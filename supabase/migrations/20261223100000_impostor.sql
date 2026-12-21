-- PYJAMA PARTY
-- Lot 2 : Imposter.
--
-- Chaque manche : le serveur tire un mot (bibliothèque de Devine le mot, dans la
-- langue et le niveau de la salle) et un ou plusieurs imposteurs. Les autres
-- joueurs voient le mot, les imposteurs non. Déroulé, dans `round_data.phase` :
--   clues → discussion → vote → last_chance (si un imposteur est désigné) → revealed
--
-- Secrets : le mot et la liste des imposteurs restent dans `secret_data`, jamais
-- lisible. Chacun lit sa propre carte par `get_impostor_card`. Les votes restent
-- cachés jusqu'à la révélation (politique existante de `game_votes`).

BEGIN;

INSERT INTO public.game_catalog (id, mode, min_players, max_players, max_rounds, sort_order)
VALUES ('impostor', 'phase_based', 3, 30, 30, 9);

CREATE OR REPLACE FUNCTION public.pick_content_internal (
  p_session_game_id uuid,
  p_content_type text DEFAULT NULL,
  p_levels text[] DEFAULT NULL,
  p_exclude uuid[] DEFAULT '{}'
)
  RETURNS public.game_content
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_game public.game_session_games;
  v_room public.rooms;
  v_used uuid[];
  v_content public.game_content;
BEGIN
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id;
  SELECT r.* INTO v_room
  FROM public.rooms r JOIN public.game_sessions s ON s.room_id = r.id
  WHERE s.id = v_game.session_id;

  IF p_levels IS NULL AND v_game.settings ? 'levels' THEN
    p_levels := ARRAY(SELECT jsonb_array_elements_text(v_game.settings -> 'levels'));
  END IF;

  SELECT COALESCE(array_agg(used.id), '{}') || p_exclude INTO v_used
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  CROSS JOIN LATERAL unnest(gr.used_content_ids) AS used(id)
  WHERE sg.session_id = v_game.session_id;

  SELECT gc.* INTO v_content
  FROM public.game_content gc
  -- Imposter pioche dans les mots de Devine le mot.
  WHERE gc.game_id = CASE v_game.game_id WHEN 'impostor' THEN 'word-guess' ELSE v_game.game_id END
    AND gc.is_active
    AND gc.approval_status = 'approved'
    AND ((gc.source = 'built_in' AND gc.language = v_room.language) OR gc.room_id = v_room.id)
    AND v_room.play_mode = ANY (gc.modes)
    AND (p_content_type IS NULL OR gc.content_type = p_content_type)
    AND CASE
      WHEN gc.content_type = 'melody' THEN true
      WHEN v_room.is_adult THEN gc.source = 'custom'
        OR (gc.is_adult AND (p_levels IS NULL OR gc.difficulty = ANY (p_levels)))
      ELSE NOT gc.is_adult AND (p_levels IS NULL OR gc.difficulty = ANY (p_levels))
    END
    -- Devine la chanson : sans réglage, seules les mélodies sont proposées.
    AND (gc.game_id <> 'music-quiz'
      OR COALESCE(v_game.settings -> 'sources', '["melody"]'::jsonb) ? COALESCE(gc.payload ->> 'region', gc.content_type))
  ORDER BY gc.id = ANY (v_used), gc.source = 'custom' DESC,
           random() * CASE WHEN cardinality(gc.modes) = 1 THEN 0.5 ELSE 1 END
  LIMIT 1;

  IF v_content.id IS NULL THEN
    RAISE EXCEPTION 'Aucun contenu disponible pour ce jeu.';
  END IF;
  RETURN v_content;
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

  -- Vérifie l'hôte, la session et l'absence de jeu en cours.
  PERFORM public.select_next_game(v_game.session_id, p_session_game_id);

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
  RETURN v_game;
END;
$function$;

