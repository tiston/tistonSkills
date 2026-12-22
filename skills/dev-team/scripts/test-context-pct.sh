#!/bin/bash
# Tests de context-pct.sh sans cmux : l'écran est passé sur l'entrée standard (surface « - »).
# Usage : test-context-pct.sh   (code 0 si tout passe)
set -u
SCRIPT="$(cd "$(dirname "$0")" && pwd)/context-pct.sh"
FAILS=0
check() {  # check <nom> <attendu> <obtenu>
  if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1 : attendu « $2 », obtenu « $3 »"; FAILS=$((FAILS + 1)); fi
}
run() {  # run <écran> [seuil] -> « sortie|code »
  local out code
  out=$(printf '%s\n' "$1" | "$SCRIPT" - ${2:+"$2"} 2>/dev/null); code=$?
  echo "$out|$code"
}

PIED_BAS='  backstage-adapter | 🌿 (feat/x) | ██████████ 🟢 9% 92k/1000k | 🤖 Opus 5.5 (xhigh)
  ⏳ 5h ██████████ 60% ↻ 23:50
  📅 7j ██████████ 66% ↻ mer. 16 17:00'
PIED_HAUT='  backstage-adapter | 🌿 (feat/x) | ██████████ ⚡ 67% 666k/1000k | 🤖 Opus 5.5 (xhigh)
  ⏳ 5h ██████████ 55% ↻ 23:50'

check "sous le seuil : pourcentage du contexte, pas celui des quotas" "9|0" "$(run "$PIED_BAS")"
check "au-dessus du seuil par défaut (40) : code 10" "67|10" "$(run "$PIED_HAUT")"
check "égal au seuil : code 10" "40|10" "$(run '| 🟡 40% 400k/1000k |')"
check "juste sous le seuil : code 0" "39|0" "$(run '| 🟡 39% 390k/1000k |')"
check "seuil donné en argument" "67|0" "$(run "$PIED_HAUT" 80)"
check "contexte de 1M affiché en m" "50|10" "$(run '| 🟠 50% 0.5m/1m |')"
check "aucun pied de page : « ? » et code 1" "?|1" "$(run 'pane vide sans statusline')"
check "quota seul sans contexte : « ? » et code 1" "?|1" "$(run '  ⏳ 5h ██████████ 60% ↻ 23:50')"
check "plusieurs pieds de page : le dernier fait foi" "70|10" "$(run "$PIED_BAS
$PIED_HAUT
| 🔴 70% 700k/1000k |")"

check "ratio utilisé/total, pas le pourcentage affiché (195k/1000k = 20)" "20|0" "$(run '| ⚡ 49% 195k/1000k |')"
check "ratio : 120k/1000k = 12, pas 30" "12|0" "$(run '| 🟢 30% 120k/1000k |')"
check "ratio au-dessus du seuil malgré un pourcentage affiché bas" "60|10" "$(run '| 🟢 15% 600k/1000k |')"
check "ratio avec total en m et utilisé en k" "25|0" "$(run '| 🟢 99% 250k/1m |')"
check "ratio avec utilisé décimal en m" "50|10" "$(run '| 🟢 1% 0.5m/1m |')"

[ "$FAILS" -eq 0 ] && echo "OK" || { echo "$FAILS échec(s)"; exit 1; }
