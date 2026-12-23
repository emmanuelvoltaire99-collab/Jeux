# PYJAMA PARTY

Application de jeux multijoueurs React, Vite et TypeScript, avec Supabase Auth,
PostgreSQL, Realtime et Storage.

## Développement frontend

```sh
npm install
cp .env.example .env.local
npm run dev
```

Le client lit `VITE_SUPABASE_URL` et `VITE_SUPABASE_ANON_KEY` depuis `.env.local`.
La clé utilisée dans le navigateur doit être la clé publique/anon du projet.
Ne jamais placer de clé `service_role` ou autre secret dans une variable `VITE_*`.

## Backend Supabase local

Prérequis : Docker et la CLI Supabase.

```sh
supabase start
supabase status
```

Récupérer l’URL API et la clé `anon`/publishable indiquées par `supabase status`,
les reporter dans `.env.local`, puis appliquer les migrations :

```sh
supabase db reset
```

La configuration locale active les connexions anonymes. Sur un projet hébergé,
activer **Authentication → Providers → Anonymous Sign-Ins**, configurer les URL
du site, puis déployer les migrations avec :

```sh
supabase link --project-ref <project-ref>
supabase db push
```

## Backend inclus

- Salles, membres, sessions, jeux, manches, réponses, votes et contenus, avec
  RLS sur toutes les tables.
- Création de salle et génération du code côté PostgreSQL. Le code est stocké
  en clair dans `room_secrets`, table inaccessible au navigateur.
- Invités authentifiés par Supabase Auth, départ et transfert d’hôte.
- Cycle complet d’une soirée : choix du jeu, manches, verrouillage, révélation,
  passage, fin de jeu et fin de session.
- Réponses et votes uniques, visibles des autres joueurs après la révélation.
- Contenu des manches tiré par le serveur (`start_next_round`) depuis
  `game_content` : aucun joueur, hôte compris, ne reçoit un secret avant la
  révélation. Seul le présentateur lit son mot (`get_round_secret`).
- Roue, remplacements, passages et rotation des joueurs arbitrés côté serveur.
- Photos dans le bucket privé `round-photos` : les règles d’accès suivent
  l’étape de dévoilement, l’original n’est lisible qu’après la révélation.
- Changements PostgreSQL publiés via Supabase Realtime, sans les secrets. Une
  relecture toutes les 8 secondes rattrape un événement perdu.

Les appels sensibles passent par des fonctions SQL `SECURITY DEFINER` avec un
`search_path` fixe et des droits d’exécution réduits.

## Navigation

L’accueil (`#/`) et la salle (`#/salle`) sont deux pages distinctes. Elles
utilisent le fragment de l’adresse : aucune règle de redirection n’est requise
chez l’hébergeur. Un rechargement sur `#/salle` ramène dans la partie en cours.

## Mode de jeu et version adulte

À la création, l’hôte fixe deux réglages, valables pour tous les jeux de la salle :

- **Physique et en ligne** (`in_person`) ou **Uniquement en ligne** (`online`).
  Les contenus déclarent les modes où ils conviennent (`game_content.modes`). À
  distance, les vérités et les défis se relèvent par écrit.
- **Version adulte (18+)** : les contenus osés (`game_content.is_adult`) remplacent
  les contenus tout public. L’hôte coche les niveaux à chaque jeu. Le serveur refuse l’entrée tant que le joueur n’a pas déclaré avoir
  18 ans ou plus (code d’erreur `PJ018`). Cette déclaration n’est pas vérifiée.

Niveaux adultes (`game_content.difficulty`) : `easy` Piquant, `medium` Osé, `hard`
Sans filtre. Catégorie et tags sont dans `game_content.payload`. Chacun peut passer
sans pénalité : `pass_challenge` pour un tour, `pass_answer` pour une réponse.

## Programme de la soirée

- `game_catalog` liste les jeux côté serveur : mode (`round_based`, `turn_based`,
  `collective`, `continuous`, `phase_based`), joueurs minimum et maximum, manches
  maximum. Les contraintes de `game_content` et `game_session_games` y renvoient.
- `game_session_games` est le programme : chaque ligne est une partie, rangée par
  `position`. Un même jeu peut y figurer plusieurs fois.
