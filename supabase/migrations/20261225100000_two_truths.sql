-- PYJAMA PARTY
-- Lot 4 : Deux vérités et un mensonge.
--
-- Chaque manche, un joueur désigné à tour de rôle écrit trois affirmations sur
-- lui, dont une fausse. Le serveur les mélange : les autres votent en secret pour
-- celle qu'ils croient fausse. Déroulé, dans `round_data.phase` :
--   writing → vote → revealed
-- Un thème est proposé (`round_data.theme`) : une idée, jamais une obligation.
-- Le joueur désigné peut passer son tour sans pénalité.
--
-- Secrets : l'indice du mensonge reste dans `secret_data` jusqu'à la révélation.
-- Les votes sont des réponses (`game_answers.answer_data.choice`), lisibles par
-- les autres seulement après la révélation (politique existante).

BEGIN;

INSERT INTO public.game_catalog (id, mode, min_players, max_players, max_rounds, sort_order)
VALUES ('two-truths-one-lie', 'turn_based', 2, 30, 60, 11);

-- Thèmes : sans rien d’intime à révéler, puisqu’on peut toujours inventer.
INSERT INTO public.game_content (game_id, content_type, language, is_adult, difficulty, payload)
SELECT 'two-truths-one-lie', 'theme', m.language, m.is_adult, m.difficulty, jsonb_build_object('text', m.text)
FROM (VALUES
  ('fr', false, NULL, 'Tes vacances'),
  ('en', false, NULL, 'Your holidays'),
  ('fr', false, NULL, 'Ton enfance'),
  ('en', false, NULL, 'Your childhood'),
  ('fr', false, NULL, 'L’école'),
  ('en', false, NULL, 'School'),
  ('fr', false, NULL, 'La nourriture'),
  ('en', false, NULL, 'Food'),
  ('fr', false, NULL, 'Tes talents cachés'),
  ('en', false, NULL, 'Your hidden talents'),
  ('fr', false, NULL, 'Les animaux'),
  ('en', false, NULL, 'Animals'),
  ('fr', false, NULL, 'Ta musique'),
  ('en', false, NULL, 'Your music'),
  ('fr', false, NULL, 'Le sport'),
  ('en', false, NULL, 'Sport'),
  ('fr', false, NULL, 'Tes voyages'),
  ('en', false, NULL, 'Your travels'),
  ('fr', false, NULL, 'Une rencontre avec une célébrité'),
  ('en', false, NULL, 'Meeting a celebrity'),
  ('fr', false, NULL, 'Tes premières fois'),
  ('en', false, NULL, 'Your firsts'),
  ('fr', false, NULL, 'Ta famille'),
  ('en', false, NULL, 'Your family'),
  ('fr', false, NULL, 'Tes manies'),
  ('en', false, NULL, 'Your quirks'),
  ('fr', false, NULL, 'Les films et séries'),
  ('en', false, NULL, 'Films and series'),
  ('fr', false, NULL, 'Une grosse bêtise'),
  ('en', false, NULL, 'A big blunder'),
  ('fr', false, NULL, 'Ton premier travail'),
  ('en', false, NULL, 'Your first job'),
  ('fr', false, NULL, 'Une peur'),
  ('en', false, NULL, 'A fear'),
  ('fr', false, NULL, 'Un record personnel'),
  ('en', false, NULL, 'A personal record'),
  ('fr', false, NULL, 'La cuisine'),
  ('en', false, NULL, 'Cooking'),
  ('fr', false, NULL, 'Le week-end dernier'),
  ('en', false, NULL, 'Last weekend'),
  ('fr', false, NULL, 'Tes collections'),
  ('en', false, NULL, 'Your collections'),
  ('fr', false, NULL, 'Un objet auquel tu tiens'),
  ('en', false, NULL, 'An object you treasure'),
  ('fr', false, NULL, 'Le Cameroun'),
  ('en', false, NULL, 'Cameroon'),
  ('fr', false, NULL, 'Une fête mémorable'),
  ('en', false, NULL, 'A memorable party'),
  ('fr', false, NULL, 'Tes rêves d’enfant'),
  ('en', false, NULL, 'Your childhood dreams'),
  ('fr', false, NULL, 'La technologie'),
  ('en', false, NULL, 'Technology'),
  ('fr', false, NULL, 'Un accident amusant'),
  ('en', false, NULL, 'A funny mishap'),
  ('fr', false, NULL, 'Tes goûts bizarres'),
  ('en', false, NULL, 'Your strange tastes'),
  ('fr', false, NULL, 'Ce que tu sais faire de tes mains'),
  ('en', false, NULL, 'What you can make with your hands'),
  ('fr', false, NULL, 'Le sommeil'),
  ('en', false, NULL, 'Sleep'),
  ('fr', true, 'easy', 'Tes rencards'),
  ('en', true, 'easy', 'Your dates'),
  ('fr', true, 'easy', 'Ta tenue de soirée idéale'),
  ('en', true, 'easy', 'Your ideal party outfit'),
  ('fr', true, 'easy', 'Tes crushs de célébrités'),
  ('en', true, 'easy', 'Your celebrity crushes'),
  ('fr', true, 'easy', 'Une soirée qui a mal tourné'),
  ('en', true, 'easy', 'A night out that went wrong'),
  ('fr', true, 'easy', 'Tes techniques de drague'),
  ('en', true, 'easy', 'Your flirting techniques'),
  ('fr', true, 'easy', 'Les applis de rencontre'),
  ('en', true, 'easy', 'Dating apps'),
  ('fr', true, 'medium', 'Un premier baiser'),
  ('en', true, 'medium', 'A first kiss'),
  ('fr', true, 'medium', 'Une déclaration ratée'),
  ('en', true, 'medium', 'A failed declaration'),
  ('fr', true, 'medium', 'Un ex mémorable'),
  ('en', true, 'medium', 'A memorable ex'),
  ('fr', true, 'medium', 'Une nuit blanche'),
  ('en', true, 'medium', 'A sleepless night'),
  ('fr', true, 'medium', 'Un message envoyé à la mauvaise personne'),
  ('en', true, 'medium', 'A message sent to the wrong person'),
  ('fr', true, 'medium', 'Tes fantasmes de voyage'),
  ('en', true, 'medium', 'Your travel fantasies'),
  ('fr', true, 'hard', 'Une situation gênante en amour'),
  ('en', true, 'hard', 'An awkward love situation'),
  ('fr', true, 'hard', 'Tes secrets de séduction'),
  ('en', true, 'hard', 'Your seduction secrets'),
  ('fr', true, 'hard', 'Une folie faite par amour'),
  ('en', true, 'hard', 'Something crazy you did for love'),
  ('fr', true, 'hard', 'Un rendez-vous très osé'),
  ('en', true, 'hard', 'A very daring date'),
  ('fr', true, 'hard', 'Une rumeur sur toi'),
  ('en', true, 'hard', 'A rumour about you'),
  ('fr', true, 'hard', 'Ta plus grande audace'),
  ('en', true, 'hard', 'Your boldest move')
) AS m(language, is_adult, difficulty, text);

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
  IF v_game.game_id IN ('photo-mystery', 'lucky-wheel', 'word-guess', 'best-friends-quiz', 'truth-or-dare', 'two-truths-one-lie') THEN
    SELECT rm.id INTO v_player_id
    FROM public.room_members rm
    LEFT JOIN public.game_rounds gr ON gr.current_player_id = rm.id
    WHERE rm.room_id = v_room_id AND rm.status = 'active'
    GROUP BY rm.id, rm.joined_at
    ORDER BY count(gr.id) FILTER (WHERE gr.session_game_id = p_session_game_id),
             count(gr.id), rm.joined_at, rm.id
    LIMIT 1;
  END IF;

  IF v_game.game_id IN ('never-have-i-ever', 'most-likely', 'best-friends-quiz', 'word-guess', 'music-quiz', 'impostor', 'two-truths-one-lie') THEN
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
    WHEN 'two-truths-one-lie' THEN
      v_public := jsonb_build_object('phase', 'writing', 'theme', v_content.payload ->> 'text');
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

