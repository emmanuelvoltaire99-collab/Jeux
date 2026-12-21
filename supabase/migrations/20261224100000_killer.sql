-- PYJAMA PARTY
-- Lot 3 : Le Killer.
--
-- Au lancement, le serveur forme une chaîne secrète : chaque joueur reçoit une
-- cible et une mission. Quand un joueur affirme avoir accompli sa mission, sa
-- cible confirme ou conteste ; l'hôte tranche les contestations (et les
-- demandes restées sans réponse 5 minutes). Une élimination validée donne au
-- tueur la cible et la mission de sa victime. Le dernier joueur actif gagne.
--
-- Deux modes, dans `settings.mode` :
--   game    : le Killer est le jeu en cours, comme les autres ;
--   evening : il tourne en arrière-plan pendant les autres jeux de la soirée.
--
-- Secrets : `killer_assignments` (cibles, missions) et `killer_claims`
-- (demandes) n'ont aucun droit de lecture et ne sont pas publiées en temps
-- réel. Chacun lit sa propre carte par `get_my_killer_card`. L'état public
-- (joueurs, éliminés sans leur tueur, gagnant) est dans
-- `game_session_games.state`, déjà diffusé aux membres de la salle.

BEGIN;

INSERT INTO public.game_catalog (id, mode, min_players, max_players, max_rounds, is_background, sort_order)
VALUES ('killer', 'continuous', 3, 30, 1, true, 10);

-- État public d'un jeu sans manches. Vide pour les autres jeux.
ALTER TABLE public.game_session_games ADD COLUMN state jsonb NOT NULL DEFAULT '{}'::jsonb;

CREATE TABLE public.killer_assignments (
  session_game_id    uuid NOT NULL REFERENCES public.game_session_games (id) ON DELETE CASCADE,
  member_id          uuid NOT NULL REFERENCES public.room_members (id) ON DELETE CASCADE,
  target_member_id   uuid REFERENCES public.room_members (id) ON DELETE SET NULL,
  mission_id         uuid REFERENCES public.game_content (id) ON DELETE SET NULL,
  mission            text NOT NULL,
  is_alive           boolean NOT NULL DEFAULT true,
  eliminated_by      uuid REFERENCES public.room_members (id) ON DELETE SET NULL,
  elimination_reason text CHECK (elimination_reason IN ('killed', 'quit', 'left')),
  eliminated_at      timestamptz,
  changes_left       integer NOT NULL DEFAULT 0 CHECK (changes_left BETWEEN 0 AND 3),
  PRIMARY KEY (session_game_id, member_id),
  CHECK (target_member_id IS DISTINCT FROM member_id)
);

CREATE TABLE public.killer_claims (
  id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  session_game_id  uuid NOT NULL REFERENCES public.game_session_games (id) ON DELETE CASCADE,
  killer_member_id uuid NOT NULL REFERENCES public.room_members (id) ON DELETE CASCADE,
  victim_member_id uuid NOT NULL REFERENCES public.room_members (id) ON DELETE CASCADE,
  mission          text NOT NULL,
  status           text NOT NULL DEFAULT 'pending'
                     CHECK (status IN ('pending', 'disputed', 'validated', 'rejected', 'cancelled')),
  resolved_by      text CHECK (resolved_by IN ('victim', 'host', 'system')),
  created_at       timestamptz NOT NULL DEFAULT now(),
  resolved_at      timestamptz,
  CHECK (killer_member_id <> victim_member_id)
);

-- Une seule demande ouverte par tueur.
CREATE UNIQUE INDEX killer_claims_one_open ON public.killer_claims (session_game_id, killer_member_id)
  WHERE status IN ('pending', 'disputed');
CREATE INDEX killer_claims_victim ON public.killer_claims (session_game_id, victim_member_id);

ALTER TABLE public.killer_assignments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.killer_claims ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.killer_assignments, public.killer_claims FROM anon, authenticated;