- L’hôte ajoute un jeu à tout moment (`add_program_game`), le retire ou abandonne
  la partie en cours (`cancel_game`, statut `cancelled`), réordonne les jeux en
  attente (`reorder_program`) et rejoue un jeu terminé (`replay_game`). Rejouer crée
  une nouvelle partie : les anciennes et leurs manches restent dans l’historique.
- Le nombre de manches dépend du jeu (30 au plus, 60 pour La Roue et Action ou
  Vérité, soit deux tours de table à 30 joueurs).

## Imposteur

Jeu à phases, de 3 à 30 joueurs. À chaque manche, le serveur tire un mot dans la
bibliothèque de « Devine le mot » (langue et niveau de la salle) et un à trois
imposteurs : 1 jusqu’à 5 joueurs, 2 jusqu’à 9, 3 au-delà. Déroulé dans
`round_data.phase` : `clues` → `discussion` → `vote` → `last_chance` → `revealed`.

- Le mot et les imposteurs restent dans `secret_data`. Chacun lit sa carte avec
  `get_impostor_card` : le mot, ou seulement son rôle.
- Indices dans un ordre tiré au sort (`submit_impostor_clue`, 1 à 3 tours). Un
  joueur ne peut pas écrire le mot ; ce contrôle épargne les imposteurs, pour
  qu’un refus ne leur apprenne rien.
- Vote secret (`vote_impostor`), dépouillé dès que tous ont voté. Un imposteur
  désigné peut voler la victoire en devinant le mot (`guess_impostor_word`).
  L’hôte fait avancer la manche si quelqu’un manque (`advance_impostor`).

## Le Killer

Jeu continu, de 3 à 30 joueurs, sans manches. Au lancement, le serveur forme une
chaîne secrète : chaque joueur reçoit une cible et une mission (bibliothèque
`game_content`, type `mission`, selon la langue, le mode et le niveau de la
salle). Deux durées, dans `settings.mode` : `game` (le jeu en cours) ou
`evening` (en arrière-plan, pendant les autres jeux ; un seul Killer à la fois).

- Cibles et missions sont dans `killer_assignments`, les demandes dans
  `killer_claims` : aucune lecture directe, aucune diffusion en temps réel.
  Chacun lit sa carte avec `get_my_killer_card`.
- L’état public est dans `game_session_games.state` : joueurs, nombre en jeu,
  sortis (sans le nom de leur tueur), contestations, gagnant. Son champ
  `version` change à chaque événement : les clients relisent alors leur carte.
- Le tueur déclare sa mission accomplie (`claim_killer_kill`) ; la cible
  confirme ou conteste (`answer_killer_claim`). L’hôte tranche les
  contestations et les demandes restées 5 minutes sans réponse
  (`get_killer_admin`, `resolve_killer_claim`) sans voir les autres missions.
- Une élimination donne au tueur la cible et la mission de sa victime. Un joueur
  peut changer de mission (`change_killer_mission`, 0 à 3 fois) ou quitter
  (`quit_killer`) sans pénalité ; un joueur parti de la salle sort aussi du jeu.
- Le dernier joueur en jeu gagne ; l’hôte peut arrêter la partie
  (`stop_killer`). Le récit (`get_killer_results`) s’ouvre à la fin.
- Missions sans contact physique ni information intime ; en salle « uniquement
  en ligne », elles se jouent dans la discussion.

## Deux vérités et un mensonge

Jeu à tour de rôle, de 2 à 30 joueurs, jusqu’à 60 manches. Le joueur désigné
écrit trois affirmations, dont une fausse (`submit_two_truths`) ; un thème lui
est proposé (`game_content`, type `theme`), sans obligation. Déroulé dans
`round_data.phase` : `writing` → `vote` → `revealed`.

- Le serveur mélange les affirmations ; l’indice du mensonge reste dans
  `secret_data` jusqu’à la révélation.
- Vote secret, modifiable (`vote_two_truths`), enregistré comme réponse
  (`game_answers.answer_data.choice`) : invisible des autres avant la révélation,
  automatique quand tous les présents ont voté. L’hôte peut révéler plus tôt
  (`reveal_two_truths`).
