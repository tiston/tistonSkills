#!/bin/bash
# Lit le pourcentage de contexte d'un agent Claude Code dans le pied de page de son pane cmux.
#
# Usage : context-pct.sh <surface:N | -> [seuil=40]
#   surface   pane de l'agent ; « - » lit l'écran sur l'entrée standard (tests)
#   seuil     pourcentage à partir duquel l'agent doit être relancé (défaut 40)
#
# Affiche le pourcentage (entier) ou « ? ». Codes de sortie :
#   0   contexte sous le seuil
#   10  contexte au seuil ou au-dessus : suivre « Relance par saturation de contexte » (SKILL.md §5)
#   1   pied de page introuvable (agent au repos sans barre d'état, pane mort, barre d'état différente)
#   2   erreur d'usage
#
# Le pourcentage rendu est le RATIO utilisé/total lu dans « <n>k/<m>k » de la barre d'état
# (ex. « 🟢 9% 92k/1000k » donne 9). Le pourcentage affiché devant n'est pas repris : il peut être
# calculé sur une autre fenêtre que le total. Les quotas (« 5h ... 60% ↻ 23:50 ») n'ont pas la forme
# « <n>k/<m>k » et sont ignorés.
# Dépend de la barre d'état de l'utilisateur (settings.json) : si elle ne montre pas ce pourcentage,
# le script rend « ? » et l'orchestrateur lit le contexte autrement (/context dans le pane).
set -u
[ $# -ge 1 ] || { sed -n '2,15p' "$0"; exit 2; }
SURFACE=$1; SEUIL=${2:-40}
case "$SEUIL" in ''|*[!0-9]*) echo "seuil invalide : $SEUIL" >&2; exit 2;; esac

if [ "$SURFACE" = "-" ]; then SCREEN=$(cat); else SCREEN=$(cmux read-screen --surface "$SURFACE" 2>/dev/null); fi

# Ratio réel utilisé/total, calculé sur « <utilisé>/<total> » : le pourcentage que la barre d'état
# affiche juste avant peut être calculé sur une autre fenêtre (vu le 2026-12-15 : « 49% 195k/1000k »
# alors que 195k/1000k = 20 %). Unités acceptées : k, m, ou rien.
PCT=$(printf '%s\n' "$SCREEN" | grep -Eo '[0-9]+% +[0-9.]+[kKmM]?/[0-9.]+[kKmM]?' | tail -1 \
  | sed -E 's/^[0-9]+% +//' | LC_ALL=C awk -F/ '
    function val(t,  u, n) { u = tolower(substr(t, length(t), 1)); n = t + 0
      if (u == "m") return n * 1000; if (u == "k") return n; return n / 1000 }
    { tot = val($2); if (tot > 0) printf "%d", (val($1) / tot) * 100 + 0.5 }')
[ -n "$PCT" ] || { echo "?"; exit 1; }
echo "$PCT"
[ "$PCT" -ge "$SEUIL" ] && exit 10
exit 0
