# tistonSkills

Collection de skills Claude Code.

## Skills

| Skill | Rôle |
|---|---|
| [`dev-team`](skills/dev-team/SKILL.md) | Orchestre une équipe d'agents Claude Code (lead, front, back, QA, UX…) dans des panes cmux pour réaliser et vérifier une tâche de dev. |

## Installation

```bash
git clone git@github.com:tiston/tistonSkills.git
cd tistonSkills
./install.sh --all          # ou: ./install.sh dev-team
```

Par défaut, chaque skill est installé en **lien symbolique** dans `~/.claude/skills`. Un `git pull` met donc les skills à jour, sans réinstaller.

| Option | Effet |
|---|---|
| `--all` | installe tous les skills du repo |
| `--list` | liste les skills et leur état (installé, conflit, absent) |
| `--copy` | copie les fichiers au lieu d'un lien (relance l'install pour mettre à jour) |
| `--force` | remplace un skill existant, après sauvegarde dans `<cible>/.backup/` |
| `--update` | `git pull` du repo + rafraîchit les copies |
| `--uninstall` | retire les skills installés par ce repo (ne touche jamais à un dossier étranger) |
| `--target DIR` | autre dossier cible (défaut : `$CLAUDE_SKILLS_DIR` ou `~/.claude/skills`) |

Si tu as déjà un skill du même nom dans `~/.claude/skills`, l'installeur refuse d'écraser. Utilise `--force`.

## Mise à jour

```bash
./install.sh --update
```

Fait un `git pull --ff-only` du repo, puis :
- skills en lien : déjà à jour grâce au pull ;
- skills en copie : recopiés (tes modifs locales dans la copie sont écrasées) ;
- nouveaux skills du repo : signalés, pas installés d'office.

Le pull échoue proprement si le repo a des modifs locales ou un historique divergent.

## Ajouter un skill

1. Crée `skills/<nom>/SKILL.md` (frontmatter `name` et `description`). Le nom du dossier doit être celui du frontmatter.
2. Mets les scripts et références dans le même dossier. Dans le SKILL.md, référence-les par `~/.claude/skills/<nom>/…`.
3. `./install.sh <nom>`.

## Tests

```bash
bash tests/test-install.sh                  # l'installeur
bash skills/dev-team/scripts/test-context-pct.sh
bash skills/dev-team/scripts/test-opencode-step.sh
python3 skills/dev-team/scripts/test-progress.py
```