-- Missions : sans contact physique, sans rien d’intime à révéler.
INSERT INTO public.game_content (game_id, content_type, language, is_adult, modes, payload)
SELECT 'killer', 'mission', m.language, m.is_adult, m.modes::text[], jsonb_build_object('text', m.text)
FROM (VALUES
  ('fr', false, '{in_person}', 'Fais dire « parapluie » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “umbrella”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te tende un verre ou une tasse.'),
  ('en', false, '{in_person}', 'Get your target to hand you a glass or a cup.'),
  ('fr', false, '{in_person}', 'Fais trinquer ta cible avec toi.'),
  ('en', false, '{in_person}', 'Get your target to clink glasses with you.'),
  ('fr', false, '{in_person}', 'Fais dire « vacances » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “holiday”.'),
  ('fr', false, '{in_person}', 'Obtiens que ta cible te donne l’heure.'),
  ('en', false, '{in_person}', 'Get your target to tell you the time.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible tienne un objet que tu lui tends (un stylo, une cuillère…).'),
  ('en', false, '{in_person}', 'Get your target to hold an object you hand them (a pen, a spoon…).'),
  ('fr', false, '{in_person}', 'Fais chanter à ta cible au moins une ligne d’une chanson.'),
  ('en', false, '{in_person}', 'Get your target to sing at least one line of a song.'),
  ('fr', false, '{in_person}', 'Fais dire « banane » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “banana”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te fasse un compliment.'),
  ('en', false, '{in_person}', 'Get your target to pay you a compliment.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te demande « Pourquoi ? ».'),
  ('en', false, '{in_person}', 'Get your target to ask you “Why?”.'),
  ('fr', false, '{in_person}', 'Fais dire « pyjama » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “pyjamas”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible imite un animal.'),
  ('en', false, '{in_person}', 'Get your target to imitate an animal.'),
  ('fr', false, '{in_person}', 'Fais rire ta cible avec une blague.'),
  ('en', false, '{in_person}', 'Make your target laugh with a joke.'),
  ('fr', false, '{in_person}', 'Fais dire « chocolat » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “chocolate”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te serve à boire ou à manger.'),
  ('en', false, '{in_person}', 'Get your target to serve you something to drink or eat.'),
  ('fr', false, '{in_person}', 'Fais dire à ta cible un nombre plus grand que cent.'),
  ('en', false, '{in_person}', 'Get your target to say a number bigger than one hundred.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible se lève pour te montrer quelque chose.'),
  ('en', false, '{in_person}', 'Get your target to stand up to show you something.'),
  ('fr', false, '{in_person}', 'Fais dire « magnifique » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “wonderful”.'),
  ('fr', false, '{in_person}', 'Fais applaudir ta cible.'),
  ('en', false, '{in_person}', 'Get your target to clap.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te parle de son film préféré.'),
  ('en', false, '{in_person}', 'Get your target to tell you about their favourite film.'),
  ('fr', false, '{in_person}', 'Fais dire « dinosaure » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “dinosaur”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te donne un conseil.'),
  ('en', false, '{in_person}', 'Get your target to give you a piece of advice.'),
  ('fr', false, '{in_person}', 'Fais dire « Cameroun » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “Cameroon”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible prononce ton prénom trois fois dans la même conversation.'),
  ('en', false, '{in_person}', 'Get your target to say your name three times in the same conversation.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te pose une question sur ta tenue.'),
  ('en', false, '{in_person}', 'Get your target to ask you a question about your outfit.'),
  ('fr', false, '{in_person}', 'Fais dire « jamais » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “never”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible lève les deux bras en l’air.'),
  ('en', false, '{in_person}', 'Get your target to raise both arms in the air.'),
  ('fr', false, '{in_person}', 'Fais dire « délicieux » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “delicious”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible t’explique une règle de jeu.'),
  ('en', false, '{in_person}', 'Get your target to explain a game rule to you.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible danse quelques pas à côté de toi.'),
  ('en', false, '{in_person}', 'Get your target to dance a few steps next to you.'),
  ('fr', false, '{in_person}', 'Fais dire « oui » trois fois de suite à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “yes” three times in a row.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te raconte un souvenir de vacances.'),
  ('en', false, '{in_person}', 'Get your target to tell you a holiday memory.'),
  ('fr', false, '{in_person}', 'Fais dire « éléphant » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “elephant”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible fredonne une musique de film.'),
  ('en', false, '{in_person}', 'Get your target to hum a film tune.'),
  ('fr', false, '{in_person}', 'Fais dire « mystère » à ta cible.'),
  ('en', false, '{in_person}', 'Get your target to say “mystery”.'),
  ('fr', false, '{in_person}', 'Fais en sorte que ta cible te montre comment elle danse sur sa chanson préférée.'),
  ('en', false, '{in_person}', 'Get your target to show you how they dance to their favourite song.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « parapluie » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “umbrella” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « pyjama » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “pyjamas” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « chocolat » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “chocolate” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible te pose une question dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to ask you a question in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire à ta cible un nombre plus grand que cent dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write a number bigger than one hundred in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « mystère » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “mystery” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible écrive ton pseudo dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write your nickname in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « vacances » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “holiday” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible te fasse un compliment dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to pay you a compliment in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire à ta cible un mot de plus de dix lettres dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write a word of more than ten letters in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « dinosaure » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “dinosaur” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible réponde « exactement » à l’un de tes messages.'),
  ('en', false, '{in_person,online}', 'Get your target to reply “exactly” to one of your messages.'),
  ('fr', false, '{in_person,online}', 'Fais écrire à ta cible le titre d’un film dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write a film title in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « banane » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “banana” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible écrive trois points d’exclamation d’affilée.'),
  ('en', false, '{in_person,online}', 'Get your target to write three exclamation marks in a row.'),
  ('fr', false, '{in_person,online}', 'Fais écrire à ta cible le nom d’un pays d’Afrique dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write the name of an African country in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « délicieux » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “delicious” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible pose une question à tout le monde dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to ask everyone a question in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire à ta cible le titre d’une chanson dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write a song title in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « jamais » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “never” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire à ta cible une phrase qui commence par « Et si ».'),
  ('en', false, '{in_person,online}', 'Get your target to write a sentence that starts with “What if”.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible écrive « bonne nuit » dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “good night” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire « Cameroun » à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “Cameroon” in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais écrire une couleur à ta cible dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write a colour in the room chat.'),
  ('fr', false, '{in_person,online}', 'Fais en sorte que ta cible écrive « moi aussi » dans la discussion.'),
  ('en', false, '{in_person,online}', 'Get your target to write “me too” in the room chat.'),
  ('fr', true, '{in_person}', 'Fais dire « coquin » à ta cible.'),
  ('en', true, '{in_person}', 'Get your target to say “naughty”.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te dise que tu sens bon.'),
  ('en', true, '{in_person}', 'Get your target to tell you that you smell nice.'),
  ('fr', true, '{in_person}', 'Fais trinquer ta cible avec toi « à l’amour ».'),
  ('en', true, '{in_person}', 'Get your target to toast “to love” with you.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible complimente ton sourire.'),
  ('en', true, '{in_person}', 'Get your target to compliment your smile.'),
  ('fr', true, '{in_person}', 'Fais dire « séduisant » à ta cible.'),
  ('en', true, '{in_person}', 'Get your target to say “seductive”.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te fasse un clin d’œil.'),
  ('en', true, '{in_person}', 'Get your target to wink at you.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te raconte un rencard raté, si elle en a envie.'),
  ('en', true, '{in_person}', 'Get your target to tell you about a disastrous date, if they feel like it.'),
  ('fr', true, '{in_person}', 'Fais dire « irrésistible » à ta cible.'),
  ('en', true, '{in_person}', 'Get your target to say “irresistible”.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te fasse une déclaration, même pour rire.'),
  ('en', true, '{in_person}', 'Get your target to declare their love to you, even as a joke.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te propose de danser un slow (tu n’es pas obligé d’accepter).'),
  ('en', true, '{in_person}', 'Get your target to ask you for a slow dance (you do not have to accept).'),
  ('fr', true, '{in_person}', 'Fais dire « bisou » à ta cible.'),
  ('en', true, '{in_person}', 'Get your target to say “kiss”.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te donne son meilleur conseil de séduction.'),
  ('en', true, '{in_person}', 'Get your target to give you their best flirting tip.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible prenne une voix sexy, le temps d’une phrase.'),
  ('en', true, '{in_person}', 'Get your target to put on a sexy voice for one sentence.'),
  ('fr', true, '{in_person}', 'Fais dire « lingerie » à ta cible.'),
  ('en', true, '{in_person}', 'Get your target to say “lingerie”.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te décrive son type de personne.'),
  ('en', true, '{in_person}', 'Get your target to describe their type.'),
  ('fr', true, '{in_person}', 'Fais rougir ta cible ou fais-la éclater de rire avec un compliment.'),
  ('en', true, '{in_person}', 'Make your target blush or burst out laughing with a compliment.'),
  ('fr', true, '{in_person}', 'Fais dire « fantasme » à ta cible.'),
  ('en', true, '{in_person}', 'Get your target to say “fantasy”.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible complimente ta tenue.'),
  ('en', true, '{in_person}', 'Get your target to compliment your outfit.'),
  ('fr', true, '{in_person}', 'Fais en sorte que ta cible te donne un surnom affectueux.'),
  ('en', true, '{in_person}', 'Get your target to give you an affectionate nickname.'),
  ('fr', true, '{in_person}', 'Fais dire « nuit torride » à ta cible.'),
  ('en', true, '{in_person}', 'Get your target to say “steamy night”.'),
  ('fr', true, '{in_person,online}', 'Fais écrire « coquin » à ta cible dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write “naughty” in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais en sorte que ta cible t’envoie un compliment osé mais poli dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to send you a bold but polite compliment in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais écrire « irrésistible » à ta cible dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write “irresistible” in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais en sorte que ta cible écrive un cœur dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write a heart in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais écrire « fantasme » à ta cible dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write “fantasy” in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais en sorte que ta cible écrive son conseil de séduction dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write their flirting tip in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais écrire « bisou » à ta cible dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write “kiss” in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais en sorte que ta cible écrive « tu me fais rougir ».'),
  ('en', true, '{in_person,online}', 'Get your target to write “you make me blush”.'),
  ('fr', true, '{in_person,online}', 'Fais écrire « lingerie » à ta cible dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write “lingerie” in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais en sorte que ta cible porte un toast « aux célibataires » dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to raise a toast “to singles” in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais écrire « séduisant » à ta cible dans la discussion.'),
  ('en', true, '{in_person,online}', 'Get your target to write “seductive” in the room chat.'),
  ('fr', true, '{in_person,online}', 'Fais en sorte que ta cible écrive une phrase de drague, même ratée.'),
  ('en', true, '{in_person,online}', 'Get your target to write a pick-up line, even a bad one.')
) AS m(language, is_adult, modes, text);

