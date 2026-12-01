#!/bin/bash
#
# Met le site cedricraulfilms.fr en ligne, en une commande, depuis le Mac.
#
#   ./mettre-en-ligne.sh            mise en ligne (montre les changements et demande confirmation)
#   ./mettre-en-ligne.sh --essai    montre ce qui partirait en ligne, sans rien changer
#   ./mettre-en-ligne.sh --retour   revient à la version précédente du site
#
# Ce que fait la mise en ligne (voir DEPLOY.md) :
#   1. envoie les vidéos et images de public/media dans le dossier des médias du serveur ;
#   2. envoie le code modifié sur le serveur, l'enregistre dans git et le pousse sur GitHub ;
#   3. construit la nouvelle version dans son propre dossier et la teste ;
#   4. l'active et redémarre le site ; l'ancienne version reste disponible (--retour).

set -euo pipefail

SERVEUR="smleye@master01"
DEPOT="/home/smleye/website_cedric_raul_films"   # dépôt git du site sur le serveur
MEDIAS="/home/smleye/cedricraulfilms-media"      # vidéos et images servies (hors git)
VERSIONS="/home/smleye"                          # dossiers cedricraulfilms-release-<commit>-<date>
SITE="https://cedricraulfilms.fr"
PORT_TEST=4399

cd "$(dirname "$0")"

# Ce qui ne part jamais avec le code : dépendances, constructions, secrets,
# réglages locaux, fichiers cachés du disque externe et vidéos (envoyées à part).
EXCLUS_CODE=(
  --exclude node_modules --exclude dist --exclude .astro --exclude .git
  --exclude .env --exclude .env.local --exclude .env.production --exclude .env.development
  --exclude .claude --exclude .impeccable --exclude '._*' --exclude .DS_Store
  --exclude '*.mp4' --exclude '*.mov' --exclude '*.avi' --exclude '*.webm'
  --exclude '/public/media/photo/' --exclude '/logs/' --exclude coverage
  --exclude playwright-report --exclude test-results --exclude package-lock.json
  --exclude deploy-media-to-pi.sh --exclude 'email-signature*.html'
)
EXCLUS_MEDIAS=(--exclude '._*' --exclude .DS_Store --exclude .gitkeep --exclude README.md)

titre() { printf '\n\033[1m%s\033[0m\n' "$1"; }
ok()    { printf '  \033[32m✓\033[0m %s\n' "$1"; }
stop()  { printf '\n\033[31m✗ %s\033[0m\n' "$1" >&2; exit 1; }
SSH=(ssh -o BatchMode=yes -o ConnectTimeout=10)
# -n : la commande ne lit pas le clavier (sinon ssh avale les réponses aux questions)
sur_serveur() { "${SSH[@]}" -n "$SERVEUR" "$@"; }
# Lance sur le serveur le script lu sur l'entrée standard, avec des arguments
# protégés (espaces, accents) : sur_serveur_script arg1 arg2 <<'DISTANT' ... DISTANT
sur_serveur_script() {
  local args="" a
  for a in "$@"; do args="$args $(printf '%q' "$a")"; done
  "${SSH[@]}" "$SERVEUR" "bash -s --$args"
}
confirmer() {
  local reponse
  read -r -p "$1 [o/N] " reponse
  [[ "$reponse" =~ ^[oOyY] ]]
}

# Active une version : pointe le site vers elle et redémarre le service.
activer() {
  sur_serveur_script "$DEPOT" "$1" <<'DISTANT'
set -e
DEPOT=$1; DIST=$2
cd "$DEPOT"
# Première fois après une installation « à l'ancienne » : dist est un vrai dossier.
if [ -d dist ] && [ ! -L dist ]; then mv dist "dist.ancien-$(date +%Y%m%d-%H%M)"; fi
ln -sfn "$DIST" dist
sudo -n systemctl restart cedric-raul
for i in 1 2 3 4 5 6 7 8 9 10; do
  sleep 1
  [ "$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:4321/)" = 200 ] && exit 0
done
exit 1
DISTANT
}

version_active() { sur_serveur "readlink $DEPOT/dist"; }

