# PoC opencode : exécuteur d'agents piloté par événements (#46)

Un commentaire `/opencode` sur une issue ou une PR de ce repo lance un Job `opencode run`,
et la réponse revient sur le fil. Piste parallèle au PoC kagent (`poc/kagent`).

**Statut : désactivé (`opencode.enabled: false`), jamais exécuté sur le cluster.** La chaîne a
été essayée en local (voir « Ce qui est vérifié »).

## Décision

`webhook GitHub → EventSource Argo Events → NATS JetStream → KEDA ScaledJob → opencode run`

| Choix | Raison |
|---|---|
| Job éphémère, pas `opencode serve` | Rien de partagé entre deux demandes (fichiers, sessions, processus), 0 pod au repos, pas d'API à protéger. Le démarrage coûte environ 1 s : un serveur chaud n'y gagnerait presque rien. |
| Réutiliser l'EventSource, le bus et la GitHub App du worker | Seul ajout : un consumer, un ScaledJob et une clé de modèle. |
| Pas de Sensor | Comme pour le worker : l'EventSource publie déjà sur le stream, et le filtre est dans `fetch.sh`. |
| Aucun projet communautaire | Voir ci-dessous. |
| opencode 2.4.4 | La branche 2 est celle vers laquelle opencode 1 propose de migrer. Version et empreinte épinglées dans `image/Dockerfile`. |
| OpenRouter, `openrouter/auto` | Même modèle que le PoC kagent, pour comparer. Une ligne à changer (`values.yaml`, `model`). À trancher (#34 demandait Claude). |

### Projets communautaires (lus le 3 décembre 2026, aucun essayé)

- [KubeOpenCode](https://github.com/kubeopencode/kubeopencode) : le plus proche (CRD `Task`/`Agent`,
  déclenchement délégué à Argo Events), mais **dépôt archivé le 1er décembre 2026**.
- [k8s-opencode](https://github.com/timothyclin/k8s-opencode) : serveurs persistants par
  utilisateur, derrière Tailscale ; aucun déclenchement par événement décrit.
- [opencode-scale](https://github.com/ssyhape-pixel/opencode-scale) : Temporal, Kong et LiteLLM en
  plus ; deux commits sur `main`.

## Un Job, trois étapes

| Conteneur | Rôle | Secrets à sa portée |
|---|---|---|
| `gh-app-token` (sidecar) | jetons d'installation sur un socket | clé de la GitHub App |
| `llm-proxy` (sidecar) | ajoute la clé du modèle, un seul modèle, 40 appels au plus | clé OpenRouter |
| `fetch` | lit l'événement, filtre, clone, écrit le prompt | NATS, socket GitHub |
| `agent` | `opencode run` | **aucun** |
| `publish` | poste la réponse et la réaction | socket GitHub |

Le **contrat de l'exécuteur** tient dans `files/agent.sh` : il lit `/task/prompt.txt` et
`/task/repo`, il écrit `/out/events.jsonl` et `/out/rc`. Changer de moteur, c'est remplacer ce
conteneur et la lecture de `events.jsonl` dans `publish.sh`.

Garde-fous :

- Le repo est public : seuls `OWNER`, `MEMBER` et `COLLABORATOR` déclenchent, et le mot
  `/opencode` doit commencer une ligne.
- La config et les plugins du dépôt cloné ne sont **pas** chargés
  (`OPENCODE_DISABLE_PROJECT_CONFIG=1`).
- Config gérée dans `/etc/opencode` : tout est refusé sauf lire, chercher, éditer et le shell.
- Pas de jeton de ServiceAccount, pas d'entrée réseau, sortie limitée à GitHub, OpenRouter, NATS
  et DNS (`CiliumNetworkPolicy`).
- L'agent ne peut ni pousser ni ouvrir de PR : il répond, c'est tout.
- `publish` traite `/out` comme des données (liens symboliques refusés, mentions `@` neutralisées).

## Constats sur opencode 2.4.4

Essais en conteneur contre un faux modèle, la doc publique ne couvrant pas ces points.

- Un plugin dans `.opencode/` du dépôt courant s'exécute au démarrage et lit l'environnement.
  `OPENCODE_DISABLE_PROJECT_CONFIG=1` l'empêche (variable non documentée, trouvée dans le
  binaire : **à revérifier à chaque montée de version**).
- L'outil `shell` voit les variables d'environnement, donc une clé passée au processus.
- Un outil refusé par les permissions laisse le code de sortie à 0 ; une erreur du fournisseur
  donne 1.
- Sans `--title`, un second modèle (`openai/gpt-6-luna-pro`) est appelé pour nommer la session.
- Les permissions filtrent des chaînes de commande : ce n'est pas une frontière de sécurité.
  La frontière est le conteneur sans secret.

## Ce qui est vérifié

En local avec Docker : NATS JetStream réel, image du worker et image de l'agent (arm64), mêmes
scripts et mêmes montages par étape, **GitHub et le modèle simulés**.

- Événement → clone → appel d'outil → commentaire et réactions.
- Depuis l'agent : clé factice, ni `/meta`, ni credentials NATS, ni socket GitHub.
- Auteur extérieur et commande citée ignorés ; modèle non autorisé et dépassement du quota
  refusés par le proxy ; erreur du fournisseur signalée sur le fil.
- `helm lint`, `kubeconform` (17 ressources), `shellcheck`.

**Non vérifié** : KEDA, Argo CD, la `CiliumNetworkPolicy` (dont le libellé de CoreDNS), le
secret OpenBao, un vrai modèle, le vrai GitHub, l'image amd64 à l'exécution (elle plante sous
émulation sur Mac ; le `Dockerfile` lance `opencode --version`, donc la CI le dira).

## Comparaison

| Critère | opencode (ce PoC) | worker `claude -p` | kagent 1.0.1 |
|---|---|---|---|
| Essai réel | local, GitHub et modèle simulés | en service sur le cluster | déployé, **ne démarre pas** : exige Agent Substrate (`dial ate-api`) |
| À opérer en plus du socle | 1 image, 1 ScaledJob, 1 consumer | 1 image, 1 ScaledJob, 1 consumer | contrôleur, UI, CRD, PostgreSQL, et Agent Substrate |
| Événements | NATS + KEDA | NATS + KEDA | pas de déclencheur GitHub : colle à écrire (non essayé) |
| Isolation | Job ; agent sans secret ; sortie réseau filtrée (non vérifiée) | Job ; clé de l'App isolée, jeton GitHub et login Claude dans le conteneur de l'agent | selon la doc, Agent Substrate (non essayé) |
| Choix du modèle | tout fournisseur géré par opencode | Claude seulement | `ModelConfig`, plusieurs fournisseurs (non essayé) |
| Coût au repos | 0 pod | 0 pod | services permanents |
| Coût par demande | jeton à l'usage (**non mesuré**) | abonnement | jeton à l'usage (non mesuré) |
| Démarrage, mémoire | environ 1 s hors modèle, 371 Mio de pic (local, arm64) | non mesurés | non mesurés |
| Observabilité | événements JSON dans les logs, jetons et coût par tâche | sortie texte | UI et traces selon la doc (non essayé) |

Le tableau n'est **pas complet** au sens de #46 : il manque les essais sur le cluster avec un
vrai modèle, et kagent n'a jamais répondu.

## Risques

- opencode bouge vite (2.x récent, doc incomplète) ; le comportement vérifié peut changer.
- Chaque événement GitHub lance un pod par consumer (un de plus qu'aujourd'hui), même sans
  commande.
- `openrouter/auto` choisit le modèle : coût et qualité variables, borne par le nombre d'appels
  seulement. Poser une limite de crédit sur la clé.
- Un texte hostile peut faire dire n'importe quoi à l'agent, ou dépenser le quota de la tâche.
- La clé OpenRouter est partagée avec le PoC kagent.

## Activer

1. Merger le changement `infrastructure` qui donne au rôle `service-claude-worker` la lecture de
   `kv/apps/kagent/openrouter`, et vérifier que le secret existe.
2. Merger ce PoC (toujours désactivé) : la CI pousse
   `ghcr.io/integrateddynamic/service-claude-worker-opencode`. Rendre le package public.
3. Passer `opencode.enabled` à `true` dans `chart/values.yaml`.
4. Commenter `/opencode …` sur une issue, puis vérifier le Job, ses logs (`fetch`, `agent`,
   `llm-proxy`, `publish`) et la réponse.

Point ouvert : l'ApplicationSet `service-repos` ne suit que `main`, il n'y a donc pas d'essai de
cette branche sur le cluster avant merge.