-- Active un jeu du programme. `p_background` : Killer de soirée, qui peut
-- démarrer pendant un autre jeu. Un seul Killer actif à la fois.
CREATE FUNCTION public.activate_game_internal (
  p_session_id uuid,
  p_session_game_id uuid,
  p_background boolean
)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_host_id uuid;
  v_session_status text;
  v_room_status text;
  v_game public.game_session_games;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT r.host_id, gs.status, r.status INTO v_host_id, v_session_status, v_room_status
  FROM public.game_sessions gs JOIN public.rooms r ON r.id = gs.room_id
  WHERE gs.id = p_session_id
  FOR UPDATE OF gs, r;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session introuvable.';
  END IF;
  IF v_host_id <> auth.uid() THEN
    RAISE EXCEPTION 'Seul l’hôte peut choisir le prochain jeu.';
  END IF;
  IF v_session_status <> 'active' OR v_room_status <> 'playing' THEN
    RAISE EXCEPTION 'La session ou la salle n’est pas active.';
  END IF;

  SELECT * INTO v_game FROM public.game_session_games
  WHERE id = p_session_game_id AND session_id = p_session_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Ce jeu ne fait pas partie de cette session.';
  END IF;
  IF v_game.status <> 'pending' THEN
    RAISE EXCEPTION 'Ce jeu n’est plus disponible.';
  END IF;

  IF v_game.game_id = 'killer' AND EXISTS (
    SELECT 1 FROM public.game_session_games
    WHERE session_id = p_session_id AND status = 'active' AND game_id = 'killer'
  ) THEN
    RAISE EXCEPTION 'Un Killer est déjà en cours.';
  END IF;

  -- Le Killer de soirée ne bloque pas les autres jeux, et réciproquement.
  IF NOT p_background AND EXISTS (
    SELECT 1 FROM public.game_session_games
    WHERE session_id = p_session_id AND status = 'active'
      AND NOT (game_id = 'killer' AND settings ->> 'mode' = 'evening')
  ) THEN
    RAISE EXCEPTION 'Un jeu est déjà en cours.';
  END IF;

  UPDATE public.game_session_games
  SET status = 'active', started_at = now()
  WHERE id = p_session_game_id
  RETURNING * INTO v_game;
  RETURN v_game;
END;
$function$;

-- Ancien point d'entrée, gardé pour les clients déjà déployés.
CREATE OR REPLACE FUNCTION public.select_next_game (
  p_session_id      uuid,
  p_session_game_id uuid
)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
BEGIN
  IF EXISTS (SELECT 1 FROM public.game_session_games WHERE id = p_session_game_id AND game_id = 'killer') THEN
    RAISE EXCEPTION 'Lance le Killer depuis ses réglages.';
  END IF;
  RETURN public.activate_game_internal(p_session_id, p_session_game_id, false);
END;
$function$;

CREATE OR REPLACE FUNCTION public.start_game (
  p_session_game_id uuid,
  p_round_count integer,
  p_settings jsonb DEFAULT '{}'::jsonb
)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_game public.game_session_games;
  v_settings jsonb := '{}'::jsonb;
  v_values text[];
  v_is_adult boolean;
