#!/usr/bin/env bash
# Démo interactive d'Elastic Triage : chaque étape affiche ses commandes, les exécute, puis
# propose une phrase à dire au public. Rien n'est créé, modifié ni supprimé dans Azure ;
# seul le test de charge (étapes 4-5) consomme un peu de la franchise Container Apps.
#
# Usage : scripts/demo.sh [--step N] [--dry-run] [--no-pause] [--no-open]
#   --step N     exécute une seule étape (0 à 8) puis quitte
#   --dry-run    étapes 4-5 et 7 : affiche ce qui serait exécuté, sans rien lancer
#   --no-pause   ne s'arrête pas entre les étapes
#   --no-open    n'ouvre ni navigateur ni fichier
# SC2119: replicas takes no argument (false positive). SC2012: result folders are timestamps.
# shellcheck disable=SC2119,SC2012
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

EXPECTED_AZ_USER="${DEMO_AZ_USER:-hallaali841@gmail.com}"
APP="${AZ_APP:-elastic-triage-native}"
LOCAL_URL="http://localhost:8080"
NATIVE_PORT=8081
NATIVE_CONTAINER="elastic-triage-demo"
REFERENCE_RUN="bench/results/azure-20261205T201857Z"

DRY_RUN=false
NO_PAUSE=false
NO_OPEN=false
ONLY_STEP=""
LOCAL_PID=""
RG="" ACR="" URL=""

# --- Affichage -------------------------------------------------------------------------------

if [[ -t 1 ]]; then
  BOLD=$'\e[1m' DIM=$'\e[2m' RED=$'\e[31m' GREEN=$'\e[32m' YELLOW=$'\e[33m' BLUE=$'\e[34m'
  MAGENTA=$'\e[35m' CYAN=$'\e[36m' RESET=$'\e[0m'
else
  BOLD="" DIM="" RED="" GREEN="" YELLOW="" BLUE="" MAGENTA="" CYAN="" RESET=""
fi

header() {
  printf '\n%s%s══════════════════════════════════════════════════════════════════%s\n' "$BOLD" "$BLUE" "$RESET"
  printf '%s%s  Étape %s — %s%s\n' "$BOLD" "$BLUE" "$1" "$2" "$RESET"
  printf '%s%s══════════════════════════════════════════════════════════════════%s\n\n' "$BOLD" "$BLUE" "$RESET"
}
info() { printf '%s›%s %s\n' "$CYAN" "$RESET" "$*"; }
ok() { printf '%s✔ %s%s\n' "$GREEN" "$*" "$RESET"; }
warn() { printf '%s⚠ %s%s\n' "$YELLOW" "$*" "$RESET"; }
err() { printf '%s✘ %s%s\n' "$RED" "$*" "$RESET"; }
say() { printf '\n%s%sÀ dire :%s %s%s%s\n' "$BOLD" "$MAGENTA" "$RESET" "$MAGENTA" "$*" "$RESET"; }
show() { printf '%s$ %s%s\n' "$DIM" "$*" "$RESET"; }

# Affiche la commande, puis l'exécute (sauf en dry-run pour les étapes qui le demandent).
run() {
  show "$*"
  eval "$*"
}
dry() {
  printf '%s[dry-run]%s %s\n' "$YELLOW" "$RESET" "$*"
}

pause() {
  $NO_PAUSE && return 0
  printf '\n%sAppuyez sur Entrée pour continuer%s' "$DIM" "$RESET"
  read -r _ </dev/tty
}

open_target() {
  if $NO_OPEN; then
    info "(--no-open) ouvrirait : $1"
  else
    show "xdg-open $1"
    xdg-open "$1" >/dev/null 2>&1 &
  fi
}

# --- Contexte Azure --------------------------------------------------------------------------

