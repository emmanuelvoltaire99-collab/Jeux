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
- Mot secret lisible par le seul joueur désigné (`get_round_secret`) et tirage
  de la roue côté serveur (`spin_wheel`).
- Changements PostgreSQL publiés via Supabase Realtime.

Les appels sensibles passent par des fonctions SQL `SECURITY DEFINER` avec un
`search_path` fixe et des droits d’exécution réduits. L’hôte fournit le contenu
des manches : son navigateur connaît donc techniquement le mot secret.

## État fonctionnel et prochaines étapes

Six jeux sont jouables. « Photo Mystère » et « Devine la chanson » sont marqués
« Bientôt disponible » (`available: false` dans `src/data/gameCatalog.ts`) : ils
demandent l’import de photos via Storage et des extraits audio sous licence.

Restent à construire : les scores, la modération et les tests automatisés.

Avant une mise en production, limiter les tentatives de code (par utilisateur et
par IP) : `join_room_by_code` n’applique actuellement aucune limite.

## Contrôles

```sh
npm run build
npm run lint
```
