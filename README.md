# Elastic Triage

[![build](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/build.yml/badge.svg)](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/build.yml)
[![codeql](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/codeql.yml/badge.svg)](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/codeql.yml)
![Java 21](https://img.shields.io/badge/Java-21-blue)
![Spring Boot 3.5](https://img.shields.io/badge/Spring%20Boot-3.5-6db33f)
![GraalVM](https://img.shields.io/badge/GraalVM-native%20image-orange)
![Terraform](https://img.shields.io/badge/Terraform-1.9%2B-7b42bc)
[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

API de classification de tickets de support sur Google Cloud Run : elle démarre de zéro quand les demandes arrivent, absorbe les pics jusqu'à quatre instances, puis revient à zéro au repos.

## Le problème

Le trafic d'un support client arrive par vagues : une panne, une facturation ratée ou une campagne marketing multiplient les tickets en quelques minutes, puis tout retombe. Une capacité fixe est soit surdimensionnée, donc payée à ne rien faire la nuit, soit sous-dimensionnée, donc saturée au moment où elle compte.

Cloud Run facture le temps de traitement des requêtes. Avec un minimum de zéro instance, un service au repos ne coûte rien ; sous la charge, il ajoute des instances en quelques secondes. La contrepartie est le **démarrage à froid** : la première requête après une période d'inactivité attend qu'une instance démarre. Ce dépôt mesure ce compromis, et le réduit avec une image native GraalVM.

## Architecture

```mermaid
flowchart LR
  client([Client]) -->|HTTPS| run[Cloud Run<br/>elastic-triage-native / -jvm]
  run --> i1[instance 1]
  run --> i2[instance …]
  run --> i4[instance 4]

  subgraph delivery[Livraison]
    gha[GitHub Actions] -->|OIDC| wif[Workload Identity<br/>Federation]
    wif --> ar[Artifact Registry]
    ar --> run
  end

  i1 -. logs JSON .-> logging[Cloud Logging]
  i1 -. traces OTLP .-> trace[Cloud Trace]
  i1 -. métriques .-> monitoring[Cloud Monitoring]
  logging <-. trace id .-> trace
```

Le service suit une architecture hexagonale : le cœur métier ne connaît ni Spring ni Google Cloud, et des tests ArchUnit le vérifient à chaque build.

```mermaid
flowchart LR
  subgraph in[adapter.in]
    web[web<br/>contrôleur, DTO, erreurs]
    health[health<br/>sonde ruleset]
  end
  subgraph core[cœur]
    app[application<br/>ClassifyTicketUseCase]
    domain[domain<br/>Classifier, règles]
  end
  subgraph out[adapter.out]
    rules[rules<br/>configuration]
    telemetry[telemetry<br/>Micrometer, OpenTelemetry]
  end
  web --> app --> domain
  app -. port .-> telemetry
  app -. port .-> rules
```

Notes de conception détaillées : [docs/architecture.md](docs/architecture.md). Décisions : [docs/adr/](docs/adr/).

## Moteur de classification

1. **Normalisation** du sujet et du corps : minuscules, décomposition Unicode (NFD) et suppression des accents, espaces regroupés. `Débité` et `DEBITE` deviennent `debite`.
2. **Règles pondérées** : chaque catégorie a une liste de mots-clés ou d'expressions, chacun avec un poids. Une règle ne correspond qu'à un mot ou une expression entière : `bug` ne correspond pas à `debugger`. Les motifs sont compilés une fois au démarrage.
3. **Score** : somme des poids des règles trouvées, par catégorie. Le score le plus élevé l'emporte.
4. **Priorité** en cas d'égalité : `SECURITY` > `BILLING` > `TECHNICAL`.
5. **Confiance** : score du gagnant divisé par le total des scores trouvés, arrondi à deux décimales. Sans aucune correspondance : `OTHER`, confiance `0.0`.

Exemple avec les règles livrées : « *Problème de paiement — je pense qu'il s'agit d'un piratage* ».

| Catégorie | Règles trouvées | Score |
|---|---|---|
| SECURITY | piratage (5) | 5 |
| BILLING | paiement (3) | 3 |

Résultat : `SECURITY`, confiance 5 / 8 = `0.63`, `matchedRules: ["piratage"]`.

Les règles et leur version sont dans [application.yml](src/main/resources/application.yml) sous `triage.rules`. Une configuration invalide (poids nul, catégorie manquante, mot-clé en double) empêche le démarrage.

## API

| Méthode | Chemin | Rôle |
|---|---|---|
| `POST` | `/api/v1/tickets/classify` | classe un ticket (aussi `/tickets/classify`) |
| `POST` | `/api/v1/tickets/classify:batch` | classe jusqu'à 100 tickets, dans l'ordre |
| `GET` | `/healthz` | vivacité |
| `GET` | `/readyz` | disponibilité : `UP` une fois les règles compilées |
| `GET` | `/v3/api-docs`, `/swagger-ui.html` | OpenAPI et Swagger UI |

Contraintes : `id` ≤ 64 caractères, `subject` ≤ 200, `body` ≤ 5000, tous non vides. Corps de requête limité à 4 Mio.

**Requête valide**

```bash
curl -s localhost:8080/api/v1/tickets/classify -H 'Content-Type: application/json' \
  -d '{"id":"T-001","subject":"Facture en double","body":"J'\''ai été débité deux fois ce mois-ci"}'
```

```json
{"id":"T-001","category":"BILLING","confidence":1.0,"matchedRules":["facture","debite"],"rulesetVersion":"2026.12.1"}
```

**Lot**

```bash
curl -s localhost:8080/api/v1/tickets/classify:batch -H 'Content-Type: application/json' \
  -d '{"tickets":[{"id":"T-001","subject":"Facture en double","body":"débité deux fois"},{"id":"T-2","body":"x"}]}'
```

```json
{"results":[{"result":{"id":"T-001","category":"BILLING","confidence":1.0,"matchedRules":["facture","debite"],"rulesetVersion":"2026.12.1"}},{"errors":[{"field":"subject","message":"must not be blank"}]}]}
```

**Champ manquant** — `400`, au format [RFC 9457 Problem Details](https://www.rfc-editor.org/rfc/rfc9457)

```bash
curl -s localhost:8080/api/v1/tickets/classify -H 'Content-Type: application/json' -d '{"id":"T-003","body":"Bonjour"}'
```

```json
{"type":"urn:elastic-triage:problem:validation","title":"Invalid ticket","status":400,"detail":"One or more fields are invalid","instance":"/api/v1/tickets/classify","errors":[{"field":"subject","message":"must not be blank"}]}
```

**Mauvais type de contenu** — `415`

```bash
curl -s localhost:8080/api/v1/tickets/classify -H 'Content-Type: text/plain' -d 'Bonjour'
```

```json
{"type":"urn:elastic-triage:problem:unsupported-media-type","title":"Unsupported media type","status":415,"detail":"Content-Type must be application/json","instance":"/api/v1/tickets/classify"}
```

Les autres erreurs suivent le même format : JSON mal formé (`400`), chemin inconnu (`404`), méthode non permise (`405`), corps trop gros (`413`), erreur interne (`500`, sans trace de pile ni message interne).

## Démarrage rapide

Prérequis : Java 21 et Docker. Pour le déploiement : `gcloud`, Terraform 1.9+ et un projet Google Cloud avec facturation.

```bash
make run             # service sur http://localhost:8080
make build           # tests, couverture, formatage, règles d'architecture
make image           # image JVM
make image-native    # image native (≈ 8 min, 7 Go de RAM pour la compilation)
docker run --rm -p 8080:8080 elastic-triage:native
```

Déploiement sur Google Cloud :

```bash
gcloud config set project <project-id>
make bootstrap       # bucket versionné pour l'état Terraform (une fois)
make push            # images dans Artifact Registry
# renseigner infra/envs/prod/terraform.tfvars (voir terraform.tfvars.example),
# avec les digests des images poussées
make infra-plan
make infra-apply
```

Les sorties Terraform donnent les URL des services et les trois variables à déclarer dans le dépôt GitHub (`GCP_PROJECT_ID`, `GCP_WIF_PROVIDER`, `GCP_DEPLOY_SA`). Ensuite, chaque tag `v*` déploie automatiquement ; `make deploy` fait la même chose depuis un poste.

## Élasticité sur Cloud Run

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

### Suivre l'élasticité dans la console

- **Nombre d'instances** : Cloud Run → service → *Métriques* → *Nombre d'instances de conteneur* (actives et inactives), ou le tableau de bord *Elastic Triage* dans Cloud Monitoring.
- **Latence** : même page, *Latences des requêtes* (p50, p95, p99), ou l'explorateur de métriques avec `run.googleapis.com/request_latencies`.
- **Retour à zéro** : après une charge, le graphique *Instances* redescend jusqu'à 0 ; `bench/scripts/scale-to-zero.sh` mesure ce délai.

## Benchmarks

Chaque commande écrit ses résultats dans `bench/results/<horodatage>/`.

| Commande | Mesure |
|---|---|
| `make bench-load` | profil k6 (montée, pic, retour au calme) sur chaque service ; export des séries Cloud Monitoring (instances, requêtes, latence) en CSV ; délai de retour à zéro |
| `make bench-coldstart` | temps jusqu'à la première réponse depuis zéro instance, JVM et native, 5 fois chacun |
| `make bench-compare` | même profil sur un service fixé à 1 instance et sur le service élastique (0 à 4) |
| `make report` | `report.md` avec tableaux et graphiques |

Seuils k6 : p95 < 300 ms et moins de 1 % d'erreurs. `bench-compare` nécessite `fixed_capacity_service = true` dans Terraform, à remettre à `false` ensuite : une instance toujours allumée est facturée.

### Résultats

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

## Observabilité

- **Logs** : une ligne JSON par événement, au format Cloud Logging (`severity`, `message`, `logging.googleapis.com/trace`, `logging.googleapis.com/spanId`). Dans l'explorateur de logs, chaque ligne mène à sa trace.
- **Identifiant de requête** : `X-Request-Id` est repris s'il est sûr (64 caractères alphanumériques au plus), sinon généré ; il est renvoyé dans la réponse et présent dans chaque log.
- **Traces** : OpenTelemetry, exportées en OTLP vers Cloud Trace. Le service suit la décision d'échantillonnage de Cloud Run et ajoute un span `classify ticket` avec la catégorie.
- **Métriques métier** dans Cloud Monitoring : `custom.googleapis.com/triage/classifications` (par catégorie) et `custom.googleapis.com/triage/classification_latency` (distribution).
- **Tableau de bord** (Terraform) : requêtes, latence p50/p95/p99, erreurs 5xx, instances, latence de démarrage, CPU, mémoire, métriques métier.
- **SLO** sur 28 jours glissants : disponibilité 99,5 %, et 95 % des requêtes sous 300 ms.
- **Alertes** : taux de 5xx > 1 %, p95 > 300 ms, consommation rapide du budget d'erreur.

## Livraison continue

À chaque tag `v*`, le workflow `deploy` :

1. s'authentifie sur Google Cloud par **Workload Identity Federation** : GitHub fournit un jeton OIDC, Google l'échange contre des identifiants de courte durée. Aucune clé JSON n'existe ; le fournisseur n'accepte que les tags `v*` de ce dépôt ;
2. construit et pousse les images JVM et native, étiquetées avec la version et le SHA du commit ;
3. déploie une **révision étiquetée sans trafic**, épinglée par digest ;
4. lance un **test de fumée** sur l'URL de cette révision : `/readyz`, puis un ticket par catégorie ;
5. bascule **100 % du trafic** si le test réussit. Sinon, le trafic reste sur la révision précédente et le job échoue ;
6. crée la release GitHub avec des notes générées.

Revenir en arrière : `gcloud run services update-traffic <service> --to-revisions <révision précédente>=100`.

## Sécurité

- Comptes de service dédiés : l'exécution n'a que l'écriture des logs, métriques et traces ; le déploiement n'a que le push dans le dépôt d'images, le déploiement des deux services et l'usage du compte d'exécution.
- Images sans root : JRE Alpine pour la JVM, distroless pour la native.
- Trivy bloque le build sur une vulnérabilité critique ; un SBOM CycloneDX accompagne chaque build ; CodeQL analyse le code Java ; Dependabot surveille Maven, Actions, Docker et Terraform.
- Les erreurs ne divulguent ni trace de pile ni message interne ; la taille des requêtes est bornée.
- Risques acceptés : Spring Boot 3.5 n'a plus de correctifs libres pour deux CVE de Spring Framework 6.2 (vues XSLT et Server-Sent Events), corrigées seulement en 7.0. Le service n'utilise aucune de ces fonctions ; [.trivyignore](.trivyignore) les justifie avec une date d'expiration, et un test d'architecture échoue si l'une d'elles apparaît. Tomcat est forcé en 10.1.62 pour ses propres correctifs.

## Coûts

Au repos, aucune instance ne tourne : le service ne coûte rien. Le CPU n'est facturé que pendant le traitement des requêtes, et quatre instances au plus bornent la facture d'un pic. Pas d'équilibreur de charge ni de ressource permanente. Les seuls coûts fixes sont le stockage des images (dix au plus, grâce à la politique de nettoyage) et l'état Terraform. Un budget mensuel alerte à 50, 90 et 100 %.

## Qualité

- Tests unitaires du moteur (normalisation, correspondance, score, égalités, confiance), tests pilotés par les données ([classification-cases.json](src/test/resources/cases/classification-cases.json)), tests web de chaque statut HTTP, test de bout en bout sur un vrai port.
- La suite tourne aussi **en image native** (`docker build -f Dockerfile.native --target test .`), sauf les tests ArchUnit et ceux qui démarrent un contexte hors du cadre de test Spring.
- **JaCoCo** : le build échoue sous 85 % de couverture de lignes sur `domain` et `application`.
- **PIT** : tests de mutation sur `domain` (`./mvnw -Ppit verify`).
- **ArchUnit** : le domaine et l'application ne dépendent que du JDK.
- **Spotless** : format Google Java Format, vérifié en CI.
- **JMH** : `./mvnw -Pjmh -DskipTests test-compile exec:exec` mesure le classement d'un ticket réaliste.

## Configuration

| Propriété | Défaut | Rôle |
|---|---|---|
| `PORT` | `8080` | port d'écoute (fourni par Cloud Run) |
| `triage.rules.version` | `2026.12.1` | version du jeu de règles, renvoyée dans chaque réponse |
| `triage.rules.categories.<catégorie>` | voir `application.yml` | mots-clés et poids |
| `triage.telemetry.enabled` | `false` | export vers Cloud Trace et Cloud Monitoring (activé sur Cloud Run) |
| `triage.telemetry.project-id` | `$GOOGLE_CLOUD_PROJECT` | projet de destination |
| `triage.cpu-cost.iterations` | `0` | travail CPU déterministe ajouté à chaque requête, **réservé aux expériences de charge** |

## Structure du dépôt

```
src/main/java    service : domain, application, adapter.in, adapter.out, config
src/test/java    tests unitaires, web, bout en bout, architecture
src/jmh/java     microbenchmark du classifieur
infra/           Terraform : modules et environnement prod, scripts d'amorçage et de déploiement
bench/           scénario k6, données, scripts de mesure et de rapport, résultats
docs/            architecture et décisions (ADR)
.github/         workflows build, deploy, CodeQL ; Dependabot
```

## Licence

[MIT](LICENSE) © Mohamed Ouijjane