azure_context() {
  [[ -n "$RG" ]] && return 0
  RG="$(terraform -chdir=infra/azure output -raw resource_group 2>/dev/null)" || RG=""
  [[ -n "$RG" ]] || RG="rg-elastic-triage"
  ACR="$(terraform -chdir=infra/azure output -raw acr_name 2>/dev/null)" || ACR=""
  [[ -n "$ACR" ]] || ACR="$(az acr list -g "$RG" --query '[0].name' -o tsv 2>/dev/null)"
  local fqdn
  fqdn="$(az containerapp show -n "$APP" -g "$RG" --query properties.configuration.ingress.fqdn -o tsv 2>/dev/null)"
  [[ -n "$fqdn" ]] && URL="https://$fqdn"
}

replicas() {
  az containerapp replica list -n "$APP" -g "$RG" --query 'length(@)' -o tsv 2>/dev/null || echo "?"
}

# --- Appels HTTP -----------------------------------------------------------------------------

ticket_json() {
  jq -cn --arg id "$1" --arg s "$2" --arg b "$3" '{id: $id, subject: $s, body: $b}'
}

classify() {
  local base="$1" id="$2" subject="$3" body="$4"
  show "curl -s $base/api/v1/tickets/classify -d '$(ticket_json "$id" "$subject" "$body")'"
  curl -s "$base/api/v1/tickets/classify" -H 'Content-Type: application/json' \
    -d "$(ticket_json "$id" "$subject" "$body")" | jq .
}

wait_healthy() {
  local url="$1" timeout_s="$2" start
  start=$(date +%s)
  until [[ "$(curl -s --max-time 2 "$url/healthz" | jq -r .status 2>/dev/null)" == "UP" ]]; do
    (($(date +%s) - start > timeout_s)) && return 1
    sleep 1
  done
}

# --- Nettoyage -------------------------------------------------------------------------------

stop_local() {
  if [[ -n "$LOCAL_PID" ]]; then
    kill -TERM -- "-$LOCAL_PID" 2>/dev/null
    wait "$LOCAL_PID" 2>/dev/null
    LOCAL_PID=""
    ok "API locale arrêtée"
  fi
}

