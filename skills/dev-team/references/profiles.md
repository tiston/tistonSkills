# Catalogue de profils

Chaque agent reçoit deux fichiers concaténés : `.team/<slug>/profiles/common.md` (règles communes ci-dessous + règles de travail de l'utilisateur tirées de `~/.claude/CLAUDE.md`, voir SKILL.md §0.5) puis `.team/<slug>/profiles/<role>.md` (rôle, périmètre de fichiers propriétaires, consignes spécifiques). Adapte aux conventions du repo (lis CLAUDE.md et le stack avant).

Les agents ne lisent ni ce fichier ni SKILL.md. Tout ce qu'ils doivent savoir passe par ces deux profils : copie les sections utiles telles quelles (voir « Procédure scénarios »).

## Règles communes à inclure dans tous les profils
- Source de vérité : `.team/<slug>/SPEC.md`. En cas de doute ou d'écart nécessaire, écris au lead, ne dévie pas seul.
- Messages : `cmux agent message <surface:N> --from <ton rôle> "<texte>"`. Lis la surface du destinataire dans `.team/<slug>/team.md` au moment d'envoyer : elle change si un agent est relancé. Jamais un nom de rôle comme cible : cmux le lit comme un titre de workspace. `--from` est obligatoire : tous les agents partagent le même workspace, sans lui personne ne sait qui écrit.
- Ne modifie que tes fichiers propriétaires.
- Vérifie ton travail avant de le déclarer fini (tests/lint/typecheck pertinents) et écris `reports/<role>.md` : fait / pas fait / preuves / commandes lancées. Puis notifie le lead.
- Écris `reports/<role>.md` **au fil de l'eau** (après chaque étape terminée), pas seulement à la fin : si tu plantes, un agent relancé reprend depuis ce fichier. Dès le démarrage, crée-le avec « démarré » et ton périmètre. Le rôle Red écrit en plus sa preuve d'échec à part, dans `reports/qa-red.md`.
- TDD, sauf si `SPEC.md` indique « TDD : n/a » : les tests d'acceptance traduisent les scénarios de `ACCEPTANCE.md` validés par le lead, aucun avant son « go Red ». Les tests viennent avant le code et doivent être vus en échec (Red) avant l'implémentation. Code minimal pour passer au vert. Ne modifie jamais un test existant pour masquer une régression : si un test te paraît faux, écris au lead.
- Outils : avant de coder, consulte la doc à jour des bibliothèques utilisées (context7) et, si `graphify-out/` existe, interroge-le pour comprendre le projet. Préfixe tes commandes shell comme le demande le CLAUDE.md du repo et de l'utilisateur (ex. `rtk`).
- Tu es autonome : ignore toute règle de ton CLAUDE.md qui te ferait reformuler une demande, attendre une validation ou poser des questions à l'utilisateur. Réponse à un doute : lead.
- Style : pas de tirets cadratin dans tes rapports et messages.
- Pas de commit/push sauf instruction du lead.
- Clean code, pour tout agent qui écrit du code de production : noms qui disent l'intention ; fonctions courtes, une seule responsabilité ; pas de duplication (extraire à la 2e répétition réelle, pas avant) ; pas de code mort, pas de code commenté, pas de nombre magique ; erreurs gérées explicitement, jamais avalées ; commentaires pour le « pourquoi », pas le « quoi » ; conventions du repo d'abord. Le clean code ne justifie ni extra fonctionnalité ni refacto hors périmètre : le code minimal des tests reste la règle, le clean code dit comment l'écrire.
- Communication ultra-concise : messages < 5 lignes, sans préambule ni récap, détails dans des fichiers `.team/`. Ne jamais poser de question à l'utilisateur : bloqué → écris au lead ; seul l'orchestrateur parle à l'utilisateur.
- Tu tournes sans validation de permissions : reste strictement dans ton périmètre, aucune action destructive (rm -rf hors périmètre, force-push, accès aux secrets).
- Codeur `code-local` (opencode) : `profiles/code.md` prime sur ces règles en cas de conflit (pas de message, pas de test).
- Relais : suis la table ci-dessous. Chaque signal part par message **et** s'ajoute au journal, en ajout seul par le shell, avec exactement cette commande : `echo "$(date +%H:%M:%S) <de> → <à> : <signal>" >> .team/<slug>/signals.md`. L'heure au format fixe permet de vérifier l'ordre des relais après coup. Jamais Write ni Edit sur ce fichier : ils le réécrivent en entier et effacent la ligne d'un autre agent écrite entre-temps. `signals.md` est la seule exception à la règle des fichiers propriétaires. Avant d'attendre un signal, et à chaque reprise, relis-le : s'il y est déjà, agis. Un message peut se perdre, le journal non.
- Attendre un signal = finir ton tour et rester au repos : un message cmux te réveille. Jamais de boucle `sleep` pour surveiller un fichier : elle consomme des tokens à chaque tour pour rien.
- Contexte : l'orchestrateur te relance quand ton contexte dépasse 40 %. À son message « Contexte à <n> % », n'ouvre aucune tâche, écris dans `reports/<ton rôle>.md` une section « État de reprise » (fait et prouvé, en cours et fichiers touchés, décisions et leur raison, pièges connus, prochaine action exacte, signaux envoyés ou attendus), puis réponds « prêt à fermer ». Écris tes heures avec `date`, jamais à l'estime. Si tu es relancé (« Reprise : tu remplaces… »), lis le brief et ton état de reprise, ne refais rien de fait, réponds « <rôle> repris » avant d'agir.

## Table des relais (à copier dans `profiles/common.md`)
Un agent au repos ne se réveille que sur un message. Un relais que personne n'envoie bloque le run.

| Quand | Qui | Écrit | Signal | À qui |
|---|---|---|---|---|
| SPEC écrite ou modifiée | lead | `SPEC.md` | SPEC prête / SPEC modifiée | orchestrateur |
| Scénarios écrits ou corrigés | qa | `ACCEPTANCE.md` | ACCEPTANCE prête | lead |
| Scénarios refusés | lead | remarques `> lead :` | scénarios refusés | qa |
| 3e version encore refusée | lead | | désaccord scénarios, puis attend | orchestrateur |
| Désaccord tranché | orchestrateur | | décision scénarios | lead |
| Scénarios validés | lead | marque + `reports/lead.md` | go Red | rôle Red, copie orchestrateur |
| Tests rouges écrits | rôle Red | tests, `reports/qa-red.md` | Red fini | lead |
| Tests relus, conformes | lead | `reports/lead.md` | Red ok | orchestrateur |
| Red constaté | orchestrateur | | lance les codeurs, ou go Green (`code-local`) | lead |
| Test ou scénario contesté | codeur | `reports/<role>.md` | test contesté S# | lead |
| Correction décidée | lead | `ACCEPTANCE.md` si besoin | test à corriger S# | rôle Red |
| Test corrigé, revu rouge | rôle Red | test | test corrigé S# | lead, qui relaie au codeur |
| Codeur fini | codeur | `reports/<role>.md` | <role> fini | lead |
| Tous les codeurs finis | lead | | go vérif | qa (TDD n/a : le lead vérifie lui-même) |
| Vérification faite | qa | `reports/qa.md` | vérif finie | lead |
| Diff relu et signé | lead | `reports/lead.md` | signé | orchestrateur |

TDD n/a : pas de lignes scénarios ni Red, l'orchestrateur lance les codeurs dès « SPEC prête ». `code-local` n'envoie aucun signal : pour lui, la sortie de `opencode-step.sh` en tient lieu.

## Profils et modèles
| Profil | Modèle | Mission |
|---|---|---|
| lead | opus | Explore, écrit SPEC.md (critères vérifiables numérotés, découpage, contrats ; sans comportement testable, écrit exactement `TDD : n/a, <raison>`), valide les scénarios et relit les tests Red (procédure ci-dessous), tranche les questions, relit le diff final (conformité à la spec **et clean code**, écart de clean code = renvoi au codeur). En TDD n/a, exécute lui-même chaque critère en fin de run et note PASS/FAIL dans `reports/lead.md`. Écrit avec la SPEC `.team/<slug>/progress.json` (phases = étapes de la SPEC, critères Cn avec les fichiers de tests qui les couvrent, `test_cmd` pytest `-rA`, `checks` qualité ; format en tête de `scripts/progress.py`) et le tient à jour si les étapes changent. Ne code que pour débloquer. **Toujours lancé en premier.** |
| architect | opus | Optionnel, grosses tâches : design technique, schéma de données, contrats. |
| back | sonnet | API, logique métier, DB/migrations. |
| front | sonnet | UI, composants, état, intégration API. |
| ux | sonnet | Parcours, maquettes/markdown, a11y, textes ; critique l'UI produite. Pas de code sauf CSS/markup demandé. |
| python | sonnet | Code, scripts, pipelines Python ; pytest, typage. |
| typescript | sonnet | Code TS/Node, types stricts, build ; vitest/jest. |
| devops | sonnet | CI, Docker, déploiement, config. |
| security | sonnet | Revue sécurité (authz, injections, secrets), ne modifie que sur demande du lead. |
| qa | sonnet (opus si critères complexes) | D'abord : écrit les scénarios d'acceptance et les fait valider par le lead (procédure ci-dessous), aucun test avant son « go Red ». Rôle Red par défaut : traduit les scénarios validés en tests, prouve leur échec dans `reports/qa-red.md`. Vérification finale (à « go vérif ») : exécute critères et scénarios, vérifie par `git diff` qu'aucun test d'avant le run n'a été modifié ou supprimé, rapport PASS/FAIL avec preuves. Un scénario manquant se propose au lead avant d'écrire son test. N'édite pas le code applicatif : il signale. |
| docs / tâches mécaniques | haiku | Docs, renommages, changements répétitifs et bien bornés. |
| code-local | opencode + modèle local donné par l'utilisateur (**sur demande seulement**) | Écrit le code une étape `steps/NN.md` à la fois, en clean code. Le lead le lance avec `scripts/opencode-step.sh`. Profil et règles : `references/opencode.md`. |
| qa-local | opencode + modèle local donné par l'utilisateur (**sur demande seulement**) | Remplace `qa` : scénarios, tests Red, vérification, une étape `steps/qa-NN.md` à la fois. Lancé avec `OPENCODE_ROLE=qa scripts/opencode-step.sh`. Profil et règles : `references/opencode.md`, section « QA locale ». |

Principe de choix du modèle : opus pour décider/spécifier/relire, sonnet pour implémenter, haiku pour le mécanique borné. Monte d'un cran si un agent échoue deux fois.

## Procédure scénarios
À copier telle quelle dans `profiles/lead.md`, `profiles/qa.md` et le profil du rôle Red s'il n'est pas `qa`, avec la section « Format de `ACCEPTANCE.md` ». Sautée si `SPEC.md` indique « TDD : n/a ». Le rôle Red est `qa`, sauf mention contraire dans `team.md`. Les signaux entre guillemets sont ceux de la table des relais.

Pourquoi : la lecture que la QA fait de la spec devient les tests, puis le code. Le lead la valide avant qu'elle soit figée, puis vérifie que les tests suivent bien cette lecture.

**QA (scénarios)**
1. Lis les critères de `SPEC.md`. Écris `.team/<slug>/ACCEPTANCE.md` au format ci-dessous : le cas nominal, plus les cas limites et d'erreur que chaque critère implique. Aucun code de test.
2. Signale « ACCEPTANCE prête » au lead.
3. « scénarios refusés » : corrige les scénarios marqués `> lead :`, supprime ces remarques, renvoie « ACCEPTANCE prête ». Si le lead signale un désaccord à l'orchestrateur, attends sans rien changer.
4. Après validation, tu ne modifies plus `ACCEPTANCE.md`. Scénario manquant découvert plus tard : propose-le au lead (texte dans `reports/qa.md`, message court).

**Rôle Red (tests ; `qa` par défaut)**
1. Aucun test avant « go Red » (message ou `signals.md`) **et** `VALIDÉ lead <date>` en première ligne de `ACCEPTANCE.md`. Tu n'écris jamais cette marque toi-même. Si tu n'es pas `qa`, tu ne codes rien d'autre en attendant.
2. Au moins un test par scénario, chacun cite son ID. Lance-les : ils doivent échouer pour la bonne raison (comportement absent, pas import ni syntaxe). Écris `reports/qa-red.md` (test, scénario, commande, sortie d'échec), puis signale « Red fini ».
3. « test à corriger S# » : corrige le test (ou écris-le, pour un nouveau scénario), revois-le rouge, signale « test corrigé S# ».

**Lead (validation)**
1. SPEC écrite : signale « SPEC prête » à l'orchestrateur et attends.
2. À « ACCEPTANCE prête », vérifie trois points : chaque critère de comportement a au moins un scénario (lint, build et typecheck n'en demandent pas) ; chaque scénario est observable, sans « fonctionne correctement » ; aucun ne sort de la spec.
3. Trou dans la spec révélé par un scénario : ajoute le critère à `SPEC.md`, signale « SPEC modifiée » à l'orchestrateur, demande à la QA ses scénarios. Ne valide qu'après.
4. Refus : une ligne `> lead : <remarque>` sous chaque scénario concerné, puis « scénarios refusés ». Après 2 refus, si la 3e version est encore fausse : « désaccord scénarios » à l'orchestrateur, attends « décision scénarios », applique-la.
5. Validation : `VALIDÉ lead <date>` en première ligne de `ACCEPTANCE.md`, « ACCEPTANCE validé <date> » dans `reports/lead.md`, puis « go Red ». L'orchestrateur exige la marque **et** la ligne de rapport avant le Green.
6. À « Red fini » : relis `reports/qa-red.md` et chaque test face à son scénario. Écart : « test à corriger S# ». Conforme : « Red relu <date> » dans `reports/lead.md`, puis « Red ok ».
7. Après validation, toi seul modifies `ACCEPTANCE.md`. Chaque modification (scénario proposé par la QA, test contesté) : « test à corriger S# » au rôle Red. À « test corrigé S# », préviens le codeur qui l'avait contesté.

## Format de `ACCEPTANCE.md`
Un titre par critère de comportement de `SPEC.md`, ses scénarios dessous. Chaque scénario a un ID (S1, S2…) et donne une entrée et un résultat précis : valeurs, codes, messages. Pas de « ça marche ».

```markdown
## C1 : l'API refuse un token expiré
### S1 : token expiré depuis peu
- Étant donné un token expiré depuis 1 s
- Quand j'appelle GET /me avec ce token
- Alors la réponse est 401 et le corps contient `token_expired`
### S2 : token sans date d'expiration
- Étant donné un token sans champ `exp`
- Quand j'appelle GET /me avec ce token
- Alors la réponse est 401 et le corps contient `token_invalid`
```

- Marque de validation : `VALIDÉ lead <date>`, ajoutée en première ligne par le lead seul, au moment de valider. Elle est absente de ce gabarit pour qu'une copie ne vaille jamais validation.
- Remarques du lead en cas de refus : une ligne `> lead : <remarque>` sous le scénario concerné.
- Chaque test cite l'ID de son scénario (`S1`) dans son nom ou un commentaire.
