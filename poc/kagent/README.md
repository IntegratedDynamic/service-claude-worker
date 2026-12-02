# PoC Kagent (spike #34)

Déploiement minimal de Kagent par Argo CD, avec un agent Claude qui répond à une tâche simple.
**Non appliqué sur le cluster** : ce dossier n'est lu ni par le chart ni par une Application
existante. Voir `docs/AGENT_FRAMEWORK_EVALUATION.md`.

## Contenu

- `argocd-application.yaml` : trois Applications Argo CD (CRDs, chart `kagent` OCI en version épinglée, puis les manifestes de l'agent).
- `manifests/external-secret.yaml` : clé OpenRouter via ExternalSecret (OpenBao), aucun secret dans le repo.
- `manifests/store.yaml` : ServiceAccount `eso-kagent` et `SecretStore openbao-app` (rôle OpenBao `kagent`).
- `manifests/modelconfig.yaml` : `ModelConfig` Claude via OpenRouter (provider OpenAI, `openAI.baseUrl` OpenRouter, modèle `openrouter/auto` (routeur OpenRouter, choix du modèle par requête)).
- `manifests/agent.yaml` : agent `poc-hello`, sans outil.

## Prérequis

- Un cluster de **test** avec Argo CD et ESO. Le `SecretStore` `openbao-app` et son ServiceAccount `eso-kagent` sont dans `manifests/store.yaml`.
- Dans OpenBao, `kv/apps/kagent/openrouter` avec la propriété `OPENROUTER_API_KEY`
  (à créer côté infra, pas dans ce repo).
- Chart `1.0.1` (vérifier la dernière stable). Le PoC n'active pas l'Agent Substrate.
  La doc 1.x demande PostgreSQL : **(à vérifier)** si le chart en embarque une par défaut,
  sinon la fournir (secrets `kagent-postgres-*`, hors repo).

## Tester

1. Appliquer `argocd-application.yaml` sur le cluster de test et attendre `Synced/Healthy`.
2. Valider les manifestes : `kubectl apply --dry-run=server -f poc/kagent/manifests/`.
3. Vérifier que le secret existe : `kubectl -n kagent get secret kagent-openrouter` (sans l'afficher).
4. Interroger l'agent :
   - UI : `kubectl -n kagent port-forward svc/kagent-ui 8080:8080`, ouvrir l'agent `poc-hello`, envoyer « Résume en une phrase ce qu'est GitOps. »
   - A2A : `kubectl -n kagent port-forward svc/kagent-controller 8083:8083`, puis lire l'AgentCard `/.well-known/agent.json` de l'agent **(chemin exact à vérifier)**.
5. Attendu : une réponse courte en français, générée par Claude (routée par OpenRouter).

Nettoyage : supprimer les Applications Argo CD (le `prune` retire les ressources).
