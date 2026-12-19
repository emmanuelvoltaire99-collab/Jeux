-- PYJAMA PARTY
-- Version adulte en trois niveaux (Piquant, Osé, Sans filtre), droit de passer
-- dans tous les jeux où l'on répond sur soi, et « Devine la chanson » avec des
-- titres camerounais, africains et internationaux à trouver par indices.
--
-- Niveaux adultes, rangés dans game_content.difficulty :
--   easy = Piquant, medium = Osé, hard = Sans filtre.
-- Catégorie et tags sont rangés dans game_content.payload.
-- Aucun contenu existant n'est supprimé ni désactivé.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Tirage
-- ---------------------------------------------------------------------------

-- Priorités : jamais vu, ajouté par la salle, puis hasard.
-- Salle adulte : uniquement du contenu adulte, aux niveaux choisis par l'hôte,
-- plus les ajouts des joueurs et les mélodies. Les contenus déjà vus reviennent
-- avant tout contenu tout public.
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
  WHERE gc.game_id = v_game.game_id
    AND gc.is_active
    AND gc.approval_status = 'approved'
    AND (gc.source = 'built_in' OR gc.room_id = v_room.id)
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

-- Prépare une chanson. Le premier indice est public tout de suite ; le titre et
-- les indices suivants restent secrets, seuls leurs horaires sont publics.
CREATE FUNCTION public.prepare_song_internal (
  p_payload jsonb, p_ends_at timestamptz, OUT public_data jsonb, OUT secret_data jsonb
)
  LANGUAGE plpgsql
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_title text := p_payload ->> 'title';
  v_hints jsonb;
  v_times jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_object('kind', kind, 'text', hint) ORDER BY progress),
         jsonb_agg(now() + (p_ends_at - now()) * progress ORDER BY progress)
  INTO v_hints, v_times
  FROM (VALUES
    (0.00::float8, 'clue', p_payload ->> 'clue'),
    (0.20, 'clue', 'Pays : ' || (p_payload ->> 'country')),
    (0.35, 'mask', regexp_replace(v_title, '[^ ’''-]', '_', 'g')),
    (0.50, 'clue', 'Année de sortie : ' || (p_payload ->> 'year')),
    (0.65, 'clue', 'Artiste : ' || (p_payload ->> 'artist')),
    (0.80, 'mask', (
      SELECT string_agg(CASE WHEN position % 2 = 1 OR letter IN (' ', '’', '''', '-') THEN letter ELSE '_' END, '' ORDER BY position)
      FROM regexp_split_to_table(v_title, '') WITH ORDINALITY AS letters(letter, position)
    ))
  ) AS plan(progress, kind, hint)
  WHERE hint IS NOT NULL;

  public_data := jsonb_build_object(
    'hints', jsonb_build_array(v_hints -> 0), 'hint_times', v_times, 'ends_at', p_ends_at, 'solved_by', '[]'::jsonb);
  secret_data := jsonb_build_object('title', v_title, 'artist', p_payload ->> 'artist', 'hints', v_hints);
END;
$function$;

-- ---------------------------------------------------------------------------
-- 2. Réglages et manches
-- ---------------------------------------------------------------------------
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

  IF p_round_count IS NULL OR p_round_count NOT BETWEEN 1 AND 5 THEN
    RAISE EXCEPTION 'Le nombre de manches doit être compris entre 1 et 5.';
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

  IF v_game.game_id IN ('never-have-i-ever', 'most-likely', 'best-friends-quiz', 'word-guess', 'music-quiz') THEN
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
          v_content.payload, now() + make_interval(secs => (v_game.settings ->> 'duration')::integer)) AS song;
      ELSE
        v_secret := jsonb_build_object('title', v_content.payload ->> 'title', 'artist', v_content.payload ->> 'artist');
        v_public := jsonb_build_object('melody', v_content.payload ->> 'melody', 'tempo', v_content.payload -> 'tempo');
      END IF;
    WHEN 'lucky-wheel' THEN
      v_public := jsonb_build_object(
        'categories', v_game.settings -> 'categories', 'spins', 0,
        'respins_left', COALESCE((v_game.settings ->> 'max_respins')::integer, 0));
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

CREATE OR REPLACE FUNCTION public.spin_wheel (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_last text;
  v_respins integer;
  v_category text;
  v_content public.game_content;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'lucky-wheel' THEN
    RAISE EXCEPTION 'Ce jeu n’utilise pas la roue.';
  END IF;
  IF NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le joueur désigné peut lancer la roue.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;
  IF c.round_data ? 'passed' THEN
    RAISE EXCEPTION 'Tu as passé ton tour.';
  END IF;

  -- Après un premier résultat, chaque nouveau lancer consomme une relance.
  v_respins := COALESCE((c.round_data ->> 'respins_left')::integer, 0);
  IF c.round_data ? 'category' THEN
    IF v_respins < 1 THEN
      RAISE EXCEPTION 'La roue a déjà été lancée.';
    END IF;
    v_respins := v_respins - 1;
  END IF;

  SELECT round_data ->> 'category' INTO v_last
  FROM public.game_rounds
  WHERE session_game_id = c.session_game_id AND round_data ? 'category'
  ORDER BY round_number DESC LIMIT 1;

  -- Jamais deux fois de suite la même catégorie, sauf s'il n'en reste qu'une.
  SELECT category INTO v_category
  FROM jsonb_array_elements_text(c.settings -> 'categories') AS category
  ORDER BY category IS NOT DISTINCT FROM v_last, random()
  LIMIT 1;

  v_content := public.pick_content_internal(c.session_game_id, v_category);
  UPDATE public.game_rounds
  SET content_id = v_content.id,
      used_content_ids = used_content_ids || v_content.id,
      round_data = round_data || jsonb_build_object(
        'category', v_category,
        'text', public.name_player_internal(v_content.payload ->> 'text', c.room_id, c.member_id),
        'spins', COALESCE((c.round_data ->> 'spins')::integer, 0) + 1,
        'respins_left', v_respins, 'level', CASE WHEN v_content.is_adult THEN v_content.difficulty END, 'responses', '{}'::jsonb)
  WHERE id = p_round_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.draw_truth_or_dare (p_round_id uuid, p_choice text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_left integer;
  v_content public.game_content;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'truth-or-dare' OR NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le joueur désigné peut choisir.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open OR c.round_data ? 'passed' THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;
  IF COALESCE(p_choice, '') NOT IN ('truth', 'dare') THEN
    RAISE EXCEPTION 'Choisis Action ou Vérité.';
  END IF;

  v_left := (c.round_data ->> 'replacements_left')::integer;
  IF c.round_data ? 'choice' THEN
    IF c.round_data ->> 'choice' <> p_choice THEN
      RAISE EXCEPTION 'Ton choix est déjà fait.';
    END IF;
    IF v_left < 1 THEN
      RAISE EXCEPTION 'Tu as utilisé tous tes remplacements.';
    END IF;
    v_left := v_left - 1;
  END IF;

  v_content := public.pick_content_internal(c.session_game_id, p_choice);
  UPDATE public.game_rounds
  SET content_id = v_content.id,
      used_content_ids = used_content_ids || v_content.id,
      round_data = round_data || jsonb_build_object(
        'choice', p_choice, 'replacements_left', v_left, 'responses', '{}'::jsonb,
        'level', CASE WHEN v_content.is_adult THEN v_content.difficulty END,
        'text', public.name_player_internal(v_content.payload ->> 'text', c.room_id, c.member_id))
  WHERE id = p_round_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.pass_word (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_content public.game_content;
  v_word record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'word-guess' OR NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le présentateur peut passer le mot.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;
  IF (c.round_data ->> 'passes_left')::integer < 1 THEN
    RAISE EXCEPTION 'Tu ne peux plus passer de mot.';
  END IF;

  v_content := public.pick_content_internal(c.session_game_id);
  -- Les indices du nouveau mot se répartissent sur le temps restant.
  v_word := public.prepare_word_internal(v_content.payload, GREATEST((c.round_data ->> 'ends_at')::timestamptz, now()));
  DELETE FROM public.game_answers WHERE round_id = p_round_id;
  UPDATE public.game_rounds
  SET content_id = v_content.id,
      used_content_ids = used_content_ids || v_content.id,
      secret_data = v_word.secret_data,
      round_data = round_data || v_word.public_data || jsonb_build_object(
        'passes_left', (c.round_data ->> 'passes_left')::integer - 1,
        'level', CASE WHEN v_content.is_adult THEN v_content.difficulty END,
        'answered', '[]'::jsonb, 'solved_by', '[]'::jsonb)
  WHERE id = p_round_id;
END;
$function$;

-- Publie les indices dont l'heure est passée, pour un mot ou une chanson.
CREATE OR REPLACE FUNCTION public.reveal_word_hint (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_due integer;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id NOT IN ('word-guess', 'music-quiz') OR c.status <> 'active' OR NOT c.is_open THEN
    RETURN;
  END IF;

  SELECT count(*) INTO v_due
  FROM jsonb_array_elements_text(COALESCE(c.round_data -> 'hint_times', '[]'::jsonb)) AS due(at)
  WHERE due.at::timestamptz <= now();
  IF v_due <= jsonb_array_length(COALESCE(c.round_data -> 'hints', '[]'::jsonb)) THEN
    RETURN;
  END IF;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('hints', (
    SELECT jsonb_agg(hint ORDER BY position)
    FROM jsonb_array_elements(c.secret_data -> 'hints') WITH ORDINALITY AS hints(hint, position)
    WHERE position <= v_due
  ))
  WHERE id = p_round_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Réponses et droit de passer
--    round_data.passed_by liste qui a passé. Répondre ensuite annule ce choix.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.record_participation_internal (p_round_id uuid, p_auto_reveal boolean)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_answered jsonb;
  v_passed jsonb;
  v_is_complete boolean;
BEGIN
  SELECT COALESCE(jsonb_agg(member_id), '[]'::jsonb) INTO v_answered
  FROM (
    SELECT member_id FROM public.game_answers WHERE round_id = p_round_id
    UNION
    SELECT voter_member_id FROM public.game_votes WHERE round_id = p_round_id
  ) AS participants;

  SELECT COALESCE(jsonb_agg(passed.member_id), '[]'::jsonb) INTO v_passed
  FROM public.game_rounds gr
  CROSS JOIN LATERAL jsonb_array_elements_text(COALESCE(gr.round_data -> 'passed_by', '[]'::jsonb)) AS passed(member_id)
  WHERE gr.id = p_round_id AND NOT v_answered ? passed.member_id;
  v_answered := v_answered || v_passed;

  SELECT NOT EXISTS (
    SELECT 1
    FROM public.game_rounds gr
    JOIN public.game_session_games sg ON sg.id = gr.session_game_id
    JOIN public.game_sessions s ON s.id = sg.session_id
    JOIN public.room_members rm ON rm.room_id = s.room_id AND rm.status = 'active'
    WHERE gr.id = p_round_id AND NOT v_answered ? rm.id::text
  ) INTO v_is_complete;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('answered', v_answered, 'passed_by', v_passed)
  WHERE id = p_round_id;

  IF p_auto_reveal AND v_is_complete THEN
    UPDATE public.game_rounds
    SET status = 'revealed', locked_at = now(), revealed_at = now(), finished_at = now()
    WHERE id = p_round_id;
  END IF;
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_answer (
  p_round_id    uuid,
  p_answer_text text  DEFAULT NULL::text,
  p_answer_data jsonb DEFAULT '{}'::jsonb
)
  RETURNS public.game_answers
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_text text := NULLIF(left(trim(COALESCE(p_answer_text, '')), 120), '');
  v_data jsonb := '{}'::jsonb;
  v_solved jsonb;
  v_expected text;
  v_answer public.game_answers;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);

  IF c.status <> 'active' OR NOT c.is_open
     OR now() > (c.round_data ->> 'ends_at')::timestamptz + interval '2 seconds' THEN
    RAISE EXCEPTION 'Cette manche n’accepte plus de réponses.';
  END IF;
  IF c.game_id IN ('most-likely', 'lucky-wheel', 'truth-or-dare') THEN
    RAISE EXCEPTION 'Ce jeu n’utilise pas de réponse écrite.';
  END IF;
  IF c.game_id IN ('photo-mystery', 'word-guess') AND c.is_player THEN
    RAISE EXCEPTION 'Le joueur désigné ne peut pas deviner son propre contenu.';
  END IF;

  IF c.game_id = 'never-have-i-ever' THEN
    IF COALESCE(p_answer_data ->> 'choice', '') NOT IN ('done', 'never') THEN
      RAISE EXCEPTION 'Choisis l’une des deux réponses.';
    END IF;
    v_text := NULL;
    v_data := jsonb_build_object('choice', p_answer_data ->> 'choice');
  ELSIF v_text IS NULL THEN
    RAISE EXCEPTION 'La réponse ne peut pas être vide.';
  END IF;

  INSERT INTO public.game_answers (round_id, member_id, answer_text, answer_data)
  VALUES (p_round_id, c.member_id, v_text, v_data)
  ON CONFLICT (round_id, member_id) DO UPDATE
  SET answer_text = EXCLUDED.answer_text, answer_data = EXCLUDED.answer_data, updated_at = now()
  RETURNING * INTO v_answer;

  -- Devine le mot et la chanson : annonce qui a trouvé, sans dévoiler la réponse.
  IF c.game_id IN ('word-guess', 'music-quiz') THEN
    v_expected := public.normalize_answer_internal(COALESCE(c.secret_data ->> 'word', c.secret_data ->> 'title'));
    SELECT COALESCE(jsonb_agg(member_id), '[]'::jsonb) INTO v_solved
    FROM public.game_answers
    WHERE round_id = p_round_id
      AND CASE
        -- « Coller la petite, de Franko » compte aussi.
        WHEN c.game_id = 'music-quiz' AND length(v_expected) >= 4
          THEN position(v_expected IN public.normalize_answer_internal(answer_text)) > 0
        ELSE public.normalize_answer_internal(answer_text) = v_expected
      END;
    UPDATE public.game_rounds
    SET round_data = round_data || jsonb_build_object('solved_by', v_solved)
    WHERE id = p_round_id;
  END IF;

  PERFORM public.record_participation_internal(p_round_id, c.game_id = 'never-have-i-ever');
  RETURN v_answer;
END;
$function$;

-- Ne pas répondre, sans pénalité ni justification. La réponse ou le vote déjà
-- envoyé est effacé. Si la personne ciblée passe, la manche s'arrête là.
CREATE FUNCTION public.pass_answer (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id NOT IN ('never-have-i-ever', 'most-likely', 'best-friends-quiz') THEN
    RAISE EXCEPTION 'Ce jeu ne demande pas de réponse personnelle.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;

  DELETE FROM public.game_answers WHERE round_id = p_round_id AND member_id = c.member_id;
  DELETE FROM public.game_votes WHERE round_id = p_round_id AND voter_member_id = c.member_id;
  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('passed_by',
        (COALESCE(round_data -> 'passed_by', '[]'::jsonb) - c.member_id::text) || to_jsonb(c.member_id))
  WHERE id = p_round_id;

  IF c.game_id = 'best-friends-quiz' AND c.is_player THEN
    UPDATE public.game_rounds SET status = 'skipped', finished_at = now() WHERE id = p_round_id;
    RETURN;
  END IF;
  PERFORM public.record_participation_internal(p_round_id, c.game_id <> 'best-friends-quiz');
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Droits d'exécution
-- ---------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.prepare_song_internal(jsonb, timestamptz) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.pass_answer(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.pass_answer(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 5. Bibliothèque : niveau des contenus adultes existants
--    Tout est « Piquant », sauf les textes ci-dessous.
-- ---------------------------------------------------------------------------
UPDATE public.game_content
SET difficulty = 'easy', updated_at = now()
WHERE source = 'built_in' AND is_adult;

UPDATE public.game_content gc
SET difficulty = library.difficulty
FROM (VALUES
  ('medium', 'Lumière allumée ou éteinte ?'),
  ('medium', 'Où rêverais-tu de passer une nuit torride ?'),
  ('medium', 'Écris le message le plus torride possible sans un seul mot osé.'),
  ('medium', 'Toi et {joueur}, inventez chacun un fantasme complètement absurde.'),
  ('medium', 'Chacun invente un titre de roman érotique.'),
  ('medium', 'Inventez une histoire coquine : chacun ajoute une phrase.'),
  ('medium', 'Lis un texto ordinaire comme dans un film érotique.'),
  ('medium', 'Quel personnage de fiction te fait fantasmer ?'),
  ('medium', 'Quelle partie du corps regardes-tu en premier ?'),
  ('medium', 'Qui oserait un strip-tease pour un pari ?'),
  ('medium', 'Qui a le tiroir secret le mieux rempli ?'),
  ('medium', 'Qui cache le mieux ses fantasmes ?'),
  ('medium', 'Je n’ai jamais envoyé une photo très suggestive de moi.'),
  ('medium', 'Je n’ai jamais envoyé un message torride à la mauvaise personne.'),
  ('medium', 'Je n’ai jamais eu une aventure d’un soir.'),
  ('medium', 'Je n’ai jamais recouché avec un ex.'),
  ('medium', 'Je n’ai jamais failli me faire surprendre dans un moment intime.'),
  ('medium', 'Je n’ai jamais oublié le prénom de la personne à mon réveil.'),
  ('medium', 'Avoue un fantasme en trois mots, et laisse les autres imaginer la suite.'),
  ('medium', 'Raconte une nuit torride uniquement avec des emojis.'),
  ('medium', 'Invente le titre du film coquin inspiré de ta vie.'),
  ('medium', 'Qu’aimerais-tu oser au lit sans l’avoir jamais demandé ?'),
  ('medium', 'Quelle est ta plus grande gêne dans un moment intime ?'),
  ('medium', 'Quel est ton fantasme le plus avouable ?'),
  ('medium', 'Strip-tease'),
  ('medium', 'Menottes'),
  ('medium', 'Kamasutra'),
  ('medium', 'Aphrodisiaque'),
  ('medium', 'Préservatif'),
  ('hard', 'Je n’ai jamais simulé.'),
  ('hard', 'Orgasme')
) AS library(difficulty, text)
WHERE gc.source = 'built_in' AND gc.is_adult AND gc.payload ->> 'text' = library.text;

-- ---------------------------------------------------------------------------
-- 6. Bibliothèque : nouveaux contenus adultes
--    mode : « both », « in_person » ou « online ».
--    {joueur} est remplacé par un autre participant.
-- ---------------------------------------------------------------------------
INSERT INTO public.game_content (game_id, content_type, difficulty, modes, is_adult, payload)
SELECT game_id, content_type, difficulty,
       CASE mode WHEN 'both' THEN ARRAY['in_person', 'online'] ELSE ARRAY[mode] END, true,
       jsonb_build_object('text', text, 'category', category, 'tags', to_jsonb(tags))
FROM (VALUES
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Je n’ai jamais stalké le nouveau partenaire de mon ex.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'secrets', ARRAY[]::text[], 'Je n’ai jamais dit « je t’aime » sans le penser.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Je n’ai jamais eu un faible pour le partenaire d’un ami.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'secrets', ARRAY['humour']::text[], 'Je n’ai jamais enregistré quelqu’un sous un faux nom dans mon téléphone.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Je n’ai jamais quitté quelqu’un en ayant déjà la suite prévue.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Je n’ai jamais fouillé le téléphone de mon partenaire.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Je n’ai jamais dragué quelqu’un uniquement pour rendre jaloux.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Je n’ai jamais créé un faux compte pour surveiller quelqu’un.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'secrets', ARRAY['humour']::text[], 'Je n’ai jamais ghosté quelqu’un que je risquais de recroiser le lendemain.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Je n’ai jamais menti sur mon âge ou mon métier pour plaire à quelqu’un.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Je n’ai jamais eu un coup de cœur pour quelqu’un de marié.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Je n’ai jamais pleuré devant les photos d’un ex.'),
  ('never-have-i-ever', 'prompt', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Je n’ai jamais relu dix fois un message avant de l’envoyer à quelqu’un qui me plaît.'),
  ('never-have-i-ever', 'prompt', 'easy', 'in_person', 'attirance', ARRAY[]::text[], 'Je n’ai jamais choisi ma tenue en pensant à quelqu’un de cette pièce.'),
  ('never-have-i-ever', 'prompt', 'easy', 'online', 'secrets', ARRAY[]::text[], 'Je n’ai jamais supprimé une conversation avant que mon partenaire tombe dessus.'),
  ('never-have-i-ever', 'prompt', 'easy', 'online', 'séduction', ARRAY['humour']::text[], 'Je n’ai jamais « liké » par erreur une vieille photo de quelqu’un que j’espionnais.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais couché avec quelqu’un dont je ne supportais pas la personnalité.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais fait l’amour ailleurs que dans une chambre, au risque d’être surpris.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais utilisé un sextoy à deux.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'secrets', ARRAY[]::text[], 'Je n’ai jamais gardé une relation secrète pendant plus d’un mois.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Je n’ai jamais annulé un engagement important pour rester au lit avec quelqu’un.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais fait l’amour dans une voiture.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais fait l’amour sous la douche.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Je n’ai jamais eu un rêve érotique avec quelqu’un que je connais bien.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Je n’ai jamais ri au pire moment, au lit.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Je n’ai jamais fantasmé sur un professeur de sport, un médecin ou un patron.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Je n’ai jamais porté de sous-vêtements sexy en espérant que quelqu’un les voie.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'secrets', ARRAY['humour']::text[], 'Je n’ai jamais quitté un lit au petit matin sans faire de bruit.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais parlé cru à quelqu’un au lit.'),
  ('never-have-i-ever', 'prompt', 'medium', 'both', 'attirance', ARRAY[]::text[], 'Je n’ai jamais couché avec un ami en jurant que ça ne changerait rien.'),
  ('never-have-i-ever', 'prompt', 'medium', 'in_person', 'séduction', ARRAY[]::text[], 'Je n’ai jamais eu envie d’embrasser quelqu’un pendant une soirée comme celle-ci.'),
  ('never-have-i-ever', 'prompt', 'medium', 'online', 'séduction', ARRAY[]::text[], 'Je n’ai jamais fait monter la température toute une nuit par messages.'),
  ('never-have-i-ever', 'prompt', 'medium', 'online', 'séduction', ARRAY[]::text[], 'Je n’ai jamais eu un appel très chaud avec quelqu’un à distance.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais fait un plan à trois.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais couché avec deux personnes différentes en moins de 24 heures.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Je n’ai jamais crié le mauvais prénom.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais testé le bondage.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'attirance', ARRAY[]::text[], 'Je n’ai jamais eu envie de coucher avec quelqu’un qui joue ce soir.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais couché avec quelqu’un en pensant à une autre personne du début à la fin.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Je n’ai jamais eu envie d’aller dans un club libertin.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais filmé mes ébats, avec l’accord de tout le monde.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais aimé donner ou recevoir une fessée.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Je n’ai jamais cassé un lit, ou un meuble, en pleine action.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Je n’ai jamais eu envie d’essayer avec un sexe qui ne m’attire pas d’habitude.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais joué un rôle au lit, costume compris.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Je n’ai jamais été interrompu par un voisin venu se plaindre du bruit.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'secrets', ARRAY[]::text[], 'Je n’ai jamais couché avec l’ex d’un ami.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais eu un orgasme assez bruyant pour réveiller quelqu’un.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais regardé un film X avec quelqu’un.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Je n’ai jamais fait durer une nuit jusqu’à ne plus pouvoir marcher droit.'),
  ('most-likely', 'prompt', 'easy', 'both', 'secrets', ARRAY['humour']::text[], 'Qui dit « c’est juste un ami » alors que personne n’y croit ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Qui a encore des photos de son ex bien cachées ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Qui tomberait amoureux après une seule nuit ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Qui a déjà deux rendez-vous prévus le même week-end ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'jalousie', ARRAY['humour']::text[], 'Qui ferait une scène de jalousie pour un simple « j’aime » ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Qui mènerait l’enquête digne d’un détective sur son partenaire ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Qui obtient un numéro de téléphone le plus vite ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Qui retournerait avec son ex pour la cinquième fois ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'secrets', ARRAY[]::text[], 'Qui cache une relation au groupe en ce moment ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Qui flirte sans s’en rendre compte ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Qui utiliserait ses larmes pour obtenir un rendez-vous ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Qui craque toujours pour la mauvaise personne ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'secrets', ARRAY['humour']::text[], 'Qui répond « je suis en route » depuis le lit de quelqu’un ?'),
  ('most-likely', 'prompt', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Qui supporterait le moins de croiser son ex bien accompagné ?'),
  ('most-likely', 'prompt', 'easy', 'in_person', 'attirance', ARRAY[]::text[], 'Qui a déjà échangé un regard de trop ce soir ?'),
  ('most-likely', 'prompt', 'easy', 'online', 'séduction', ARRAY['humour']::text[], 'Qui a le plus de conversations archivées à cacher ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'secrets', ARRAY['humour']::text[], 'Qui a l’historique de navigation le plus compromettant ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Qui réveille les voisins ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Qui donne les meilleurs conseils au lit sans les appliquer ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Qui coucherait le premier soir, et l’assumerait fièrement au petit-déjeuner ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Qui transformerait un massage innocent en tout autre chose ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Qui a déjà pensé à un scénario très précis avec un collègue ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Qui prend toujours les commandes au lit ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Qui s’endort juste après, sans un mot ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Qui craquerait pour un uniforme ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Qui porte la plus belle lingerie sous des vêtements très sages ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Qui mettrait une liste de lecture spéciale et la couperait au mauvais moment ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Qui oserait le faire dans un lieu public ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Qui embrasse le mieux, d’après sa réputation ou son assurance ?'),
  ('most-likely', 'prompt', 'medium', 'both', 'secrets', ARRAY[]::text[], 'Qui a eu une aventure dont personne ici n’est au courant ?'),
  ('most-likely', 'prompt', 'medium', 'in_person', 'séduction', ARRAY[]::text[], 'Qui ferait monter la température rien qu’en dansant ?'),
  ('most-likely', 'prompt', 'medium', 'online', 'séduction', ARRAY[]::text[], 'Qui envoie les messages les plus brûlants après minuit ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui proposerait un plan à trois avec le plus grand naturel ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Qui a le fantasme qui choquerait tout le groupe ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui tiendrait le moins longtemps sans sexe ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Qui a déjà simulé avec un talent digne d’un César ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'groupe', ARRAY[]::text[], 'Qui aurait le plus de succès dans un club libertin ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Qui tient une liste de ses conquêtes, avec des notes ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui est le plus doué avec sa langue, et pas seulement pour parler ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui possède le plus de sextoys ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui aime les mots les plus crus au lit ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Qui aimerait se faire attacher ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Qui aimerait regarder plutôt que participer ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Qui ferait une pause en pleine action pour répondre au téléphone ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui recommencerait trois fois dans la même nuit ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Qui donnerait une note à son partenaire juste après ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'groupe', ARRAY[]::text[], 'Qui passerait la nuit avec quelqu’un de ce groupe sans hésiter ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui coucherait avec son ex ce soir si le téléphone sonnait ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qui a testé le plus de positions ?'),
  ('most-likely', 'prompt', 'hard', 'both', 'fantasmes', ARRAY['humour']::text[], 'Qui tournerait dans un film X sous un pseudonyme ridicule ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Quel défaut pardonnes-tu toujours à quelqu’un de très beau ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Combien de temps attends-tu avant de répondre à quelqu’un qui te plaît ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Quel comportement te rend immédiatement jaloux ou jalouse ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'dilemme', ARRAY[]::text[], 'Infidélité : tu pardonnes, tu pars ou tu te venges ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Avec quel ex accepterais-tu de dîner demain ? Un surnom suffit.'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Quel mensonge dis-tu le plus souvent en début de relation ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Barbe, parfum, voix ou sourire : qu’est-ce qui t’achève ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'secrets', ARRAY[]::text[], 'Sur combien de personnes as-tu craqué cette année ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Quel est le vrai motif de ta dernière rupture ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Quel est ton lieu idéal pour un rendez-vous qui finit tard ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Que ferais-tu si tu trouvais un message suspect : en parler, enquêter ou te taire ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Quel métier trouves-tu le plus sexy ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'dilemme', ARRAY[]::text[], 'Argent, beauté ou humour : lequel abandonnes-tu chez un partenaire ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'secrets', ARRAY[]::text[], 'Qu’est-ce que ton partenaire ne doit jamais voir dans ton téléphone ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Qui fait le premier pas : toi, l’autre ou l’alcool ?'),
  ('best-friends-quiz', 'prompt', 'easy', 'both', 'ex', ARRAY[]::text[], 'Quelle note sur dix donnes-tu à ton dernier ex ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Matin, sieste ou nuit : quand as-tu le plus envie ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Quel endroit de ton corps te fait craquer quand on l’embrasse ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Au lit, plutôt dominer, te laisser faire ou alterner ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Quel scénario de jeu de rôle te tenterait le plus ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Quel est le détail qui te coupe l’envie en une seconde ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Quel lieu interdit te fait fantasmer ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Quelle pièce de lingerie ou quel sous-vêtement te fait le plus d’effet ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Longs préliminaires ou passage direct à l’action ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Lit, douche, cuisine ou voiture : ton endroit favori ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Que fais-tu juste après : câlin, douche, sommeil ou frigo ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Quel accessoire accepterais-tu d’essayer ce mois-ci ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Quelle est la durée idéale, préliminaires compris ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Quel geste simple suffit à te faire monter en température ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Musique, silence ou bruit des voisins ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'secrets', ARRAY[]::text[], 'Au bout de combien de rendez-vous passes-tu au lit ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Quel est le rêve érotique qui revient le plus souvent ?'),
  ('best-friends-quiz', 'prompt', 'medium', 'both', 'au lit', ARRAY[]::text[], 'De quoi es-tu le plus fier ou la plus fière au lit ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Quelle est ta position préférée ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Combien de fois par semaine, dans ta vie idéale ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Quelle pratique refuses-tu catégoriquement ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Que préfères-tu entendre : des mots doux, des mots crus ou le silence ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'dilemme', ARRAY[]::text[], 'Sexe génial sans amour, ou grand amour sans étincelle au lit ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Plan à trois : jamais, peut-être ou quand tu veux ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Plutôt donner ou recevoir ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Quelle est ta plus longue période sans sexe depuis tes dix-huit ans ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'À quelle fréquence regardes-tu du contenu pour adultes ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Quelle est la chose la plus osée que tu aies faite avec quelqu’un ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Attacher, être attaché ou surtout pas ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Combien de fois as-tu déjà simulé : jamais, parfois ou souvent ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Quel sextoy emporterais-tu sur une île déserte ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qu’est-ce qui te fait jouir à coup sûr ? Un mot suffit.'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'fantasmes', ARRAY[]::text[], 'Être regardé, regarder ou fermer la porte à clé ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Quel mot cru te fait le plus d’effet ?'),
  ('best-friends-quiz', 'prompt', 'hard', 'both', 'dilemme', ARRAY[]::text[], 'Un partenaire fou de sexe ou un partenaire qui n’y pense jamais ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Quel est le dernier mensonge que tu as dit à quelqu’un qui te plaisait ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'As-tu déjà fouillé le téléphone d’un partenaire, et qu’as-tu trouvé ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Qui, dans ce groupe, te rendrait jaloux ou jalouse en arrivant à ton bras ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'ex', ARRAY[]::text[], 'Quel message rêves-tu encore d’envoyer à ton ex ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'secrets', ARRAY[]::text[], 'As-tu déjà été l’autre personne dans une histoire, sans le savoir ou en le sachant ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'attirance', ARRAY[]::text[], 'Quelle personne de ce groupe aurais-tu pu aimer dans une autre vie ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'secrets', ARRAY[]::text[], 'Quelle est la pire chose que tu aies faite par jalousie ?'),
  ('truth-or-dare', 'truth', 'easy', 'both', 'ex', ARRAY[]::text[], 'Pour quelle raison honteuse as-tu déjà quitté quelqu’un ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'fantasmes', ARRAY['confidence']::text[], 'Quel fantasme n’as-tu jamais avoué à un partenaire, par peur de sa réaction ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'au lit', ARRAY['confidence']::text[], 'Qu’est-ce qu’on t’a déjà fait au lit que tu voudrais revivre ce soir ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'au lit', ARRAY['confidence']::text[], 'As-tu déjà pensé à quelqu’un d’autre en plein acte ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Quel est l’endroit le plus risqué où tu as fait l’amour ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Raconte ton dernier rêve érotique, sans donner de nom.'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Qu’est-ce que tu portes quand tu sais que la nuit sera longue ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Quelle remarque entendue au lit n’as-tu jamais digérée ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Quelle est la situation la plus gênante qui t’ait excité ?'),
  ('truth-or-dare', 'truth', 'medium', 'both', 'secrets', ARRAY[]::text[], 'As-tu déjà couché avec quelqu’un pour les mauvaises raisons ? Lesquelles ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Quelle est la chose la plus crue que tu aimes entendre au lit ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Raconte ton pire fiasco sexuel, du début à la fin.'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'attirance', ARRAY['confidence']::text[], 'Avec qui, dans ce groupe, passerais-tu la nuit si personne ne devait jamais le savoir ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Quelle pratique as-tu essayée et ne referas jamais ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Quelle pratique as-tu découverte et ne veux plus arrêter ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'À quoi penses-tu quand tu te fais plaisir ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Combien de partenaires as-tu eus, sans arrondir dans le sens qui t’arrange ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'fantasmes', ARRAY['confidence']::text[], 'Plan à trois avec deux personnes de ce groupe : tu refuses, tu négocies ou tu choisis ?'),
  ('truth-or-dare', 'truth', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Qu’est-ce qui te fait perdre le contrôle à chaque fois ?'),
  ('truth-or-dare', 'dare', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Drague {joueur} en te faisant passer pour son pire ex.'),
  ('truth-or-dare', 'dare', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Présente ta bande-annonce d’amant ou d’amante, façon cinéma.'),
  ('truth-or-dare', 'dare', 'easy', 'both', 'jalousie', ARRAY['humour']::text[], 'Fais une scène de jalousie à {joueur} parce qu’il reste une seule part de pizza.'),
  ('truth-or-dare', 'dare', 'easy', 'both', 'ex', ARRAY['humour']::text[], 'Compose l’annonce de vente de ton dernier ex : état, défauts, prix.'),
  ('truth-or-dare', 'dare', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Donne trois raisons de sortir avec toi, et une raison de fuir.'),
  ('truth-or-dare', 'dare', 'easy', 'in_person', 'séduction', ARRAY['humour']::text[], 'Demande le numéro de {joueur} comme si vous veniez de vous rencontrer.'),
  ('truth-or-dare', 'dare', 'easy', 'in_person', 'jalousie', ARRAY['humour']::text[], 'Joue la personne qui découvre un cheveu suspect sur la veste de {joueur}.'),
  ('truth-or-dare', 'dare', 'easy', 'online', 'séduction', ARRAY['humour']::text[], 'Écris le premier message que tu enverrais à {joueur} sur une application de rencontre.'),
  ('truth-or-dare', 'dare', 'easy', 'online', 'ex', ARRAY['humour']::text[], 'Écris le message d’excuses que ton ex aurait dû t’envoyer.'),
  ('truth-or-dare', 'dare', 'medium', 'both', 'au lit', ARRAY['confidence']::text[], 'Raconte, sans donner de nom, la nuit que tu n’as jamais oubliée.'),
  ('truth-or-dare', 'dare', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Donne ton mode d’emploi au lit en trois étapes, comme une notice.'),
  ('truth-or-dare', 'dare', 'medium', 'both', 'fantasmes', ARRAY['humour']::text[], 'Propose à {joueur} un scénario de jeu de rôle complètement ridicule.'),
  ('truth-or-dare', 'dare', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Décris ta tenue de séduction idéale comme un commentateur de défilé.'),
  ('truth-or-dare', 'dare', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Donne un avis cinq étoiles sur ta dernière nuit à deux, comme pour un hôtel.'),
  ('truth-or-dare', 'dare', 'medium', 'in_person', 'séduction', ARRAY[]::text[], 'Ferme les yeux et décris à voix basse le baiser parfait, sans rire.'),
  ('truth-or-dare', 'dare', 'medium', 'in_person', 'séduction', ARRAY['humour']::text[], 'Danse trente secondes comme si le loyer en dépendait, vêtements compris.'),
  ('truth-or-dare', 'dare', 'medium', 'online', 'séduction', ARRAY[]::text[], 'Écris le début d’un message brûlant et arrête-toi juste avant le pire.'),
  ('truth-or-dare', 'dare', 'medium', 'online', 'fantasmes', ARRAY['humour']::text[], 'Écris l’annonce d’un rendez-vous très coquin, en style petite annonce de voiture.'),
  ('truth-or-dare', 'dare', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Annonce ce qui te fait perdre la tête au lit, sur le ton d’un journal télévisé.'),
  ('truth-or-dare', 'dare', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Classe tes trois positions préférées et défends ton numéro un comme un avocat.'),
  ('truth-or-dare', 'dare', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Donne à chaque joueur un surnom de star du X, en restant gentil.'),
  ('truth-or-dare', 'dare', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Raconte ta dernière nuit torride en remplaçant chaque mot sensible par un légume.'),
  ('truth-or-dare', 'dare', 'hard', 'both', 'fantasmes', ARRAY['confidence']::text[], 'Avoue trois fantasmes, dont un faux. Le groupe cherche le menteur.'),
  ('truth-or-dare', 'dare', 'hard', 'in_person', 'au lit', ARRAY['humour']::text[], 'Imite ton visage au meilleur moment. Le groupe juge la sincérité.'),
  ('truth-or-dare', 'dare', 'hard', 'in_person', 'au lit', ARRAY['humour']::text[], 'Mime ta position préférée en solo, sans te déshabiller, jusqu’à ce que le groupe la trouve.'),
  ('truth-or-dare', 'dare', 'hard', 'online', 'au lit', ARRAY['humour']::text[], 'Décris ta position préférée en emojis. Le groupe doit la trouver.'),
  ('truth-or-dare', 'dare', 'hard', 'online', 'au lit', ARRAY['confidence']::text[], 'Écris la phrase la plus crue que tu oserais dire au lit.'),
  ('lucky-wheel', 'action', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Lis l’étiquette ou le message le plus proche comme une invitation très coquine.'),
  ('lucky-wheel', 'action', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Donne trois règles de politesse à respecter au lit.'),
  ('lucky-wheel', 'action', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Décris ton corps comme une annonce immobilière : atouts, vue et exposition.'),
  ('lucky-wheel', 'action', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Explique en trois phrases comment te rendre fou ou folle de plaisir.'),
  ('lucky-wheel', 'action', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Invente la pire phrase d’accroche possible et adresse-la à {joueur}.'),
  ('lucky-wheel', 'action', 'easy', 'both', 'ex', ARRAY['humour']::text[], 'Remercie ton ex comme si tu recevais un prix de cinéma.'),
  ('lucky-wheel', 'action', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Dis à {joueur} ce que son charme a de plus dangereux.'),
  ('lucky-wheel', 'action', 'easy', 'both', 'jalousie', ARRAY['humour']::text[], 'Annonce ta prochaine rupture comme un bulletin météo.'),
  ('lucky-wheel', 'action', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Vends une nuit avec toi en vingt secondes, comme au téléachat.'),
  ('lucky-wheel', 'action', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Commente tes préliminaires comme une recette de cuisine.'),
  ('lucky-wheel', 'action', 'medium', 'both', 'fantasmes', ARRAY['humour']::text[], 'Donne le titre et le résumé du film érotique dont tu es la vedette.'),
  ('lucky-wheel', 'action', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Décris, sans le nommer, la personne la plus attirante du groupe.'),
  ('lucky-wheel', 'action', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Raconte ta dernière nuit torride en remplaçant chaque mot sensible par un fruit.'),
  ('lucky-wheel', 'action', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Donne ton palmarès au lit comme un sportif en interview d’après-match.'),
  ('lucky-wheel', 'action', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Invente la notice de sécurité à lire avant de coucher avec toi.'),
  ('lucky-wheel', 'action', 'hard', 'both', 'fantasmes', ARRAY['confidence']::text[], 'Résume ton fantasme le plus fort en cinq mots exactement.'),
  ('lucky-wheel', 'truth', 'easy', 'both', 'ex', ARRAY[]::text[], 'Quelle est la personne que tu n’aurais jamais dû quitter ?'),
  ('lucky-wheel', 'truth', 'easy', 'both', 'attirance', ARRAY[]::text[], 'De qui as-tu été amoureux sans jamais le dire ?'),
  ('lucky-wheel', 'truth', 'easy', 'both', 'jalousie', ARRAY[]::text[], 'Quel est ton geste le plus ridicule commis par jalousie ?'),
  ('lucky-wheel', 'truth', 'easy', 'both', 'secrets', ARRAY[]::text[], 'Quel secret amoureux ton meilleur ami ignore-t-il encore ?'),
  ('lucky-wheel', 'truth', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Quel bruit, quelle odeur ou quel mot réveille ton désir ?'),
  ('lucky-wheel', 'truth', 'medium', 'both', 'secrets', ARRAY[]::text[], 'Quelle a été ta nuit la plus inattendue ?'),
  ('lucky-wheel', 'truth', 'medium', 'both', 'fantasmes', ARRAY[]::text[], 'Quel fantasme as-tu déjà réalisé, et valait-il le coup ?'),
  ('lucky-wheel', 'truth', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Qu’est-ce que tu n’oses toujours pas demander au lit ?'),
  ('lucky-wheel', 'truth', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Qu’est-ce que tu fais au lit mieux que la plupart des gens ?'),
  ('lucky-wheel', 'truth', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Quel est ton record en une nuit, et qui peut en témoigner sans être nommé ?'),
  ('lucky-wheel', 'truth', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Plutôt lumière, miroir ou yeux bandés, et pourquoi ?'),
  ('lucky-wheel', 'truth', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Quelle est la dernière fois que tu t’es fait plaisir, et avec quelle idée en tête ?'),
  ('lucky-wheel', 'truth', 'hard', 'both', 'fantasmes', ARRAY['confidence']::text[], 'Quel fantasme garderais-tu secret même sous serment ?'),
  ('lucky-wheel', 'question', 'easy', 'both', 'dilemme', ARRAY[]::text[], 'Savoir tout du passé amoureux de ton partenaire, ou ne rien savoir du tout ?'),
  ('lucky-wheel', 'question', 'easy', 'both', 'dilemme', ARRAY[]::text[], 'Un partenaire trop jaloux ou un partenaire jamais jaloux ?'),
  ('lucky-wheel', 'question', 'easy', 'both', 'dilemme', ARRAY[]::text[], 'Lire dans les pensées de ton ex ou dans celles de ton crush ?'),
  ('lucky-wheel', 'question', 'easy', 'both', 'dilemme', ARRAY[]::text[], 'Épouser ton meilleur ami ou vivre une passion de six mois ?'),
  ('lucky-wheel', 'question', 'medium', 'both', 'dilemme', ARRAY[]::text[], 'Faire l’amour au lever du soleil ou au milieu de la nuit ?'),
  ('lucky-wheel', 'question', 'medium', 'both', 'dilemme', ARRAY[]::text[], 'Un partenaire trop bruyant ou totalement silencieux ?'),
  ('lucky-wheel', 'question', 'medium', 'both', 'dilemme', ARRAY[]::text[], 'Baisers dans le cou ou mots murmurés à l’oreille ?'),
  ('lucky-wheel', 'question', 'medium', 'both', 'dilemme', ARRAY[]::text[], 'Être surpris par tes voisins ou par tes beaux-parents ?'),
  ('lucky-wheel', 'question', 'hard', 'both', 'dilemme', ARRAY[]::text[], 'Un an sans sexe, ou un an avec la même position ?'),
  ('lucky-wheel', 'question', 'hard', 'both', 'dilemme', ARRAY[]::text[], 'Un partenaire très endurant ou un partenaire très imaginatif ?'),
  ('lucky-wheel', 'question', 'hard', 'both', 'dilemme', ARRAY[]::text[], 'Un plan à trois avec deux inconnus ou avec deux amis ?'),
  ('lucky-wheel', 'question', 'hard', 'both', 'dilemme', ARRAY[]::text[], 'Renoncer à l’orgasme ou aux préliminaires pour toujours ?'),
  ('lucky-wheel', 'question', 'hard', 'both', 'dilemme', ARRAY[]::text[], 'Que ton groupe voie ton historique ou entende ta nuit la plus bruyante ?'),
  ('lucky-wheel', 'imitation', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Imite {joueur} qui tente une approche irrésistible à deux heures du matin.'),
  ('lucky-wheel', 'imitation', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Imite quelqu’un qui cherche ses sous-vêtements dans le noir.'),
  ('lucky-wheel', 'imitation', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Imite un conseiller clientèle qui gère une panne au lit.'),
  ('lucky-wheel', 'imitation', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Imite deux personnes au lit quand les colocataires rentrent plus tôt que prévu.'),
  ('lucky-wheel', 'imitation', 'easy', 'both', 'jalousie', ARRAY['humour']::text[], 'Imite quelqu’un qui lit « vu à 22 h 14 » et n’a toujours pas de réponse.'),
  ('lucky-wheel', 'imitation', 'easy', 'both', 'ex', ARRAY['humour']::text[], 'Imite un ex qui revient « juste pour récupérer un pull ».'),
  ('lucky-wheel', 'imitation', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Imite {joueur} qui découvre que son crush est en ligne.'),
  ('lucky-wheel', 'imitation', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Imite quelqu’un qui ment très mal sur l’endroit où il a dormi.'),
  ('lucky-wheel', 'imitation', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Joue un GPS qui guide un amant perdu.'),
  ('lucky-wheel', 'imitation', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Imite un commentateur de football devant des préliminaires interminables.'),
  ('lucky-wheel', 'imitation', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Imite un vendeur de lingerie beaucoup trop passionné.'),
  ('lucky-wheel', 'imitation', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Imite deux personnes qui font semblant de dormir après une nuit agitée.'),
  ('lucky-wheel', 'imitation', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Imite un orgasme simulé par une très mauvaise actrice de série.'),
  ('lucky-wheel', 'imitation', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Imite un professeur très sérieux qui explique la levrette à un jury.'),
  ('lucky-wheel', 'imitation', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Imite quelqu’un qui se bloque le dos en pleine acrobatie.'),
  ('lucky-wheel', 'imitation', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Imite le voisin du dessous pendant la nuit la plus chaude de l’année.'),
  ('lucky-wheel', 'group', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Chacun vote à voix haute ou par écrit : le métier le plus excitant au monde.'),
  ('lucky-wheel', 'group', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Chacun avoue l’excuse qu’il donne quand il n’a pas envie.'),
  ('lucky-wheel', 'group', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Chacun raconte sa pire panne ou son pire fou rire au lit, en une phrase.'),
  ('lucky-wheel', 'group', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Chacun répond en même temps : donner ou recevoir ?'),
  ('lucky-wheel', 'group', 'easy', 'both', 'attirance', ARRAY['humour']::text[], 'Chacun donne son pire critère de sélection, celui qu’il n’avoue jamais.'),
  ('lucky-wheel', 'group', 'easy', 'both', 'ex', ARRAY['humour']::text[], 'Chacun résume sa pire rupture en cinq mots.'),
  ('lucky-wheel', 'group', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Chacun dit quel joueur ferait le meilleur complice pour draguer.'),
  ('lucky-wheel', 'group', 'easy', 'both', 'secrets', ARRAY[]::text[], 'Chacun avoue le surnom le plus gênant qu’un partenaire lui a donné.'),
  ('lucky-wheel', 'group', 'medium', 'both', 'fantasmes', ARRAY['confidence']::text[], 'Chacun révèle un fantasme ou en invente un. Le groupe devine lesquels sont vrais.'),
  ('lucky-wheel', 'group', 'medium', 'both', 'au lit', ARRAY[]::text[], 'Chacun nomme l’endroit le plus insolite où il aimerait faire l’amour.'),
  ('lucky-wheel', 'group', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Chacun donne le morceau à ne jamais passer pendant l’amour.'),
  ('lucky-wheel', 'group', 'medium', 'both', 'séduction', ARRAY[]::text[], 'Chacun révèle ce qui l’excite et qui n’a rien de sexuel.'),
  ('lucky-wheel', 'group', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'À trois, chacun montre ou écrit sa note sur dix : sa vie sexuelle du moment.'),
  ('lucky-wheel', 'group', 'hard', 'both', 'au lit', ARRAY[]::text[], 'Chacun complète : « Au lit, je ne dis jamais non à… »'),
  ('lucky-wheel', 'group', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Chacun donne sa position préférée en la décrivant comme un sport olympique.'),
  ('lucky-wheel', 'group', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Chacun avoue une pratique qui l’intrigue, sans avoir à se justifier.'),
  ('lucky-wheel', 'duel', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Toi et {joueur}, faites chacun une promesse coquine digne d’une campagne électorale.'),
  ('lucky-wheel', 'duel', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Toi et {joueur}, écrivez ou jouez le pire dialogue d’oreiller.'),
  ('lucky-wheel', 'duel', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Toi et {joueur}, commentez chacun une nuit torride comme un match en prolongation.'),
  ('lucky-wheel', 'duel', 'hard', 'both', 'fantasmes', ARRAY['confidence']::text[], 'Toi et {joueur}, avouez chacun un fantasme. Le groupe désigne le plus audacieux.'),
  ('lucky-wheel', 'duel', 'easy', 'both', 'séduction', ARRAY['humour']::text[], 'Toi et {joueur}, trouvez chacun la meilleure excuse pour fuir un mauvais rendez-vous.'),
  ('lucky-wheel', 'duel', 'easy', 'both', 'ex', ARRAY['humour']::text[], 'Toi et {joueur}, racontez chacun votre pire râteau. Le groupe désigne le plus cruel.'),
  ('lucky-wheel', 'duel', 'easy', 'both', 'séduction', ARRAY[]::text[], 'Toi et {joueur}, dites chacun ce qui vous plairait chez l’autre.'),
  ('lucky-wheel', 'duel', 'easy', 'both', 'jalousie', ARRAY['humour']::text[], 'Toi et {joueur}, jouez un couple qui se dispute pour un prénom inconnu dans un téléphone.'),
  ('lucky-wheel', 'duel', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Toi et {joueur}, décrivez chacun la nuit idéale. Le groupe choisit où il irait.'),
  ('lucky-wheel', 'duel', 'medium', 'both', 'fantasmes', ARRAY['humour']::text[], 'Toi et {joueur}, inventez chacun un scénario pour pimenter un couple de retraités.'),
  ('lucky-wheel', 'duel', 'medium', 'both', 'au lit', ARRAY['humour']::text[], 'Toi et {joueur}, trouvez chacun le meilleur nom de code pour « ce soir, j’ai envie ».'),
  ('lucky-wheel', 'duel', 'medium', 'both', 'séduction', ARRAY['humour']::text[], 'Toi et {joueur}, rendez la phrase « il faut sortir les poubelles » la plus torride possible.'),
  ('lucky-wheel', 'duel', 'hard', 'both', 'au lit', ARRAY['confidence']::text[], 'Toi et {joueur}, donnez chacun trois choses que vous aimez au lit, dont une fausse.'),
  ('lucky-wheel', 'duel', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Toi et {joueur}, citez des positions à tour de rôle. Le premier à court s’incline.'),
  ('lucky-wheel', 'duel', 'hard', 'both', 'au lit', ARRAY['humour']::text[], 'Toi et {joueur}, défendez chacun une cause : « lumière allumée » contre « lumière éteinte ».'),
  ('lucky-wheel', 'duel', 'hard', 'both', 'fantasmes', ARRAY['humour']::text[], 'Toi et {joueur}, inventez chacun le sextoy du futur : nom, fonction et slogan.')
) AS library(game_id, content_type, difficulty, mode, category, tags, text);

INSERT INTO public.game_content (game_id, content_type, difficulty, is_adult, payload)
SELECT 'word-guess', 'word', difficulty, true,
       jsonb_build_object('text', word, 'category', category, 'clues', jsonb_build_array(vague, precise))
FROM (VALUES
  ('easy', 'Râteau', 'Séduction', 'On le prend sans le vouloir', 'Il sert aussi au jardin'),
  ('easy', 'Crush', 'Attirance', 'On le regarde plus qu’on ne lui parle', 'Mot anglais pour un béguin'),
  ('easy', 'Jalousie', 'Amour', 'Elle lit les messages des autres', 'C’est aussi un store de fenêtre'),
  ('easy', 'Friendzone', 'Séduction', 'On y entre plein d’espoir', '« Je t’aime bien, mais… »'),
  ('easy', 'Rencard', 'Séduction', 'Il commence souvent par un retard', 'Rendez-vous galant, en familier'),
  ('easy', 'Rupture', 'Amour', 'Elle se fait parfois par texto', 'La fin d’une histoire à deux'),
  ('easy', 'Ghosting', 'Séduction', 'Plus aucun signe de vie', 'Disparaître comme un fantôme'),
  ('easy', 'Amant', 'Amour', 'Il connaît les horaires du mari', 'Il finit dans le placard'),
  ('easy', 'Maîtresse', 'Amour', 'Elle passe les fêtes toute seule', 'Elle attend qu’il quitte sa femme'),
  ('easy', 'Baiser volé', 'Amour', 'Il surprend toujours', 'Truffaut en a fait un film'),
  ('easy', 'Ex', 'Amour', 'Il revient quand tout va bien', 'Deux lettres pour un ancien amour'),
  ('easy', 'Saint-Valentin', 'Événement', 'Les fleurs y coûtent le double', 'Le 14 février'),
  ('easy', 'Coup de foudre', 'Amour', 'Il n’a pas besoin d’orage', 'Amour dès le premier regard'),
  ('easy', 'Lune de miel', 'Amour', 'Elle vient après la fête', 'Voyage des jeunes mariés'),
  ('easy', 'Décolleté', 'Vêtement', 'On essaie de ne pas le fixer', 'Il dévoile le haut de la poitrine'),
  ('easy', 'Bas résille', 'Vêtement', 'Il est plein de trous exprès', 'Collants en filet'),
  ('medium', 'Préliminaires', 'Au lit', 'Souvent trop courts', 'L’entrée avant le plat principal'),
  ('medium', 'Porte-jarretelles', 'Vêtement', 'Il tient sans les mains', 'Il retient les bas'),
  ('medium', 'Sexto', 'Séduction', 'Attention au destinataire', 'Message très chaud'),
  ('medium', 'Libido', 'Désir', 'Elle monte et descend sans prévenir', 'Freud a beaucoup écrit sur elle'),
  ('medium', 'Quickie', 'Au lit', 'Il tient dans une pause déjeuner', 'Un rapport express, en anglais'),
  ('medium', 'String', 'Vêtement', 'Il cache très peu', 'Ficelle à l’arrière'),
  ('medium', 'Corset', 'Vêtement', 'Il coupe le souffle', 'Il serre la taille avec des lacets'),
  ('medium', 'Pole dance', 'Spectacle', 'Il faut des bras solides', 'On tourne autour d’une barre'),
  ('medium', 'Fantasme', 'Désir', 'Il se passe surtout dans la tête', 'Un scénario qu’on n’avoue pas toujours'),
  ('medium', 'Film érotique', 'Spectacle', 'L’histoire y compte assez peu', 'Il passait tard le dimanche soir'),
  ('medium', 'Bain moussant', 'Détente', 'À deux, il déborde', 'De l’eau chaude et des bulles'),
  ('medium', 'Langue', 'Corps', 'Elle a plusieurs talents', 'Elle sert à parler et à goûter'),
  ('medium', 'Téton', 'Corps', 'Il pointe quand il fait froid', 'Au bout du sein'),
  ('medium', 'Nuit blanche', 'Au lit', 'On la regrette au bureau', 'On ne ferme pas l’œil'),
  ('medium', 'Voyeur', 'Désir', 'Il préfère regarder', 'Il aime les trous de serrure'),
  ('medium', 'Dominatrice', 'Rôle', 'On lui obéit avec plaisir', 'Elle porte du cuir et une cravache'),
  ('medium', 'Fessée', 'Au lit', 'Elle claque', 'Main contre postérieur'),
  ('hard', 'Vibromasseur', 'Accessoire', 'Il lui faut une bonne batterie', 'Jouet intime qui tremble'),
  ('hard', 'Levrette', 'Position', 'Elle porte un nom d’animal', 'Position à quatre pattes'),
  ('hard', 'Échangisme', 'Pratique', 'Il se pratique au moins à quatre', 'Les couples s’y mélangent'),
  ('hard', 'Point G', 'Corps', 'On le cherche sans carte', 'Une lettre suffit à le nommer'),
  ('hard', 'Soixante-neuf', 'Position', 'Il se lit dans les deux sens', 'Un nombre, tête-bêche'),
  ('hard', 'Missionnaire', 'Position', 'Il voyageait pour la foi', 'La position la plus classique'),
  ('hard', 'Éjaculation', 'Corps', 'Parfois trop précoce', 'Le bouquet final masculin'),
  ('hard', 'Fellation', 'Pratique', 'Il vaut mieux ranger ses dents', 'Plaisir donné avec la bouche à un homme'),
  ('hard', 'Cunnilingus', 'Pratique', 'Un mot latin difficile à épeler', 'Plaisir donné avec la bouche à une femme'),
  ('hard', 'Clitoris', 'Corps', 'Il n’a qu’une mission : le plaisir', 'Des milliers de terminaisons nerveuses'),
  ('hard', 'Érection', 'Corps', 'Elle arrive parfois au mauvais moment', 'Le garde-à-vous masculin'),
  ('hard', 'Lubrifiant', 'Accessoire', 'Il aide à tout faire glisser', 'En tube, dans la table de nuit'),
  ('hard', 'Masturbation', 'Pratique', 'On n’a besoin de personne', 'Plaisir en solo'),
  ('hard', 'Plan à trois', 'Pratique', 'Il faut un grand lit', 'Un couple et un invité'),
  ('hard', 'Bondage', 'Pratique', 'Les marins seraient doués', 'Des cordes et des nœuds au lit'),
  ('hard', 'Sodomie', 'Pratique', 'Elle passe par la porte de derrière', 'Pratique anale'),
  ('hard', 'Orgie', 'Pratique', 'Les Romains en avaient la réputation', 'Fête où tout le monde s’emmêle'),
  ('hard', 'Andromaque', 'Position', 'Une héroïne de tragédie', 'La femme est au-dessus')
) AS words(difficulty, word, category, vague, precise);

-- ---------------------------------------------------------------------------
-- 7. Devine la chanson : titres, sans extrait ni paroles
--    Deux versions d'un même titre : l'indice tout public et l'indice adulte.
-- ---------------------------------------------------------------------------
INSERT INTO public.game_content (game_id, content_type, difficulty, is_adult, payload)
SELECT 'music-quiz', 'song', CASE WHEN version.is_adult THEN song.difficulty END, version.is_adult,
       jsonb_strip_nulls(jsonb_build_object(
         'region', song.region, 'country', song.country, 'year', song.year,
         'title', song.title, 'artist', song.artist, 'clue', version.clue))
FROM (VALUES
  ('cameroon', 'Cameroun', 2015, 'Coller la petite', 'Franko', 'Une danse serrée que tout le pays a imitée', 'medium', 'Sur la piste, plus aucun espace entre vous'),
  ('cameroon', 'Cameroun', 2017, 'Calée', 'Daphne', 'Bien installée, elle ne bougera plus', 'easy', 'Elle a pris toute la place dans ton lit'),
  ('cameroon', 'Cameroun', 2017, 'Jusqu’à la gare', 'Daphne', 'Un amour qui raccompagne très loin', 'easy', 'Il te raccompagne, et il rate exprès le dernier train'),
  ('cameroon', 'Cameroun', 2018, 'Supporter', 'Locko', 'Il ne rate aucun match de ta vie', 'easy', 'Il crie ton nom, et pas seulement au stade'),
  ('cameroon', 'Cameroun', 2017, 'Jamais Jamais', 'Mr Leo', 'Un refus, dit deux fois pour être bien clair', 'easy', 'Ce qu’on jure à son ex, avant de rappeler'),
  ('cameroon', 'Cameroun', 2013, 'Hein Père', 'Stanley Enow', 'Une question très camerounaise adressée au papa', 'easy', 'Ce que le beau-père demande en te trouvant dans la chambre'),
  ('cameroon', 'Cameroun', 2019, 'Anita', 'Salatiel', 'Un prénom féminin de cinq lettres', 'easy', 'Le prénom qui a fait disputer plus d’un couple'),
  ('cameroon', 'Cameroun', 2018, 'Do le dab', 'Tenor', 'Un geste, le visage caché dans le coude', 'easy', 'Le geste de victoire après une nuit réussie'),
  ('cameroon', 'Cameroun', NULL::integer, 'Argent', 'Blanche Bailly', 'Il ne fait pas le bonheur, paraît-il', 'medium', 'Sans lui, certains rendez-vous s’arrêtent au dessert'),
  ('cameroon', 'Cameroun', NULL::integer, 'Mimbayeur', 'Blanche Bailly', 'Au pays, celui qui aime frimer', 'easy', 'Il te promet dix rounds et dort après le premier'),
  ('cameroon', 'Cameroun', 2016, 'La Sauce', 'Reniss', 'Elle accompagne le riz et le couscous', 'medium', 'Plus elle est relevée, plus on en redemande'),
  ('cameroon', 'Cameroun', 2017, 'Ça sort comme ça sort', 'Maahlox Le Vibeur', 'Aucun filtre, aucune préparation', 'hard', 'Au moment du final, plus rien à retenir'),
  ('cameroon', 'Cameroun et États-Unis', 2022, 'People', 'Libianca', 'Les gens, en anglais', 'easy', 'En anglais, ceux qui parlent de ta vie intime'),
  ('cameroon', 'Cameroun', 2022, 'Chacun sa chance', 'Krys M', 'Tout le monde y aura droit un jour', 'medium', 'Le règlement d’un plan à trois bien organisé'),
  ('cameroon', 'Cameroun', 2020, 'Tchapeu Tchapeu', 'Happy d’Efoulan', 'Un mbolé au titre répété deux fois', 'medium', 'Deux coups, et toujours le même bruit'),
  ('cameroon', 'Cameroun', 2024, 'Credit Alert', 'Kocee', 'Une notification bancaire qui fait plaisir', 'easy', 'Le message le plus excitant, et il vient de la banque'),
  ('cameroon', 'Cameroun', 2015, 'Wule Bang Bang', 'Magasco', 'Le titre finit par deux détonations', 'hard', 'Deux coups à la fin, et les voisins comptent'),
  ('cameroon', 'Cameroun', NULL::integer, 'Yélélé', 'X-Maleya', 'Trois syllabes, et la même voyelle partout', 'easy', 'Trois petits cris, de plus en plus contents'),
  ('cameroon', 'Cameroun', 1972, 'Soul Makossa', 'Manu Dibango', 'Un saxophone devenu célèbre dans le monde entier', 'medium', 'Un souffle puissant et des doigts agiles'),
  ('cameroon', 'Cameroun', NULL::integer, 'Le ventre et le bas-ventre', 'Lady Ponce', 'Une leçon d’anatomie version bikutsi', 'hard', 'Deux étages, et tout se joue au rez-de-chaussée'),
  ('cameroon', 'Cameroun', 2020, 'Coucou', 'Charlotte Dipanda', 'Deux syllabes pour dire bonjour', 'easy', 'Le message innocent envoyé à une heure du matin'),
  ('cameroon', 'Cameroun', 2016, 'Le gars là est laid', 'Mink’s', 'Un avis sans pitié sur le physique d’un homme', 'easy', 'Moche le jour, irremplaçable la nuit'),
  ('cameroon', 'Cameroun', 2019, 'Ça a cuit', 'KO-C', 'Le plat est prêt, et la situation aussi', 'medium', 'Après des préliminaires à feu doux, c’est prêt'),
  ('cameroon', 'Cameroun', 2017, 'Bollo c’est bollo', 'KO-C', 'Un petit boulot reste un travail', 'hard', 'Il n’y a pas de sot métier, même sous la couette'),
  ('cameroon', 'Cameroun', 2018, 'Balancé', 'KO-C', 'Un mouvement de gauche à droite', 'medium', 'Le mouvement de hanches qu’on te demande de refaire'),
  ('cameroon', 'Cameroun', NULL::integer, 'Ascenseur', 'K-Tino', 'On y entre pour changer d’étage', 'hard', 'Il monte, il descend, et on l’arrête entre deux étages'),
  ('cameroon', 'Cameroun', 2017, 'Pala Pala Woman', 'Mani Bella', 'Le nom d’une lutte traditionnelle et une femme', 'hard', 'Elle te met au tapis, et tu demandes la revanche'),
  ('cameroon', 'Cameroun', 2026, 'Kidnappé', 'Cysoul et Lady Ponce', 'Un enlèvement par amour', 'easy', 'Un enlèvement sans demande de rançon'),
  ('cameroon', 'Cameroun', 2026, 'Ma Moitié', 'Krys M et Cysoul', 'Cinquante pour cent d’un couple', 'easy', 'Cinquante pour cent du couple, cent pour cent des reproches'),
  ('cameroon', 'Cameroun', 2025, 'Mon ex', 'Mimie et Kocee', 'Une personne du passé amoureux', 'easy', 'Bloqué lundi, débloqué vendredi'),
  ('cameroon', 'Cameroun', 2017, 'Under My Bed', 'Magasco', 'En anglais, là où se cachent les monstres', 'medium', 'La cachette quand le mari rentre plus tôt'),
  ('cameroon', 'Cameroun', 2021, 'Paye Ma Chose', 'Mink’s', 'On réclame son dû', 'hard', 'Après le plaisir, la facture'),
  ('cameroon', 'Cameroun', 2024, 'Sans caleçon', 'Mink’s et Elow’n', NULL, 'hard', 'Il a oublié un vêtement, et ce n’est pas un hasard'),
  ('cameroon', 'Cameroun', 2018, 'Mouiller maillot', 'Coco Argentée', 'Se donner à fond, comme un sportif', 'hard', 'Se donner à fond, jusqu’à être trempé'),
  ('africa', 'Côte d’Ivoire', NULL::integer, 'Premier gaou', 'Magic System', 'On peut se faire avoir une fois, pas deux', 'easy', 'La première arnaque amoureuse, celle qu’on excuse'),
  ('africa', 'Nigeria', 2022, 'Last Last', 'Burna Boy', 'Un mot anglais répété, pour parler de la fin', 'medium', 'Promis, c’est l’ultime fois, dit-on à chaque fois'),
  ('africa', 'Nigeria', 2022, 'Calm Down', 'Rema', 'En anglais, on te demande de te détendre', 'medium', 'Ce qu’on murmure à un partenaire trop pressé'),
  ('africa', 'Nigeria', 2017, 'Fall', 'Davido', 'Tomber, en anglais', 'medium', 'Tomber amoureux, ou tomber du lit'),
  ('africa', 'Nigeria', 2020, 'Essence', 'Wizkid et Tems', 'Le parfum d’une personne, ou le carburant', 'medium', 'L’odeur qui reste sur l’oreiller'),
  ('africa', 'Afrique du Sud', 2023, 'Water', 'Tyla', 'Elle coule du robinet, en anglais', 'hard', 'Quand la température monte, il en faut partout'),
  ('africa', 'Afrique du Sud', 2019, 'Jerusalema', 'Master KG', 'Une ville sainte et un défi de danse mondial', 'easy', 'Même les plus sages ont bougé les hanches dessus'),
  ('africa', 'RDC', 2017, 'Eloko Oyo', 'Fally Ipupa', '« Cette chose-là », en lingala', 'hard', 'Cette chose-là, dont on ne dit pas le nom'),
  ('africa', 'RDC', 2019, 'Yo Pe', 'Innoss’B', '« Toi aussi », en lingala', 'easy', 'Deux mots de lingala pour un désir partagé'),
  ('africa', 'Nigeria', 2019, 'Love Nwantiti', 'CKay', 'L’amour en anglais, puis un mot igbo', 'medium', 'Un petit peu d’amour, murmuré sous les draps'),
  ('africa', 'Nigeria', 2022, 'Rush', 'Ayra Starr', 'L’urgence, en anglais', 'hard', 'En anglais, la montée d’adrénaline juste avant'),
  ('africa', 'Sénégal', 1994, '7 Seconds', 'Youssou N’Dour et Neneh Cherry', 'Un duo et un compte très court', 'hard', 'La durée que tu n’avoueras jamais à tes amis'),
  ('africa', 'Nigeria', 2013, 'Alingo', 'P-Square', 'Un duo de jumeaux et un pas de danse', 'medium', 'Deux jumeaux, donc deux fois plus de tentations'),
  ('africa', 'Côte d’Ivoire', 2014, 'Okeninkpin', 'Serge Beynaud', 'Un coupé-décalé au nom difficile à épeler', 'hard', 'Un déhanché qui donne des idées pour la nuit'),
  ('africa', 'Nigeria', 2026, 'Gratitude', 'Asake', 'La reconnaissance, quand on dit merci', 'easy', 'Ce que ton partenaire te doit après cette nuit'),
  ('africa', 'RDC', 2026, 'Je n’aime que toi', 'Fally Ipupa', 'Une déclaration tout à fait exclusive', 'easy', 'Une promesse envoyée à trois contacts'),
  ('africa', 'RDC', 2026, 'Doucement', 'Fally Ipupa et Joé Dwèt Filé', 'Sans se presser, sans faire de bruit', 'medium', 'Le conseil qu’on donne aux amants trop pressés'),
  ('africa', 'Côte d’Ivoire', 2026, 'STRIP', 'Himra et Gazo', NULL, 'hard', 'Moins il reste de tissu, plus ça paie'),
  ('world', 'France', 2026, 'Dedans', 'L2B', 'Le contraire de dehors', 'hard', 'Ni devant, ni derrière'),
  ('world', 'France', 2026, 'Chambre d’hôtel', 'Rsko et Mauvais Djo', 'On y dort en voyage', 'medium', 'On la paie à la nuit, on l’utilise deux heures'),
  ('world', 'France', 2026, 'Vive la monnaie', 'GIMS et Mauvais Djo', 'On acclame les pièces et les billets', 'easy', 'L’aphrodisiaque préféré des gens intéressés'),
  ('world', 'France', 2018, 'Djadja', 'Aya Nakamura', 'Un surnom, celui d’un garçon qui raconte n’importe quoi', 'medium', 'Il raconte qu’il a couché avec toi, et c’est faux'),
  ('world', 'France', 2026, 'Tchiki', 'Aya Nakamura', 'Deux syllabes pour le tube de l’été 2026', 'medium', 'Deux syllabes qui font rouler les hanches'),
  ('world', 'France', 2024, 'Kongolese sous BBL', 'Theodora', 'Une nationalité et une chirurgie des fesses', 'hard', 'Des formes refaites, et elle les assume'),
  ('world', 'France', 2017, 'Reine', 'Dadju', 'La femme du roi', 'easy', 'Au lit, c’est elle qui porte la couronne'),
  ('world', 'France', 2020, 'Le temps', 'Tayc', 'Il passe, et on court toujours après', 'easy', 'Prends-le, personne n’aime les rapides'),
  ('world', 'France', 2018, 'Ramenez la coupe à la maison', 'Vegedream', 'L’ordre donné aux Bleus champions du monde', 'easy', 'Un trophée qu’on espère voir dans sa chambre'),
  ('world', 'France et Haïti', 2024, '4 Kampé', 'Joé Dwèt Filé', 'Un chiffre et un mot créole', 'hard', 'Quatre, debout : même fatigué, on tient la position'),
  ('world', 'Belgique', 2013, 'Papaoutai', 'Stromae', 'Une question d’enfant écrite en un seul mot', 'easy', 'On cherche le père, et il y a plusieurs candidats'),
  ('world', 'Colombie', 2010, 'Waka Waka', 'Shakira', 'L’hymne de la Coupe du monde en Afrique du Sud', 'medium', 'Elle y prouve que ses hanches ne mentent pas'),
  ('world', 'Porto Rico', 2017, 'Despacito', 'Luis Fonsi', '« Tout doucement », en espagnol', 'medium', 'En espagnol, la bonne vitesse pour déshabiller quelqu’un'),
  ('world', 'Royaume-Uni', 2017, 'Shape of You', 'Ed Sheeran', 'Un roux amoureux d’une silhouette', 'medium', 'Il est amoureux de ton corps, il le dit à tout le monde'),
  ('world', 'États-Unis', 2023, 'Flowers', 'Miley Cyrus', 'On peut se les offrir soi-même', 'medium', 'Quand on sait se faire plaisir toute seule'),
  ('world', 'Corée du Sud', 2024, 'APT.', 'ROSÉ et Bruno Mars', 'Un jeu à boire coréen, en trois lettres', 'easy', 'On t’invite à l’appartement, juste pour un verre'),
  ('world', 'États-Unis', 2024, 'Espresso', 'Sabrina Carpenter', 'Un petit café bien serré', 'hard', 'Court et intense, et il t’empêche de dormir'),
  ('world', 'États-Unis', 2024, 'Birds of a Feather', 'Billie Eilish', 'En anglais, ceux du même plumage s’assemblent', 'easy', 'Deux oiseaux dans le même nid, sans leurs plumes'),
  ('world', 'États-Unis', 2013, 'Drunk in Love', 'Beyoncé et Jay-Z', NULL, 'hard', 'Deux verres de trop et on finit dans la cuisine'),
  ('world', 'États-Unis', 1973, 'Let’s Get It On', 'Marvin Gaye', NULL, 'hard', 'Le classique qu’on lance quand les mots ne servent plus à rien'),
  ('world', 'France', 1969, 'Je t’aime… moi non plus', 'Serge Gainsbourg et Jane Birkin', NULL, 'hard', 'Un duo de soupirs interdit d’antenne dans plusieurs pays'),
  ('world', 'Barbade', NULL::integer, 'S&M', 'Rihanna', NULL, 'hard', 'Deux initiales, une cravache et beaucoup de cuir')
) AS song(region, country, year, title, artist, clue, difficulty, adult_clue)
CROSS JOIN LATERAL (VALUES (false, song.clue), (true, song.adult_clue)) AS version(is_adult, clue)
WHERE version.clue IS NOT NULL;

COMMIT;