BEGIN
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;

  -- Vérifie l'hôte, la session et l'absence de jeu en cours (le Killer de soirée tourne à côté).
  PERFORM public.activate_game_internal(v_game.session_id, p_session_game_id,
    v_game.game_id = 'killer' AND p_settings ->> 'mode' = 'evening');

  IF (SELECT count(*) FROM public.room_members rm JOIN public.game_sessions s ON s.room_id = rm.room_id
      WHERE s.id = v_game.session_id AND rm.status = 'active')
     < (SELECT min_players FROM public.game_catalog WHERE id = v_game.game_id) THEN
    RAISE EXCEPTION 'Pas assez de joueurs pour ce jeu.';
  END IF;

  IF p_round_count IS NULL OR p_round_count < 1 OR p_round_count > (
    SELECT max_rounds FROM public.game_catalog WHERE id = v_game.game_id
  ) THEN
    RAISE EXCEPTION 'Nombre de manches invalide pour ce jeu.';
  END IF;

  IF v_game.game_id = 'lucky-wheel' THEN
    SELECT array_agg(category ORDER BY position) INTO v_values
    FROM unnest(ARRAY['action', 'truth', 'imitation', 'question', 'group', 'duel'])
      WITH ORDINALITY AS allowed(category, position)
    WHERE NOT (p_settings ? 'categories') OR (p_settings -> 'categories') ? category;
    IF v_values IS NULL THEN
      RAISE EXCEPTION 'Garde au moins une catégorie sur la roue.';
    END IF;
    v_settings := jsonb_build_object(
      'categories', v_values,
      'max_respins', LEAST(GREATEST(COALESCE((p_settings ->> 'max_respins')::integer, 1), 0), 3)
    );

  ELSIF v_game.game_id = 'never-have-i-ever' THEN
    SELECT array_agg(level) INTO v_values
    FROM unnest(ARRAY['easy', 'medium', 'hard']) AS level
    WHERE CASE WHEN p_settings ? 'levels' THEN (p_settings -> 'levels') ? level ELSE level <> 'hard' END;
    IF v_values IS NULL THEN
      RAISE EXCEPTION 'Garde au moins un niveau de contenu.';
    END IF;
    v_settings := jsonb_build_object('levels', v_values);

  ELSIF v_game.game_id = 'word-guess' THEN
    v_settings := jsonb_build_object(
      'duration', LEAST(GREATEST(COALESCE((p_settings ->> 'duration')::integer, 60), 30), 180),
      'max_passes', LEAST(GREATEST(COALESCE((p_settings ->> 'max_passes')::integer, 1), 0), 5)
    );

  ELSIF v_game.game_id = 'music-quiz' THEN
    -- Un client plus ancien n'envoie pas « sources » : il ne sait lire que les mélodies.
    SELECT array_agg(source) INTO v_values
    FROM unnest(ARRAY['cameroon', 'africa', 'world', 'melody']) AS source
    WHERE CASE WHEN p_settings ? 'sources' THEN (p_settings -> 'sources') ? source ELSE source = 'melody' END;
    IF v_values IS NULL THEN
      RAISE EXCEPTION 'Garde au moins une sélection musicale.';
    END IF;
    v_settings := jsonb_build_object(
      'sources', v_values,
      'duration', LEAST(GREATEST(COALESCE((p_settings ->> 'duration')::integer, 60), 30), 180)
    );

  ELSIF v_game.game_id = 'impostor' THEN
    v_settings := jsonb_build_object(
      'impostors', LEAST(GREATEST(COALESCE((p_settings ->> 'impostors')::integer, 1), 1), 3),
      'clue_rounds', LEAST(GREATEST(COALESCE((p_settings ->> 'clue_rounds')::integer, 1), 1), 3),
      'show_category', COALESCE((p_settings ->> 'show_category')::boolean, true)
    );

  ELSIF v_game.game_id = 'killer' THEN
    v_settings := jsonb_build_object(
      'mode', CASE WHEN p_settings ->> 'mode' = 'evening' THEN 'evening' ELSE 'game' END,
      'mission_changes', LEAST(GREATEST(COALESCE((p_settings ->> 'mission_changes')::integer, 1), 0), 3)
    );

  ELSIF v_game.game_id = 'truth-or-dare' THEN
    v_settings := jsonb_build_object(
      'max_replacements', LEAST(GREATEST(COALESCE((p_settings ->> 'max_replacements')::integer, 1), 0), 5)
    );
  END IF;

  -- Salle adulte : les niveaux s'appliquent à tous les jeux.
  SELECT r.is_adult INTO v_is_adult
  FROM public.game_sessions s JOIN public.rooms r ON r.id = s.room_id
  WHERE s.id = v_game.session_id;
  IF v_is_adult THEN
    SELECT array_agg(level) INTO v_values
    FROM unnest(ARRAY['easy', 'medium', 'hard']) AS level
    WHERE NOT (p_settings ? 'levels') OR (p_settings -> 'levels') ? level;
    IF v_values IS NULL THEN
      RAISE EXCEPTION 'Garde au moins un niveau de contenu.';
    END IF;
    v_settings := v_settings || jsonb_build_object('levels', v_values);
  END IF;

  UPDATE public.game_session_games
  SET round_count = p_round_count, settings = v_settings
  WHERE id = p_session_game_id
  RETURNING * INTO v_game;

  IF v_game.game_id = 'killer' THEN
    PERFORM public.setup_killer_internal(p_session_game_id);
    SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id;
  END IF;
  RETURN v_game;
END;
$function$;

CREATE OR REPLACE FUNCTION public.start_next_round (p_session_game_id uuid)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_game public.game_session_games;
  v_room_id uuid;
  v_host_id uuid;
  v_session_status text;
  v_round_number integer;
  v_player_id uuid;
  v_content public.game_content;
  v_public jsonb := '{}'::jsonb;
  v_secret jsonb := '{}'::jsonb;
  v_round_id uuid;
  v_ends_at timestamptz;
