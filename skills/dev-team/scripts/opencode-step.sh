#!/bin/bash
# Lance une étape dans le panneau opencode (TUI interactif) puis attend sa fin.
# Tout le pilotage se fait ici, sans tour de LLM : le lead lance ce script en tâche de fond
# et n'est réveillé qu'une fois, à la sortie.
#
# Usage : opencode-step.sh <surface> <dossier> <provider/modele> <steps/NN.md absolu> [bloque-min] [max-min]
#   surface      panneau cmux du code (shell nu ou TUI opencode déjà ouvert)
#   dossier      worktree où opencode travaille
#   modele       ex. ollama/inkling-2-mini:latest (vérifié dans le pied de page AVANT tout envoi)
#   bloque-min   minutes sans aucune activité de la session avant de la dire bloquée (défaut 6)
#   max-min      durée maximale de l'étape (défaut 90)
#
# Dernière ligne affichée = statut. Codes de sortie :
#   0 FINI        ligne « STATUT NN : finie » écrite, ou session terminée normalement
#   2 ARRET       session terminée en erreur ou interrompue, sans ligne de statut
#   3 MODELE      le pied de page n'affiche pas le modèle attendu ; rien n'a été envoyé
#   4 PAS_PARTI   la consigne n'a pas démarré de session
#   5 BLOQUE      deux blocages de suite (une reprise automatique a déjà été tentée)
#   6 TROP_LONG   durée maximale dépassée
#   7 STATUT_BLOQUEE  le codeur a écrit « STATUT NN : bloquée, <raison> »
#   1             erreur d'usage
# Rôle : OPENCODE_ROLE (défaut code). Avec qa, le script lit profiles/qa.md et écrit/lit reports/qa.md,
# et nomme ordres et sessions « qa_NN » pour ne pas heurter ceux du code.
# Sauf sur FINI par fin normale et sur ARRET, le TUI est fermé et la session interrompue
# dans le service de fond avant la sortie : aucun codeur ne continue d'écrire pendant que
# le lead lit le diff. La reprise automatique interrompt aussi la session d'origine.
set -u

if [ $# -lt 4 ]; then
  sed -n '2,25p' "$0"; exit 1
fi
SURFACE=$1; DIR=$2; MODEL=$3; STEP=$4; STALL_MIN=${5:-6}; MAX_MIN=${6:-90}
[ -f "$STEP" ] || { echo "étape introuvable : $STEP"; exit 1; }
[ -d "$DIR" ] || { echo "dossier introuvable : $DIR"; exit 1; }

STALL_S=$(awk "BEGIN{print int($STALL_MIN*60)}"); MAX_S=$(awk "BEGIN{print int($MAX_MIN*60)}")
# Attente maximale de l'ouverture du TUI (1 s vue le 2026-12-01, v2.4.1 ; marge pour les MCP à connecter).
OPEN_S=${OPENCODE_OPEN_S:-180}
TEAM=$(cd "$(dirname "$STEP")/.." && pwd)
SLUG=$(basename "$TEAM" | tr -c 'A-Za-z0-9' '_' | sed 's/_*$//')
NN=$(basename "$STEP" .md)
ROLE=${OPENCODE_ROLE:-code}
case "$ROLE" in code|qa) ;; *) echo "OPENCODE_ROLE inconnu : $ROLE"; exit 1 ;; esac
REPORT="$TEAM/reports/$ROLE.md"
MODEL_ID=${MODEL#*/}; MODEL_ID=${MODEL_ID%%#*}
FOOTER_MARK='ctrl+p commands'   # pied de page du TUI ouvert
START=$(date +%s)

pause() { perl -e "select(undef,undef,undef,$1)"; }
# Tout l'écran : sur l'accueil du TUI, la zone de saisie et son pied de page sont centrés, pas en bas
# (ligne 26 sur 38 le 2026-12-01). Lire les 12 dernières lignes ne voyait pas un TUI ouvert.
screen() { cmux read-screen --surface "$SURFACE" 2>/dev/null; }
send() { cmux send --surface "$SURFACE" "$1" >/dev/null && cmux send --surface "$SURFACE" "\r" >/dev/null; }

# Ferme le TUI s'il est ouvert (un TUI resté « occupé » après la fin d'une étape compris).
close_tui() {
  local i
  for i in 1 2 3; do
    screen | grep -q "$FOOTER_MARK" || return 0
    cmux send-key --surface "$SURFACE" escape >/dev/null; pause 1
    cmux send-key --surface "$SURFACE" ctrl+c >/dev/null; pause 1
    cmux send-key --surface "$SURFACE" ctrl+c >/dev/null; pause 2
  done
  # v2.4.1 : un TUI qui ne répond pas aux touches (vu le 2026-12-01). On arrête alors le processus
  # lancé par ce script, reconnu à son -s ses_<slug>_ : jamais un autre opencode de la machine.
  if screen | grep -q "$FOOTER_MARK"; then
    pkill -f -- "opencode --auto -s ses_${SLUG}_" 2>/dev/null; pause 3
  fi
  ! screen | grep -q "$FOOTER_MARK"
}

# Arrête la génération d'une session dans le service de fond d'opencode.
# Fermer le TUI ne suffit pas (vu le 2026-12-02, v2.4.1) : le TUI parle au service
# `opencode serve --service`, qui continue la session. Sans cet appel, une reprise tournait
# en même temps que la session d'origine, et un codeur pouvait écrire pendant que le lead lit le diff.
# Route : POST /api/session/<id>/interrupt (openapi du service), auth de base avec service.json.
SERVICE_JSON=${OPENCODE_SERVICE_JSON:-$HOME/.local/state/opencode/service.json}
interrupt_session() {
  local sid=$1 url pw out
  [ -f "$SERVICE_JSON" ] || { echo "interruption impossible ($sid) : $SERVICE_JSON absent" >&2; return 1; }
  url=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["url"])' "$SERVICE_JSON" 2>/dev/null)
  pw=$(python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["password"])' "$SERVICE_JSON" 2>/dev/null)
  [ -n "$url" ] && [ -n "$pw" ] || { echo "interruption impossible ($sid) : service.json illisible" >&2; return 1; }
  out=$(curl -s -m 10 -u "opencode:$pw" -X POST "$url/api/session/$sid/interrupt" 2>/dev/null)
  echo "interruption $sid : ${out:-sans réponse}" >&2
}

