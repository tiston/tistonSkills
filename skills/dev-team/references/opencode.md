# Codeur local : opencode avec un modèle local (sur demande)

**Quand :** seulement si l'utilisateur le demande (opencode, modèle local, Ollama…). Sinon, prends les codeurs Claude du catalogue. Le modèle vient de l'utilisateur, au format `provider/modele` (ex. `ollama/inkling-2-mini:latest`) : ne le choisis pas à sa place.

**Ce que ça coûte, mesuré** (lot 25a d'Organon, code par opencode, contre le lot 20c, code par Sonnet, 2026-12-01) :
- Le code ne consomme plus de tokens Claude : le codeur pesait 24 % de la facture du 20c.
- Le lead a coûté 2,4 fois plus pour 1 000 lignes. 17 % de son coût venaient du pilotage du panneau : lire l'écran, attendre, interrompre, relancer. Le reste venait d'étapes plus détaillées et de relectures plus longues.
- Bilan : pas de gain à volume égal.
- Limite : une seule comparaison, entre deux lots différents (une app Electron contre un service Python). C'est un ordre de grandeur, pas une loi.

Ce mode n'est rentable que si le pilotage sort des tours du lead. C'est le rôle de `scripts/opencode-step.sh` : un appel par étape, un seul réveil du lead.

## Montage
- **Panneau `code`** : un shell nu (`cmux new-pane --direction <…> --focus false`, puis `cmux rename-tab … "code"`). Le script y ouvre le TUI d'opencode à chaque étape. N'utilise pas `opencode run` : l'utilisateur veut le TUI interactif, visible comme un Claude Code.
- **Modèle** : le TUI n'a pas d'option `-m`. Il reprend le dernier modèle utilisé (`~/.local/state/opencode/model.json`). Un `"model"` dans le `opencode.json` du projet ne l'emporte pas (testé le 2026-12-01, opencode v2.4.1). Le script vérifie le pied de page à chaque lancement. En cas d'écart (sortie `MODELE`), le lead ouvre le TUI dans le panneau, choisit le modèle avec `/models`, puis relance le script.
- **Signal de fin** : opencode n'a pas de hook cmux et ne reçoit pas `cmux agent message`. La sortie du script est le seul signal. Le codeur n'envoie donc pas de message au lead : un message en plus réveillerait le lead une seconde fois.
- **Règles de dialogue** : son AGENTS.md global peut en contenir. La consigne de départ du script les écarte, et `profiles/common.md` aussi.
- **`--auto`** approuve tout ce qui n'est pas explicitement refusé. Le profil garde donc les interdits : aucune action destructive, aucun commit, aucune lecture de `.env`.

## Une étape, un appel
**Une seule session opencode à la fois sur le modèle local.** Le lead ne lance jamais deux scripts d'étape en parallèle, même pour deux étapes sans fichier commun. Il attend la sortie du script avant de lancer l'étape suivante.
- La première étape attend le « go Green » de l'orchestrateur : Red constaté, ou SPEC relue en TDD n/a (SKILL.md §3).
- Pourquoi : ce qui coûte, c'est un tour sans cache. Mesures du 23b (2026-12-02, inkling-2-mini, contexte chargé de 262 144) :
  - une session seule (05b) : 3 à 32 s avant le premier token quand le préfixe est en cache, 157 à 224 s quand il ne l'est pas (66 000 à 87 000 tokens d'entrée) ;
  - trois sessions ouvertes (05a) : 158 à 275 s à chaque tour, et le cache plafonnait à 16 384 tokens.
  - Lecture probable, non vérifiée : les sessions parallèles s'évincent le cache l'une l'autre, donc chaque tour repart sans cache. Le seuil de blocage saute, la reprise automatique ajoute une session, et l'étape n'avance plus.
  - Même seul, un contexte qui dépasse 60 000 tokens a perdu son cache à presque chaque tour (cause non trouvée). Des étapes courtes gardent le contexte petit.
- Avant de lancer une étape, vérifier qu'aucune session de l'équipe ne tourne encore : `opencode session list`, puis l'export des sessions `ses_<slug>_` dont la date bouge.

