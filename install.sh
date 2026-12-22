#!/usr/bin/env bash
# Installe les skills de ce repo dans ~/.claude/skills (ou --target).
# Par défaut : lien symbolique, donc un `git pull` met à jour les skills installés.
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
SKILLS_SRC="$REPO/skills"
TARGET="${CLAUDE_SKILLS_DIR:-$HOME/.claude/skills}"
MARKER=".installed-by-tistonskills"
MODE=link
FORCE=0
ACTION=install
ALL=0
NAMES=()

usage() {
  cat <<EOF
Usage: ./install.sh [options] <skill>... | --all

Options:
  --all           tous les skills du repo
  --list          liste les skills disponibles et leur état
  --copy          copie les fichiers au lieu d'un lien symbolique
  --force         remplace un skill existant (sauvegarde dans <target>/.backup)
  --update        git pull du repo, puis rafraîchit les skills installés en copie
  --uninstall     retire les skills installés par ce repo
  --target DIR    dossier cible (défaut: \$CLAUDE_SKILLS_DIR ou ~/.claude/skills)
  -h, --help      cette aide
EOF
}

die() { echo "erreur: $*" >&2; exit 1; }

available() {
  local d
  for d in "$SKILLS_SRC"/*/; do
    [ -f "${d}SKILL.md" ] && basename "$d"
  done
  return 0
}

state_of() { # état d'un skill dans la cible
  local dest="$TARGET/$1"
  if [ -L "$dest" ]; then
    if [ "$(readlink "$dest")" = "$SKILLS_SRC/$1" ]; then echo "installé (lien)"; else echo "conflit (autre lien)"; fi
  elif [ -d "$dest" ]; then
    if [ -f "$dest/$MARKER" ]; then echo "installé (copie)"; else echo "conflit (dossier existant)"; fi
  else
    echo "non installé"
  fi
}

list_skills() {
  local n
  for n in $(available); do printf '%-24s %s\n' "$n" "$(state_of "$n")"; done
}

install_one() {
  local name="$1" src="$SKILLS_SRC/$1" dest="$TARGET/$1"
  [ -f "$src/SKILL.md" ] || die "skill inconnu: $name (voir --list)"

  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ] && [ "$MODE" = link ]; then
    echo "déjà installé: $name"; return 0
  fi

  if [ -e "$dest" ] || [ -L "$dest" ]; then
    if [ -L "$dest" ] || [ -f "$dest/$MARKER" ]; then
      rm -rf "$dest"   # installé par ce repo (ou lien) : on remplace sans sauvegarde
    elif [ "$FORCE" -eq 1 ]; then
      local bak="$TARGET/.backup/$name.$(date +%Y%m%d-%H%M%S)"
      mkdir -p "$TARGET/.backup"
      mv "$dest" "$bak"
      echo "sauvegarde: $bak"
    else
      die "$dest existe déjà. Relance avec --force pour le remplacer (sauvegarde auto)."
    fi
  fi

  mkdir -p "$TARGET"
  if [ "$MODE" = link ]; then
    ln -s "$src" "$dest"
    echo "installé (lien): $name -> $src"
  else
    mkdir -p "$dest"
    cp -R "$src/." "$dest/"
    touch "$dest/$MARKER"
    echo "installé (copie): $name"
  fi
}

uninstall_one() {
  local name="$1" dest="$TARGET/$1"
  if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$SKILLS_SRC/$name" ]; then
    rm "$dest"; echo "retiré: $name"
  elif [ -d "$dest" ] && [ -f "$dest/$MARKER" ]; then
    rm -rf "$dest"; echo "retiré: $name"
  elif [ -e "$dest" ] || [ -L "$dest" ]; then
    die "$dest n'a pas été installé par ce repo, je n'y touche pas."
  else
    echo "absent: $name"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --all) ALL=1 ;;
    --list) ACTION=list ;;
    --copy) MODE=copy ;;
    --force) FORCE=1 ;;
    --uninstall) ACTION=uninstall ;;
    --update) ACTION=update ;;
    --refresh) ACTION=refresh ;;   # interne : étape 2 de --update
    --target) [ $# -ge 2 ] || die "--target demande un dossier"; TARGET="$2"; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) usage >&2; die "option inconnue: $1" ;;
    *) NAMES+=("$1") ;;
  esac
  shift
done

if [ "$ACTION" = list ]; then list_skills; exit 0; fi

if [ "$ACTION" = update ]; then
  [ -d "$REPO/.git" ] || die "$REPO n'est pas un clone git, impossible de mettre à jour."
  git -C "$REPO" pull --ff-only || die "git pull a échoué (modifs locales ou historique divergent ?)."
  # Le script a pu changer avec le pull : on relance la version à jour.
  exec "$REPO/install.sh" --target "$TARGET" --refresh
fi

if [ "$ACTION" = refresh ]; then
  MODE=copy
  for n in $(available); do
    case "$(state_of "$n")" in
      "installé (copie)") install_one "$n" ;;
      "installé (lien)") echo "à jour (lien): $n" ;;
      "non installé") echo "nouveau skill disponible: $n (./install.sh $n)" ;;
      *) echo "ignoré: $n ($(state_of "$n"))" ;;
    esac
  done
  exit 0
fi

if [ "$ALL" -eq 1 ]; then
  while IFS= read -r n; do NAMES+=("$n"); done < <(available)
fi
if [ "${#NAMES[@]}" -eq 0 ]; then usage >&2; echo >&2; echo "Skills disponibles:" >&2; list_skills >&2; exit 2; fi

for n in "${NAMES[@]}"; do
  if [ "$ACTION" = uninstall ]; then uninstall_one "$n"; else install_one "$n"; fi
done
