#!/usr/bin/env node
// GitHub App installation tokens, with the App private key kept out of the Claude
// container (#28).
//
//   gh-app-token.js serve   In the `gh-app-token` sidecar only. Reads the App
//                           credentials (GITHUB_APP_DIR, default /etc/github-app:
//                           app-id, installation-id, private-key), mints installation
//                           tokens, caches each one until 5 min before it expires,
//                           and hands it out on a unix socket.
//   gh-app-token.js         Client. Connects to the socket and prints a token on
//                           stdout. Never touches GITHUB_APP_DIR.
//
// GH_APP_SOCKET: socket path, default /run/gh-app/token.sock (an emptyDir shared by
// both containers). GITHUB_API_URL: default https://api.github.com (tests point it
// at a local stub). Protocol: one line per connection, `ok <token>` or
// `error <message>`. Nothing is logged that contains a token or the key.
const fs = require("fs");
const net = require("net");
const path = require("path");
const crypto = require("crypto");

const SOCKET = process.env.GH_APP_SOCKET || "/run/gh-app/token.sock";
const API = (process.env.GITHUB_API_URL || "https://api.github.com").replace(/\/$/, "");
const REFRESH_MARGIN_MS = 5 * 60 * 1000;

function serve() {
  const dir = process.env.GITHUB_APP_DIR || "/etc/github-app";
  const appId = fs.readFileSync(`${dir}/app-id`, "utf8").trim();
  const installationId = fs.readFileSync(`${dir}/installation-id`, "utf8").trim();
  const privateKey = crypto.createPrivateKey(fs.readFileSync(`${dir}/private-key`, "utf8"));

  const b64url = (s) => Buffer.from(s).toString("base64url");
  function jwt() {
    const now = Math.floor(Date.now() / 1000);
    const header = b64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
    const payload = b64url(JSON.stringify({ iat: now - 60, exp: now + 540, iss: appId }));
    const sig = crypto.sign("RSA-SHA256", Buffer.from(`${header}.${payload}`), privateKey);
    return `${header}.${payload}.${sig.toString("base64url")}`;
  }

  let cached = null; // {token, expiresAt (ms)}
  let inflight = null; // one mint at a time, shared by concurrent clients
  async function mint() {
    const res = await fetch(`${API}/app/installations/${installationId}/access_tokens`, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${jwt()}`,
        Accept: "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
      },
    });
    const body = await res.json().catch(() => ({}));
    if (!res.ok || !body.token) throw new Error(`github ${res.status}: ${body.message || "no token"}`);
    const expiresAt = Date.parse(body.expires_at) || Date.now() + 60 * 60 * 1000;
    return { token: body.token, expiresAt };
  }
  async function token() {
    if (cached && Date.now() < cached.expiresAt - REFRESH_MARGIN_MS) return cached.token;
    if (!inflight) {
      inflight = mint()
        .then((t) => (cached = t))
        .finally(() => (inflight = null));
    }
    return (await inflight).token;
  }

  fs.mkdirSync(path.dirname(SOCKET), { recursive: true });
  fs.rmSync(SOCKET, { force: true }); // stale socket from a previous run
  // Socket mode 0660: this process runs as uid 0 with the pod's gid 1000, so the
  // claude uid (group 1000) can connect, and nobody else.
  process.umask(0o117);
  const server = net.createServer((conn) => {
    conn.on("error", () => {});
    token().then(
      (t) => conn.end(`ok ${t}\n`),
      (err) => {
        console.error(`gh-app-token: ${err.message}`);
        conn.end(`error ${err.message}\n`);
      },
    );
  });
  server.listen(SOCKET, () => console.error(`gh-app-token: serving on ${SOCKET}`));
  const stop = () => server.close(() => process.exit(0));
  process.on("SIGTERM", stop);
  process.on("SIGINT", stop);
}

function client() {
  const attempts = 10; // the sidecar may still be starting: retry ~10 s
  const tryOnce = (left) => {
    let data = "";
    const conn = net.createConnection(SOCKET);
    conn.setEncoding("utf8");
    conn.on("data", (d) => (data += d));
    conn.on("end", () => {
      const line = data.trim();
      if (line.startsWith("ok ")) {
        process.stdout.write(line.slice(3));
      } else {
        console.error(`gh-app-token: ${line.replace(/^error /, "") || "empty answer"}`);
        process.exitCode = 1;
      }
    });
    conn.on("error", (err) => {
      if (left > 1 && (err.code === "ENOENT" || err.code === "ECONNREFUSED")) {
        setTimeout(() => tryOnce(left - 1), 1000);
      } else {
        console.error(`gh-app-token: ${SOCKET}: ${err.message}`);
        process.exitCode = 1;
      }
    });
  };
  tryOnce(attempts);
}

if (process.argv[2] === "serve") serve();
else if (process.argv.length > 2) {
  console.error("usage: gh-app-token.js [serve]");
  process.exit(2);
} else client();