Le lead écrit `steps/NN.md` (voir plus bas), puis lance **en tâche de fond** (`run_in_background`) :
```sh
~/.claude/skills/dev-team/scripts/opencode-step.sh <surface-code> <worktree> <provider/modele> <chemin absolu de steps/NN.md> [bloque-min=6] [max-min=90]
```
Le script fait tout le pilotage :
1. Il ferme le TUI précédent, même resté « occupé » après sa fin.
2. Il ouvre le TUI sur une session neuve `ses_<slug>_<NN>_<heure>`, **sans consigne**.
3. Il vérifie le modèle dans le pied de page **avant tout envoi**. S'il ne correspond pas, rien ne part : aucun code ne quitte la machine vers un autre fournisseur.
4. Il tape la consigne : lire les profils, exécuter l'étape, écrire la ligne de statut. La consigne est d'abord écrite dans `.team/<slug>/.order-<NN>.txt`.
5. Toutes les 15 s, il lit la ligne de statut de `reports/code.md` et l'état de la session dans la base d'opencode (`opencode session export`). Il ne lit pas l'écran.
6. Au premier blocage, il reprend une fois tout seul : il ferme le TUI, **interrompt la session d'origine**, puis relance une session neuve en demandant de reprendre depuis le rapport et le diff.
7. Avant de sortir, il ferme le TUI et interrompt la session, sauf quand elle est déjà terminée d'elle-même. Aucun codeur n'écrit donc pendant que le lead lit le diff.

**Fermer le TUI n'arrête pas la génération** (vu le 2026-12-02, v2.4.1). Le TUI parle au service de fond `opencode serve --service`, qui continue la session. Au lot 23b, la reprise automatique a tourné à côté de la session d'origine, et une reprise d'une étape abandonnée tournait encore une heure plus tard : trois sessions sur Ollama, premier token à 3 ou 4 min. Le script interrompt donc chaque session qu'il quitte par `POST <url>/api/session/<id>/interrupt` (url et mot de passe dans `~/.local/state/opencode/service.json`, utilisateur `opencode` ; réponse `{"interrupted":true}`, puis l'export montre `idle interrupted`). Pour vérifier qu'aucune session ne traîne : `opencode session list`, puis l'export des sessions de l'équipe dont la date bouge encore.

Il sort sur une seule ligne :

| Sortie | Code | Ce que fait le lead |
|---|---|---|
| `FINI` | 0 | Ligne `STATUT NN : finie` écrite, ou session terminée normalement. Lit le rapport, relit le diff, vérifie. |
| `ARRET` | 2 | La session s'est terminée en erreur ou a été interrompue (ex. timeout d'Ollama), sans ligne de statut. Relance le script une fois. |
| `MODELE` | 3 | Rien n'a été envoyé. Ouvre le TUI dans le panneau, choisis le modèle avec `/models`, ferme-le, puis relance. |
| `PAS_PARTI` | 4 | Lit l'écran une fois, corrige la cause (chemin, opencode absent), puis relance. |
| `BLOQUE` | 5 | Deuxième blocage après la reprise automatique : échec de l'étape. |
| `TROP_LONG` | 6 | Échec de l'étape. |
| `STATUT_BLOQUEE` | 7 | Le codeur s'est déclaré bloqué : la raison est dans la ligne. Le lead tranche, corrige l'étape ou fait corriger le test par la QA. |

Testé le 2026-12-01 dans un dépôt jetable, avec inkling-2-mini : `FINI` par la ligne de statut, `MODELE` (aucune session créée, TUI fermé), `BLOQUE` après une reprise automatique (TUI fermé). `ARRET`, `PAS_PARTI`, `TROP_LONG` et `STATUT_BLOQUEE` n'ont pas encore été vus en vrai.
Relance d'une étape déjà tentée : le script préfixe d'« ancien » les lignes `STATUT NN :` précédentes, sinon il les relisait (faux `STATUT_BLOQUEE` ou faux `FINI` en 15 s). Test sans cmux ni opencode : `scripts/test-opencode-step.sh` (2026-12-08).

**Pendant que le script tourne**, le lead ne lit pas l'écran du code, ne tape rien dans son panneau et ne l'interrompt pas. Il peut préparer l'étape suivante (stub, consigne de la QA).
- Pourquoi : chaque coup d'œil coûte un tour complet du lead, qui relit tout son contexte. Au 25a, ces tours ont coûté plus que ce que le code local économisait.
- Le lead y a aussi interrompu une session probablement saine, 2 min 24 s après son départ et 5 s après le début d'un appel au modèle, la croyant bloquée.

