# Démo en direct

Le script [scripts/demo.sh](../scripts/demo.sh) déroule la présentation sans rien taper ni copier. Chaque étape affiche ses commandes avant de les exécuter, puis une phrase **« À dire : »** à lire au public, et attend `Entrée` avant la suite.

Il ne lance jamais `terraform apply` ou `destroy`, et ne supprime rien. Le seul coût est le test de charge (étapes 4-5) : environ cinq minutes de réplicas, dans la franchise mensuelle de Container Apps.

## Lancer la démo

Depuis la racine du dépôt :

```bash
make demo                                  # menu interactif
make demo DEMO_ARGS=--dry-run              # répétition : les étapes 4-5 et 7 affichent ce qu'elles lanceraient
scripts/demo.sh --step 2                   # une seule étape, puis retour au shell
scripts/demo.sh --step 8 --dry-run --no-pause --no-open   # tout, sans pause, sans ouvrir de fenêtre
```

Le menu propose les étapes 0 à 7, `8` pour la démo complète et `q` pour quitter. Après chaque étape, le menu revient.

Avant la séance : `az login --use-device-code` avec le compte de la démo, Docker démarré, et l'image native construite une fois (`make image-native`, environ 8 minutes). L'étape 2 ne reconstruit pas l'image.

## Les étapes

**0. Vérifications avant la démo.** Affiche le compte Azure connecté, en rouge si ce n'est pas le compte attendu (`DEMO_AZ_USER` pour en changer). Vérifie que Docker tourne, puis affiche l'URL publique et le nombre de réplicas, qui doit être 0 au repos.

**1. Développement.** Démarre l'API en local (`spring-boot:run`) et attend `/healthz`, puis ouvre Swagger UI. Envoie un ticket par catégorie (SECURITY, BILLING, TECHNICAL, OTHER) et un ticket invalide, qui doit recevoir une erreur 400 au format Problem Details. L'API est arrêtée à la fin de l'étape.

**2. Conteneurisation.** Montre l'image native, la lance sur le port 8081 et mesure le temps jusqu'à la première réponse de `/healthz` (moins d'une seconde, conteneur compris). Classe un ticket, puis arrête le conteneur.

**3. Déploiement cloud.** Liste les images du registre ACR, affiche l'URL publique et ouvre la page de l'application dans le portail Azure. Lance `make plan` en lecture seule : le résultat attendu est « No changes ». En cas d'erreur 401/403, le script explique la cause et continue. Affiche enfin les réglages de mise à l'échelle : 0 à 4 réplicas, 20 requêtes simultanées par réplica.

**4-5. Test de charge et autoscaling.** Ouvre un second terminal qui affiche le nombre de réplicas toutes les 10 secondes. Lance le même profil k6 que `make bench-load` (montée à 200 req/s, 3 minutes de pic) contre l'URL publique, sans attendre le retour à zéro. Les résultats vont dans un nouveau dossier `bench/results/<horodatage>/`.

**6. Monitoring.** Résume la dernière exécution : requêtes, débit, p95, erreurs, réplicas max. Exporte au besoin les métriques Azure Monitor, génère `report.md` avec `make report`, puis l'ouvre avec ses graphiques. Propose aussi d'afficher la référence du 5 décembre (`azure-20261205T201857Z`), qui compare l'application fixe et l'application élastique et inclut les démarrages à froid.

**7. Scale-to-zero.** Interroge le nombre de réplicas toutes les 15 secondes avec un compteur de temps, jusqu'à 0, puis affiche la durée totale. Comptez environ 5 à 8 minutes après la fin de la charge.

**8. Démo complète.** Enchaîne les étapes 0 à 7 dans l'ordre, avec une pause entre chacune.

## Dépannage

| Symptôme | Cause | Solution |
|---|---|---|
| Étape 0 : compte Azure en rouge, ou « Aucune session Azure » | session expirée ou mauvais compte | `az logout`, puis `az login --use-device-code` avec le compte de la démo |
| Étape 3 : « Terraform n'a pas pu lire Azure (401/403) » | session expirée, ou compte en lecture seule sur l'abonnement | même solution ; la démo continue sans le plan |
| Étape 3 : « Écart entre le code et Azure » | abonnement actif différent de celui de l'état Terraform | `az account set --subscription <id>`, puis relancer l'étape |
| « Docker ne répond pas » | Docker Desktop arrêté | démarrer Docker Desktop, attendre qu'il soit prêt, relancer l'étape |
| Étape 1 : « Le port 8080 est déjà utilisé » | une autre instance tourne | l'arrêter, puis relancer l'étape |
| Étape 2 : « Image elastic-triage:native absente » | image jamais construite sur ce poste | `make image-native` avant la séance |
| Pas de réseau, ou test de charge impossible | connexion de la salle | sauter les étapes 3 à 5 et 7 ; à l'étape 6, répondre `o` pour afficher la référence du 5 décembre (résultats réels, graphiques compris) |
| Pas de second terminal à l'étape 4 | `gnome-terminal` absent | le suivi des réplicas s'affiche dans le même terminal |
