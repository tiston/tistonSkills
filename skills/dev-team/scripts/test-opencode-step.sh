#!/bin/bash
# Tests de opencode-step.sh sans cmux ni opencode : on extrait les fonctions à tester du script
# et on les exécute sur un rapport temporaire.
#
# Bug couvert : relancer une étape déjà tentée. L'ancienne ligne « STATUT NN : ... » restait dans
# reports/code.md ; dès que le nouveau codeur écrivait « démarré », status_line la relisait et le
# script sortait en faux STATUT_BLOQUEE (ou faux FINI) au bout de 15 s.
#
# Usage : test-opencode-step.sh   (code 0 si tout passe)
set -u
SCRIPT="$(cd "$(dirname "$0")" && pwd)/opencode-step.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
FAILS=0

# Extrait une fonction du script (de « nom() { » jusqu'au « } » en colonne 0).
extract() { awk -v f="$1() {" 'index($0, f) == 1 {on=1} on {print} on && /^}$/ {exit}' "$SCRIPT"; }
eval "$(extract status_line)"
eval "$(extract archive_old_status)" 2>/dev/null
eval "$(extract order_text)" 2>/dev/null
eval "$(extract step_tag)" 2>/dev/null

check() {  # check <nom> <attendu> <obtenu>
  if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 : attendu « $2 », obtenu « $3 »"; FAILS=$((FAILS + 1)); fi
}

# Variables lues par les fonctions, comme dans le script.
NN=03
REPORT="$TMP/code.md"
printf 'étape 02\nSTATUT 02 : finie\nétape 03, 1re tentative\nSTATUT 03 : bloquée, test S2 faux\n' > "$REPORT"
touch -t 202601010000 "$REPORT"   # rapport écrit avant le début de la nouvelle tentative
START=$(date +%s)

# Démarrage de la nouvelle tentative de l'étape 03 (ce que fait le script avant launch).
if type archive_old_status >/dev/null 2>&1; then archive_old_status; fi
echo "démarré, étape 03, 2e tentative" >> "$REPORT"

check "S1 ancienne ligne STATUT ignorée à la relance" "rien" "$(status_line)"
check "S2 ligne STATUT d'une autre étape intacte" "1" "$(grep -c '^STATUT 02 : finie$' "$REPORT")"

echo "STATUT 03 : finie" >> "$REPORT"
check "S3 nouvelle ligne STATUT finie détectée" "finie" "$(status_line)"

# Première tentative d'une étape : aucun ancien statut, rien à neutraliser.
NN=04
check "S4 étape sans ancien statut : rien" "rien" "$(status_line)"
echo "STATUT 04 : bloquée, import manquant" >> "$REPORT"
check "S5 nouvelle ligne STATUT bloquée détectée" "bloquee" "$(status_line)"

# Rôle du codeur opencode : code par défaut, qa (ou autre) via OPENCODE_ROLE.
TEAM=/t/.team/x; STEP=/t/.team/x/steps/03.md; NN=03
ROLE=code; REPORT="$TEAM/reports/$ROLE.md"
check "S6 rôle code : profil et rapport code" "ok" "$(order_text 2>/dev/null | grep -q 'profiles/code.md' && order_text | grep -q 'reports/code.md' && echo ok)"
check "S7 rôle code : tag de session inchangé" "03" "$(step_tag 2>/dev/null)"
ROLE=qa; REPORT="$TEAM/reports/$ROLE.md"
check "S8 rôle qa : profil et rapport qa, pas code" "ok" "$(order_text 2>/dev/null | grep -q 'profiles/qa.md' && order_text | grep -q 'reports/qa.md' && ! order_text | grep -q 'code.md' && echo ok)"
check "S9 rôle qa : tag préfixé, pas de collision avec le code" "qa_03" "$(step_tag 2>/dev/null)"

[ "$FAILS" -eq 0 ] && echo "OK" || echo "$FAILS échec(s)"
exit "$FAILS"