**Seuil de blocage : 6 min par défaut.** Mesures du 25a (inkling-2-mini sur Ollama), dans des sessions saines :
- jusqu'à 137 s avant le premier token ;
- jusqu'à 149 s entre deux événements.

Avec un autre modèle, mesure d'abord et passe le seuil en argument. Pour mesurer : `opencode session export <id>`, puis les écarts entre horodatages.

## Écrire une étape pour un petit modèle
- **Autonome** : l'étape donne tout ce qu'il faut.
  - la liste fermée des fichiers à toucher ;
  - les règles et les signatures ;
  - les extraits d'API vérifiés par le lead avec context7 (le modèle local ne vérifie pas la doc de façon fiable) ;
  - les tests rouges que l'étape doit faire passer : fichier, nom, ID de scénario (S1…), sauf en TDD n/a ;
  - les commandes de vérification exactes et le résultat attendu.
- **Clean code** : l'étape rappelle les règles qui comptent pour elle (noms, taille des fonctions, gestion d'erreur) et les conventions du repo à imiter, avec un fichier existant comme modèle. Un petit modèle suit un exemple mieux qu'une règle abstraite.
- **Pas le corps des fonctions**, sauf l'échafaudage. Sinon, c'est le lead qui code.
- **Taille** : au jugement du lead. Des étapes plus grosses font moins de cycles, mais un petit modèle risque davantage de se bloquer. Non mesuré.
- **Pièges connus de l'environnement** : le lead les écrit dans l'étape dès qu'il les connaît. Exemples : un fichier `.mts` lancé par node sans résolveur, une promesse non attrapée qui écrit une URL dans les logs.

## Échecs
- Échec d'une étape (`BLOQUE`, `TROP_LONG`, ou deux `ARRET` de suite) : le lead regarde ce qui a été écrit (`git status`, `git diff`), puis relance une fois. Il peut découper l'étape.
- Deuxième échec sur la même étape : le lead prévient l'orchestrateur, qui pose la question à l'utilisateur. **Jamais de bascule vers un codeur Claude sans son accord explicite.** La règle « monte d'un cran de modèle » ne s'applique pas dans ce mode.

## Profil `code-local` (à écrire dans `profiles/code.md`)
- Ce profil prime sur `profiles/common.md` en cas de conflit.
- Tu écris le code de production, une étape `steps/NN.md` à la fois. Tu es autonome : aucune question, aucune attente de validation.
- Lis l'étape en entier, puis les fichiers qu'elle cite, avant d'écrire.
- Ne touche **que** les fichiers listés dans l'étape. Jamais les tests : si un test te paraît faux, dis-le dans ta ligne de statut.
- Code minimal pour faire passer les tests rouges de l'étape. Rien de plus. Écris-le en clean code : noms parlants, fonctions courtes à une responsabilité, pas de duplication, pas de code mort ni de nombre magique, erreurs gérées explicitement. Si l'étape indique TDD n/a, il n'y a pas de test : satisfais ses commandes de vérification.
- Utilise context7 s'il est disponible. Sinon, tiens-toi aux extraits d'API de l'étape. Ne devine aucune option.
- Vérifie avec les commandes de l'étape et recopie leurs sorties réelles.
- Aucune action destructive, aucun commit, aucun push, aucune lecture de `.env`.
- Termine en mettant à jour `reports/code.md` :
  - l'étape, les fichiers touchés, les commandes lancées et leurs sorties ;
  - **en dernière ligne**, `STATUT NN : finie` ou `STATUT NN : bloquée, <raison en une ligne>`.
- N'envoie pas de message au lead : le script le prévient.

