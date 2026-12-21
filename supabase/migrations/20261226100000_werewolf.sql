-- PYJAMA PARTY
-- Lot 5 : Le Loup.
--
-- Une manche = une partie complète : des nuits et des jours jusqu'à la victoire.
-- Le serveur distribue les rôles (loups-garous, voyante, sorcière, villageois)
-- et sert de modérateur : aucun joueur, pas même l'hôte, ne connaît tous les rôles.
-- Déroulé, dans `round_data.phase` : night → day → vote → night … → revealed
--
-- Nuit : les loups votent pour une victime (unanimité ou majorité ; égalité tirée
-- au sort), la voyante examine un joueur, la sorcière peut sauver la victime
-- (une fois) et empoisonner un joueur (une fois). Le jour se lève dès que chacun
-- a agi, ou quand l'hôte le décide. Jour : annonce des morts et de leur rôle,
-- débat, puis vote secret ; seul le décompte par joueur est publié.
-- Le village gagne sans loups vivants ; les loups gagnent quand ils sont au
-- moins aussi nombreux que les autres joueurs vivants.
--
-- Secrets : rôles, votes et actions de nuit dans `secret_data`, jamais lisible.
-- Chacun lit sa carte avec `get_werewolf_card`. `round_data.version` change à
-- chaque action : les clients relisent alors leur carte.

BEGIN;

