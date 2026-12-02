# PoC Kagent (issue #34)

Déploiement minimal de Kagent par Argo CD, avec un agent sans outil qui répond à une tâche simple, modèle Claude.
**Non déployé et non testé sur un cluster** : à relire avant usage.

## Contenu

- `argocd/application-crds.yaml` : chart `kagent-crds` (sync-wave 0).
- `argocd/application-kagent.yaml` : chart `kagent` avec `providers: null` (le chart ne crée ni Secret ni ModelConfig), plus les `manifests/`.
- `manifests/` : `ExternalSecret` (clé API Anthropic depuis OpenBao), `ModelConfig`, `Agent` `hello-agent` (aucun outil), namespace `kagent`.

Aucun secret dans le repo : la clé vient d'OpenBao via ESO (chemin `kv/apps/kagent/anthropic`, clé `ANTHROPIC_API_KEY`,
à créer à la main et à autoriser côté infra, hors de ce repo). La `SecretStore` `openbao-app` du namespace `kagent`
est à créer sur le modèle de `chart/templates/store.yaml`.

## Prérequis

- Adapter `repoURL` si les manifestes sont copiés dans le repo GitOps.
- Vérifier et épingler `targetRevision` des charts (0.10.7 est la version du CLI citée par la doc, pas confirmée pour les charts).
- PostgreSQL pour les sessions : voir les valeurs du chart pour autre chose qu'un PoC.

## Tester

1. Faire appliquer les deux `Application` par Argo CD depuis le repo GitOps (pas à la main).
2. Vérifier : `kubectl -n kagent get agent hello-agent` indique l'agent prêt.
3. Invoquer :
   ```sh
   kagent invoke --agent hello-agent -t "Que fait Argo CD ?"
   ```
   ou ouvrir l'UI (`kagent dashboard`) et choisir `kagent/hello-agent`.
4. Attendu : une réponse en texte de Claude. L'agent n'a aucun outil.
