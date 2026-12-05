# Alternative : Google Cloud Run

Azure Container Apps est la plateforme principale du projet (voir le [README](../../README.md)). Le déploiement sur Google Cloud Run reste dans le dépôt, complet et documenté, comme alternative : même service, même modèle serverless avec retour à zéro. Décision : [ADR 8](../adr/0008-azure-container-apps-instead-of-cloud-run.md).

Ce qui est propre à Google Cloud :

- Terraform : [infra/envs/prod/](../../infra/envs/prod/) et [infra/modules/](../../infra/modules/) (état dans un bucket GCS) ;
- scripts : [infra/bootstrap/](../../infra/bootstrap/), [infra/scripts/deploy.sh](../../infra/scripts/deploy.sh), [bench/scripts/](../../bench/scripts/) (hors `azure/`) ;
- workflow : [deploy.yml](../../.github/workflows/deploy.yml) (`deploy-cloud-run`), lancé à la main sur un tag `v*` ;
- cibles `gcp-*` du Makefile ;
- profil Spring `gcp` ([application-gcp.yml](../../src/main/resources/application-gcp.yml)) : logs au format Cloud Logging, métriques vers Cloud Monitoring, traces vers Cloud Trace. Le module Terraform Cloud Run l'active (`SPRING_PROFILES_ACTIVE=gcp`).

## Déploiement

Prérequis : `gcloud`, Terraform 1.9+ et un projet Google Cloud avec facturation.

```bash
gcloud config set project <project-id>
make gcp-bootstrap       # bucket versionné pour l'état Terraform (une fois)
make gcp-push            # images dans Artifact Registry
# renseigner infra/envs/prod/terraform.tfvars (voir terraform.tfvars.example),
# avec les digests des images poussées
make gcp-infra-plan
make gcp-infra-apply
```

Les sorties Terraform donnent les URL des services et les trois variables à déclarer dans le dépôt GitHub (`GCP_PROJECT_ID`, `GCP_WIF_PROVIDER`, `GCP_DEPLOY_SA`). Ensuite, le workflow `deploy-cloud-run` se lance à la main (*Actions → deploy-cloud-run → Run workflow*, sur un tag `v*`) ; `make gcp-deploy` fait la même chose depuis un poste.

### Élasticité sur Cloud Run

| Réglage | Valeur | Effet |
|---|---|---|
| Instances min / max | 0 / 4 | zéro coût au repos ; plafond de coût et de charge |
| Concurrence | 20 | une instance traite 20 requêtes à la fois ; au-delà, Cloud Run en démarre une autre |
| CPU / mémoire | 1 vCPU / 512 Mio | par instance |
| Allocation CPU | pendant les requêtes | pas de CPU facturé entre les requêtes |
| Startup CPU boost | activé | CPU supplémentaire pendant le démarrage |
| Sonde de démarrage | `/readyz` | aucune requête avant que les règles soient compilées |
| Délai de requête | 30 s | |

Cloud Run décide du nombre d'instances à partir des requêtes en cours et de l'utilisation CPU : avec une concurrence de 20, 60 requêtes simultanées demandent au moins trois instances. Quand le trafic s'arrête, les instances inactives sont arrêtées après quelques minutes, jusqu'à zéro.

**Démarrages à froid.** Une instance JVM charge des milliers de classes et prépare le contexte Spring au premier démarrage. Deux leviers :

- l'**image JVM** embarque une archive CDS (Class Data Sharing) produite pendant le build ;
- l'**image native** est compilée à l'avance par GraalVM : pas de JIT à chauffer, contexte Spring pré-calculé (AOT), mémoire plus faible.

Les deux images tournent côte à côte (`elastic-triage-jvm` et `elastic-triage-native`) pour les comparer avec le même trafic.

**Arrêt propre.** À l'arrêt d'une instance, Cloud Run envoie `SIGTERM` puis laisse 10 secondes : le service termine les requêtes en cours (arrêt gracieux, 6 s), puis envoie les dernières traces et métriques.

#### Suivre l'élasticité dans la console

- **Nombre d'instances** : Cloud Run → service → *Métriques* → *Nombre d'instances de conteneur* (actives et inactives), ou le tableau de bord *Elastic Triage* dans Cloud Monitoring.
- **Latence** : même page, *Latences des requêtes* (p50, p95, p99), ou l'explorateur de métriques avec `run.googleapis.com/request_latencies`.
- **Retour à zéro** : après une charge, le graphique *Instances* redescend jusqu'à 0 ; `bench/scripts/scale-to-zero.sh` mesure ce délai.