## Orchestrateur
- Ne surveille pas le panneau du code non plus : le lead reçoit les sorties du script.
- Surveille quand même la ligne `STATUT` de `reports/code.md` (un `Monitor` qui lit le fichier, pas l'écran). Une étape peut durer plus de 60 min. Au 23b (2026-12-02), le hook du plugin ttl-guard a bloqué la notification de fin du script parce que le dernier échange du lead datait de 61 min, et le lead est resté au repos. Si le lead ne bouge pas après un `STATUT`, réveille-le par `cmux agent message <surface du lead> --from orchestrator` (surface lue dans `team.md`) avec la sortie du script (`tasks/<id>.output`). Le deuxième envoi passe le hook.
- À la clôture, si l'utilisateur le demande, mesure le coût Claude de chaque rôle :
  - source : les journaux `~/.claude/projects/<dossier>/*.jsonl`, champ `message.usage` des messages `assistant` ;
  - dédoublonne par `message.id` ;
  - applique les tarifs du skill `claude-api`.

## QA locale (`qa-local`, sur demande)
**Quand :** seulement si l'utilisateur veut que la QA tourne aussi sur opencode. Elle remplace le `qa` Claude. Non mesuré : ni le coût ni la fiabilité d'un petit modèle sur les scénarios n'ont été vus en vrai (2026-12-21, montage testé sur le script seulement, `scripts/test-opencode-step.sh`).

- **Panneau** : un shell nu renommé `qa`, séparé de `code` (le TUI est refermé à chaque étape, mais deux rôles évitent de se marcher dessus). Surface notée sous `qa` dans `team.md`.
- **Lancement** : `OPENCODE_ROLE=qa ~/.claude/skills/dev-team/scripts/opencode-step.sh <surface-qa> <worktree> <provider/modele> <chemin absolu de steps/qa-NN.md> [bloque-min] [max-min]`, en tâche de fond. Le script lit `profiles/qa.md`, écrit/lit la ligne `STATUT NN :` dans `reports/qa.md`, nomme ordres et sessions `qa_NN`. Mêmes sorties et mêmes réactions du lead que pour le code.
- **Une seule session opencode à la fois**, code et QA confondus, tant qu'il n'y a qu'un modèle local. Le lead sérialise. En TDD, les étapes QA (3a, 3b) précèdent le code, donc le conflit ne se pose qu'en vérification et en correction de tests.
- **Pas de message** : la sortie du script remplace le signal. Le lead lit ensuite le fichier produit :
  - étape « scénarios » : `FINI` vaut « ACCEPTANCE prête ». Le lead valide ou refuse (remarques `> lead :`), puis lance une étape de correction si refus. Après 2 refus et une 3e version fausse, désaccord à l'orchestrateur comme d'habitude.
  - étape « Red » (aucune avant la marque `VALIDÉ lead`) : `FINI` vaut « Red fini ». Le lead relit chaque test face à son scénario.
  - étape « vérification » : `FINI` vaut « vérif finie », avec `reports/qa.md` PASS/FAIL et preuves.
  - « test à corriger S# » : une étape `steps/qa-NN.md` dédiée, écrite par le lead.
- **Étapes QA** : mêmes règles que « Écrire une étape pour un petit modèle » : autonome, liste fermée de fichiers (ACCEPTANCE.md, fichiers de tests, rapports), commandes exactes, résultat attendu. Une étape par phase, jamais « scénarios puis tests » dans la même.
- **Vérification finale** : le lead relance lui-même les commandes clés et lit le diff. Une QA de petit modèle qui écrit PASS ne dispense pas du contrôle de l'orchestrateur (SKILL.md §6.3). Avec `qa-local`, le lead vérifie en plus par `git diff` qu'aucun test d'avant le run n'a bougé : ne te fie pas à sa phrase.
- **Échec** : comme pour le code. Deuxième échec sur la même étape : l'orchestrateur demande à l'utilisateur. Pas de bascule vers une QA Claude sans son accord.

### Profil `qa-local` (à écrire dans `profiles/qa.md`)
- Ce profil prime sur `profiles/common.md` en cas de conflit.
- Tu es la QA, une étape `steps/qa-NN.md` à la fois. Autonome : aucune question, aucune attente de validation, aucun message au lead (le script le prévient).
- Copie les sections « Procédure scénarios » (côté QA et rôle Red si tu l'es) et « Format de `ACCEPTANCE.md` » de `references/profiles.md`, sans le choix des signaux : ils n'existent pas ici, c'est la sortie du script.
- Ne touche que les fichiers listés dans l'étape. Jamais le code applicatif. Jamais la marque `VALIDÉ lead`.
- Tests Red : écris-les en clean code aussi (un test, un comportement, nom qui cite l'ID du scénario, pas de duplication de montage).
- Termine en mettant à jour `reports/qa.md` : étape, fichiers touchés, commandes et sorties réelles, **dernière ligne** `STATUT NN : finie` ou `STATUT NN : bloquée, <raison en une ligne>`. Le Red écrit en plus `reports/qa-red.md`.