-- Pas de verrouillage générique pour les jeux à phases.
CREATE OR REPLACE FUNCTION public.lock_round (p_round_id uuid)
  RETURNS public.game_rounds
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_round public.game_rounds;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF NOT c.is_host AND NOT (c.is_player AND c.game_id IN ('photo-mystery', 'word-guess')) THEN
    RAISE EXCEPTION 'Seul l’hôte peut verrouiller cette manche.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est pas active.';
  END IF;
  -- Les jeux à phases avancent par leurs propres commandes.
  IF c.game_id IN ('impostor', 'two-truths-one-lie') THEN
    RAISE EXCEPTION 'Ce jeu avance par étapes, sans verrouillage.';
  END IF;

  UPDATE public.game_rounds SET status = 'locked', locked_at = now()
  WHERE id = p_round_id RETURNING * INTO v_round;
  v_round.secret_data := '{}';
  v_round.used_content_ids := '{}';
  RETURN v_round;
END;
$function$;

CREATE FUNCTION public.two_truths_context_internal (p_round_id uuid)
  RETURNS TABLE (
    member_id uuid, is_host boolean, is_player boolean, status text, is_open boolean,
    round_data jsonb, secret_data jsonb, phase text
  )
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'two-truths-one-lie' THEN
    RAISE EXCEPTION 'Cette action est réservée à Deux vérités et un mensonge.';
  END IF;
  RETURN QUERY SELECT c.member_id, c.is_host, c.is_player, c.status, c.is_open,
    c.round_data, c.secret_data, c.round_data ->> 'phase';
