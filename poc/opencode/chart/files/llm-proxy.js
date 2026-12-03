// Native sidecar that keeps the model key out of the agent container: the agent
// talks to 127.0.0.1, the key is added here. It also bounds what the key can buy:
// one endpoint, one model, a capped number of calls per task.
const http = require("http");
const https = require("https");

const KEY = process.env.OPENROUTER_API_KEY;
const MODEL = process.env.ALLOWED_MODEL;
const MAX = Number(process.env.MAX_REQUESTS || 40);
const UPSTREAM = new URL(process.env.UPSTREAM || "https://openrouter.ai/api/v1");
const PORT = Number(process.env.PORT || 8099);
let calls = 0;

function refuse(res, status, message) {
  console.error(`llm-proxy: ${status} ${message}`);
  res.writeHead(status, { "content-type": "application/json" });
  res.end(JSON.stringify({ error: { message, code: status } }));
}

http
  .createServer((req, res) => {
    if (req.url === "/healthz") return res.end("ok");
    if (req.method !== "POST" || req.url !== "/v1/chat/completions") return refuse(res, 404, `${req.method} ${req.url} not allowed`);
    const chunks = [];
    let size = 0;
    req.on("data", (c) => {
      size += c.length;
      if (size > 8e6) req.destroy();
      else chunks.push(c);
    });
    req.on("end", () => {
      let body;
      try {
        body = JSON.parse(Buffer.concat(chunks));
      } catch {
        return refuse(res, 400, "invalid JSON");
      }
      if (body.model !== MODEL) return refuse(res, 403, `model ${body.model} not allowed`);
      if (++calls > MAX) return refuse(res, 429, `more than ${MAX} calls in one task`);
      // OpenRouter extras that pick other models or add billed features.
      delete body.models;
      delete body.route;
      delete body.plugins;
      const data = JSON.stringify(body);
      const client = UPSTREAM.protocol === "http:" ? http : https;
      const up = client.request(
        `${UPSTREAM.href.replace(/\/$/, "")}/chat/completions`,
        {
          method: "POST",
          headers: {
            authorization: `Bearer ${KEY}`,
            "content-type": "application/json",
            "content-length": Buffer.byteLength(data),
            accept: req.headers.accept || "*/*",
          },
        },
        (r) => {
          console.error(`llm-proxy: call ${calls}/${MAX} -> ${r.statusCode}`);
          res.writeHead(r.statusCode, { "content-type": r.headers["content-type"] || "application/json" });
          r.pipe(res);
        },
      );
      up.on("error", (e) => refuse(res, 502, e.message));
      up.end(data);
    });
  })
  .listen(PORT, "127.0.0.1", () => console.error(`llm-proxy: 127.0.0.1:${PORT}, model ${MODEL}`));

process.on("SIGTERM", () => process.exit(0));