-- Ordre de parole, imposteurs et parties publique et secrète d'une manche.
CREATE FUNCTION public.prepare_impostor_internal (
  p_room_id uuid, p_settings jsonb, p_payload jsonb, OUT public_data jsonb, OUT secret_data jsonb
)
  LANGUAGE plpgsql
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_order uuid[];
  v_count integer;
  v_impostors uuid[];
BEGIN
  SELECT array_agg(id ORDER BY random()) INTO v_order
  FROM public.room_members WHERE room_id = p_room_id AND status = 'active';
  IF COALESCE(cardinality(v_order), 0) < 3 THEN
    RAISE EXCEPTION 'Il faut au moins 3 joueurs pour Imposter.';
  END IF;

  -- Toujours moins d'imposteurs que de joueurs ordinaires.
  v_count := LEAST(
    COALESCE((p_settings ->> 'impostors')::integer, 1),
    CASE WHEN cardinality(v_order) < 6 THEN 1 WHEN cardinality(v_order) < 10 THEN 2 ELSE 3 END
  );
  SELECT array_agg(id) INTO v_impostors
  FROM (SELECT id FROM unnest(v_order) AS id ORDER BY random() LIMIT v_count) AS chosen;

  public_data := jsonb_build_object(
    'phase', 'clues', 'order', to_jsonb(v_order), 'turn', 0,
    'clue_rounds', COALESCE((p_settings ->> 'clue_rounds')::integer, 1),
    'clues', '[]'::jsonb, 'voted', '[]'::jsonb, 'impostor_count', v_count
  ) || CASE WHEN COALESCE((p_settings ->> 'show_category')::boolean, true)
       THEN jsonb_build_object('category', p_payload ->> 'category') ELSE '{}'::jsonb END;
  secret_data := jsonb_build_object('word', p_payload ->> 'text', 'impostors', to_jsonb(v_impostors));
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

-- Contexte d'une manche d'Imposter, verrouillée. Refuse les autres jeux.
CREATE FUNCTION public.impostor_context_internal (p_round_id uuid)
  RETURNS TABLE (
    member_id uuid, is_host boolean, status text, is_open boolean,
    round_data jsonb, secret_data jsonb, phase text, in_game boolean, is_impostor boolean
  )
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'impostor' THEN
    RAISE EXCEPTION 'Cette action est réservée à Imposter.';
  END IF;
  RETURN QUERY SELECT c.member_id, c.is_host, c.status, c.is_open, c.round_data, c.secret_data,
    c.round_data ->> 'phase',
    (c.round_data -> 'order') ? c.member_id::text,
    (c.secret_data -> 'impostors') ? c.member_id::text;
END;
$function$;

