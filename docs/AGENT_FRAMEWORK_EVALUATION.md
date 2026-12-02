# Évaluation d'un framework agentique (issue #34)

Statut : spike. Aucun déploiement sur le cluster, aucune migration du worker actuel.

## Méthode et niveau de confiance

Les faits sur Kagent viennent de sa documentation et de son README (lus pendant ce spike).
Pour les autres candidats, les infos sont de moindre qualité : **à revérifier avant toute décision
d'adoption**. Les cases marquées « ? » n'ont pas pu être confirmées.

## Candidats

| Critère | **Kagent** | **Kagenti** | **Claude Agent SDK + Argo Events/KEDA** (câblage maison, = worker actuel étendu) |
|---|---|---|---|
| Périmètre | Agents définis en CRD (`Agent`, `ModelConfig`, `RemoteMCPServer`), contrôleur, UI, CLI, API A2A/MCP, sessions (PostgreSQL) | Plateforme Kubernetes pour agents (identité, déploiement) ; périmètre exact à confirmer | SDK d'agent + orchestration d'événements/Jobs déjà en place |
| Maturité | Projet CNCF (Sandbox), « en développement actif », API `v1alpha2`. Thoughtworks Radar : *Trial* | ? (le README consulté était ambigu) | SDK stable ; l'orchestration est à écrire et maintenir par nous |
| Argo CD / GitOps | Bon : tout est CRD, charts Helm OCI (`kagent-crds`, `kagent`), `providers: null` permet de gérer `ModelConfig` en GitOps | ? | Natif : c'est déjà notre chart |
| Claude comme modèle | Oui, provider `Anthropic` (clé API dans un Secret). Le support dépend du « harness » | ? | Natif |
| Secrets | Secret K8s référencé par `ModelConfig` (`apiKeySecret`) → compatible ESO/OpenBao | ? | Déjà ESO/OpenBao |
| Sécurité / RBAC / isolation | RBAC K8s standard, `requireApproval` sur les outils (human-in-the-loop). Les outils Kubernetes fournis sont puissants : à restreindre par `toolNames` et RBAC minimal. Isolation par agent à valider | Annonce identité (AuthBridge) ; à confirmer | Isolation par Job éphémère, déjà en place |
| Licence | Apache 2.0 | Apache 2.0 (selon le README consulté) | SDK : conditions Anthropic ; Argo/KEDA Apache 2.0 |
| Dépendance SaaS | Aucune obligatoire (PostgreSQL + fournisseur de modèle) | ? | Aucune |

## Choix

**Kagent** : seul candidat vérifié qui soit Kubernetes-native, OSS (Apache 2.0), CNCF, déployable
par Argo CD via des CRD, avec Claude supporté, et sans service SaaS obligatoire.

## Risques

1. **Maturité** : Sandbox CNCF, API `v1alpha2` : les CRD peuvent casser entre versions. Épingler les versions de chart.
2. **Authentification Claude** : le worker utilise un token `claude setup-token` (abonnement). Le provider `Anthropic` de Kagent attend une **clé API** facturée à l'usage. Il faut une clé API dans OpenBao ; ne pas réutiliser le token d'abonnement dans un framework tiers.
3. **Surface d'attaque** : les outils K8s fournis (dont suppression de ressources) donnent beaucoup de pouvoir. Le PoC n'en donne **aucun** à l'agent.
4. **Stockage** : sessions en PostgreSQL à héberger (à prévoir côté Scaleway).
5. **Redondance** : Kagent ne remplace pas le déclenchement GitHub → Argo Events → KEDA ; il remplacerait seulement l'étape « exécuter l'agent ». À trancher dans une issue ultérieure.
6. **Évaluation incomplète** : Kagenti et d'autres alternatives (ex. un SDK type LangGraph) n'ont pas été évalués à fond.
7. **Non testé** : le PoC n'a pas été déployé (hors périmètre) ; ses manifestes n'ont pas été validés contre un cluster.

## PoC

Voir `poc/kagent/README.md`.