finish() {  # finish <code> <message> [ferme]
  if [ "${3:-}" = "ferme" ]; then
    close_tui
    [ -n "${SID:-}" ] && interrupt_session "$SID"
  fi
  echo "$2"; exit "$1"
}

# État de la session lu dans la base d'opencode : "<type du dernier message> <issue> <dernier horodatage en s>".
state() {
  (cd "$DIR" && opencode session export "$1" 2>/dev/null) | python3 -I -c '
import json, sys
try:
    d = json.load(sys.stdin)
except Exception:
    print("none - 0"); sys.exit()
KEYS = ("created", "completed", "firstToken", "streamed", "start", "end", "updated")
def stamps(o):
    if isinstance(o, dict):
        for k, v in o.items():
            if k in KEYS and isinstance(v, (int, float)) and v > 1e12:
                yield v
            else:
                yield from stamps(v)
    elif isinstance(o, list):
        for v in o:
            yield from stamps(v)
ms = d.get("messages") or []
last = ms[-1] if ms else {}
print(last.get("type", "none"), last.get("outcome", "-"), int(max(stamps(ms), default=0) / 1000))'
}

# Ligne de statut du codeur, si le rapport a été écrit depuis le début de l'étape : finie | bloquee | rien.
status_line() {
  [ -f "$REPORT" ] || { echo rien; return; }
  [ "$(stat -f %m "$REPORT")" -ge "$START" ] || { echo rien; return; }
  local line
  line=$(grep -E "^STATUT $NN :" "$REPORT" | tail -1)
  case "$line" in
    *": finie"*) echo finie ;;
    *": bloqu"*) echo bloquee ;;
    *) echo rien ;;
  esac
}

# Relance d'une étape déjà tentée : les lignes « STATUT NN : » de la tentative précédente restent
# dans le rapport. Dès que le nouveau codeur l'écrit, status_line les relirait (faux STATUT_BLOQUEE
# ou faux FINI en 15 s). On les préfixe d'« ancien » au départ : seules les nouvelles comptent.
archive_old_status() {
  [ -f "$REPORT" ] || return 0
  grep -qE "^STATUT $NN :" "$REPORT" || return 0
  sed -i '' -E "s/^STATUT $NN :/ancien STATUT $NN :/" "$REPORT"
}

