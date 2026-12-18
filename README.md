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
- Changements PostgreSQL publiés via Supabase Realtime, sans les secrets.

Les appels sensibles passent par des fonctions SQL `SECURITY DEFINER` avec un
`search_path` fixe et des droits d’exécution réduits.

## Jeux

Les huit jeux sont jouables, de 1 à 5 manches, sans score ni classement. L’hôte
choisit chaque jeu et ses réglages. Les joueurs peuvent ajouter leurs propres
questions et défis, sauf pour les jeux à secret. « Devine la chanson » joue par
synthèse des mélodies du domaine public : aucun fichier audio n’est distribué.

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