- Le joueur désigné peut passer son tour sans pénalité (`pass_two_truths`).
- Pas de verrouillage générique (`lock_round`) pour les jeux à phases.

## Le Loup

Jeu à phases, de 6 à 30 joueurs. Une manche est une partie complète (1 à 10 par
jeu) : des nuits et des jours jusqu’à la victoire d’un camp. Le serveur
distribue les rôles et sert de modérateur : aucun joueur, l’hôte compris, ne les
connaît tous. Loups-garous : automatique (1 jusqu’à 7 joueurs, puis 2, 3, 4, 5)
ou fixé par l’hôte, au plus un pour trois joueurs. Voyante et sorcière en option.
Déroulé dans `round_data.phase` : `night` → `day` → `vote` → `night` … → `revealed`.

- Rôles, votes et actions de nuit dans `secret_data`. Chacun lit sa carte avec
  `get_werewolf_card` : les loups voient la meute et ses votes, la voyante ses
  visions, la sorcière la victime et ses potions.
- Nuit : `werewolf_wolf_vote` (victime arrêtée quand tous les loups ont voté ;
  égalité tirée au sort), `werewolf_seer_look`, `werewolf_witch_act` (une potion
  de vie, une de mort). Le jour se lève quand chacun a agi, ou par l’hôte.
- Jour : morts annoncés avec leur rôle, débat, vote secret (`werewolf_day_vote`) ;
  seul le décompte par joueur est publié. Égalité : personne n’est éliminé.
- Les éliminés regardent sans agir ; un joueur parti de la salle meurt.
- Le village gagne sans loups vivants ; les loups, dès qu’ils sont au moins aussi
  nombreux que les autres. Les rôles sont alors publiés.

## Discussion et reprise de l’animation

- `room_messages` : discussion de la salle, en temps réel, lisible par les seuls
  membres actifs. L’écriture passe par `send_room_message` (300 caractères, 5
  messages en 10 secondes au plus). L’auteur ou l’hôte retire un message.
- `room_presence` : dernier signe de vie de chaque joueur (`touch_presence`, toutes
  les 30 secondes), illisible directement et hors du temps réel. Si l’hôte ne
  répond plus depuis 3 minutes, un autre joueur peut reprendre l’animation
  (`claim_host`).

## Guide et langues

Un bandeau (`src/guide.ts`, `GuideBanner`) montre l’étape en cours et dit à chaque
joueur ce qu’il doit faire, ou qui la partie attend. Sur mobile, un point signale
l’onglet « Salle » quand c’est son tour.

Le site existe en français et en anglais (`src/i18n`) :

- **L’interface** suit la langue du navigateur, puis le choix fait avec le bouton
  FR / EN, propre à chaque appareil. Le texte français sert de clé : un texte
  passé à `t()` sans traduction dans `en.ts` fait échouer la compilation.
- **Les questions** suivent la langue de la salle (`rooms.language`), choisie par
  l’hôte à la création : tous les joueurs reçoivent la même question. Chaque contenu
  intégré existe dans les deux langues (`game_content.language`).

## Jeux

Les douze jeux sont jouables, sans score ni classement ; chaque jeu a son nombre
maximal de manches (`game_catalog.max_rounds`), le Killer n’en a pas. L’hôte
choisit chaque jeu et ses réglages. Les joueurs peuvent ajouter leurs propres
questions et défis, sauf pour les jeux à secret. « Devine la chanson » fait
deviner des titres camerounais, africains et internationaux par indices, sans
extrait ni paroles : aucune source gratuite n’autorise un extrait à titre caché.
Les mélodies du domaine public, jouées par synthèse, restent disponibles.

Dans « Devine le mot », cinq indices paraissent à 15, 35, 50, 65 et 80 % du temps.
Seuls leurs horaires sont publics : le serveur refuse de livrer un indice en avance.

Restent à faire : la modération automatique des contenus, des tests automatisés
dans le dépôt et l’effacement des photos d’un présentateur qui quitte la salle
avant la fin du jeu.

Avant une mise en production, limiter les tentatives de code (par utilisateur et
par IP) : `join_room_by_code` n’applique actuellement aucune limite.

## Contrôles

```sh
npm run build
npm run lint
```
