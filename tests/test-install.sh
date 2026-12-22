#!/usr/bin/env bash
# Tests de install.sh. Chaque cas tourne dans un dossier cible temporaire.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INSTALL="$ROOT/install.sh"
pass=0; fail=0

check() { # check "nom" commande...
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then pass=$((pass+1)); echo "ok   $name"
  else fail=$((fail+1)); echo "FAIL $name"; fi
}
fails() { ! "$@"; }
is_link_to_repo() { [ -L "$1" ] && [ "$(cd "$1" && pwd -P)" = "$(cd "$ROOT/skills/dev-team" && pwd -P)" ]; }
is_real_dir() { [ -d "$1" ] && [ ! -L "$1" ]; }

new_target() { mktemp -d "${TMPDIR:-/tmp}/tiston-test.XXXXXX"; }

# 1. --list
T=$(new_target)
check "list mentionne dev-team" bash -c "'$INSTALL' --list | grep -q dev-team"

# 2. installation par lien symbolique
check "install dev-team (exit 0)" "$INSTALL" --target "$T" dev-team
check "dev-team est un lien vers le repo" is_link_to_repo "$T/dev-team"

# 3. idempotence
check "relancer l'install est sans erreur" "$INSTALL" --target "$T" dev-team

# 4. skill inconnu
check "skill inconnu refuse" fails "$INSTALL" --target "$T" nope-skill

# 5. conflit avec un dossier existant
T2=$(new_target); mkdir "$T2/dev-team"; echo keep > "$T2/dev-team/mine.txt"
check "conflit refuse sans --force" fails "$INSTALL" --target "$T2" dev-team
check "conflit laisse le dossier intact" test -f "$T2/dev-team/mine.txt"

# 6. --force sauvegarde puis installe
check "--force installe" "$INSTALL" --target "$T2" --force dev-team
check "--force pose le lien" is_link_to_repo "$T2/dev-team"
check "--force garde une sauvegarde" bash -c "ls '$T2'/.backup/dev-team.*/mine.txt"

# 7. --copy
T3=$(new_target)
check "--copy installe" "$INSTALL" --target "$T3" --copy dev-team
check "--copy cree un vrai dossier" is_real_dir "$T3/dev-team"
check "--copy contient SKILL.md" test -f "$T3/dev-team/SKILL.md"
check "--copy garde les scripts executables" test -x "$T3/dev-team/scripts/progress.py"

# 8. --uninstall
check "uninstall du lien" "$INSTALL" --target "$T" --uninstall dev-team
check "le lien a disparu" test ! -e "$T/dev-team"
check "uninstall de la copie" "$INSTALL" --target "$T3" --uninstall dev-team
check "la copie a disparu" test ! -e "$T3/dev-team"
T4=$(new_target); mkdir "$T4/dev-team"
check "uninstall refuse un dossier etranger" fails "$INSTALL" --target "$T4" --uninstall dev-team
check "dossier etranger intact" test -d "$T4/dev-team"

# 9. --all et sans argument
T5=$(new_target)
check "--all installe" "$INSTALL" --target "$T5" --all
check "--all installe dev-team" is_link_to_repo "$T5/dev-team"
check "sans argument: erreur d'usage" fails "$INSTALL" --target "$T5"

# 10. --update (repo origine local, clone, puis nouveau commit en amont)
O=$(new_target); C=$(new_target); T6=$(new_target); T7=$(new_target)
G="git -c user.name=t -c user.email=t@t"
cp -R "$ROOT/install.sh" "$ROOT/skills" "$O/"
( cd "$O" && git init -q -b main && git add -A && $G commit -qm init )
rmdir "$C"; git clone -q "$O" "$C"
"$C/install.sh" --target "$T6" --copy dev-team >/dev/null
"$C/install.sh" --target "$T7" dev-team >/dev/null
echo "v2" > "$O/skills/dev-team/NEW.txt"
mkdir -p "$O/skills/autre"; printf -- '---\nname: autre\n---\n' > "$O/skills/autre/SKILL.md"
( cd "$O" && git add -A && $G commit -qm v2 )
check "update (cible en lien): exit 0" "$C/install.sh" --target "$T7" --update
check "update (cible en copie): exit 0" "$C/install.sh" --target "$T6" --update
check "update tire le nouveau commit" test -f "$C/skills/dev-team/NEW.txt"
check "update rafraichit la copie" test -f "$T6/dev-team/NEW.txt"
check "update garde le marqueur de copie" test -f "$T6/dev-team/.installed-by-tistonskills"
check "update voit via le lien" test -f "$T7/dev-team/NEW.txt"
check "update n'installe pas les nouveaux skills" test ! -e "$T6/autre"
check "update signale le nouveau skill" bash -c "'$C/install.sh' --target '$T6' --update | grep -q autre"
rm -rf "$O" "$C" "$T6" "$T7"

rm -rf "$T" "$T2" "$T3" "$T4" "$T5"
echo "---"; echo "$pass ok, $fail echec(s)"
[ "$fail" -eq 0 ]