# ---------------------------------------------------------------------------
# Retour à la version précédente
# ---------------------------------------------------------------------------
if [ "${1:-}" = "--retour" ]; then
  titre "Retour à la version précédente"
  ACTIVE=$(version_active)
  PRECEDENTE=$(sur_serveur "ls -1dt $VERSIONS/cedricraulfilms-release-*/dist/server/entry.mjs 2>/dev/null" \
    | sed 's#/server/entry.mjs##' | grep -vxF "$ACTIVE" | head -1 || true)
  [ -n "$PRECEDENTE" ] || stop "Aucune autre version trouvée sur le serveur."
  echo "  Version actuelle   : $ACTIVE"
  echo "  Version précédente : $PRECEDENTE"
  confirmer "Revenir à la version précédente ?" || stop "Annulé, rien n'a changé."
  if activer "$PRECEDENTE"; then
    ok "Le site tourne sur la version précédente."
  else
    activer "$ACTIVE" || true
    stop "La version précédente ne démarre pas : le site est resté sur la version actuelle."
  fi
  exit 0
fi

[ "${1:-}" = "" ] || [ "${1:-}" = "--essai" ] || stop "Option inconnue : $1 (voir l'en-tête du script)."
ESSAI=false; [ "${1:-}" = "--essai" ] && ESSAI=true

# ---------------------------------------------------------------------------
# 1. Vérifications avant de commencer
# ---------------------------------------------------------------------------
titre "Vérifications"
sur_serveur true 2>/dev/null || stop "Impossible de joindre le serveur ($SERVEUR). Le Raspberry Pi est-il allumé ?"
ok "Serveur joignable"

sur_serveur "test -d $MEDIAS/video" || stop "Dossier des médias introuvable sur le serveur : $MEDIAS"

ETAT=$(sur_serveur_script "$DEPOT" <<'DISTANT'
set -e
cd "$1"
git fetch -q origin
echo "derriere=$(git rev-list --count HEAD..origin/main)"
echo "branche=$(git rev-parse --abbrev-ref HEAD)"
# Modifications non enregistrées, hors package-lock.json et le lien dist.
echo "sale=$(git status --porcelain | grep -v -e ' package-lock.json$' -e '^?? dist$' | wc -l)"
DISTANT
)
eval "$ETAT"
[ "$branche" = main ] || stop "Le dépôt du serveur n'est pas sur la branche main (il est sur $branche)."
[ "$derriere" = 0 ] || stop "GitHub contient $derriere modification(s) absente(s) du serveur. Récupère-les d'abord pour ne pas les écraser."
[ "$sale" = 0 ] || stop "Le dépôt du serveur contient des modifications non enregistrées. Vérifie-les avec : ssh $SERVEUR 'cd $DEPOT && git status'"
ok "Dépôt du serveur propre et à jour avec GitHub"

if ! sur_serveur "cat $DEPOT/package.json" | cmp -s - package.json; then
  stop "package.json a changé (dépendances). Cette mise à jour se fait à la main : voir DEPLOY.md, « Changer les dépendances »."
fi
ok "Dépendances inchangées"

# ---------------------------------------------------------------------------
# 2. Ce qui va partir
# ---------------------------------------------------------------------------
titre "Médias à envoyer (public/media → serveur)"
MEDIAS_A_ENVOYER=$(rsync -rn --size-only --itemize-changes "${EXCLUS_MEDIAS[@]}" \
  public/media/ "$SERVEUR:$MEDIAS/" | grep '^<f' | cut -c11- || true)
if [ -n "$MEDIAS_A_ENVOYER" ]; then echo "$MEDIAS_A_ENVOYER" | sed 's/^/  /'; else echo "  (aucun)"; fi

titre "Code à envoyer"
CODE_A_ENVOYER=$(rsync -rcn --itemize-changes "${EXCLUS_CODE[@]}" \
  ./ "$SERVEUR:$DEPOT/" | grep '^<f' | cut -c11- || true)
if [ -n "$CODE_A_ENVOYER" ]; then echo "$CODE_A_ENVOYER" | sed 's/^/  /'; else echo "  (aucun)"; fi

if $ESSAI; then
  titre "Essai terminé : rien n'a été envoyé ni modifié."
  exit 0
fi
if [ -z "$MEDIAS_A_ENVOYER" ] && [ -z "$CODE_A_ENVOYER" ]; then
  titre "Rien à mettre en ligne : le site est déjà à jour."
  exit 0
fi
echo
confirmer "Mettre tout ça en ligne ?" || stop "Annulé, rien n'a été envoyé."