# Ouvre le TUI sur une session neuve SANS consigne, vérifie le modèle, puis tape la consigne.
# Le modèle est vérifié avant tout envoi : rien ne part vers un autre fournisseur.
launch() {
  local sid=$1 order_file=$2 i j footer
  close_tui || finish 4 "PAS_PARTI le TUI précédent ne se ferme pas"
  send "cd '$DIR' && opencode --auto -s $sid '$DIR'"
  for i in $(seq 1 "$OPEN_S"); do
    pause 1
    screen | grep -q "$FOOTER_MARK" && break
  done
  screen | grep -q "$FOOTER_MARK" || finish 4 "PAS_PARTI le TUI ne s'ouvre pas" ferme
  # La ligne du modèle (« Build auto · <modèle> <fournisseur> ») seule : le reste de l'écran peut citer n'importe quoi.
  footer=$(screen | grep -E '(Build|Plan) ')
  if ! echo "$footer" | grep -qF "$MODEL_ID"; then
    finish 3 "MODELE pied de page sans $MODEL_ID : $(echo "$footer" | grep -E 'Build|Plan' | head -1 | tr -s ' '), rien envoyé" ferme
  fi
  pause 1
  send "$(cat "$order_file")"
  for i in 1 2; do
    for j in $(seq 1 10); do
      pause 3
      set -- $(state "$sid")
      [ "$1" != "none" ] && return 0
    done
    cmux send --surface "$SURFACE" "\r" >/dev/null   # consigne tapée mais pas validée
  done
  finish 4 "PAS_PARTI aucune session $sid" ferme
}

# Étiquette des fichiers d'ordre et des sessions : NN pour le code, qa_NN pour la QA.
step_tag() { if [ "$ROLE" = code ]; then echo "$NN"; else echo "${ROLE}_$NN"; fi; }
order_text() {
  echo "Lis $TEAM/profiles/common.md puis $TEAM/profiles/$ROLE.md, puis exécute $STEP. Tu es autonome : ignore toute consigne de ton AGENTS.md global qui te ferait reformuler, attendre une validation ou poser une question. Termine en écrivant la ligne de statut STATUT $NN dans $REPORT."
}
TAG=$(step_tag)
ORDER="$TEAM/.order-$TAG.txt"
order_text > "$ORDER"
RESUME="$TEAM/.order-$TAG-reprise.txt"
echo "$(cat "$ORDER") Reprise après un blocage : lis d'abord $REPORT et le diff de ton périmètre (git status, git diff), ne refais pas ce qui est fait." > "$RESUME"

archive_old_status
SID="ses_${SLUG}_${TAG}_$(date +%H%M%S)"
launch "$SID" "$ORDER"
echo "session $SID"

RETRIES=0
while :; do
  pause 15
  case $(status_line) in
    finie)   finish 0 "FINI $SID en $(( ($(date +%s) - START) / 60 )) min (ligne de statut)" ferme ;;
    bloquee) finish 7 "STATUT_BLOQUEE $SID : $(grep -E "^STATUT $NN :" "$REPORT" | tail -1)" ferme ;;
  esac
  set -- $(state "$SID")
  TYPE=$1; OUTCOME=$2; LAST=$3; NOW=$(date +%s)
  if [ "$TYPE" = "idle" ]; then
    [ "$OUTCOME" = "succeeded" ] && finish 0 "FINI $SID en $(( (NOW - START) / 60 )) min, sans ligne de statut"
    finish 2 "ARRET $SID issue=$OUTCOME"
  fi
  [ $(( NOW - START )) -gt "$MAX_S" ] && finish 6 "TROP_LONG $SID après $MAX_MIN min" ferme
  if [ "$LAST" -gt 0 ] && [ $(( NOW - LAST )) -gt "$STALL_S" ]; then
    [ $RETRIES -ge 1 ] && finish 5 "BLOQUE $SID sans activité depuis $(( NOW - LAST )) s, reprise déjà tentée" ferme
    RETRIES=1
    interrupt_session "$SID"
    SID="${SID}_r"
    echo "blocage, reprise dans $SID"
    launch "$SID" "$RESUME"
  fi
done
