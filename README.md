# Elastic Triage

[![build](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/build.yml/badge.svg)](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/build.yml)
[![deploy-azure](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/deploy-azure.yml/badge.svg)](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/deploy-azure.yml)
[![codeql](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/codeql.yml/badge.svg)](https://github.com/MohamedOuijjane/elastic-triage/actions/workflows/codeql.yml)
![Azure Container Apps](https://img.shields.io/badge/Azure-Container%20Apps-0078d4)
![Java 21](https://img.shields.io/badge/Java-21-blue)
![Spring Boot 3.5](https://img.shields.io/badge/Spring%20Boot-3.5-6db33f)
![GraalVM](https://img.shields.io/badge/GraalVM-native%20image-orange)
![Terraform](https://img.shields.io/badge/Terraform-1.9%2B-7b42bc)
[![License: MIT](https://img.shields.io/badge/license-MIT-lightgrey)](LICENSE)

API de classification de tickets de support sur **Azure Container Apps** : elle démarre de zéro réplica quand les demandes arrivent, absorbe les pics jusqu'à quatre réplicas, puis revient à zéro au repos. Image native GraalVM, infrastructure en Terraform, mesures avec k6 et Azure Monitor.

Une variante Google Cloud Run, complète, reste dans le dépôt : [docs/alternatives/cloud-run.md](docs/alternatives/cloud-run.md).

## Le problème

Le trafic d'un support client arrive par vagues : une panne, une facturation ratée ou une campagne marketing multiplient les tickets en quelques minutes, puis tout retombe. Une capacité fixe est soit surdimensionnée, donc payée à ne rien faire la nuit, soit sous-dimensionnée, donc saturée au moment où elle compte.

Azure Container Apps, en plan Consumption, facture à la seconde le temps où des réplicas tournent. Avec un minimum de zéro réplica, un service au repos ne coûte rien ; sous la charge, une règle de mise à l'échelle HTTP (KEDA) ajoute des réplicas. La contrepartie est le **démarrage à froid** : la première requête après une période d'inactivité attend qu'un réplica soit planifié, que l'image soit tirée et que le processus démarre. Ce dépôt mesure ce compromis, et réduit la part du processus avec une image native GraalVM.

## Architecture

```mermaid
flowchart LR
  client([Client]) -->|HTTPS| ingress[Ingress externe<br/>Container Apps]
  ingress --> app[Container App<br/>elastic-triage-native]
  scaler[Règle HTTP KEDA<br/>20 requêtes simultanées] -.-> app
  app --> r1[réplica 1]
  app --> r2[réplica …]
  app --> r4[réplica 4]

  subgraph delivery[Livraison]
    gha[GitHub Actions] -->|OIDC| fic[Identité managée<br/>identifiant fédéré]
    fic --> acr[Azure Container Registry]
  end
  acr -->|AcrPull, identité managée| app

  r1 -. logs et métriques JSON sur stdout .-> logs[Log Analytics]
  app -. Replicas, Requests, ResponseTime .-> monitor[Azure Monitor]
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

Prérequis : Java 21 et Docker. Pour le déploiement : Azure CLI (`az login`), Terraform 1.9+ et un abonnement Azure.

```bash
make run             # service sur http://localhost:8080
make build           # tests, couverture, formatage, règles d'architecture
make image           # image JVM
make image-native    # image native (≈ 8 min ; NATIVE_BUILDER_JVM_ARGS=-Xmx6g si la mémoire manque)
docker run --rm -p 8080:8080 elastic-triage:native
```

Déploiement sur Azure Container Apps (région `francecentral` par défaut, `AZ_LOCATION=...` pour une autre) :

```bash
az login
make plan apply      # 1) groupe de ressources, ACR, Log Analytics, environnement, identités, budget
make push            # 2) image native dans ACR ; son digest est écrit dans infra/azure/image.auto.tfvars
make plan apply      #    crée l'application Container Apps avec ce digest
make smoke           # /readyz, puis un ticket par catégorie, sur l'URL publique
make url             # URL publique
make azure-github    # variables du dépôt et environnement GitHub « azure » pour le workflow de release
```

Deux étapes, parce qu'une application Container Apps ne peut pas être créée sans image à tirer. Ensuite, chaque tag `v*` déploie automatiquement ; `make deploy` fait la même chose depuis un poste. `make destroy` supprime tout.

Pour présenter le projet en direct sans rien taper : `make demo`, un menu pas à pas avec une phrase à dire après chaque étape ([docs/demo.md](docs/demo.md)).

## Élasticité sur Azure Container Apps

| Réglage | Valeur | Effet |
|---|---|---|
| Réplicas min / max | 0 / 4 | zéro coût au repos ; plafond de coût et de charge |
| Règle de mise à l'échelle | HTTP, `concurrentRequests = 20` | au-delà de 20 requêtes simultanées par réplica, KEDA en ajoute un |
| CPU / mémoire | 1 vCPU / 2 Gio | par réplica ; en Consumption, la mémoire vaut deux fois le CPU |
| Profil | Consumption | facturé à la seconde d'activité, rien à zéro réplica |
| Sonde de démarrage | `/readyz` | aucune requête avant que les règles soient compilées |
| Sondes de disponibilité / vivacité | `/readyz` / `/healthz` | |
| Révisions | mode unique | la révision précédente sert jusqu'à ce que la nouvelle soit prête |

La règle HTTP de KEDA vise 20 requêtes simultanées par réplica. En pratique, elle réagit vite au volume : à 200 req/s, l'application atteint ses 4 réplicas dès la première minute, alors que chaque requête ne prend que 2 ms côté serveur (voir les [résultats](#résultats)). Quand le trafic s'arrête, les réplicas sont arrêtés après une période de refroidissement (300 s par défaut), jusqu'à zéro.

**Démarrages à froid.** Depuis zéro, Container Apps doit planifier un réplica, tirer l'image depuis ACR, puis démarrer le processus. L'**image native** (compilée à l'avance par GraalVM, contexte Spring pré-calculé) réduit la dernière étape au minimum : le processus démarre en moins d'une demi-seconde. Les deux premières dépendent de la plateforme ; les [mesures](#résultats) montrent qu'elles dominent.

**Arrêt propre.** À l'arrêt d'un réplica, Container Apps envoie `SIGTERM` puis laisse 30 secondes : le service termine les requêtes en cours (arrêt gracieux, 6 s).

### Suivre l'élasticité dans le portail

- **Réplicas** : Container App → *Surveillance* → *Métriques* → *Replica Count* (`Replicas`), ou `az containerapp replica list`.
- **Requêtes et latence** : mêmes métriques, `Requests` et `ResponseTime` (moyenne côté serveur).
- **Retour à zéro** : après une charge, `Replicas` redescend jusqu'à 0 ; `bench/scripts/azure/scale-to-zero.sh` mesure ce délai.

## Benchmarks

Chaque commande écrit ses résultats dans `bench/results/<horodatage>/`. k6 est pris dans le `PATH`, ou lancé depuis son image Docker s'il n'est pas installé.

| Commande | Mesure |
|---|---|
| `make bench-load` | profil k6 (montée à 200 req/s, pic de 3 min, retour au calme) ; export Azure Monitor (`Replicas`, `Requests`, `ResponseTime`) en CSV sur la fenêtre du test ; délai de retour à zéro réplica |
| `make bench-coldstart` | temps jusqu'à la première réponse depuis zéro réplica, image native, 5 fois |
| `make bench-compare` | même profil sur une application fixée à 1 réplica et sur l'application élastique (0 à 4) |
| `make report` | `report.md` avec tableaux et graphiques |

Seuils k6 : p95 < 300 ms et moins de 1 % d'erreurs. `bench-compare` nécessite `fixed_capacity_app = true` dans Terraform, à remettre à `false` juste après : un réplica toujours allumé est facturé.

### Résultats

Mesuré le 5 décembre 2026 sur Azure Container Apps (`francecentral`, Consumption, 1 vCPU / 2 Gio par réplica), k6 lancé depuis un poste à Agadir (Maroc). Données brutes, graphiques et rapport : [bench/results/azure-20261205T201857Z/](bench/results/azure-20261205T201857Z/report.md).

| Application | Requêtes | p95 k6 (ms) | Erreurs (%) | Débit (req/s) | Réplicas max | Temps de réponse moyen côté serveur (ms) | Retour à zéro (s) |
|---|---|---|---|---|---|---|---|
| fixe (1 réplica) | 47 954 | 58,1 | 0,00 | 159,8 | 1 | 1 à 2 | sans objet |
| élastique native (0–4) | 48 048 | 74,2 | 0,00 | 160,2 | 4 | 1,75 à 6 | 454 |

| Démarrage à froid (native, depuis zéro réplica) | Essais | Médiane (ms) | Min (ms) | Max (ms) |
|---|---|---|---|---|
| Container Apps | 5 | 27 012 | 16 666 | 34 032 |

Ce que montrent ces chiffres :

- **Charge** : à 200 req/s, l'application élastique passe à 4 réplicas dès la première minute, alors qu'un réplica unique tient le même profil avec un p95 plus bas. Le classement coûte environ 2 ms côté serveur : la règle HTTP ajoute des réplicas d'après le volume de requêtes, bien avant que le CPU ne sature. L'essentiel du p95 mesuré par k6 est le trajet réseau entre le client (Agadir) et la région France Central.
- **Retour à zéro** : 454 s après la fin de la charge, soit la période de refroidissement de 300 s plus l'arrêt progressif des réplicas.
- **Démarrage à froid** : le processus natif démarre en moins d'une demi-seconde (0,37 s en local) ; le reste appartient à la plateforme. D'après les logs système (`ContainerAppSystemLogs_CL`), pour l'essai de 27,0 s : environ 13 s avant que KEDA n'active le déploiement (`s0-upstream_rq_total`), 2 s de planification, 3,6 s de téléchargement de l'image (64 Mo), environ 7 s de création et de démarrage du conteneur. L'attente de l'activation varie d'un essai à l'autre (6 s pour l'essai de 16,7 s) et explique l'essentiel de l'écart entre les essais. Pour une première réponse rapide après une longue inactivité, `min_replicas = 1` supprime le démarrage à froid au prix d'un réplica toujours facturé.


## Observabilité

- **Logs** : une ligne JSON par événement au format Elastic Common Schema (`@timestamp`, `log.level`, `message`, `traceId`, `spanId`, `requestId`), écrite sur la sortie standard. Container Apps l'envoie dans Log Analytics, table `ContainerAppConsoleLogs_CL` ; `make logs` la suit en direct.
- **Identifiant de requête** : `X-Request-Id` est repris s'il est sûr (64 caractères alphanumériques au plus), sinon généré ; il est renvoyé dans la réponse et présent dans chaque log.
- **Métriques de la plateforme** (Azure Monitor) : réplicas, requêtes par code de statut, temps de réponse moyen, CPU, mémoire, redémarrages.
- **Métriques métier** : une fois par minute et par réplica, le service écrit dans ses logs le débit par catégorie (`triage.classifications`) et la latence de classement (`triage.classification_latency`). Exemple de requête KQL :

```kusto
ContainerAppConsoleLogs_CL
| where ContainerAppName_s == "elastic-triage-native"
| extend entry = parse_json(Log_s)
| where tostring(entry.message) startswith "triage."
| project TimeGenerated, message = tostring(entry.message)
```

- **Profil `gcp`** : sur Cloud Run, les mêmes métriques partent vers Cloud Monitoring et les traces vers Cloud Trace (voir l'[alternative Cloud Run](docs/alternatives/cloud-run.md)).

## Livraison continue

À chaque tag `v*`, le workflow `deploy-azure` :

1. s'exécute dans l'environnement GitHub `azure`, dont la règle de déploiement n'admet que les tags `v*` ;
2. s'authentifie sur Azure par **OIDC** : GitHub fournit un jeton, Azure l'échange contre un jeton de courte durée pour une identité managée, via un identifiant fédéré qui n'accepte que cet environnement de ce dépôt. Aucun secret ni clé n'existe ;
3. construit et pousse l'image native dans ACR, étiquetée avec la version et le SHA du commit ;
4. crée une **nouvelle révision** épinglée par digest ; en mode révision unique, l'ancienne sert le trafic jusqu'à ce que la nouvelle soit prête ;
5. lance un **test de fumée** sur l'URL publique : `/readyz`, puis un ticket par catégorie ; en cas d'échec, l'image précédente est redéployée et le job échoue ;
6. crée la release GitHub avec des notes générées.

L'identité de déploiement n'a que `AcrPush` sur le registre, `Container Apps Contributor` sur le groupe de ressources et `Managed Identity Operator` sur l'identité d'exécution.

## Sécurité

- Identités managées dédiées : l'exécution n'a que `AcrPull` sur le registre ; le déploiement n'a que les trois rôles ci-dessus. Le compte administrateur du registre est désactivé.
- Images sans root : JRE Alpine pour la JVM, distroless pour la native.
- Trivy bloque le build sur une vulnérabilité critique ; un SBOM CycloneDX accompagne chaque build ; CodeQL analyse le code Java ; Dependabot surveille Maven, Actions, Docker et Terraform.
- Les erreurs ne divulguent ni trace de pile ni message interne ; la taille des requêtes est bornée.
- Risques acceptés : Spring Boot 3.5 n'a plus de correctifs libres pour deux CVE de Spring Framework 6.2 (vues XSLT et Server-Sent Events), corrigées seulement en 7.0. Le service n'utilise aucune de ces fonctions ; [.trivyignore](.trivyignore) les justifie avec une date d'expiration, et un test d'architecture échoue si l'une d'elles apparaît. Tomcat est forcé en 10.1.62 pour ses propres correctifs.

## Coûts

Au repos, aucun réplica ne tourne : l'application ne coûte rien. Le plan Consumption facture les vCPU-secondes, les Gio-secondes et les requêtes au-delà d'une franchise mensuelle par abonnement (180 000 vCPU-s, 360 000 Gio-s, 2 millions de requêtes) ; un benchmark complet reste dedans. Quatre réplicas au plus bornent la facture d'un pic.

Coûts fixes : le registre ACR Basic (de l'ordre de 5 USD par mois) et l'ingestion Log Analytics au-delà de la franchise (plafonnée à 1 Go par jour). Un budget d'abonnement de 10 par mois alerte les propriétaires à 50 % et 90 % du réel, et à 100 % du prévisionnel.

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
| `PORT` | `8080` | port d'écoute |
| `SPRING_PROFILES_ACTIVE` | aucun | `gcp` sur Cloud Run : format Cloud Logging et export Google Cloud |
| `triage.rules.version` | `2026.12.1` | version du jeu de règles, renvoyée dans chaque réponse |
| `triage.rules.categories.<catégorie>` | voir `application.yml` | mots-clés et poids |
| `triage.telemetry.log-metrics` | `true` | métriques métier dans les logs, une fois par `log-metrics-step` (`60s`) |
| `triage.telemetry.enabled` | `false` | export vers Cloud Trace et Cloud Monitoring (profil `gcp`) |
| `triage.telemetry.project-id` | `$GOOGLE_CLOUD_PROJECT` | projet Google Cloud de destination |
| `triage.cpu-cost.iterations` | `0` | travail CPU déterministe ajouté à chaque requête, **réservé aux expériences de charge** |

## Structure du dépôt

```
src/main/java    service : domain, application, adapter.in, adapter.out, config
src/test/java    tests unitaires, web, bout en bout, architecture
src/jmh/java     microbenchmark du classifieur
infra/azure/     Terraform Azure : registre, environnement, application, identités, budget
infra/           Terraform Google Cloud (envs/prod, modules), scripts d'amorçage et de déploiement
bench/           scénario k6, données, scripts de mesure (azure/ pour Azure Monitor), rapport, résultats
scripts/         démo en direct (demo.sh)
docs/            architecture, décisions (ADR), alternative Cloud Run, guide de la démo
.github/         workflows build, deploy-azure, deploy-cloud-run, CodeQL ; Dependabot
```

## Alternative : Google Cloud Run

Le même service se déploie sur Google Cloud Run (Terraform, Workload Identity Federation, Cloud Monitoring, Cloud Trace). Correspondance :

| Azure (principal) | Google Cloud (alternative) |
|---|---|
| Container Apps | Cloud Run |
| Azure Container Registry | Artifact Registry |
| Azure Monitor | Cloud Monitoring |
| Log Analytics | Cloud Logging |
| Identité managée + identifiant fédéré GitHub | Workload Identity Federation + compte de service |
| Règle HTTP KEDA `concurrentRequests` | concurrence par instance |
| Réplicas min / max | instances min / max |

Détails, commandes `gcp-*` et workflow manuel : [docs/alternatives/cloud-run.md](docs/alternatives/cloud-run.md).

## Licence

[MIT](LICENSE) © Mohamed Ouijjane
