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

- Migration initiale pour profils, catalogue des huit jeux, salles, membres,
  configuration, questions, manches, votes, réponses, scores, fichiers et
  invitations.
- RLS sur toutes les tables et bucket privé `room-media`.
- Création de salle et génération du code côté PostgreSQL, stockage du code
  sous forme de hash et adhésion atomique aux salles privées/publiques.
- Limitation à dix tentatives de code par minute et par session invitée
  authentifiée. La production devra aussi appliquer une limite par IP via la
  passerelle ou une Edge Function pour résister au renouvellement de sessions.
- Invités authentifiés par Supabase Auth, présence de salle, départ/transfert
  d’hôte, lancement de la première manche, progression de phase, votes uniques
  et réponses uniques.
- Changements PostgreSQL publiés via Supabase Realtime.

Les appels sensibles passent par des fonctions SQL `SECURITY DEFINER` avec
`search_path` vide et des droits d’exécution réduits. Le navigateur ne reçoit
jamais le code hashé d’une salle privée.

## État fonctionnel et prochaines étapes

Le frontend peut créer et rejoindre des salles, afficher les membres en temps
réel, lister les salles publiques et lancer la première manche. Le contenu
jouable de chaque mini-jeu, les évaluateurs de réponses/points, la modération
et le cycle complet d’une soirée restent à construire. Les fichiers photo/audio
ne sont pas téléversés par l’interface à ce stade.

Avant déploiement, ajouter des tests d’intégration exécutés contre `supabase
start` pour les permissions RLS, les courses d’inscription, les transitions,
les doubles votes/réponses, le transfert d’hôte et le contrôle de fichiers.

## Contrôles

```sh
npm run build
npm run lint
```