BEGIN
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;

  SELECT r.id, r.host_id, s.status INTO v_room_id, v_host_id, v_session_status
  FROM public.game_sessions s JOIN public.rooms r ON r.id = s.room_id
  WHERE s.id = v_game.session_id;

  IF v_host_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Seul l’hôte peut démarrer une manche.';
  END IF;
  IF v_session_status <> 'active' OR v_game.status <> 'active' THEN
    RAISE EXCEPTION 'Le jeu ou la session n’est pas actif.';
  END IF;
  IF v_game.game_id = 'killer' THEN
    RAISE EXCEPTION 'Le Killer se joue sans manches.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.game_rounds
    WHERE session_game_id = p_session_game_id AND status IN ('ready', 'active', 'locked')
  ) THEN
    RAISE EXCEPTION 'La manche précédente doit être terminée.';
  END IF;

  SELECT COALESCE(MAX(round_number), 0) + 1 INTO v_round_number
  FROM public.game_rounds WHERE session_game_id = p_session_game_id;
  IF v_round_number > v_game.round_count THEN
    RAISE EXCEPTION 'Toutes les manches de ce jeu ont été jouées.';
  END IF;

  -- Rotation équitable : le moins désigné dans ce jeu, puis dans la soirée.
  IF v_game.game_id IN ('photo-mystery', 'lucky-wheel', 'word-guess', 'best-friends-quiz', 'truth-or-dare') THEN
    SELECT rm.id INTO v_player_id
    FROM public.room_members rm
    LEFT JOIN public.game_rounds gr ON gr.current_player_id = rm.id
    WHERE rm.room_id = v_room_id AND rm.status = 'active'
    GROUP BY rm.id, rm.joined_at
    ORDER BY count(gr.id) FILTER (WHERE gr.session_game_id = p_session_game_id),
             count(gr.id), rm.joined_at, rm.id
    LIMIT 1;
  END IF;

  IF v_game.game_id IN ('never-have-i-ever', 'most-likely', 'best-friends-quiz', 'word-guess', 'music-quiz', 'impostor') THEN
    v_content := public.pick_content_internal(p_session_game_id);
  END IF;

  CASE v_game.game_id
    WHEN 'never-have-i-ever' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text', 'level', v_content.difficulty);
    WHEN 'most-likely', 'best-friends-quiz' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text');
    WHEN 'word-guess' THEN
      v_ends_at := now() + make_interval(secs => (v_game.settings ->> 'duration')::integer);
      SELECT word.public_data, word.secret_data INTO v_public, v_secret
      FROM public.prepare_word_internal(v_content.payload, v_ends_at) AS word;
      v_public := v_public || jsonb_build_object(
        'passes_left', (v_game.settings ->> 'max_passes')::integer, 'ends_at', v_ends_at);
    WHEN 'music-quiz' THEN
      IF v_content.content_type = 'song' THEN
        SELECT song.public_data, song.secret_data INTO v_public, v_secret
        FROM public.prepare_song_internal(
          v_content.payload, now() + make_interval(secs => (v_game.settings ->> 'duration')::integer),
          v_content.language) AS song;
      ELSE
        v_secret := jsonb_build_object('title', v_content.payload ->> 'title', 'artist', v_content.payload ->> 'artist');
        v_public := jsonb_build_object('melody', v_content.payload ->> 'melody', 'tempo', v_content.payload -> 'tempo');
      END IF;
    WHEN 'lucky-wheel' THEN
      v_public := jsonb_build_object(
        'categories', v_game.settings -> 'categories', 'spins', 0,
        'respins_left', COALESCE((v_game.settings ->> 'max_respins')::integer, 0));
    WHEN 'impostor' THEN
      SELECT card.public_data, card.secret_data INTO v_public, v_secret
      FROM public.prepare_impostor_internal(v_room_id, v_game.settings, v_content.payload) AS card;
    WHEN 'truth-or-dare' THEN
      v_public := jsonb_build_object('replacements_left', (v_game.settings ->> 'max_replacements')::integer);
    ELSE
      v_public := jsonb_build_object('stage', 0);
  END CASE;
  IF v_content.is_adult THEN
    v_public := v_public || jsonb_build_object('level', v_content.difficulty);
  END IF;

  -- « ready » : le présentateur de Photo Mystère prépare encore son image.
  INSERT INTO public.game_rounds (
    session_game_id, round_number, status, current_player_id, content_id,
    used_content_ids, round_data, secret_data, started_at
  )
  VALUES (
    p_session_game_id, v_round_number,
    CASE WHEN v_game.game_id = 'photo-mystery' THEN 'ready' ELSE 'active' END,
    v_player_id, v_content.id,
    CASE WHEN v_content.id IS NULL THEN '{}'::uuid[] ELSE ARRAY[v_content.id] END,
    v_public || '{"answered": []}'::jsonb, v_secret,
    CASE WHEN v_game.game_id = 'photo-mystery' THEN NULL ELSE now() END
  )
  RETURNING id INTO v_round_id;
  RETURN v_round_id;
END;
$function$;

-- Met à jour l'état public : fusionne `p_patch` et incrémente `version`, que
-- les clients suivent pour relire leur carte.
CREATE FUNCTION public.killer_touch_internal (p_session_game_id uuid, p_patch jsonb DEFAULT '{}'::jsonb)
  RETURNS void
  LANGUAGE sql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  UPDATE public.game_session_games
  SET state = state || p_patch || jsonb_build_object(
    'version', COALESCE((state ->> 'version')::integer, 0) + 1,
    'alive', (SELECT count(*) FROM public.killer_assignments
              WHERE session_game_id = p_session_game_id AND is_alive),
    'reviews', (SELECT count(*) FROM public.killer_claims
                WHERE session_game_id = p_session_game_id AND status = 'disputed'))
  WHERE id = p_session_game_id;
$function$;