### Benchmarks

Chaque commande écrit ses résultats dans `bench/results/<horodatage>/`.

| Commande | Mesure |
|---|---|
| `make gcp-bench-load` | profil k6 (montée, pic, retour au calme) sur chaque service ; export des séries Cloud Monitoring (instances, requêtes, latence) en CSV ; délai de retour à zéro |
| `make gcp-bench-coldstart` | temps jusqu'à la première réponse depuis zéro instance, JVM et native, 5 fois chacun |
| `make gcp-bench-compare` | même profil sur un service fixé à 1 instance et sur le service élastique (0 à 4) |
| `make report` | `report.md` avec tableaux et graphiques |

Seuils k6 : p95 < 300 ms et moins de 1 % d'erreurs. `bench-compare` nécessite `fixed_capacity_service = true` dans Terraform, à remettre à `false` ensuite : une instance toujours allumée est facturée.

#### Résultats

Ces tableaux sont remplis à partir d'exécutions réelles ; ils restent vides tant qu'aucune n'a été faite.

| Service | p95 (ms) | Erreurs (%) | Débit (req/s) | Instances max | Retour à zéro (s) |
|---|---|---|---|---|---|
| fixe (1 instance) | | | | | |
| élastique JVM (0–4) | | | | | |
| élastique native (0–4) | | | | | |

| Démarrage à froid | Médiane (ms) | Min (ms) | Max (ms) |
|---|---|---|---|
| JVM | | | |
| native | | | |

### Observabilité

- **Logs** : une ligne JSON par événement, au format Cloud Logging (`severity`, `message`, `logging.googleapis.com/trace`, `logging.googleapis.com/spanId`). Dans l'explorateur de logs, chaque ligne mène à sa trace.
- **Identifiant de requête** : `X-Request-Id` est repris s'il est sûr (64 caractères alphanumériques au plus), sinon généré ; il est renvoyé dans la réponse et présent dans chaque log.
- **Traces** : OpenTelemetry, exportées en OTLP vers Cloud Trace. Le service suit la décision d'échantillonnage de Cloud Run et ajoute un span `classify ticket` avec la catégorie.
- **Métriques métier** dans Cloud Monitoring : `custom.googleapis.com/triage/classifications` (par catégorie) et `custom.googleapis.com/triage/classification_latency` (distribution).
- **Tableau de bord** (Terraform) : requêtes, latence p50/p95/p99, erreurs 5xx, instances, latence de démarrage, CPU, mémoire, métriques métier.
- **SLO** sur 28 jours glissants : disponibilité 99,5 %, et 95 % des requêtes sous 300 ms.
- **Alertes** : taux de 5xx > 1 %, p95 > 300 ms, consommation rapide du budget d'erreur.

### Livraison continue

Lancé à la main sur un tag `v*`, le workflow `deploy-cloud-run` :

1. s'authentifie sur Google Cloud par **Workload Identity Federation** : GitHub fournit un jeton OIDC, Google l'échange contre des identifiants de courte durée. Aucune clé JSON n'existe ; le fournisseur n'accepte que les tags `v*` de ce dépôt ;
2. construit et pousse les images JVM et native, étiquetées avec la version et le SHA du commit ;
3. déploie une **révision étiquetée sans trafic**, épinglée par digest ;
4. lance un **test de fumée** sur l'URL de cette révision : `/readyz`, puis un ticket par catégorie ;
5. bascule **100 % du trafic** si le test réussit. Sinon, le trafic reste sur la révision précédente et le job échoue.

La release GitHub est créée par le workflow Azure (`deploy-azure`).

Revenir en arrière : `gcloud run services update-traffic <service> --to-revisions <révision précédente>=100`.

### Coûts

Au repos, aucune instance ne tourne : le service ne coûte rien. Le CPU n'est facturé que pendant le traitement des requêtes, et quatre instances au plus bornent la facture d'un pic. Pas d'équilibreur de charge ni de ressource permanente. Les seuls coûts fixes sont le stockage des images (dix au plus, grâce à la politique de nettoyage) et l'état Terraform. Un budget mensuel alerte à 50, 90 et 100 %.
