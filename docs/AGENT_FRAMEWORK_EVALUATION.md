# Évaluation d'un framework agentique (spike #34)

Statut : spike. Rien n'est déployé. Les informations viennent de la doc publique de
chaque projet, lue le 2026-12-02 ; ce qui n'a pas pu être confirmé est marqué **(à vérifier)**.
Aucune des options n'a été exécutée sur un cluster.

## Besoin

Orchestrer des agents sur le cluster (Scaleway, GitOps Argo CD) sans câbler à la main chaque
déclencheur, avec Claude comme modèle, sans SaaS obligatoire, sans secret dans le repo.

## Comparatif

| Critère | Kagent | Kagenti | Claude Agent SDK (+ Job/Argo Events actuel) |
|---|---|---|---|
| Nature | Framework Kubernetes-native : agents, modèles et outils MCP déclarés en CRD (`Agent`, `ModelConfig`, `RemoteMCPServer`) | Plateforme Kubernetes pour agents (identité, passerelle MCP, A2A) **(à vérifier : la page lue décrit un projet parent, périmètre non confirmé)** | SDK de code (Python/TS), pas de plan de contrôle K8s |
| Périmètre | Contrôleur + UI + CLI + API A2A/MCP | Installeur de plateforme, accent identité/sécurité | Boucle d'agent dans un process ; l'orchestration reste à écrire |
| Maturité | Projet CNCF, version 1.0.x ; pas de mise à jour en place depuis 0.10.x | Plus jeune **(à vérifier)** | Maintenu par Anthropic |
| Argo CD / GitOps | Bon : charts Helm OCI (`kagent-crds`, `kagent`) + manifests CRD, donc Applications Argo CD | Installeur dédié, intégration GitOps **(à vérifier)** | Déjà en place (chart + Job), mais tout est à écrire |
| Claude | `ModelConfig` `provider: Anthropic` documenté | Non confirmé | Natif |
| Secrets | Secret K8s référencé par `apiKeySecret`/`apiKeySecretKey`, compatible avec l'ExternalSecret/OpenBao déjà utilisé ici | Non confirmé | Token injecté comme aujourd'hui |
| Sécurité / isolation | RBAC par namespace via CRD ; option « Agent Substrate » (bac à sable gVisor, SPIFFE) qui exige Kubernetes ≥ 1.37, PostgreSQL et un stockage objet | Identité des workloads (SPIFFE) **(à vérifier)** | Isolation = celle du Job (déjà maîtrisée) |
| Dépendances | PostgreSQL requis par la doc 1.x **(à vérifier : chemin minimal)** | Plus lourd **(à vérifier)** | Aucune |
| Licence | Apache 2.0 | Apache 2.0 | Conditions Anthropic, pas une licence OSS permissive **(à vérifier)** |
| SaaS obligatoire | Non | Non | Non (API Claude, comme aujourd'hui) |

## Choix

**Kagent**, parce que c'est le seul des trois qui apporte un plan de contrôle déclaratif
(agents, modèles, outils en CRD) déployable par Argo CD, avec Claude et des Secrets
Kubernetes documentés, sous Apache 2.0 et en projet CNCF.

## Risques

- **Maturité 1.0** : API CRD qui bouge (la doc mélange `v1alpha2` et `v1alpha3`) ; épingler la version du chart et relire les CRD à chaque montée.
- **Prérequis lourds pour l'isolation forte** : Agent Substrate demande Kubernetes ≥ 1.37, PostgreSQL et un stockage objet. Le PoC l'évite ; la version du cluster Scaleway est à confirmer.
- **Surface d'attaque** : un contrôleur avec droits dans le cluster et une UI ; ne pas l'exposer sans authentification.
- **Souveraineté partielle** : l'appel au modèle reste un appel à l'API Claude (externe), comme le worker actuel ; seul l'hébergement du framework est souverain.
- **Chevauchement avec le worker** : Kagent ne remplace pas GitHub → NATS → Job ; la migration est hors périmètre.
- **PoC non exécuté** : les manifestes n'ont pas été appliqués. `apiVersion` et noms de champs viennent de la doc et doivent être validés sur un cluster de test (`kubectl apply --dry-run=server`).

## Suite proposée

1. Valider le PoC sur un cluster de test (voir `poc/kagent/README.md`).
2. Décider si l'état PostgreSQL est acceptable, sinon réévaluer.
3. Ensuite seulement, une issue pour intégrer un agent au flux du worker.