-- Chaîne aléatoire des joueurs présents, missions distinctes tant qu'il y en a.
CREATE FUNCTION public.setup_killer_internal (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_game public.game_session_games;
  v_room public.rooms;
  v_players uuid[];
  v_missions public.game_content[];
  v_count integer;
  v_changes integer;
BEGIN
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id;
  SELECT r.* INTO v_room FROM public.rooms r JOIN public.game_sessions s ON s.room_id = r.id
  WHERE s.id = v_game.session_id;

  SELECT array_agg(id ORDER BY random()) INTO v_players
  FROM public.room_members WHERE room_id = v_room.id AND status = 'active';
  v_count := COALESCE(cardinality(v_players), 0);
  IF v_count < 3 THEN
    RAISE EXCEPTION 'Pas assez de joueurs pour ce jeu.';
  END IF;

  -- Salle adulte : missions 18+ et missions tout public mélangées.
  SELECT array_agg(gc ORDER BY random()) INTO v_missions
  FROM public.game_content gc
  WHERE gc.game_id = 'killer' AND gc.content_type = 'mission'
    AND gc.is_active AND gc.approval_status = 'approved' AND gc.source = 'built_in'
    AND gc.language = v_room.language
    AND v_room.play_mode = ANY (gc.modes)
    AND (v_room.is_adult OR NOT gc.is_adult);
  IF v_missions IS NULL THEN
    RAISE EXCEPTION 'Aucun contenu disponible pour ce jeu.';
  END IF;

  v_changes := COALESCE((v_game.settings ->> 'mission_changes')::integer, 0);
  INSERT INTO public.killer_assignments (session_game_id, member_id, target_member_id, mission_id, mission, changes_left)
  SELECT p_session_game_id, v_players[i], v_players[i % v_count + 1],
         (v_missions[(i - 1) % cardinality(v_missions) + 1]).id,
         (v_missions[(i - 1) % cardinality(v_missions) + 1]).payload ->> 'text',
         v_changes
  FROM generate_series(1, v_count) AS i;

  UPDATE public.game_session_games
  SET state = jsonb_build_object(
    'mode', COALESCE(settings ->> 'mode', 'game'),
    'players', to_jsonb(v_players),
    'eliminated', '[]'::jsonb,
    'winner', NULL,
    'ended', NULL)
  WHERE id = p_session_game_id;
  PERFORM public.killer_touch_internal(p_session_game_id);
END;
$function$;

-- Contexte d'une action : verrouille la partie, vérifie l'appartenance à la salle.
CREATE FUNCTION public.killer_context_internal (p_session_game_id uuid)
  RETURNS TABLE (game_status text, session_status text, member_id uuid, is_host boolean)
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_game public.game_session_games;
  v_room public.rooms;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id FOR UPDATE;
  IF NOT FOUND OR v_game.game_id <> 'killer' THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;
  SELECT r.* INTO v_room
  FROM public.game_sessions s JOIN public.rooms r ON r.id = s.room_id
  WHERE s.id = v_game.session_id;
  SELECT s.status INTO session_status FROM public.game_sessions s WHERE s.id = v_game.session_id;
  SELECT rm.id INTO member_id FROM public.room_members rm
  WHERE rm.room_id = v_room.id AND rm.user_id = auth.uid() AND rm.status = 'active';
  IF member_id IS NULL THEN
    RAISE EXCEPTION 'Vous ne faites pas partie de cette salle.';
  END IF;
  game_status := v_game.status;
  is_host := v_room.host_id = auth.uid();
  RETURN NEXT;
END;
$function$;

-- Fin de partie dès qu'il reste au plus un joueur actif.
CREATE FUNCTION public.killer_check_end_internal (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_alive uuid[];
BEGIN
  SELECT array_agg(member_id) INTO v_alive FROM public.killer_assignments
  WHERE session_game_id = p_session_game_id AND is_alive;
  IF COALESCE(cardinality(v_alive), 0) > 1 THEN
    RETURN;
  END IF;
  UPDATE public.killer_claims SET status = 'cancelled', resolved_by = 'system', resolved_at = now()
  WHERE session_game_id = p_session_game_id AND status IN ('pending', 'disputed');
  UPDATE public.game_session_games SET status = 'completed', finished_at = now()
  WHERE id = p_session_game_id;
  PERFORM public.killer_touch_internal(p_session_game_id,
    jsonb_build_object('winner', v_alive[1], 'ended', 'winner'));
END;
$function$;

-- Retire un joueur vivant (abandon ou départ de la salle) : son chasseur
-- hérite de sa cible et garde sa propre mission.
CREATE FUNCTION public.killer_remove_internal (p_session_game_id uuid, p_member_id uuid, p_reason text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_row public.killer_assignments;
BEGIN
  UPDATE public.killer_assignments
  SET is_alive = false, elimination_reason = p_reason, eliminated_at = now()
  WHERE session_game_id = p_session_game_id AND member_id = p_member_id AND is_alive
  RETURNING * INTO v_row;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  UPDATE public.killer_assignments
  SET target_member_id = NULLIF(v_row.target_member_id, member_id)
  WHERE session_game_id = p_session_game_id AND is_alive AND target_member_id = p_member_id;

  UPDATE public.killer_claims SET status = 'cancelled', resolved_by = 'system', resolved_at = now()
  WHERE session_game_id = p_session_game_id AND status IN ('pending', 'disputed')
    AND p_member_id IN (killer_member_id, victim_member_id);

  UPDATE public.game_session_games
  SET state = jsonb_set(state, '{eliminated}', COALESCE(state -> 'eliminated', '[]'::jsonb)
    || jsonb_build_array(jsonb_build_object('member_id', p_member_id, 'reason', p_reason, 'at', now())))
  WHERE id = p_session_game_id;
  PERFORM public.killer_touch_internal(p_session_game_id);
  PERFORM public.killer_check_end_internal(p_session_game_id);
END;
$function$;

-- Les joueurs partis de la salle quittent la partie.
CREATE FUNCTION public.killer_repair_internal (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_member uuid;
BEGIN
  FOR v_member IN
    SELECT ka.member_id FROM public.killer_assignments ka
    JOIN public.room_members rm ON rm.id = ka.member_id
    WHERE ka.session_game_id = p_session_game_id AND ka.is_alive AND rm.status <> 'active'
  LOOP
    IF (SELECT status FROM public.game_session_games WHERE id = p_session_game_id) = 'active' THEN
      PERFORM public.killer_remove_internal(p_session_game_id, v_member, 'left');
    END IF;
  END LOOP;
END;
$function$;

-- Élimination validée : le tueur reprend la cible et la mission de sa victime.
CREATE FUNCTION public.killer_validate_internal (p_claim_id uuid, p_resolved_by text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_claim public.killer_claims;
  v_victim public.killer_assignments;
BEGIN
  UPDATE public.killer_claims SET status = 'validated', resolved_by = p_resolved_by, resolved_at = now()
  WHERE id = p_claim_id
  RETURNING * INTO v_claim;

  UPDATE public.killer_assignments
  SET is_alive = false, elimination_reason = 'killed', eliminated_by = v_claim.killer_member_id, eliminated_at = now()
  WHERE session_game_id = v_claim.session_game_id AND member_id = v_claim.victim_member_id
  RETURNING * INTO v_victim;

  UPDATE public.killer_assignments
  SET target_member_id = NULLIF(v_victim.target_member_id, member_id),
      mission = v_victim.mission, mission_id = v_victim.mission_id
  WHERE session_game_id = v_claim.session_game_id AND member_id = v_claim.killer_member_id;

  -- La demande que la victime avait elle-même en cours tombe.
  UPDATE public.killer_claims SET status = 'cancelled', resolved_by = 'system', resolved_at = now()
  WHERE session_game_id = v_claim.session_game_id AND status IN ('pending', 'disputed')
    AND killer_member_id = v_claim.victim_member_id;

  UPDATE public.game_session_games
  SET state = jsonb_set(state, '{eliminated}', COALESCE(state -> 'eliminated', '[]'::jsonb)
    || jsonb_build_array(jsonb_build_object('member_id', v_claim.victim_member_id, 'reason', 'killed', 'at', now())))
  WHERE id = v_claim.session_game_id;
  PERFORM public.killer_touch_internal(v_claim.session_game_id);
  PERFORM public.killer_check_end_internal(v_claim.session_game_id);
END;
$function$;

-- Carte personnelle : sa cible et sa mission, la demande en cours, celle qui vise le joueur.
CREATE FUNCTION public.get_my_killer_card (p_session_game_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
  v_row public.killer_assignments;
  v_mine public.killer_claims;
  v_against public.killer_claims;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF v_ctx.game_status = 'active' THEN
    PERFORM public.killer_repair_internal(p_session_game_id);
  END IF;
  IF (SELECT status FROM public.game_session_games WHERE id = p_session_game_id) <> 'active' THEN
    RETURN jsonb_build_object('role', 'ended');
  END IF;

  SELECT * INTO v_row FROM public.killer_assignments
  WHERE session_game_id = p_session_game_id AND member_id = v_ctx.member_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('role', 'spectator');
  END IF;
  IF NOT v_row.is_alive THEN
    RETURN jsonb_build_object('role', 'eliminated', 'reason', v_row.elimination_reason);
  END IF;

  SELECT * INTO v_mine FROM public.killer_claims
  WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
    AND status IN ('pending', 'disputed');
  SELECT * INTO v_against FROM public.killer_claims
  WHERE session_game_id = p_session_game_id AND victim_member_id = v_ctx.member_id
    AND status IN ('pending', 'disputed');

  RETURN jsonb_build_object(
    'role', 'alive',
    'target_member_id', v_row.target_member_id,
    'mission', v_row.mission,
    'changes_left', v_row.changes_left,
    'my_claim', CASE WHEN v_mine.id IS NULL THEN NULL
      ELSE jsonb_build_object('id', v_mine.id, 'status', v_mine.status) END,
    'claim_against_me', CASE WHEN v_against.id IS NULL THEN NULL
      ELSE jsonb_build_object('id', v_against.id, 'status', v_against.status,
        'killer_member_id', v_against.killer_member_id, 'mission', v_against.mission) END
  );
END;
$function$;

CREATE FUNCTION public.claim_killer_kill (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
  v_row public.killer_assignments;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF v_ctx.game_status <> 'active' THEN
    RAISE EXCEPTION 'Ce jeu n’est pas actif.';
  END IF;
  PERFORM public.killer_repair_internal(p_session_game_id);

  SELECT * INTO v_row FROM public.killer_assignments
  WHERE session_game_id = p_session_game_id AND member_id = v_ctx.member_id AND is_alive;
  IF NOT FOUND OR v_row.target_member_id IS NULL
     OR (SELECT status FROM public.game_session_games WHERE id = p_session_game_id) <> 'active' THEN
    RAISE EXCEPTION 'Tu n’es plus en jeu.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.killer_claims
    WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
      AND status IN ('pending', 'disputed')
  ) THEN
    RAISE EXCEPTION 'Ta demande est déjà en attente.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.killer_claims
    WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
      AND status = 'rejected' AND resolved_at > now() - interval '1 minute'
  ) THEN
    RAISE EXCEPTION 'Attends une minute avant une nouvelle demande.';
  END IF;

  INSERT INTO public.killer_claims (session_game_id, killer_member_id, victim_member_id, mission)
  VALUES (p_session_game_id, v_ctx.member_id, v_row.target_member_id, v_row.mission);
  PERFORM public.killer_touch_internal(p_session_game_id);
END;
$function$;

-- La cible confirme (élimination) ou conteste (l'hôte tranchera).
CREATE FUNCTION public.answer_killer_claim (p_claim_id uuid, p_accept boolean)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
  v_claim public.killer_claims;
BEGIN
  SELECT * INTO v_claim FROM public.killer_claims WHERE id = p_claim_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Demande introuvable.';
  END IF;
  SELECT * INTO v_ctx FROM public.killer_context_internal(v_claim.session_game_id);
  SELECT * INTO v_claim FROM public.killer_claims WHERE id = p_claim_id FOR UPDATE;
  IF v_ctx.game_status <> 'active' OR v_claim.status <> 'pending' THEN
    RAISE EXCEPTION 'Cette demande n’est plus en attente.';
  END IF;
  IF v_claim.victim_member_id <> v_ctx.member_id THEN
    RAISE EXCEPTION 'Seule la cible peut répondre à cette demande.';
  END IF;

  IF p_accept IS TRUE THEN
    PERFORM public.killer_validate_internal(p_claim_id, 'victim');
  ELSE
    UPDATE public.killer_claims SET status = 'disputed' WHERE id = p_claim_id;
    PERFORM public.killer_touch_internal(v_claim.session_game_id);
  END IF;
END;
$function$;

-- L'hôte tranche une contestation, ou une demande sans réponse depuis 5 minutes.
CREATE FUNCTION public.resolve_killer_claim (p_claim_id uuid, p_accept boolean)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
  v_claim public.killer_claims;
BEGIN
  SELECT * INTO v_claim FROM public.killer_claims WHERE id = p_claim_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Demande introuvable.';
  END IF;
  SELECT * INTO v_ctx FROM public.killer_context_internal(v_claim.session_game_id);
  IF NOT v_ctx.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut trancher.';
  END IF;
  SELECT * INTO v_claim FROM public.killer_claims WHERE id = p_claim_id FOR UPDATE;
  IF v_ctx.game_status <> 'active' OR NOT (
    v_claim.status = 'disputed'
    OR (v_claim.status = 'pending' AND v_claim.created_at < now() - interval '5 minutes')
  ) THEN
    RAISE EXCEPTION 'Cette demande n’est plus en attente.';
  END IF;

  IF p_accept IS TRUE THEN
    PERFORM public.killer_validate_internal(p_claim_id, 'host');
  ELSE
    UPDATE public.killer_claims SET status = 'rejected', resolved_by = 'host', resolved_at = now()
    WHERE id = p_claim_id;
    PERFORM public.killer_touch_internal(v_claim.session_game_id);
  END IF;
END;
$function$;

CREATE FUNCTION public.cancel_killer_claim (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  UPDATE public.killer_claims SET status = 'cancelled', resolved_by = 'system', resolved_at = now()
  WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
    AND status IN ('pending', 'disputed');
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Cette demande n’est plus en attente.';
  END IF;
  PERFORM public.killer_touch_internal(p_session_game_id);
END;
$function$;

-- Mission trop difficile ou inadaptée : on en tire une autre, sans pénalité.
CREATE FUNCTION public.change_killer_mission (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
  v_row public.killer_assignments;
  v_room public.rooms;
  v_mission public.game_content;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF v_ctx.game_status <> 'active' THEN
    RAISE EXCEPTION 'Ce jeu n’est pas actif.';
  END IF;
  SELECT * INTO v_row FROM public.killer_assignments
  WHERE session_game_id = p_session_game_id AND member_id = v_ctx.member_id AND is_alive;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tu n’es plus en jeu.';
  END IF;
  IF v_row.changes_left < 1 THEN
    RAISE EXCEPTION 'Tu as déjà changé de mission autant que possible.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.killer_claims
    WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
      AND status IN ('pending', 'disputed')
  ) THEN
    RAISE EXCEPTION 'Ta demande est déjà en attente.';
  END IF;

  SELECT r.* INTO v_room FROM public.rooms r
  JOIN public.game_sessions s ON s.room_id = r.id
  JOIN public.game_session_games sg ON sg.session_id = s.id
  WHERE sg.id = p_session_game_id;

  SELECT gc.* INTO v_mission FROM public.game_content gc
  WHERE gc.game_id = 'killer' AND gc.content_type = 'mission'
    AND gc.is_active AND gc.approval_status = 'approved' AND gc.source = 'built_in'
    AND gc.language = v_room.language AND v_room.play_mode = ANY (gc.modes)
    AND (v_room.is_adult OR NOT gc.is_adult)
    AND gc.id IS DISTINCT FROM v_row.mission_id
  ORDER BY EXISTS (
    SELECT 1 FROM public.killer_assignments ka
    WHERE ka.session_game_id = p_session_game_id AND ka.is_alive AND ka.mission_id = gc.id
  ), random()
  LIMIT 1;
  IF v_mission.id IS NULL THEN
    RAISE EXCEPTION 'Aucun contenu disponible pour ce jeu.';
  END IF;

  UPDATE public.killer_assignments
  SET mission = v_mission.payload ->> 'text', mission_id = v_mission.id, changes_left = changes_left - 1
  WHERE session_game_id = p_session_game_id AND member_id = v_ctx.member_id;
END;
$function$;

-- Quitter la partie, sans pénalité.
CREATE FUNCTION public.quit_killer (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF v_ctx.game_status <> 'active' THEN
    RAISE EXCEPTION 'Ce jeu n’est pas actif.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.killer_assignments
    WHERE session_game_id = p_session_game_id AND member_id = v_ctx.member_id AND is_alive
  ) THEN
    RAISE EXCEPTION 'Tu n’es plus en jeu.';
  END IF;
  PERFORM public.killer_remove_internal(p_session_game_id, v_ctx.member_id, 'quit');
END;
$function$;

-- L'hôte arrête la partie : les joueurs encore en jeu sont les survivants.
CREATE FUNCTION public.stop_killer (p_session_game_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF NOT v_ctx.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut terminer ce jeu.';
  END IF;
  IF v_ctx.game_status <> 'active' OR v_ctx.session_status <> 'active' THEN
    RAISE EXCEPTION 'Ce jeu n’est pas actif.';
  END IF;
  UPDATE public.killer_claims SET status = 'cancelled', resolved_by = 'system', resolved_at = now()
  WHERE session_game_id = p_session_game_id AND status IN ('pending', 'disputed');
  UPDATE public.game_session_games SET status = 'completed', finished_at = now()
  WHERE id = p_session_game_id;
  PERFORM public.killer_touch_internal(p_session_game_id, jsonb_build_object('ended', 'stopped'));
END;
$function$;

-- Pour l'hôte : seulement les demandes à trancher, pas les cibles ni les missions des autres.
CREATE FUNCTION public.get_killer_admin (p_session_game_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF NOT v_ctx.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut trancher.';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', id, 'status', status, 'killer_member_id', killer_member_id,
      'victim_member_id', victim_member_id, 'mission', mission, 'created_at', created_at)
      ORDER BY created_at)
    FROM public.killer_claims
    WHERE session_game_id = p_session_game_id AND v_ctx.game_status = 'active'
      AND (status = 'disputed' OR (status = 'pending' AND created_at < now() - interval '5 minutes'))
  ), '[]'::jsonb);
END;
$function$;

-- Récit de la partie, une fois terminée : éliminations, missions, survivants.
CREATE FUNCTION public.get_killer_results (p_session_game_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_game public.game_session_games;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;
  SELECT sg.* INTO v_game FROM public.game_session_games sg
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.room_members rm ON rm.room_id = s.room_id AND rm.user_id = auth.uid() AND rm.status = 'active'
  WHERE sg.id = p_session_game_id AND sg.game_id = 'killer';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Vous ne faites pas partie de cette salle.';
  END IF;
  IF v_game.status NOT IN ('completed', 'skipped', 'cancelled') THEN
    RAISE EXCEPTION 'Le récit sera disponible à la fin de la partie.';
  END IF;

  RETURN jsonb_build_object(
    'winner', v_game.state -> 'winner',
    'ended', v_game.state -> 'ended',
    'kills', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'killer_member_id', killer_member_id, 'victim_member_id', victim_member_id,
        'mission', mission, 'at', resolved_at) ORDER BY resolved_at)
      FROM public.killer_claims
      WHERE session_game_id = p_session_game_id AND status = 'validated'), '[]'::jsonb),
    'survivors', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'member_id', member_id, 'target_member_id', target_member_id, 'mission', mission))
      FROM public.killer_assignments
      WHERE session_game_id = p_session_game_id AND is_alive), '[]'::jsonb)
  );
END;
$function$;

DO $block$
DECLARE
  f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.activate_game_internal(uuid,uuid,boolean)', 'public.killer_touch_internal(uuid,jsonb)',
    'public.setup_killer_internal(uuid)', 'public.killer_context_internal(uuid)',
    'public.killer_check_end_internal(uuid)', 'public.killer_remove_internal(uuid,uuid,text)',
    'public.killer_repair_internal(uuid)', 'public.killer_validate_internal(uuid,text)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;

  FOREACH f IN ARRAY ARRAY[
    'public.get_my_killer_card(uuid)', 'public.claim_killer_kill(uuid)',
    'public.answer_killer_claim(uuid,boolean)', 'public.resolve_killer_claim(uuid,boolean)',
    'public.cancel_killer_claim(uuid)', 'public.change_killer_mission(uuid)', 'public.quit_killer(uuid)',
    'public.stop_killer(uuid)', 'public.get_killer_admin(uuid)', 'public.get_killer_results(uuid)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$block$;

COMMIT;