END;
$function$;

-- Révélation : le mensonge devient public, les votes lisibles par get_round_results.
CREATE FUNCTION public.reveal_two_truths_internal (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
BEGIN
  UPDATE public.game_rounds
  SET status = 'revealed', revealed_at = now(), finished_at = now(),
      round_data = round_data || jsonb_build_object('phase', 'revealed', 'lie', (secret_data ->> 'lie')::integer)
  WHERE id = p_round_id;
END;
$function$;

-- Le joueur désigné écrit ses trois affirmations et indique la fausse.
CREATE FUNCTION public.submit_two_truths (p_round_id uuid, p_statements text[], p_lie integer)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_clean text[];
  v_order integer[];
BEGIN
  SELECT * INTO c FROM public.two_truths_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'writing' THEN
    RAISE EXCEPTION 'Ce n’est plus le moment d’écrire.';
  END IF;
  IF NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le joueur désigné écrit les affirmations.';
  END IF;
  IF p_lie IS NULL OR p_lie NOT BETWEEN 0 AND 2 THEN
    RAISE EXCEPTION 'Indique laquelle des trois est fausse.';
  END IF;

  SELECT array_agg(regexp_replace(trim(COALESCE(s, '')), '\s+', ' ', 'g') ORDER BY i) INTO v_clean
  FROM unnest(p_statements) WITH ORDINALITY AS item(s, i);
  IF COALESCE(cardinality(v_clean), 0) <> 3
     OR EXISTS (SELECT 1 FROM unnest(v_clean) AS s WHERE char_length(s) NOT BETWEEN 1 AND 140) THEN
    RAISE EXCEPTION 'Écris trois affirmations de 1 à 140 caractères.';
  END IF;
  IF (SELECT count(DISTINCT public.normalize_answer_internal(s)) FROM unnest(v_clean) AS s) < 3 THEN
    RAISE EXCEPTION 'Les trois affirmations doivent être différentes.';
  END IF;

  -- Ordre mélangé : la position ne trahit pas le mensonge.
  SELECT array_agg(i ORDER BY random()) INTO v_order FROM generate_series(0, 2) AS i;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object(
        'phase', 'vote',
        'statements', jsonb_build_array(v_clean[v_order[1] + 1], v_clean[v_order[2] + 1], v_clean[v_order[3] + 1]),
        'voted', '[]'::jsonb),
      secret_data = jsonb_build_object('lie', array_position(v_order, p_lie) - 1)
  WHERE id = p_round_id;
END;
$function$;

-- Vote secret pour l'affirmation qu'on croit fausse ; modifiable jusqu'à la révélation.
CREATE FUNCTION public.vote_two_truths (p_round_id uuid, p_choice integer)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_voted jsonb;
  v_presenter uuid;
BEGIN
  SELECT * INTO c FROM public.two_truths_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'vote' THEN
    RAISE EXCEPTION 'Le vote n’est pas ouvert.';
  END IF;
  IF c.is_player THEN
    RAISE EXCEPTION 'Tu connais déjà la réponse !';
  END IF;
  IF p_choice IS NULL OR p_choice NOT BETWEEN 0 AND 2 THEN
    RAISE EXCEPTION 'Choisis l’une des trois affirmations.';
  END IF;

  INSERT INTO public.game_answers (round_id, member_id, answer_data)
  VALUES (p_round_id, c.member_id, jsonb_build_object('choice', p_choice))
  ON CONFLICT (round_id, member_id) DO UPDATE
  SET answer_data = EXCLUDED.answer_data, updated_at = now();

  SELECT jsonb_agg(DISTINCT id) INTO v_voted
  FROM jsonb_array_elements_text(COALESCE(c.round_data -> 'voted', '[]'::jsonb) || to_jsonb(c.member_id::text)) AS id;
  UPDATE public.game_rounds SET round_data = round_data || jsonb_build_object('voted', v_voted)
  WHERE id = p_round_id
  RETURNING current_player_id INTO v_presenter;

  -- Tous les joueurs présents ont voté : révélation immédiate.
  IF NOT EXISTS (
    SELECT 1 FROM public.room_members rm
    JOIN public.room_members me ON me.id = c.member_id
    WHERE rm.room_id = me.room_id AND rm.status = 'active'
      AND rm.id IS DISTINCT FROM v_presenter AND NOT v_voted ? rm.id::text
  ) THEN
    PERFORM public.reveal_two_truths_internal(p_round_id);
  END IF;
END;
$function$;

-- Le joueur désigné passe son tour, sans pénalité.
CREATE FUNCTION public.pass_two_truths (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.two_truths_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'writing' THEN
    RAISE EXCEPTION 'Ce n’est plus le moment d’écrire.';
  END IF;
  IF NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le joueur désigné peut passer son tour.';
  END IF;
  UPDATE public.game_rounds
  SET status = 'skipped', finished_at = now(),
      round_data = round_data || '{"passed": true}'::jsonb
  WHERE id = p_round_id;
END;
$function$;

-- L'hôte révèle sans attendre les derniers votes.
CREATE FUNCTION public.reveal_two_truths (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.two_truths_context_internal(p_round_id);
  IF NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut révéler cette manche.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'vote' THEN
    RAISE EXCEPTION 'Le vote n’est pas ouvert.';
  END IF;
  PERFORM public.reveal_two_truths_internal(p_round_id);
END;
$function$;

DO $block$
DECLARE
  f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.two_truths_context_internal(uuid)', 'public.reveal_two_truths_internal(uuid)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;

  FOREACH f IN ARRAY ARRAY[
    'public.submit_two_truths(uuid,text[],integer)', 'public.vote_two_truths(uuid,integer)',
    'public.pass_two_truths(uuid)', 'public.reveal_two_truths(uuid)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$block$;

COMMIT;