cleanup() {
  stop_local
  docker rm -f "$NATIVE_CONTAINER" >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'echo; exit 130' INT

# --- Étapes ----------------------------------------------------------------------------------

step_checks() {
  header 0 "Vérifications avant la démo"
  local user
  user="$(az account show --query user.name -o tsv 2>/dev/null)"
  if [[ -z "$user" ]]; then
    err "Aucune session Azure active."
    info "Lancez : az login --use-device-code"
  elif [[ "${user,,}" != "${EXPECTED_AZ_USER,,}" ]]; then
    err "Compte Azure connecté : $user (attendu : $EXPECTED_AZ_USER)"
    info "Changez de compte : az logout, puis az login --use-device-code avec $EXPECTED_AZ_USER"
  else
    ok "Compte Azure : $user"
  fi

  if docker info >/dev/null 2>&1; then ok "Docker tourne"; else err "Docker ne répond pas : démarrez Docker Desktop"; fi
  for tool in jq curl terraform; do
    command -v "$tool" >/dev/null || err "Outil manquant : $tool"
  done

  azure_context
  if [[ -n "$URL" ]]; then ok "URL publique : $URL"; else err "Application $APP introuvable dans $RG"; fi
  local count
  count="$(replicas)"
  if [[ "$count" == "0" ]]; then
    ok "Réplicas actifs : 0 (au repos, rien n'est facturé)"
  else
    warn "Réplicas actifs : $count (pas encore revenu à zéro ; il le fera après 5 min sans trafic)"
  fi
  say "Tout est prêt : l'application est déployée sur Azure Container Apps et, au repos, elle tourne sur zéro réplica, donc elle ne coûte rien."
}

step_dev() {
  header 1 "Développement"
  if curl -s --max-time 2 "$LOCAL_URL/healthz" >/dev/null; then
    err "Le port 8080 est déjà utilisé : arrêtez l'autre processus puis relancez l'étape."
    return 1
  fi
  local log start
  log="$(mktemp -t elastic-triage-demo.XXXXXX.log)"
  show "./mvnw -q spring-boot:run   (en arrière-plan, journal : $log)"
  setsid ./mvnw -q spring-boot:run >"$log" 2>&1 &
  LOCAL_PID=$!
  start=$(date +%s)
  info "Attente de /healthz…"
  if ! wait_healthy "$LOCAL_URL" 180; then
    err "L'API n'a pas démarré en 3 minutes. Fin du journal :"
    tail -20 "$log"
    stop_local
    return 1
  fi
  ok "API locale prête en $(($(date +%s) - start)) s (compilation comprise)"
  open_target "$LOCAL_URL/swagger-ui.html"

  echo
  classify "$LOCAL_URL" T-001 "Compte compromis" "J'ai reçu un message de phishing"
  classify "$LOCAL_URL" T-002 "Facture en double" "J'ai été débité deux fois ce mois-ci"
  classify "$LOCAL_URL" T-003 "Application" "Le bouton ne fonctionne pas"
  classify "$LOCAL_URL" T-004 "Horaires" "Quand êtes-vous ouverts ?"

  echo
  info "Ticket invalide (sujet vide) : la réponse attendue est 400, au format Problem Details"
  show "curl -s $LOCAL_URL/api/v1/tickets/classify -d '$(ticket_json T-005 "" "Bonjour")'"
  local body status
  body="$(curl -s -w '\n%{http_code}' "$LOCAL_URL/api/v1/tickets/classify" -H 'Content-Type: application/json' \
    -d "$(ticket_json T-005 "" "Bonjour")")"
  status="${body##*$'\n'}"
  printf '%s\n' "${body%$'\n'*}" | jq .
  if [[ "$status" == "400" ]]; then ok "HTTP $status"; else err "HTTP $status (attendu : 400)"; fi

  echo
  stop_local
  say "Le cœur du service est un moteur de règles pondérées : chaque ticket reçoit une catégorie, une confiance et les règles trouvées. Une entrée invalide renvoie une erreur 400 standard, sans détail interne."
}

step_container() {
  header 2 "Conteneurisation"
  run "docker images | grep -E '^(IMAGE|REPOSITORY|elastic-triage)'"
  if ! docker image inspect elastic-triage:native >/dev/null 2>&1; then
    err "Image elastic-triage:native absente. Construisez-la avant la démo : make image-native (≈ 8 min)."
    return 1
  fi
  docker rm -f "$NATIVE_CONTAINER" >/dev/null 2>&1
  echo
  show "docker run -d --rm --name $NATIVE_CONTAINER -p $NATIVE_PORT:8080 elastic-triage:native"
  local start end
  start=$(date +%s%N)
  docker run -d --rm --name "$NATIVE_CONTAINER" -p "$NATIVE_PORT:8080" elastic-triage:native >/dev/null
  until curl -s --max-time 1 "http://localhost:$NATIVE_PORT/healthz" >/dev/null; do
    (($(date +%s%N) - start > 30000000000)) && {
      err "Le conteneur ne répond pas après 30 s"
      docker logs "$NATIVE_CONTAINER" | tail -10
      return 1
    }
    sleep 0.05
  done
  end=$(date +%s%N)
  ok "Première réponse de /healthz après $(((end - start) / 1000000)) ms (démarrage du conteneur compris)"
  local started
  started="$(docker logs "$NATIVE_CONTAINER" 2>&1 | grep -o 'Started ElasticTriageApplication in [0-9.]* seconds' | head -1)"
  [[ -n "$started" ]] && info "Journal du service : $started"
  echo
  classify "http://localhost:$NATIVE_PORT" T-006 "Paiement refusé" "Mon prélèvement a échoué"
  echo
  run "docker stop $NATIVE_CONTAINER >/dev/null"
  ok "Conteneur arrêté"
  say "L'image native est compilée à l'avance par GraalVM : pas de JVM à chauffer, le service répond en une fraction de seconde. C'est ce qui rend le démarrage depuis zéro supportable."
}

step_cloud() {
  header 3 "Déploiement cloud"
  azure_context
  if [[ -n "$ACR" ]]; then
    run "az acr repository show-tags -n $ACR --repository native --orderby time_desc --top 5 -o table"
  else
    err "Registre ACR introuvable dans $RG"
  fi
  echo
  ok "URL publique : ${URL:-inconnue}"
  local app_id
  app_id="$(az containerapp show -n "$APP" -g "$RG" --query id -o tsv 2>/dev/null)"
  [[ -n "$app_id" ]] && open_target "https://portal.azure.com/#resource${app_id}/overview"

  echo
  info "Terraform, en lecture seule : l'infrastructure réelle correspond-elle au code ?"
  show "make plan"
  local out rc plan_ok=false
  out="$(make plan 2>&1)"
  rc=$?
  out="$(printf '%s\n' "$out" | sed 's/\x1b\[[0-9;]*m//g')"
  if grep -q "No changes" <<<"$out"; then
    ok "No changes. Your infrastructure matches the configuration."
    plan_ok=true
  elif grep -qiE 'AuthorizationFailed|status code 40[13]|AADSTS|expired|az login|Unauthorized|Forbidden' <<<"$out"; then
    err "Terraform n'a pas pu lire Azure (401/403) : la session a expiré, ou le compte connecté n'a pas de droits sur l'abonnement."
    info "Corrigez avec : az logout, puis az login --use-device-code. La démo continue."
  elif ((rc == 0)); then
    warn "$(grep -E '^Plan:' <<<"$out")"
    warn "Écart entre le code et Azure (ou abonnement actif différent de celui de l'état Terraform)."
  else
    err "make plan a échoué :"
    printf '%s\n' "$out" | grep -E 'Error|error' | head -5
  fi

  echo
  info "Réglages de mise à l'échelle :"
  show "az containerapp show -n $APP -g $RG --query properties.template.scale"
  az containerapp show -n "$APP" -g "$RG" --query properties.template.scale -o json 2>/dev/null |
    jq -r '"  réplicas min        : \(.minReplicas // 0)",
           "  réplicas max        : \(.maxReplicas)",
           "  requêtes simultanées: \(.rules[0].http.metadata.concurrentRequests) par réplica (règle \(.rules[0].name))"'
  if $plan_ok; then
    say "Toute l'infrastructure est décrite en Terraform : registre, environnement, application, identités et budget. Terraform confirme qu'Azure correspond exactement au code. L'application va de zéro à quatre réplicas, avec un réplica de plus toutes les vingt requêtes simultanées."
  else
    say "Toute l'infrastructure est décrite en Terraform : registre, environnement, application, identités et budget ; un plan Terraform compare Azure au code avant chaque changement. L'application va de zéro à quatre réplicas, avec un réplica de plus toutes les vingt requêtes simultanées."
  fi
}

step_load() {
  header "4-5" "Test de charge et autoscaling"
  azure_context
  local stamp out watch
  stamp="$(date -u +%Y%m%dT%H%M%SZ)"
  out="bench/results/$stamp/$APP"
  watch="while true; do printf '%s  réplicas = %s\n' \"\$(date +%H:%M:%S)\" \"\$(az containerapp replica list -n $APP -g $RG --query 'length(@)' -o tsv)\"; sleep 10; done"

  if $DRY_RUN; then
    dry "gnome-terminal --title 'Réplicas' -- bash -c \"$watch\""
    dry "mkdir -p $out"
    dry "k6 run -e BASE_URL=$URL -e SUMMARY_FILE=$out/k6-summary.json bench/k6/load.js | tee $out/k6.txt"
    dry "(k6 depuis le PATH, sinon l'image grafana/k6) ; profil : montée à 200 req/s en 1 min, 3 min de pic, 1 min de descente"
    dry "printf 'start=…\\nend=…\\nurl=$URL\\n' > $out/window.txt   (sans attendre le retour à zéro)"
    say "Je lance cinq minutes de charge, jusqu'à deux cents requêtes par seconde. Dans la deuxième fenêtre, on voit le nombre de réplicas monter tout seul."
    return 0
  fi

  if command -v gnome-terminal >/dev/null; then
    show "gnome-terminal --title 'Réplicas' -- bash -c '<réplicas toutes les 10 s>'"
    gnome-terminal --title "Réplicas" -- bash -c "$watch" >/dev/null 2>&1
  else
    warn "gnome-terminal absent : le suivi des réplicas s'affiche ici, toutes les 10 s"
    bash -c "$watch" &
  fi

  mkdir -p "$out"
  # shellcheck source=bench/scripts/azure/common.sh
  AZ_RG="$RG" source bench/scripts/azure/common.sh
  local start end
  start="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  show "k6 run -e BASE_URL=$URL bench/k6/load.js   (≈ 5 min)"
  k6_run -e BASE_URL="$URL" -e SUMMARY_FILE="$out/k6-summary.json" bench/k6/load.js | tee "$out/k6.txt"
  end="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'start=%s\nend=%s\nurl=%s\n' "$start" "$end" "$URL" >"$out/window.txt"
  ok "Résultats dans bench/results/$stamp/"
  info "Réplicas actifs maintenant : $(replicas)"
  say "Sous la charge, Container Apps est passé de zéro à plusieurs réplicas sans intervention, et aucune requête n'a échoué. La fenêtre de suivi reste ouverte : on va la regarder redescendre."
}

summary() {
  local dir="$1" svc
  for svc in "$dir"/*/; do
    [[ -f "$svc/k6-summary.json" ]] || continue
    local max="n/a"
    [[ -f "$svc/replicas.csv" ]] && max="$(tail -n +2 "$svc/replicas.csv" | tr -d '\r' | cut -d, -f2 | sort -g | tail -1 | xargs printf '%.0f')"
    printf '\n%s%s%s\n' "$BOLD" "$(basename "$svc")" "$RESET"
    jq -r --arg max "$max" '.metrics as $m |
      "  requêtes      : \($m.http_reqs.values.count)",
      "  débit         : \($m.http_reqs.values.rate * 10 | round / 10) req/s",
      "  p95           : \($m.http_req_duration.values["p(95)"] * 10 | round / 10) ms",
      "  erreurs       : \($m.http_req_failed.values.rate * 100 * 100 | round / 100) %",
      "  réplicas max  : \($max)"' "$svc/k6-summary.json"
  done
}

step_monitoring() {
  header 6 "Monitoring"
  local latest
  latest="$(ls -td bench/results/*/ 2>/dev/null | head -1)"
  latest="${latest%/}"
  if [[ -z "$latest" ]]; then
    err "Aucun résultat dans bench/results/ ; utilisez la référence ci-dessous."
  else
    info "Dernière exécution : $latest"
    local svc
    for svc in "$latest"/*/; do
      if [[ -f "$svc/window.txt" && ! -f "$svc/replicas.csv" ]]; then
        azure_context
        local start
        start="$(sed -n 's/^start=//p' "$svc/window.txt")"
        run "python3 bench/scripts/azure/metrics.py \"\$(az containerapp show -n $APP -g $RG --query id -o tsv)\" $start $(date -u +%Y-%m-%dT%H:%M:%SZ) $svc"
      fi
    done
    summary "$latest"
    echo
    if [[ "$latest" == "$REFERENCE_RUN" ]]; then
      info "La dernière exécution est la référence : rapport déjà généré."
    else
      run "make --no-print-directory report RUN=$latest"
    fi
    open_target "$latest/report.md"
    for chart in "$latest"/*.png; do [[ -f "$chart" ]] && open_target "$chart"; done
  fi

  if [[ "$latest" != "$REFERENCE_RUN" && -d "$REFERENCE_RUN" ]]; then
    local answer="${DEMO_SHOW_REFERENCE:-n}"
    if ! $NO_PAUSE; then
      printf '\n%sAfficher aussi la référence du 5 décembre (fixe contre élastique, démarrages à froid) ? [o/N] %s' "$BOLD" "$RESET"
      read -r answer </dev/tty
    fi
    if [[ "${answer,,}" == o* ]]; then
      summary "$REFERENCE_RUN"
      open_target "$REFERENCE_RUN/report.md"
      for chart in "$REFERENCE_RUN"/*.png; do open_target "$chart"; done
    fi
  fi
  say "Azure Monitor enregistre les réplicas, les requêtes et le temps de réponse ; le script les exporte en CSV et en graphiques. Côté serveur, un ticket est classé en deux millisecondes environ ; le reste du temps mesuré est le réseau."
}

step_zero() {
  header 7 "Retour à zéro (scale-to-zero)"
  azure_context
  if $DRY_RUN; then
    dry "toutes les 15 s : az containerapp replica list -n $APP -g $RG --query 'length(@)' -o tsv"
    dry "affiche « mm:ss  réplicas = N » jusqu'à N = 0 (au plus 30 min), puis la durée totale"
    say "Sans trafic, Container Apps attend cinq minutes, puis arrête les réplicas un par un jusqu'à zéro. À partir de là, l'application ne coûte plus rien."
    return 0
  fi
  local start count elapsed
  start=$(date +%s)
  while true; do
    count="$(replicas)"
    elapsed=$(($(date +%s) - start))
    printf '  %02d:%02d  réplicas = %s\n' $((elapsed / 60)) $((elapsed % 60)) "$count"
    if [[ "$count" == "0" ]]; then
      ok "Revenu à zéro après $((elapsed / 60)) min $((elapsed % 60)) s de suivi"
      break
    fi
    if ((elapsed > 1800)); then
      warn "Toujours pas à zéro après 30 min ; arrêt du suivi"
      break
    fi
    sleep 15
  done
  say "Sans trafic, Container Apps attend cinq minutes, puis arrête les réplicas jusqu'à zéro. À partir de là, l'application ne coûte plus rien, et la prochaine requête la redémarre."
}

step_all() {
  local step
  for step in step_checks step_dev step_container step_cloud step_load step_monitoring step_zero; do
    "$step"
    pause
  done
}

# --- Menu ------------------------------------------------------------------------------------

run_choice() {
  case "$1" in
    0) step_checks ;;
    1) step_dev ;;
    2) step_container ;;
    3) step_cloud ;;
    4 | 5) step_load ;;
    6) step_monitoring ;;
    7) step_zero ;;
    8) step_all ;;
    *) err "Choix inconnu : $1"; return 1 ;;
  esac
}

menu() {
  while true; do
    printf '\n%s%sElastic Triage — démo%s%s\n\n' "$BOLD" "$CYAN" "$RESET" "$($DRY_RUN && echo "  ${YELLOW}(dry-run)${RESET}")"
    printf '  0. Vérifications avant la démo\n'
    printf '  1. Développement\n'
    printf '  2. Conteneurisation\n'
    printf '  3. Déploiement cloud\n'
    printf '  4. Test de charge + 5. Autoscaling\n'
    printf '  6. Monitoring\n'
    printf '  7. Scale-to-zero\n'
    printf '  8. Démo complète (0 à 7)\n'
    printf '  q. Quitter\n\n'
    local choice
    read -r -p "Votre choix : " choice </dev/tty || exit 0
    [[ "$choice" == q || "$choice" == Q ]] && exit 0
    [[ -z "$choice" ]] && continue
    run_choice "$choice"
    [[ "$choice" != 8 ]] && pause
  done
}

usage() {
  sed -n '2,10p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while (($#)); do
  case "$1" in
    --step) ONLY_STEP="${2:?--step attend un numéro}"; shift ;;
    --dry-run) DRY_RUN=true ;;
    --no-pause) NO_PAUSE=true ;;
    --no-open) NO_OPEN=true ;;
    -h | --help) usage; exit 0 ;;
    *) err "Option inconnue : $1"; usage; exit 2 ;;
  esac
  shift
done

if [[ -n "$ONLY_STEP" ]]; then
  run_choice "$ONLY_STEP"
else
  menu
fi