# ---------------------------------------------------------------------------
# 3. Envoi des médias (n'affecte pas le site tant qu'aucun code ne les utilise)
# ---------------------------------------------------------------------------
if [ -n "$MEDIAS_A_ENVOYER" ]; then
  titre "Envoi des médias"
  rsync -r --size-only --partial "${EXCLUS_MEDIAS[@]}" public/media/ "$SERVEUR:$MEDIAS/"
  ok "Médias envoyés"
fi

# ---------------------------------------------------------------------------
# 4. Envoi du code, enregistrement dans git, envoi sur GitHub
# ---------------------------------------------------------------------------
if [ -n "$CODE_A_ENVOYER" ]; then
  titre "Enregistrement du code"
  read -r -p "Décris les changements en une phrase (ex. « Ajoute le teaser de Julie & Marc ») : " MESSAGE
  [ -n "$MESSAGE" ] || MESSAGE="Mise à jour du site"
  rsync -rc "${EXCLUS_CODE[@]}" ./ "$SERVEUR:$DEPOT/"
  sur_serveur_script "$DEPOT" "$MESSAGE" <<'DISTANT'
set -e
cd "$1"
git add -A -- . ':!package-lock.json' ':!dist'
git commit -q -m "$2"
git push -q origin main
git log -1 --format='  ✓ Enregistré sur GitHub : %h %s'
DISTANT
fi

# ---------------------------------------------------------------------------
# 5. Construction et test de la nouvelle version (le site actuel continue de tourner)
# ---------------------------------------------------------------------------
titre "Construction de la nouvelle version (1 à 2 minutes)"
NOUVELLE=$(sur_serveur_script "$DEPOT" "$VERSIONS" "$MEDIAS" "$PORT_TEST" <<'DISTANT'
set -e
DEPOT=$1; VERSIONS=$2; MEDIAS=$3; PORT=$4
cd "$DEPOT"
COMMIT=$(git rev-parse --short HEAD)
REL="$VERSIONS/cedricraulfilms-release-$COMMIT-$(date +%Y%m%d-%H%M)"
mkdir "$REL"
git archive HEAD | tar -x -C "$REL"
ln -s "$DEPOT/node_modules" "$REL/node_modules"
cd "$REL"
npm run build >"$REL/construction.log" 2>&1 || { echo "ECHEC_CONSTRUCTION $REL/construction.log"; exit 0; }
cd dist/client && mv media media-packaged && ln -s "$MEDIAS" media && cd "$REL"
# Test sur un port à part, sans toucher au site en ligne.
HOST=127.0.0.1 PORT=$PORT NODE_ENV=production timeout 30 \
  node --preserve-symlinks ./dist/server/entry.mjs >"$REL/test.log" 2>&1 </dev/null &
TEST_PID=$!
for i in $(seq 1 20); do
  sleep 1
  CODE=$(curl -s -o /tmp/accueil-test.html -w '%{http_code}' "http://127.0.0.1:$PORT/" || true)
  [ "$CODE" = 200 ] && break
done
kill "$TEST_PID" 2>/dev/null || true
if [ "$CODE" = 200 ] && grep -q 'Les films' /tmp/accueil-test.html; then
  echo "$REL/dist"
else
  echo "ECHEC_TEST $REL/test.log"
fi
DISTANT
)
case "$NOUVELLE" in
  ECHEC_CONSTRUCTION*) stop "La construction a échoué : le site en ligne n'a pas changé. Détails sur le serveur : ${NOUVELLE#ECHEC_CONSTRUCTION }" ;;
  ECHEC_TEST*)         stop "La nouvelle version ne répond pas correctement : le site en ligne n'a pas changé. Détails : ${NOUVELLE#ECHEC_TEST }" ;;
esac
ok "Nouvelle version construite et testée"

# ---------------------------------------------------------------------------
# 6. Activation (coupure de quelques secondes)
# ---------------------------------------------------------------------------
titre "Activation"
ANCIENNE=$(version_active)
if activer "$NOUVELLE"; then
  ok "Nouvelle version active"
else
  activer "$ANCIENNE" || true
  stop "La nouvelle version ne démarre pas : le site est revenu à l'ancienne version."
fi

CODE=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$SITE/" || true)
[ "$CODE" = 200 ] && ok "$SITE répond" || echo "  ⚠️  $SITE répond $CODE : vérifie le site dans ton navigateur."

titre "C'est en ligne : $SITE"
echo "  En cas de souci : ./mettre-en-ligne.sh --retour"