-- Ce que voit ce joueur : le mot, ou seulement qu'il est l'imposteur.
CREATE FUNCTION public.get_impostor_card (p_round_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF NOT c.in_game THEN
    RETURN jsonb_build_object('role', 'spectator');
  END IF;
  IF c.is_impostor THEN
    RETURN jsonb_build_object('role', 'impostor');
  END IF;
  RETURN jsonb_build_object('role', 'player', 'word', c.secret_data ->> 'word');
END;
$function$;

-- Fin de manche : tout devient lisible par get_round_results.
CREATE FUNCTION public.finish_impostor_internal (
  p_round_id uuid, p_outcome text, p_reason text, p_accused uuid, p_guess text
)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
BEGIN
  UPDATE public.game_rounds
  SET status = 'revealed', revealed_at = now(), finished_at = now(),
      round_data = round_data || jsonb_build_object(
        'phase', 'revealed', 'outcome', p_outcome, 'reason', p_reason, 'accused', p_accused),
      secret_data = secret_data || jsonb_build_object('guess', p_guess)
  WHERE id = p_round_id;
END;
$function$;

-- Tour suivant ; après le dernier indice, place à la discussion.
CREATE FUNCTION public.next_impostor_turn_internal (p_round_id uuid, p_round_data jsonb, p_clue jsonb)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_turn integer := (p_round_data ->> 'turn')::integer + 1;
  v_total integer := jsonb_array_length(p_round_data -> 'order') * (p_round_data ->> 'clue_rounds')::integer;
BEGIN
  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object(
    'turn', v_turn,
    'clues', (round_data -> 'clues') || jsonb_build_array(p_clue),
    'phase', CASE WHEN v_turn >= v_total THEN 'discussion' ELSE 'clues' END)
  WHERE id = p_round_id;
END;
$function$;

CREATE FUNCTION public.submit_impostor_clue (p_round_id uuid, p_text text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_text text := regexp_replace(trim(COALESCE(p_text, '')), '\s+', ' ', 'g');
  v_order jsonb;
  v_word text;
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'clues' THEN
    RAISE EXCEPTION 'Ce n’est plus le moment des indices.';
  END IF;
  v_order := c.round_data -> 'order';
  IF v_order ->> ((c.round_data ->> 'turn')::integer % jsonb_array_length(v_order)) <> c.member_id::text THEN
    RAISE EXCEPTION 'Ce n’est pas ton tour.';
  END IF;
  IF char_length(v_text) NOT BETWEEN 1 AND 40 THEN
    RAISE EXCEPTION 'Un indice contient de 1 à 40 caractères.';
  END IF;
  -- Contrôle épargné aux imposteurs : un refus leur apprendrait le mot.
  v_word := public.normalize_answer_internal(c.secret_data ->> 'word');
  IF NOT c.is_impostor AND v_word <> ''
     AND position(v_word IN public.normalize_answer_internal(v_text)) > 0 THEN
    RAISE EXCEPTION 'Ton indice contient le mot secret. Trouve une autre formulation.';
  END IF;

  PERFORM public.next_impostor_turn_internal(p_round_id, c.round_data,
    jsonb_build_object('member_id', c.member_id, 'text', v_text));
END;
$function$;

-- Dépouillement : un seul joueur en tête, sinon personne n'est désigné.
CREATE FUNCTION public.close_impostor_vote_internal (p_round_id uuid, p_secret jsonb)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_accused uuid;
BEGIN
  SELECT CASE WHEN count(*) FILTER (WHERE votes = top) = 1 THEN (array_agg(target ORDER BY votes DESC))[1] END
  INTO v_accused
  FROM (
    SELECT target_member_id AS target, count(*) AS votes, max(count(*)) OVER () AS top
    FROM public.game_votes WHERE round_id = p_round_id GROUP BY target_member_id
  ) AS tally;

  IF v_accused IS NOT NULL AND (p_secret -> 'impostors') ? v_accused::text THEN
    UPDATE public.game_rounds
    SET round_data = round_data || jsonb_build_object('phase', 'last_chance', 'accused', v_accused)
    WHERE id = p_round_id;
  ELSE
    PERFORM public.finish_impostor_internal(p_round_id, 'impostors',
      CASE WHEN v_accused IS NULL THEN 'no_majority' ELSE 'wrong_accusation' END, v_accused, NULL);
  END IF;
END;
$function$;

CREATE FUNCTION public.vote_impostor (p_round_id uuid, p_target_member_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_voted jsonb;
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'vote' THEN
    RAISE EXCEPTION 'Le vote n’est pas ouvert.';
  END IF;
  IF NOT c.in_game THEN
    RAISE EXCEPTION 'Tu regardes cette manche sans y jouer.';
  END IF;
  IF p_target_member_id = c.member_id THEN
    RAISE EXCEPTION 'Tu ne peux pas voter pour toi-même.';
  END IF;
  IF NOT (c.round_data -> 'order') ? p_target_member_id::text THEN
    RAISE EXCEPTION 'Le joueur choisi ne participe pas à cette manche.';
  END IF;

  INSERT INTO public.game_votes (round_id, voter_member_id, target_member_id)
  VALUES (p_round_id, c.member_id, p_target_member_id)
  ON CONFLICT (round_id, voter_member_id) DO UPDATE
  SET target_member_id = EXCLUDED.target_member_id, created_at = now();

  SELECT jsonb_agg(DISTINCT id) INTO v_voted
  FROM jsonb_array_elements_text((c.round_data -> 'voted') || to_jsonb(c.member_id::text)) AS id;
  UPDATE public.game_rounds SET round_data = round_data || jsonb_build_object('voted', v_voted)
  WHERE id = p_round_id;

  -- Tous les joueurs encore présents ont voté : dépouillement immédiat.
  IF NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements_text(c.round_data -> 'order') AS player(id)
    JOIN public.room_members rm ON rm.id = player.id::uuid AND rm.status = 'active'
    WHERE NOT v_voted ? player.id
  ) THEN
    PERFORM public.close_impostor_vote_internal(p_round_id, c.secret_data);
  END IF;
END;
$function$;

-- Dernière chance de l'imposteur désigné : deviner le mot.
CREATE FUNCTION public.guess_impostor_word (p_round_id uuid, p_text text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_text text := regexp_replace(trim(COALESCE(p_text, '')), '\s+', ' ', 'g');
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'last_chance' THEN
    RAISE EXCEPTION 'Ce n’est pas le moment de deviner le mot.';
  END IF;
  IF c.round_data ->> 'accused' <> c.member_id::text THEN
    RAISE EXCEPTION 'Seul l’imposteur démasqué peut deviner le mot.';
  END IF;
  IF char_length(v_text) NOT BETWEEN 1 AND 80 THEN
    RAISE EXCEPTION 'La réponse doit contenir entre 1 et 80 caractères.';
  END IF;

  IF public.normalize_answer_internal(v_text) = public.normalize_answer_internal(c.secret_data ->> 'word') THEN
    PERFORM public.finish_impostor_internal(p_round_id, 'impostors', 'word_guessed', c.member_id, v_text);
  ELSE
    PERFORM public.finish_impostor_internal(p_round_id, 'players', 'found', c.member_id, v_text);
  END IF;
END;
$function$;

-- L'hôte fait avancer la manche : passe le tour d'un absent, ouvre ou clôt le vote,
-- ou termine si l'imposteur démasqué ne répond pas.
CREATE FUNCTION public.advance_impostor (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_order jsonb;
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut faire avancer la manche.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est pas active.';
  END IF;

  CASE c.phase
    WHEN 'clues' THEN
      v_order := c.round_data -> 'order';
      PERFORM public.next_impostor_turn_internal(p_round_id, c.round_data, jsonb_build_object(
        'member_id', v_order ->> ((c.round_data ->> 'turn')::integer % jsonb_array_length(v_order)), 'skipped', true));
    WHEN 'discussion' THEN
      UPDATE public.game_rounds SET round_data = round_data || '{"phase": "vote"}'::jsonb WHERE id = p_round_id;
    WHEN 'vote' THEN
      PERFORM public.close_impostor_vote_internal(p_round_id, c.secret_data);
    WHEN 'last_chance' THEN
      PERFORM public.finish_impostor_internal(p_round_id, 'players', 'found', (c.round_data ->> 'accused')::uuid, NULL);
    ELSE
      RAISE EXCEPTION 'Cette manche n’est pas active.';
  END CASE;
END;
$function$;

DO $block$
DECLARE
  f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.prepare_impostor_internal(uuid,jsonb,jsonb)', 'public.impostor_context_internal(uuid)',
    'public.finish_impostor_internal(uuid,text,text,uuid,text)', 'public.next_impostor_turn_internal(uuid,jsonb,jsonb)',
    'public.close_impostor_vote_internal(uuid,jsonb)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;

  FOREACH f IN ARRAY ARRAY[
    'public.get_impostor_card(uuid)', 'public.submit_impostor_clue(uuid,text)', 'public.vote_impostor(uuid,uuid)',
    'public.guess_impostor_word(uuid,text)', 'public.advance_impostor(uuid)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$block$;

COMMIT;