INSERT INTO public.game_catalog (id, mode, min_players, max_players, max_rounds, sort_order)
VALUES ('werewolf', 'phase_based', 6, 30, 10, 12);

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

  ELSIF v_game.game_id = 'werewolf' THEN
    v_settings := jsonb_build_object(
      'wolves', LEAST(GREATEST(COALESCE((p_settings ->> 'wolves')::integer, 0), 0), 5),
      'seer', COALESCE((p_settings ->> 'seer')::boolean, true),
      'witch', COALESCE((p_settings ->> 'witch')::boolean, true)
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
    WHEN 'werewolf' THEN
      SELECT roles.public_data, roles.secret_data INTO v_public, v_secret
      FROM public.prepare_werewolf_internal(v_room_id, v_game.settings) AS roles;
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
  IF c.game_id IN ('impostor', 'two-truths-one-lie', 'werewolf') THEN
    RAISE EXCEPTION 'Ce jeu avance par étapes, sans verrouillage.';
  END IF;

  UPDATE public.game_rounds SET status = 'locked', locked_at = now()
  WHERE id = p_round_id RETURNING * INTO v_round;
  v_round.secret_data := '{}';
  v_round.used_content_ids := '{}';
  RETURN v_round;
END;
$function$;

-- Distribution des rôles d'une nouvelle partie.
CREATE FUNCTION public.prepare_werewolf_internal (p_room_id uuid, p_settings jsonb)
  RETURNS TABLE (public_data jsonb, secret_data jsonb)
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_players uuid[];
  v_count integer;
  v_wolves integer;
  v_seer boolean := COALESCE((p_settings ->> 'seer')::boolean, true);
  v_witch boolean := COALESCE((p_settings ->> 'witch')::boolean, true);
  v_roles jsonb := '{}'::jsonb;
  i integer;
BEGIN
  SELECT array_agg(id ORDER BY random()) INTO v_players
  FROM public.room_members WHERE room_id = p_room_id AND status = 'active';
  v_count := COALESCE(cardinality(v_players), 0);
  IF v_count < 6 THEN
    RAISE EXCEPTION 'Pas assez de joueurs pour ce jeu.';
  END IF;

  v_wolves := COALESCE(NULLIF((p_settings ->> 'wolves')::integer, 0),
    CASE WHEN v_count < 8 THEN 1 WHEN v_count < 12 THEN 2 WHEN v_count < 17 THEN 3 WHEN v_count < 23 THEN 4 ELSE 5 END);
  v_wolves := LEAST(GREATEST(v_wolves, 1), GREATEST((v_count - 1) / 3, 1));

  FOR i IN 1 .. v_count LOOP
    v_roles := v_roles || jsonb_build_object(v_players[i]::text, CASE
      WHEN i <= v_wolves THEN 'werewolf'
      WHEN i = v_wolves + 1 AND v_seer THEN 'seer'
      WHEN i = v_wolves + 1 + v_seer::integer AND v_witch THEN 'witch'
      ELSE 'villager' END);
  END LOOP;

  public_data := jsonb_build_object(
    'phase', 'night', 'day', 1, 'version', 0,
    'players', to_jsonb(v_players), 'alive', to_jsonb(v_players),
    'composition', jsonb_build_object('werewolf', v_wolves, 'seer', v_seer::integer, 'witch', v_witch::integer,
      'villager', v_count - v_wolves - v_seer::integer - v_witch::integer),
    'deaths', '[]'::jsonb, 'dawn', '[]'::jsonb, 'voted', '[]'::jsonb);
  secret_data := jsonb_build_object(
    'roles', v_roles, 'wolf_votes', '{}'::jsonb, 'victim', NULL, 'victim_locked', false,
    'seer_done', false, 'witch_done', false, 'healed', false, 'poisoned', NULL,
    'potions', jsonb_build_object('heal', true, 'poison', true),
    'seer_log', '[]'::jsonb, 'day_votes', '{}'::jsonb);
  RETURN NEXT;
END;
$function$;

-- Joueurs vivants d'un rôle (ou de tous les rôles si NULL).
CREATE FUNCTION public.werewolf_alive_internal (p_round_data jsonb, p_secret jsonb, p_role text)
  RETURNS text[]
  LANGUAGE sql
  IMMUTABLE
  SET search_path TO 'public'
  AS $function$
  SELECT COALESCE(array_agg(id), '{}') FROM jsonb_array_elements_text(p_round_data -> 'alive') AS id
  WHERE p_role IS NULL OR p_secret -> 'roles' ->> id = p_role;
$function$;

-- Signale un changement aux clients, qui relisent leur carte.
CREATE FUNCTION public.werewolf_touch_internal (p_round_id uuid)
  RETURNS void
  LANGUAGE sql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('version', COALESCE((round_data ->> 'version')::integer, 0) + 1)
  WHERE id = p_round_id;
$function$;

-- Un joueur meurt : son rôle devient public.
CREATE FUNCTION public.werewolf_kill_internal (p_round_id uuid, p_member text, p_cause text)
  RETURNS void
  LANGUAGE sql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  UPDATE public.game_rounds
  SET round_data = jsonb_set(round_data, '{alive}', (round_data -> 'alive') - p_member)
        || jsonb_build_object('deaths', (round_data -> 'deaths') || jsonb_build_array(jsonb_build_object(
          'member_id', p_member, 'role', secret_data -> 'roles' ->> p_member,
          'cause', p_cause, 'day', (round_data ->> 'day')::integer))),
      secret_data = secret_data || jsonb_build_object(
        'wolf_votes', (secret_data -> 'wolf_votes') - p_member,
        'day_votes', (secret_data -> 'day_votes') - p_member)
  WHERE id = p_round_id AND (round_data -> 'alive') ? p_member;
$function$;

-- Fin de partie si un camp l'emporte. Renvoie vrai si la partie est finie.
CREATE FUNCTION public.werewolf_check_end_internal (p_round_id uuid)
  RETURNS boolean
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_round public.game_rounds;
  v_wolves integer;
  v_others integer;
  v_outcome text;
BEGIN
  SELECT * INTO v_round FROM public.game_rounds WHERE id = p_round_id;
  v_wolves := cardinality(public.werewolf_alive_internal(v_round.round_data, v_round.secret_data, 'werewolf'));
  v_others := jsonb_array_length(v_round.round_data -> 'alive') - v_wolves;
  v_outcome := CASE WHEN v_wolves = 0 THEN 'village' WHEN v_wolves >= v_others THEN 'wolves' END;
  IF v_outcome IS NULL THEN
    RETURN false;
  END IF;
  UPDATE public.game_rounds
  SET status = 'revealed', revealed_at = now(), finished_at = now(),
      round_data = round_data || jsonb_build_object('phase', 'revealed', 'outcome', v_outcome, 'roles', secret_data -> 'roles')
  WHERE id = p_round_id;
  RETURN true;
END;
$function$;

-- Lever du jour : morts de la nuit, puis nouvelle journée.
CREATE FUNCTION public.werewolf_dawn_internal (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_secret jsonb;
  v_victim text;
  v_poisoned text;
  v_dead jsonb := '[]'::jsonb;
  v_top integer;
BEGIN
  SELECT secret_data INTO v_secret FROM public.game_rounds WHERE id = p_round_id;
  v_victim := v_secret ->> 'victim';
  -- Loups indécis quand l'hôte lève le jour : majorité des votes exprimés.
  IF NOT (v_secret ->> 'victim_locked')::boolean THEN
    SELECT max(n) INTO v_top FROM (
      SELECT count(*) AS n FROM jsonb_each_text(v_secret -> 'wolf_votes') GROUP BY value) AS tally;
    SELECT target INTO v_victim FROM (
      SELECT value AS target, count(*) AS n FROM jsonb_each_text(v_secret -> 'wolf_votes') GROUP BY value) AS tally
    WHERE n = v_top ORDER BY random() LIMIT 1;
  END IF;
  v_poisoned := v_secret ->> 'poisoned';

  IF v_victim IS NOT NULL AND NOT (v_secret ->> 'healed')::boolean THEN
    PERFORM public.werewolf_kill_internal(p_round_id, v_victim, 'wolves');
    v_dead := v_dead || to_jsonb(v_victim);
  END IF;
  IF v_poisoned IS NOT NULL AND NOT v_dead ? v_poisoned THEN
    PERFORM public.werewolf_kill_internal(p_round_id, v_poisoned, 'witch');
    v_dead := v_dead || to_jsonb(v_poisoned);
  END IF;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('phase', 'day', 'dawn', v_dead, 'voted', '[]'::jsonb),
      secret_data = secret_data || jsonb_build_object(
        'wolf_votes', '{}'::jsonb, 'victim', NULL, 'victim_locked', false, 'seer_done', false,
        'witch_done', false, 'healed', false, 'poisoned', NULL, 'day_votes', '{}'::jsonb)
  WHERE id = p_round_id;
  PERFORM public.werewolf_check_end_internal(p_round_id);
END;
$function$;

-- Le jour se lève dès que les loups, la voyante et la sorcière vivants ont agi.
CREATE FUNCTION public.werewolf_try_dawn_internal (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_round public.game_rounds;
  v_wolves text[];
  v_top integer;
  v_victim text;
BEGIN
  SELECT * INTO v_round FROM public.game_rounds WHERE id = p_round_id;
  IF v_round.status <> 'active' OR v_round.round_data ->> 'phase' <> 'night' THEN
    RETURN;
  END IF;

  -- Tous les loups vivants ont voté : la victime est arrêtée.
  v_wolves := public.werewolf_alive_internal(v_round.round_data, v_round.secret_data, 'werewolf');
  IF NOT (v_round.secret_data ->> 'victim_locked')::boolean
     AND NOT EXISTS (SELECT 1 FROM unnest(v_wolves) AS w WHERE NOT (v_round.secret_data -> 'wolf_votes') ? w) THEN
    SELECT max(n) INTO v_top FROM (
      SELECT count(*) AS n FROM jsonb_each_text(v_round.secret_data -> 'wolf_votes') GROUP BY value) AS tally;
    SELECT target INTO v_victim FROM (
      SELECT value AS target, count(*) AS n FROM jsonb_each_text(v_round.secret_data -> 'wolf_votes') GROUP BY value) AS tally
    WHERE n = v_top ORDER BY random() LIMIT 1;
    UPDATE public.game_rounds
    SET secret_data = secret_data || jsonb_build_object('victim', v_victim, 'victim_locked', true)
    WHERE id = p_round_id
    RETURNING * INTO v_round;
  END IF;

  IF (v_round.secret_data ->> 'victim_locked')::boolean
     AND ((v_round.secret_data ->> 'seer_done')::boolean
          OR cardinality(public.werewolf_alive_internal(v_round.round_data, v_round.secret_data, 'seer')) = 0)
     AND ((v_round.secret_data ->> 'witch_done')::boolean
          OR cardinality(public.werewolf_alive_internal(v_round.round_data, v_round.secret_data, 'witch')) = 0) THEN
    PERFORM public.werewolf_dawn_internal(p_round_id);
  END IF;
END;
$function$;

-- Dépouillement du vote du village : un seul joueur en tête, sinon personne.
CREATE FUNCTION public.werewolf_close_vote_internal (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_secret jsonb;
  v_counts jsonb;
  v_target text;
BEGIN
  SELECT secret_data INTO v_secret FROM public.game_rounds WHERE id = p_round_id;
  SELECT COALESCE(jsonb_object_agg(target, n), '{}'::jsonb),
         CASE WHEN count(*) FILTER (WHERE n = top) = 1 THEN (array_agg(target ORDER BY n DESC))[1] END
  INTO v_counts, v_target
  FROM (
    SELECT value AS target, count(*) AS n, max(count(*)) OVER () AS top
    FROM jsonb_each_text(v_secret -> 'day_votes') GROUP BY value
  ) AS tally;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('last_vote', jsonb_build_object(
        'target', v_target, 'counts', v_counts, 'day', (round_data ->> 'day')::integer))
  WHERE id = p_round_id;
  IF v_target IS NOT NULL THEN
    PERFORM public.werewolf_kill_internal(p_round_id, v_target, 'vote');
  END IF;
  IF NOT public.werewolf_check_end_internal(p_round_id) THEN
    UPDATE public.game_rounds
    SET round_data = round_data || jsonb_build_object(
          'phase', 'night', 'day', (round_data ->> 'day')::integer + 1, 'dawn', '[]'::jsonb, 'voted', '[]'::jsonb),
        secret_data = secret_data || '{"day_votes": {}}'::jsonb
    WHERE id = p_round_id;
  END IF;
END;
$function$;

-- Vote clos dès que tous les vivants ont voté.
CREATE FUNCTION public.werewolf_try_close_internal (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_round public.game_rounds;
BEGIN
  SELECT * INTO v_round FROM public.game_rounds WHERE id = p_round_id;
  IF v_round.status = 'active' AND v_round.round_data ->> 'phase' = 'vote'
     AND NOT EXISTS (
       SELECT 1 FROM jsonb_array_elements_text(v_round.round_data -> 'alive') AS id
       WHERE NOT (v_round.secret_data -> 'day_votes') ? id) THEN
    PERFORM public.werewolf_close_vote_internal(p_round_id);
  END IF;
END;
$function$;

-- Contexte d'une action. Les joueurs partis de la salle meurent (rôle révélé).
CREATE FUNCTION public.werewolf_context_internal (p_round_id uuid)
  RETURNS TABLE (
    member_id uuid, is_host boolean, status text, is_open boolean,
    round_data jsonb, secret_data jsonb, phase text, role text, is_alive boolean
  )
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_gone text;
  v_round public.game_rounds;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'werewolf' THEN
    RAISE EXCEPTION 'Cette action est réservée au Loup.';
  END IF;

  IF c.status = 'active' AND c.is_open THEN
    FOR v_gone IN
      SELECT gone.mid FROM jsonb_array_elements_text(c.round_data -> 'alive') AS gone(mid)
      WHERE NOT EXISTS (SELECT 1 FROM public.room_members rm WHERE rm.id = gone.mid::uuid AND rm.status = 'active')
    LOOP
      PERFORM public.werewolf_kill_internal(p_round_id, v_gone, 'left');
    END LOOP;
    IF FOUND THEN
      IF NOT public.werewolf_check_end_internal(p_round_id) THEN
        PERFORM public.werewolf_try_dawn_internal(p_round_id);
        PERFORM public.werewolf_try_close_internal(p_round_id);
      END IF;
      PERFORM public.werewolf_touch_internal(p_round_id);
    END IF;
  END IF;

  SELECT * INTO v_round FROM public.game_rounds WHERE id = p_round_id;
  RETURN QUERY SELECT c.member_id, c.is_host, v_round.status, c.is_open,
    v_round.round_data, v_round.secret_data, v_round.round_data ->> 'phase',
    v_round.secret_data -> 'roles' ->> c.member_id::text,
    (v_round.round_data -> 'alive') ? c.member_id::text;
END;
$function$;

-- Ce que voit ce joueur : son rôle, et ce que son rôle lui apprend.
CREATE FUNCTION public.get_werewolf_card (p_round_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_card jsonb;
  v_night boolean;
BEGIN
  SELECT * INTO c FROM public.werewolf_context_internal(p_round_id);
  IF c.role IS NULL THEN
    RETURN jsonb_build_object('role', 'spectator');
  END IF;
  v_night := c.status = 'active' AND c.phase = 'night';
  v_card := jsonb_build_object('role', c.role, 'alive', c.is_alive,
    'my_vote', CASE WHEN c.phase = 'vote' THEN c.secret_data -> 'day_votes' -> c.member_id::text END);

  IF c.role = 'werewolf' THEN
    v_card := v_card || jsonb_build_object(
      'wolves', (SELECT jsonb_agg(key) FROM jsonb_each_text(c.secret_data -> 'roles') WHERE value = 'werewolf'),
      'wolf_votes', CASE WHEN v_night THEN c.secret_data -> 'wolf_votes' END,
      'victim', CASE WHEN v_night AND (c.secret_data ->> 'victim_locked')::boolean THEN c.secret_data -> 'victim' END);
  ELSIF c.role = 'seer' THEN
    v_card := v_card || jsonb_build_object('seer_log', c.secret_data -> 'seer_log',
      'done', v_night AND (c.secret_data ->> 'seer_done')::boolean);
  ELSIF c.role = 'witch' THEN
    v_card := v_card || jsonb_build_object('potions', c.secret_data -> 'potions',
      'done', v_night AND (c.secret_data ->> 'witch_done')::boolean,
      'victim_locked', v_night AND (c.secret_data ->> 'victim_locked')::boolean,
      'victim', CASE WHEN v_night AND (c.secret_data ->> 'victim_locked')::boolean THEN c.secret_data -> 'victim' END);
  END IF;
  RETURN v_card;
END;
$function$;

-- Contrôles communs aux actions de nuit.
CREATE FUNCTION public.werewolf_night_check_internal (
  p_status text, p_is_open boolean, p_phase text, p_is_alive boolean, p_my_role text, p_role text
)
  RETURNS void
  LANGUAGE plpgsql
  SET search_path TO 'public'
  AS $function$
BEGIN
  IF p_status <> 'active' OR NOT p_is_open OR p_phase <> 'night' THEN
    RAISE EXCEPTION 'Ce n’est pas la nuit.';
  END IF;
  IF NOT p_is_alive THEN
    RAISE EXCEPTION 'Les joueurs éliminés regardent la partie sans agir.';
  END IF;
  IF p_my_role IS DISTINCT FROM p_role THEN
    RAISE EXCEPTION 'Ton rôle ne permet pas cette action.';
  END IF;
END;
$function$;

-- Vote d'un loup pour la victime de la nuit ; modifiable tant que la victime n'est pas arrêtée.
CREATE FUNCTION public.werewolf_wolf_vote (p_round_id uuid, p_target_member_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.werewolf_context_internal(p_round_id);
  PERFORM public.werewolf_night_check_internal(c.status, c.is_open, c.phase, c.is_alive, c.role, 'werewolf');
  IF (c.secret_data ->> 'victim_locked')::boolean THEN
    RAISE EXCEPTION 'La meute a déjà choisi.';
  END IF;
  IF p_target_member_id IS NULL OR NOT (c.round_data -> 'alive') ? p_target_member_id::text
     OR c.secret_data -> 'roles' ->> p_target_member_id::text = 'werewolf' THEN
    RAISE EXCEPTION 'Choisis un joueur vivant qui n’est pas un loup.';
  END IF;
  UPDATE public.game_rounds
  SET secret_data = jsonb_set(secret_data, ARRAY['wolf_votes', c.member_id::text], to_jsonb(p_target_member_id::text))
  WHERE id = p_round_id;
  PERFORM public.werewolf_try_dawn_internal(p_round_id);
  PERFORM public.werewolf_touch_internal(p_round_id);
END;
$function$;

-- La voyante découvre le rôle d'un joueur, une fois par nuit.
CREATE FUNCTION public.werewolf_seer_look (p_round_id uuid, p_target_member_id uuid)
  RETURNS text
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_role text;
BEGIN
  SELECT * INTO c FROM public.werewolf_context_internal(p_round_id);
  PERFORM public.werewolf_night_check_internal(c.status, c.is_open, c.phase, c.is_alive, c.role, 'seer');
  IF (c.secret_data ->> 'seer_done')::boolean THEN
    RAISE EXCEPTION 'Tu as déjà examiné un joueur cette nuit.';
  END IF;
  IF p_target_member_id IS NULL OR p_target_member_id = c.member_id
     OR NOT (c.round_data -> 'alive') ? p_target_member_id::text THEN
    RAISE EXCEPTION 'Choisis un autre joueur vivant.';
  END IF;
  v_role := c.secret_data -> 'roles' ->> p_target_member_id::text;
  UPDATE public.game_rounds
  SET secret_data = secret_data || jsonb_build_object('seer_done', true,
    'seer_log', (secret_data -> 'seer_log') || jsonb_build_array(jsonb_build_object(
      'target', p_target_member_id, 'role', v_role, 'day', (round_data ->> 'day')::integer)))
  WHERE id = p_round_id;
  PERFORM public.werewolf_try_dawn_internal(p_round_id);
  PERFORM public.werewolf_touch_internal(p_round_id);
  RETURN v_role;
END;
$function$;

-- La sorcière, après le choix des loups : sauver la victime, empoisonner, ou rien.
CREATE FUNCTION public.werewolf_witch_act (p_round_id uuid, p_heal boolean, p_poison_member_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.werewolf_context_internal(p_round_id);
  PERFORM public.werewolf_night_check_internal(c.status, c.is_open, c.phase, c.is_alive, c.role, 'witch');
  IF (c.secret_data ->> 'witch_done')::boolean THEN
    RAISE EXCEPTION 'Tu as déjà joué cette nuit.';
  END IF;
  IF NOT (c.secret_data ->> 'victim_locked')::boolean THEN
    RAISE EXCEPTION 'Attends le choix des loups.';
  END IF;
  IF p_heal IS TRUE AND (NOT (c.secret_data -> 'potions' ->> 'heal')::boolean OR c.secret_data ->> 'victim' IS NULL) THEN
    RAISE EXCEPTION 'Ta potion de vie n’est plus disponible.';
  END IF;
  IF p_poison_member_id IS NOT NULL THEN
    IF NOT (c.secret_data -> 'potions' ->> 'poison')::boolean THEN
      RAISE EXCEPTION 'Ta potion de mort n’est plus disponible.';
    END IF;
    IF p_poison_member_id = c.member_id OR NOT (c.round_data -> 'alive') ? p_poison_member_id::text THEN
      RAISE EXCEPTION 'Choisis un autre joueur vivant.';
    END IF;
  END IF;

  UPDATE public.game_rounds
  SET secret_data = secret_data || jsonb_build_object(
    'witch_done', true,
    'healed', p_heal IS TRUE,
    'poisoned', p_poison_member_id,
    'potions', jsonb_build_object(
      'heal', (secret_data -> 'potions' ->> 'heal')::boolean AND p_heal IS NOT TRUE,
      'poison', (secret_data -> 'potions' ->> 'poison')::boolean AND p_poison_member_id IS NULL))
  WHERE id = p_round_id;
  PERFORM public.werewolf_try_dawn_internal(p_round_id);
  PERFORM public.werewolf_touch_internal(p_round_id);
END;
$function$;

-- Vote secret du village ; modifiable jusqu'au dépouillement.
CREATE FUNCTION public.werewolf_day_vote (p_round_id uuid, p_target_member_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_voted jsonb;
BEGIN
  SELECT * INTO c FROM public.werewolf_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'vote' THEN
    RAISE EXCEPTION 'Le vote n’est pas ouvert.';
  END IF;
  IF NOT c.is_alive THEN
    RAISE EXCEPTION 'Les joueurs éliminés regardent la partie sans agir.';
  END IF;
  IF p_target_member_id = c.member_id THEN
    RAISE EXCEPTION 'Tu ne peux pas voter pour toi-même.';
  END IF;
  IF p_target_member_id IS NULL OR NOT (c.round_data -> 'alive') ? p_target_member_id::text THEN
    RAISE EXCEPTION 'Choisis un autre joueur vivant.';
  END IF;

  SELECT jsonb_agg(DISTINCT id) INTO v_voted
  FROM jsonb_array_elements_text((c.round_data -> 'voted') || to_jsonb(c.member_id::text)) AS id;
  UPDATE public.game_rounds
  SET secret_data = jsonb_set(secret_data, ARRAY['day_votes', c.member_id::text], to_jsonb(p_target_member_id::text)),
      round_data = round_data || jsonb_build_object('voted', v_voted)
  WHERE id = p_round_id;
  PERFORM public.werewolf_try_close_internal(p_round_id);
  PERFORM public.werewolf_touch_internal(p_round_id);
END;
$function$;

-- L'hôte fait avancer la partie : lever le jour, ouvrir ou clore le vote.
CREATE FUNCTION public.advance_werewolf (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.werewolf_context_internal(p_round_id);
  IF NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut faire avancer la manche.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est pas active.';
  END IF;
  CASE c.phase
    WHEN 'night' THEN PERFORM public.werewolf_dawn_internal(p_round_id);
    WHEN 'day' THEN
      UPDATE public.game_rounds SET round_data = round_data || '{"phase": "vote", "voted": []}'::jsonb WHERE id = p_round_id;
    WHEN 'vote' THEN PERFORM public.werewolf_close_vote_internal(p_round_id);
    ELSE RAISE EXCEPTION 'Cette manche n’est pas active.';
  END CASE;
  PERFORM public.werewolf_touch_internal(p_round_id);
END;
$function$;

DO $block$
DECLARE
  f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.prepare_werewolf_internal(uuid,jsonb)', 'public.werewolf_alive_internal(jsonb,jsonb,text)',
    'public.werewolf_touch_internal(uuid)', 'public.werewolf_kill_internal(uuid,text,text)',
    'public.werewolf_check_end_internal(uuid)', 'public.werewolf_dawn_internal(uuid)',
    'public.werewolf_try_dawn_internal(uuid)', 'public.werewolf_close_vote_internal(uuid)',
    'public.werewolf_try_close_internal(uuid)', 'public.werewolf_context_internal(uuid)',
    'public.werewolf_night_check_internal(text,boolean,text,boolean,text,text)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;

  FOREACH f IN ARRAY ARRAY[
    'public.get_werewolf_card(uuid)', 'public.werewolf_wolf_vote(uuid,uuid)', 'public.werewolf_seer_look(uuid,uuid)',
    'public.werewolf_witch_act(uuid,boolean,uuid)', 'public.werewolf_day_vote(uuid,uuid)', 'public.advance_werewolf(uuid)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$block$;

COMMIT;
