-- PYJAMA PARTY
-- Gameplay complet des huit jeux, entièrement arbitré par le serveur.
-- Le contenu des manches est choisi ici : aucun navigateur, pas même celui de
-- l'hôte, ne reçoit un mot, un titre ou une réponse secrète avant la révélation.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Contenus : seuls les contenus personnalisés de sa salle sont lisibles.
--    Les contenus intégrés contiennent les mots et les titres à deviner.
-- ---------------------------------------------------------------------------
DROP POLICY "Room members can read approved game content" ON public.game_content;

CREATE POLICY "Room members can read their custom content"
ON public.game_content
FOR SELECT
TO authenticated
USING (source = 'custom' AND public.is_active_room_member(room_id));

-- Contenus déjà tirés pendant la manche (mots passés, défis remplacés).
-- Colonne non accordée aux joueurs, comme secret_data.
ALTER TABLE public.game_rounds
  ADD COLUMN used_content_ids uuid[] NOT NULL DEFAULT '{}';

-- ---------------------------------------------------------------------------
-- 2. Fonctions internes (jamais exécutables par les joueurs)
-- ---------------------------------------------------------------------------

-- Verrouille la manche et décrit le rôle de l'appelant. Échoue s'il n'est pas membre.
CREATE FUNCTION public.round_context_internal (p_round_id uuid)
  RETURNS TABLE (
    room_id uuid, session_game_id uuid, game_id text, settings jsonb,
    member_id uuid, is_host boolean, is_player boolean,
    status text, round_data jsonb, secret_data jsonb, is_open boolean
  )
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
#variable_conflict use_column
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  PERFORM 1 FROM public.game_rounds gr WHERE gr.id = p_round_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Manche introuvable.';
  END IF;

  RETURN QUERY
  SELECT r.id, sg.id, sg.game_id, sg.settings,
         rm.id, r.host_id = rm.user_id, COALESCE(gr.current_player_id = rm.id, false),
         gr.status, gr.round_data, gr.secret_data,
         s.status = 'active' AND sg.status = 'active'
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  JOIN public.room_members rm
    ON rm.room_id = r.id AND rm.user_id = auth.uid() AND rm.status = 'active'
  WHERE gr.id = p_round_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tu ne participes pas à cette salle.';
  END IF;
END;
$function$;

-- Tire un contenu jamais vu dans la session ; les contenus de la salle passent en premier.
CREATE FUNCTION public.pick_content_internal (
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
  v_room_id uuid;
  v_used uuid[];
  v_content public.game_content;
BEGIN
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id;
  SELECT room_id INTO v_room_id FROM public.game_sessions WHERE id = v_game.session_id;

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
    AND (gc.source = 'built_in' OR gc.room_id = v_room_id)
    AND (p_content_type IS NULL OR gc.content_type = p_content_type)
    AND (p_levels IS NULL OR gc.difficulty = ANY (p_levels))
  ORDER BY gc.id = ANY (v_used), gc.source = 'custom' DESC, random()
  LIMIT 1;

  IF v_content.id IS NULL THEN
    RAISE EXCEPTION 'Aucun contenu disponible pour ce jeu.';
  END IF;
  RETURN v_content;
END;
$function$;

-- Compare deux réponses sans tenir compte de la casse, des accents ni de la ponctuation.
CREATE FUNCTION public.normalize_answer_internal (p_text text)
  RETURNS text
  LANGUAGE sql
  IMMUTABLE
  SET search_path TO 'public'
  AS $function$
  SELECT regexp_replace(
    translate(lower(COALESCE(p_text, '')), 'àâäáãéèêëíìîïóòôöõúùûüçñÿ', 'aaaaaeeeeiiiiooooouuuucny'),
    '[^a-z0-9]', '', 'g'
  );
$function$;

-- ---------------------------------------------------------------------------
-- 3. Déroulement : session, jeu, manche
-- ---------------------------------------------------------------------------

-- Démarre la salle et prépare ses jeux en une seule transaction.
CREATE FUNCTION public.start_session (p_room_id uuid, p_round_count integer DEFAULT 3)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_session_id uuid;
BEGIN
  v_session_id := public.start_room(p_room_id);
  PERFORM public.configure_session_games(
    v_session_id,
    (SELECT game_ids FROM public.rooms WHERE id = p_room_id),
    p_round_count
  );
  RETURN v_session_id;
END;
$function$;

-- Valide les réglages de l'hôte puis active le jeu choisi.
CREATE FUNCTION public.start_game (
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
    FROM unnest(ARRAY['action', 'truth', 'imitation', 'question', 'group'])
      WITH ORDINALITY AS allowed(category, position)
    WHERE NOT (p_settings ? 'categories') OR (p_settings -> 'categories') ? category;
    IF v_values IS NULL THEN
      RAISE EXCEPTION 'Garde au moins une catégorie sur la roue.';
    END IF;
    v_settings := jsonb_build_object('categories', v_values);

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

  ELSIF v_game.game_id = 'truth-or-dare' THEN
    v_settings := jsonb_build_object(
      'max_replacements', LEAST(GREATEST(COALESCE((p_settings ->> 'max_replacements')::integer, 1), 0), 5)
    );
  END IF;

  UPDATE public.game_session_games
  SET round_count = p_round_count, settings = v_settings
  WHERE id = p_session_game_id
  RETURNING * INTO v_game;
  RETURN v_game;
END;
$function$;

-- Démarre la manche suivante : désigne le joueur et tire le contenu.
CREATE FUNCTION public.start_next_round (p_session_game_id uuid)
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
    v_content := public.pick_content_internal(
      p_session_game_id,
      NULL,
      CASE WHEN v_game.game_id = 'never-have-i-ever'
        THEN ARRAY(SELECT jsonb_array_elements_text(v_game.settings -> 'levels')) END
    );
  END IF;

  CASE v_game.game_id
    WHEN 'never-have-i-ever' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text', 'level', v_content.difficulty);
    WHEN 'most-likely', 'best-friends-quiz' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text');
    WHEN 'word-guess' THEN
      v_secret := jsonb_build_object('word', v_content.payload ->> 'text');
      v_public := jsonb_build_object(
        'category', v_content.payload ->> 'category',
        'passes_left', (v_game.settings ->> 'max_passes')::integer,
        'ends_at', now() + make_interval(secs => (v_game.settings ->> 'duration')::integer)
      );
    WHEN 'music-quiz' THEN
      v_secret := jsonb_build_object('title', v_content.payload ->> 'title', 'artist', v_content.payload ->> 'artist');
      v_public := jsonb_build_object('melody', v_content.payload ->> 'melody', 'tempo', v_content.payload -> 'tempo');
    WHEN 'lucky-wheel' THEN
      v_public := jsonb_build_object('categories', v_game.settings -> 'categories');
    WHEN 'truth-or-dare' THEN
      v_public := jsonb_build_object('replacements_left', (v_game.settings ->> 'max_replacements')::integer);
    ELSE
      v_public := jsonb_build_object('stage', 0);
  END CASE;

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

-- L'ancienne fonction laissait l'hôte fournir, donc connaître, le secret.
REVOKE EXECUTE ON FUNCTION public.start_round(uuid, uuid, uuid, jsonb, jsonb) FROM authenticated;

-- Le présentateur peut aussi verrouiller Photo Mystère et Devine le mot.
-- Ces trois fonctions ne renvoient plus secret_data à l'hôte.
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

  UPDATE public.game_rounds SET status = 'locked', locked_at = now()
  WHERE id = p_round_id RETURNING * INTO v_round;
  v_round.secret_data := '{}';
  v_round.used_content_ids := '{}';
  RETURN v_round;
END;
$function$;

CREATE OR REPLACE FUNCTION public.reveal_round (p_round_id uuid)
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
  IF NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut révéler cette manche.';
  END IF;
  IF c.status <> 'locked' OR NOT c.is_open THEN
    RAISE EXCEPTION 'La manche doit être verrouillée avant sa révélation.';
  END IF;

  UPDATE public.game_rounds
  SET status = 'revealed', revealed_at = now(), finished_at = now(),
      round_data = CASE WHEN c.game_id = 'photo-mystery'
        THEN round_data || '{"stage": 3}'::jsonb ELSE round_data END
  WHERE id = p_round_id RETURNING * INTO v_round;
  v_round.secret_data := '{}';
  v_round.used_content_ids := '{}';
  RETURN v_round;
END;
$function$;

CREATE OR REPLACE FUNCTION public.skip_round (p_round_id uuid)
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
  IF NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut passer cette manche.';
  END IF;
  IF c.status NOT IN ('ready', 'active', 'locked') OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche ne peut plus être passée.';
  END IF;

  UPDATE public.game_rounds SET status = 'skipped', finished_at = now()
  WHERE id = p_round_id RETURNING * INTO v_round;
  v_round.secret_data := '{}';
  v_round.used_content_ids := '{}';
  RETURN v_round;
END;
$function$;

-- Verrouille et révèle d'un coup : pour les jeux sans réponse secrète.
CREATE FUNCTION public.close_round (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id NOT IN ('lucky-wheel', 'truth-or-dare') THEN
    RAISE EXCEPTION 'Verrouille puis révèle cette manche.';
  END IF;
  IF NOT c.round_data ? 'text' AND NOT c.round_data ? 'passed' THEN
    RAISE EXCEPTION 'Le joueur désigné n’a pas encore joué.';
  END IF;
  PERFORM public.lock_round(p_round_id);
  PERFORM public.reveal_round(p_round_id);
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Réponses et votes
--    round_data.answered liste qui a répondu, jamais ce qui a été répondu.
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.record_participation_internal (p_round_id uuid, p_auto_reveal boolean)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_answered jsonb;
  v_is_complete boolean;
BEGIN
  SELECT COALESCE(jsonb_agg(member_id), '[]'::jsonb) INTO v_answered
  FROM (
    SELECT member_id FROM public.game_answers WHERE round_id = p_round_id
    UNION
    SELECT voter_member_id FROM public.game_votes WHERE round_id = p_round_id
  ) AS participants;

  SELECT NOT EXISTS (
    SELECT 1
    FROM public.game_rounds gr
    JOIN public.game_session_games sg ON sg.id = gr.session_game_id
    JOIN public.game_sessions s ON s.id = sg.session_id
    JOIN public.room_members rm ON rm.room_id = s.room_id AND rm.status = 'active'
    WHERE gr.id = p_round_id AND NOT v_answered ? rm.id::text
  ) INTO v_is_complete;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('answered', v_answered)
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

  -- Devine le mot : annonce qui a trouvé, sans dévoiler le mot.
  IF c.game_id = 'word-guess' THEN
    SELECT COALESCE(jsonb_agg(member_id), '[]'::jsonb) INTO v_solved
    FROM public.game_answers
    WHERE round_id = p_round_id
      AND public.normalize_answer_internal(answer_text)
        = public.normalize_answer_internal(c.secret_data ->> 'word');
    UPDATE public.game_rounds
    SET round_data = round_data || jsonb_build_object('solved_by', v_solved)
    WHERE id = p_round_id;
  END IF;

  PERFORM public.record_participation_internal(p_round_id, c.game_id = 'never-have-i-ever');
  RETURN v_answer;
END;
$function$;

CREATE OR REPLACE FUNCTION public.submit_vote (p_round_id uuid, p_target_member_id uuid)
  RETURNS public.game_votes
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_vote public.game_votes;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);

  IF c.game_id <> 'most-likely' THEN
    RAISE EXCEPTION 'Ce jeu ne permet pas les votes.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Les votes sont fermés pour cette manche.';
  END IF;
  IF p_target_member_id = c.member_id THEN
    RAISE EXCEPTION 'Tu ne peux pas voter pour toi-même.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.room_members
    WHERE id = p_target_member_id AND room_id = c.room_id AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Le joueur choisi ne participe pas à cette salle.';
  END IF;

  INSERT INTO public.game_votes (round_id, voter_member_id, target_member_id)
  VALUES (p_round_id, c.member_id, p_target_member_id)
  ON CONFLICT (round_id, voter_member_id) DO UPDATE
  SET target_member_id = EXCLUDED.target_member_id, created_at = now()
  RETURNING * INTO v_vote;

  PERFORM public.record_participation_internal(p_round_id, true);
  RETURN v_vote;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 5. La Roue et Action ou Vérité
-- ---------------------------------------------------------------------------
DROP FUNCTION public.spin_wheel(uuid);
CREATE FUNCTION public.spin_wheel (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_last text;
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
  IF c.round_data ? 'category' OR c.round_data ? 'passed' THEN
    RAISE EXCEPTION 'La roue a déjà été lancée.';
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
      round_data = round_data || jsonb_build_object('category', v_category, 'text', v_content.payload ->> 'text')
  WHERE id = p_round_id;
END;
$function$;

-- Premier appel : fixe le choix. Appels suivants : remplace le contenu, dans la limite prévue.
CREATE FUNCTION public.draw_truth_or_dare (p_round_id uuid, p_choice text)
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
        'choice', p_choice, 'text', v_content.payload ->> 'text', 'replacements_left', v_left)
  WHERE id = p_round_id;
END;
$function$;

CREATE FUNCTION public.pass_challenge (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id NOT IN ('lucky-wheel', 'truth-or-dare') OR NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le joueur désigné peut passer son tour.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;
  UPDATE public.game_rounds SET round_data = round_data || '{"passed": true}'::jsonb
  WHERE id = p_round_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 6. Devine le mot
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.pass_word (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_content public.game_content;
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
  DELETE FROM public.game_answers WHERE round_id = p_round_id;
  UPDATE public.game_rounds
  SET content_id = v_content.id,
      used_content_ids = used_content_ids || v_content.id,
      secret_data = jsonb_build_object('word', v_content.payload ->> 'text'),
      round_data = round_data || jsonb_build_object(
        'category', v_content.payload ->> 'category',
        'passes_left', (c.round_data ->> 'passes_left')::integer - 1,
        'answered', '[]'::jsonb, 'solved_by', '[]'::jsonb)
  WHERE id = p_round_id;
END;
$function$;

-- Le présentateur confirme que le mot a été trouvé, à l'oral ou à l'écrit.
CREATE FUNCTION public.confirm_word_found (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'word-guess' OR NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le présentateur peut confirmer.';
  END IF;
  PERFORM public.lock_round(p_round_id);
  UPDATE public.game_rounds SET round_data = round_data || '{"found": true}'::jsonb
  WHERE id = p_round_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 7. Devine la chanson : départ commun, calé sur l'horloge du serveur
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.server_now ()
  RETURNS timestamptz
  LANGUAGE sql
  VOLATILE
  SET search_path TO 'public'
  AS $function$ SELECT clock_timestamp(); $function$;

CREATE FUNCTION public.play_clip (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'music-quiz' OR NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut lancer l’extrait.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;
  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('play_at', clock_timestamp() + interval '3 seconds')
  WHERE id = p_round_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 8. Photo Mystère
--    Fichiers : <salle>/<manche>/<étape>.jpg. Étapes 0 à 2 : versions
--    minuscules, de plus en plus nettes. Étape 3 : image d'origine.
-- ---------------------------------------------------------------------------
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES ('round-photos', 'round-photos', false, 3145728, ARRAY['image/jpeg'])
ON CONFLICT (id) DO UPDATE
SET public = false,
    file_size_limit = EXCLUDED.file_size_limit,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

CREATE FUNCTION public.can_access_round_photo (p_name text, p_action text)
  RETURNS boolean
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
BEGIN
  IF p_name !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-3]\.jpg$' THEN
    RETURN false;
  END IF;
  RETURN EXISTS (
    SELECT 1
    FROM public.game_rounds gr
    JOIN public.game_session_games sg ON sg.id = gr.session_game_id AND sg.game_id = 'photo-mystery'
    JOIN public.game_sessions s ON s.id = sg.session_id
    JOIN public.room_members rm
      ON rm.room_id = s.room_id AND rm.user_id = auth.uid() AND rm.status = 'active'
    WHERE gr.id::text = split_part(p_name, '/', 2)
      AND s.room_id::text = split_part(p_name, '/', 1)
      AND CASE p_action
        WHEN 'write' THEN gr.current_player_id = rm.id AND gr.status = 'ready'
        WHEN 'delete' THEN gr.current_player_id = rm.id AND gr.status IN ('revealed', 'skipped')
        ELSE gr.current_player_id = rm.id OR (
          gr.status IN ('active', 'locked', 'revealed')
          AND left(split_part(p_name, '/', 3), 1)::integer <= (gr.round_data ->> 'stage')::integer
        )
      END
  );
END;
$function$;

CREATE POLICY "Players read round photos up to the revealed stage"
ON storage.objects FOR SELECT TO authenticated
USING (bucket_id = 'round-photos' AND public.can_access_round_photo(name, 'read'));

CREATE POLICY "Presenter uploads round photos"
ON storage.objects FOR INSERT TO authenticated
WITH CHECK (bucket_id = 'round-photos' AND public.can_access_round_photo(name, 'write'));

CREATE POLICY "Presenter replaces round photos"
ON storage.objects FOR UPDATE TO authenticated
USING (bucket_id = 'round-photos' AND public.can_access_round_photo(name, 'write'))
WITH CHECK (bucket_id = 'round-photos' AND public.can_access_round_photo(name, 'write'));

CREATE POLICY "Presenter deletes finished round photos"
ON storage.objects FOR DELETE TO authenticated
USING (bucket_id = 'round-photos' AND public.can_access_round_photo(name, 'delete'));

CREATE FUNCTION public.submit_photo (p_round_id uuid, p_answer text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'photo-mystery' OR NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le présentateur peut envoyer la photo.';
  END IF;
  IF c.status <> 'ready' OR NOT c.is_open THEN
    RAISE EXCEPTION 'La photo de cette manche est déjà envoyée.';
  END IF;
  IF char_length(trim(COALESCE(p_answer, ''))) NOT BETWEEN 2 AND 120 THEN
    RAISE EXCEPTION 'La réponse secrète doit contenir entre 2 et 120 caractères.';
  END IF;
  IF (
    SELECT count(*) FROM storage.objects
    WHERE bucket_id = 'round-photos'
      AND name IN (
        SELECT c.room_id || '/' || p_round_id || '/' || stage || '.jpg'
        FROM generate_series(0, 3) AS stage
      )
  ) <> 4 THEN
    RAISE EXCEPTION 'La photo n’a pas été entièrement envoyée. Réessaie.';
  END IF;

  UPDATE public.game_rounds
  SET status = 'active', started_at = now(),
      secret_data = jsonb_build_object('answer', trim(p_answer))
  WHERE id = p_round_id;
END;
$function$;

CREATE FUNCTION public.sharpen_photo (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_stage integer;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'photo-mystery' OR NOT (c.is_host OR c.is_player) THEN
    RAISE EXCEPTION 'Seul l’hôte ou le présentateur peut dévoiler la photo.';
  END IF;
  IF c.status NOT IN ('active', 'locked') OR NOT c.is_open THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;
  v_stage := (c.round_data ->> 'stage')::integer;
  IF v_stage >= 2 THEN
    RAISE EXCEPTION 'La prochaine étape est la révélation.';
  END IF;
  UPDATE public.game_rounds SET round_data = round_data || jsonb_build_object('stage', v_stage + 1)
  WHERE id = p_round_id;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 9. Contenus personnalisés (jeux sans secret uniquement)
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.add_custom_content (
  p_room_id uuid, p_game_id text, p_content_type text, p_text text, p_level text DEFAULT NULL
)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_member_id uuid;
  v_text text := regexp_replace(trim(COALESCE(p_text, '')), '\s+', ' ', 'g');
BEGIN
  -- Le verrou sur la salle rend la limite fiable en cas d'ajouts simultanés.
  PERFORM 1 FROM public.rooms WHERE id = p_room_id FOR UPDATE;
  SELECT id INTO v_member_id FROM public.room_members
  WHERE room_id = p_room_id AND user_id = auth.uid() AND status = 'active';
  IF v_member_id IS NULL THEN
    RAISE EXCEPTION 'Tu ne participes pas à cette salle.';
  END IF;
  IF NOT (CASE p_game_id
    WHEN 'never-have-i-ever' THEN p_content_type = 'prompt' AND COALESCE(p_level, '') IN ('easy', 'medium', 'hard')
    WHEN 'most-likely' THEN p_content_type = 'prompt'
    WHEN 'best-friends-quiz' THEN p_content_type = 'prompt'
    WHEN 'truth-or-dare' THEN p_content_type IN ('truth', 'dare')
    WHEN 'lucky-wheel' THEN p_content_type IN ('action', 'truth', 'imitation', 'question', 'group')
    ELSE false
  END) THEN
    RAISE EXCEPTION 'Ce type de contenu n’est pas accepté.';
  END IF;
  IF char_length(v_text) NOT BETWEEN 5 AND 160 THEN
    RAISE EXCEPTION 'Le texte doit contenir entre 5 et 160 caractères.';
  END IF;
  IF (SELECT count(*) FROM public.game_content WHERE room_id = p_room_id) >= 50 THEN
    RAISE EXCEPTION 'La salle a atteint la limite de 50 contenus personnalisés.';
  END IF;

  INSERT INTO public.game_content (game_id, content_type, source, difficulty, room_id, created_by_member_id, payload)
  VALUES (p_game_id, p_content_type, 'custom',
          CASE WHEN p_game_id = 'never-have-i-ever' THEN p_level END,
          p_room_id, v_member_id, jsonb_build_object('text', v_text));
END;
$function$;

-- L'auteur peut retirer son contenu ; l'hôte peut tout modérer.
CREATE FUNCTION public.delete_custom_content (p_content_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
BEGIN
  DELETE FROM public.game_content gc
  USING public.rooms r, public.room_members rm
  WHERE gc.id = p_content_id
    AND gc.source = 'custom'
    AND r.id = gc.room_id
    AND rm.room_id = r.id AND rm.user_id = auth.uid() AND rm.status = 'active'
    AND (rm.id = gc.created_by_member_id OR r.host_id = rm.user_id);
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tu ne peux pas supprimer ce contenu.';
  END IF;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 10. Droits d'exécution
-- ---------------------------------------------------------------------------
DO $block$
DECLARE
  f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.round_context_internal(uuid)',
    'public.pick_content_internal(uuid,text,text[],uuid[])',
    'public.normalize_answer_internal(text)',
    'public.record_participation_internal(uuid,boolean)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;

  FOREACH f IN ARRAY ARRAY[
    'public.start_session(uuid,integer)', 'public.start_game(uuid,integer,jsonb)',
    'public.start_next_round(uuid)', 'public.close_round(uuid)', 'public.spin_wheel(uuid)',
    'public.draw_truth_or_dare(uuid,text)', 'public.pass_challenge(uuid)', 'public.pass_word(uuid)',
    'public.confirm_word_found(uuid)', 'public.server_now()', 'public.play_clip(uuid)',
    'public.can_access_round_photo(text,text)', 'public.submit_photo(uuid,text)',
    'public.sharpen_photo(uuid)', 'public.add_custom_content(uuid,text,text,text,text)',
    'public.delete_custom_content(uuid)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$block$;

-- ---------------------------------------------------------------------------
-- 11. Bibliothèque intégrée
-- ---------------------------------------------------------------------------
INSERT INTO public.game_content (game_id, content_type, difficulty, payload)
SELECT game_id, content_type, difficulty, jsonb_build_object('text', text)
FROM (VALUES
  ('never-have-i-ever', 'prompt', 'easy', 'Je n’ai jamais chanté devant un public.'),
  ('never-have-i-ever', 'prompt', 'easy', 'Je n’ai jamais envoyé un message à la mauvaise personne.'),
  ('never-have-i-ever', 'prompt', 'easy', 'Je ne me suis jamais endormi au cinéma.'),
  ('never-have-i-ever', 'prompt', 'easy', 'Je n’ai jamais oublié un anniversaire important.'),
  ('never-have-i-ever', 'prompt', 'easy', 'Je n’ai jamais raté un train ou un bus de quelques secondes.'),
  ('never-have-i-ever', 'prompt', 'easy', 'Je n’ai jamais dormi à la belle étoile.'),
  ('never-have-i-ever', 'prompt', 'easy', 'Je n’ai jamais mangé un dessert avant le plat.'),
  ('never-have-i-ever', 'prompt', 'easy', 'Je n’ai jamais parlé à un animal comme à un humain.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais fait semblant de connaître une chanson.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais ri au pire moment possible.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais inventé une excuse pour annuler une sortie.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais salué quelqu’un qui ne me saluait pas.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais fait semblant de dormir pour éviter une corvée.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais mangé en cachette ce qui appartenait à un autre.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais offert un cadeau que j’avais moi-même reçu.'),
  ('never-have-i-ever', 'prompt', 'medium', 'Je n’ai jamais passé une journée entière en pyjama.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais eu le béguin pour l’ami d’un ami.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais relu les messages d’un ex.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais menti sur mon âge.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais quitté un rendez-vous plus tôt que prévu.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais envoyé un message que j’ai regretté le lendemain.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais fait semblant d’aimer un cadeau de ma moitié.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais déclaré ma flamme en premier.'),
  ('never-have-i-ever', 'prompt', 'hard', 'Je n’ai jamais embrassé quelqu’un dès le premier soir.'),

  ('most-likely', 'prompt', NULL, 'Qui oublierait son téléphone pendant les vacances ?'),
  ('most-likely', 'prompt', NULL, 'Qui parlerait à tous les inconnus de la soirée ?'),
  ('most-likely', 'prompt', NULL, 'Qui arriverait en retard à sa propre fête ?'),
  ('most-likely', 'prompt', NULL, 'Qui adopterait dix chats d’un coup ?'),
  ('most-likely', 'prompt', NULL, 'Qui survivrait le plus longtemps sur une île déserte ?'),
  ('most-likely', 'prompt', NULL, 'Qui deviendrait célèbre par accident ?'),
  ('most-likely', 'prompt', NULL, 'Qui pleurerait devant un dessin animé ?'),
  ('most-likely', 'prompt', NULL, 'Qui se perdrait même avec un GPS ?'),
  ('most-likely', 'prompt', NULL, 'Qui gagnerait un concours de danse improvisé ?'),
  ('most-likely', 'prompt', NULL, 'Qui mangerait la dernière part sans demander ?'),
  ('most-likely', 'prompt', NULL, 'Qui partirait en voyage sur un coup de tête ?'),
  ('most-likely', 'prompt', NULL, 'Qui garderait le mieux un secret ?'),
  ('most-likely', 'prompt', NULL, 'Qui ferait le meilleur président ?'),
  ('most-likely', 'prompt', NULL, 'Qui s’endormirait en premier ce soir ?'),
  ('most-likely', 'prompt', NULL, 'Qui répondrait à un message trois semaines plus tard ?'),

  ('best-friends-quiz', 'prompt', NULL, 'Quel est ton dessert préféré ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle série regarderais-tu en boucle ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle est ta petite manie la plus connue ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle est ta destination de rêve ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Que fais-tu en premier le matin ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quel animal aimerais-tu être ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quel plat refuses-tu de manger ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle chanson chantes-tu sous la douche ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle est ta couleur préférée ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quel métier rêvais-tu de faire enfant ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Que ferais-tu en premier si tu gagnais au loto ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle est ta plus grande peur ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle application utilises-tu le plus ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quelle est ta saison préférée ?'),
  ('best-friends-quiz', 'prompt', NULL, 'Quel super-pouvoir choisirais-tu ?'),

  ('truth-or-dare', 'truth', NULL, 'Quelle est ta peur la plus amusante ?'),
  ('truth-or-dare', 'truth', NULL, 'Quel est ton souvenir de vacances le plus drôle ?'),
  ('truth-or-dare', 'truth', NULL, 'Qu’est-ce qui t’a fait rire aux larmes récemment ?'),
  ('truth-or-dare', 'truth', NULL, 'Quel talent inutile possèdes-tu ?'),
  ('truth-or-dare', 'truth', NULL, 'Quelle mode as-tu suivie puis regrettée ?'),
  ('truth-or-dare', 'truth', NULL, 'Quel est le cadeau le plus étrange que tu aies reçu ?'),
  ('truth-or-dare', 'truth', NULL, 'Quel film fais-tu semblant d’avoir vu ?'),
  ('truth-or-dare', 'truth', NULL, 'Quelle est ta pire expérience en cuisine ?'),
  ('truth-or-dare', 'truth', NULL, 'Quel personnage de fiction te ressemble le plus ?'),
  ('truth-or-dare', 'truth', NULL, 'Quelle habitude aimerais-tu perdre ?'),
  ('truth-or-dare', 'truth', NULL, 'Quel compliment t’a le plus marqué ?'),
  ('truth-or-dare', 'truth', NULL, 'Quelle chanson as-tu honte d’adorer ?'),
  ('truth-or-dare', 'dare', NULL, 'Imite ton personnage préféré pendant trente secondes.'),
  ('truth-or-dare', 'dare', NULL, 'Fais découvrir au groupe un bruit étrange avec ta bouche.'),
  ('truth-or-dare', 'dare', NULL, 'Parle comme un présentateur télé jusqu’à la prochaine manche.'),
  ('truth-or-dare', 'dare', NULL, 'Danse sans musique pendant vingt secondes.'),
  ('truth-or-dare', 'dare', NULL, 'Invente un slogan pour l’objet le plus proche de toi.'),
  ('truth-or-dare', 'dare', NULL, 'Raconte ta journée façon bande-annonce de film.'),
  ('truth-or-dare', 'dare', NULL, 'Chante le refrain de ton choix avec une voix d’opéra.'),
  ('truth-or-dare', 'dare', NULL, 'Fais un compliment sincère à chaque joueur.'),
  ('truth-or-dare', 'dare', NULL, 'Mime un métier jusqu’à ce que quelqu’un le devine.'),
  ('truth-or-dare', 'dare', NULL, 'Récite l’alphabet à l’envers le plus loin possible.'),
  ('truth-or-dare', 'dare', NULL, 'Joue une statue pendant trente secondes sans rire.'),
  ('truth-or-dare', 'dare', NULL, 'Présente la météo de demain comme à la télévision.'),

  ('lucky-wheel', 'action', NULL, 'Tiens en équilibre sur un pied pendant trente secondes.'),
  ('lucky-wheel', 'action', NULL, 'Fais dix pas de danse de ton invention.'),
  ('lucky-wheel', 'action', NULL, 'Dessine un animal les yeux fermés et montre-le.'),
  ('lucky-wheel', 'action', NULL, 'Parle en chuchotant jusqu’à la prochaine manche.'),
  ('lucky-wheel', 'action', NULL, 'Invente une poignée de main avec ton voisin.'),
  ('lucky-wheel', 'truth', NULL, 'Quel est ton plaisir coupable ?'),
  ('lucky-wheel', 'truth', NULL, 'Quelle est ta plus belle gaffe ?'),
  ('lucky-wheel', 'truth', NULL, 'Quelle est la dernière chose que tu as perdue ?'),
  ('lucky-wheel', 'truth', NULL, 'De quoi es-tu le plus fier cette année ?'),
  ('lucky-wheel', 'truth', NULL, 'Quel mensonge innocent racontes-tu souvent ?'),
  ('lucky-wheel', 'imitation', NULL, 'Imite un animal : le groupe doit deviner lequel.'),
  ('lucky-wheel', 'imitation', NULL, 'Imite un commentateur sportif qui décrit la pièce.'),
  ('lucky-wheel', 'imitation', NULL, 'Imite un robot dont la batterie se vide.'),
  ('lucky-wheel', 'imitation', NULL, 'Imite un chef étoilé qui goûte un plat raté.'),
  ('lucky-wheel', 'imitation', NULL, 'Imite un touriste complètement perdu.'),
  ('lucky-wheel', 'question', NULL, 'Quel objet emporterais-tu sur la Lune ?'),
  ('lucky-wheel', 'question', NULL, 'Quelle époque aimerais-tu visiter ?'),
  ('lucky-wheel', 'question', NULL, 'Avec quel personnage dînerais-tu ce soir ?'),
  ('lucky-wheel', 'question', NULL, 'Quelle loi amusante inventerais-tu ?'),
  ('lucky-wheel', 'question', NULL, 'Quel plat mangerais-tu toute ta vie ?'),
  ('lucky-wheel', 'group', NULL, 'Tout le monde prend une photo de groupe ridicule.'),
  ('lucky-wheel', 'group', NULL, 'Le groupe fait une ola en commençant par toi.'),
  ('lucky-wheel', 'group', NULL, 'Inventez une histoire : chacun ajoute un mot.'),
  ('lucky-wheel', 'group', NULL, 'Le dernier à toucher son nez raconte une blague.'),
  ('lucky-wheel', 'group', NULL, 'Chantez tous ensemble la même comptine.')
) AS library(game_id, content_type, difficulty, text);

INSERT INTO public.game_content (game_id, content_type, payload)
SELECT 'word-guess', 'word', jsonb_build_object('text', word, 'category', category)
FROM (VALUES
  ('Téléphone', 'Objet'), ('Poubelle', 'Objet'), ('Parapluie', 'Objet'), ('Miroir', 'Objet'),
  ('Valise', 'Objet'), ('Oreiller', 'Objet'), ('Échelle', 'Objet'), ('Réveil', 'Objet'),
  ('Chocolat', 'Nourriture'), ('Pastèque', 'Nourriture'), ('Crêpe', 'Nourriture'), ('Piment', 'Nourriture'),
  ('Fromage', 'Nourriture'), ('Pizza', 'Nourriture'), ('Girafe', 'Animal'), ('Pingouin', 'Animal'),
  ('Crocodile', 'Animal'), ('Papillon', 'Animal'), ('Hérisson', 'Animal'), ('Perroquet', 'Animal'),
  ('Astronaute', 'Métier'), ('Pompier', 'Métier'), ('Boulanger', 'Métier'), ('Magicien', 'Métier'),
  ('Dentiste', 'Métier'), ('Pyjama', 'Vêtement'), ('Chaussette', 'Vêtement'), ('Écharpe', 'Vêtement'),
  ('Plage', 'Lieu'), ('Volcan', 'Lieu'), ('Bibliothèque', 'Lieu'), ('Aéroport', 'Lieu'),
  ('Football', 'Loisir'), ('Camping', 'Loisir'), ('Karaoké', 'Loisir'), ('Anniversaire', 'Événement'),
  ('Mariage', 'Événement'), ('Orage', 'Nature'), ('Arc-en-ciel', 'Nature'), ('Désert', 'Nature')
) AS words(word, category);

-- Mélodies du domaine public, jouées par synthèse : aucun enregistrement protégé.
-- Notation : note + octave, deux-points, durée en temps ; R = silence.
INSERT INTO public.game_content (game_id, content_type, payload)
SELECT 'music-quiz', 'melody',
       jsonb_build_object('title', title, 'artist', artist, 'tempo', tempo, 'melody', melody)
FROM (VALUES
  ('Frère Jacques', 'Chanson traditionnelle', 132, 'C4:1 D4:1 E4:1 C4:1 C4:1 D4:1 E4:1 C4:1 E4:1 F4:1 G4:2 E4:1 F4:1 G4:2 G4:.5 A4:.5 G4:.5 F4:.5 E4:1 C4:1 G4:.5 A4:.5 G4:.5 F4:.5 E4:1 C4:1'),
  ('Au clair de la lune', 'Chanson traditionnelle', 120, 'C4:1 C4:1 C4:1 D4:1 E4:2 D4:2 C4:1 E4:1 D4:1 D4:1 C4:4 C4:1 C4:1 C4:1 D4:1 E4:2 D4:2 C4:1 E4:1 D4:1 D4:1 C4:4'),
  ('Ode à la joie', 'Ludwig van Beethoven', 126, 'E4:1 E4:1 F4:1 G4:1 G4:1 F4:1 E4:1 D4:1 C4:1 C4:1 D4:1 E4:1 E4:1.5 D4:.5 D4:2 E4:1 E4:1 F4:1 G4:1 G4:1 F4:1 E4:1 D4:1 C4:1 C4:1 D4:1 E4:1 D4:1.5 C4:.5 C4:2'),
  ('Ah ! vous dirai-je, maman', 'Chanson traditionnelle', 120, 'C4:1 C4:1 G4:1 G4:1 A4:1 A4:1 G4:2 F4:1 F4:1 E4:1 E4:1 D4:1 D4:1 C4:2'),
  ('Vive le vent', 'James Pierpont', 160, 'E4:1 E4:1 E4:2 E4:1 E4:1 E4:2 E4:1 G4:1 C4:1.5 D4:.5 E4:4 F4:1 F4:1 F4:1.5 F4:.5 F4:1 E4:1 E4:1 E4:.5 E4:.5 E4:1 D4:1 D4:1 E4:1 D4:2 G4:2'),
  ('La Lettre à Élise', 'Ludwig van Beethoven', 132, 'E5:.5 D#5:.5 E5:.5 D#5:.5 E5:.5 B4:.5 D5:.5 C5:.5 A4:1.5 C4:.5 E4:.5 A4:.5 B4:1.5 E4:.5 G#4:.5 B4:.5 C5:1.5 E4:.5 E5:.5 D#5:.5 E5:.5 D#5:.5 E5:.5 B4:.5 D5:.5 C5:.5 A4:2'),
  ('Joyeux anniversaire', 'Patty et Mildred Hill', 112, 'G4:.75 G4:.25 A4:1 G4:1 C5:1 B4:2 G4:.75 G4:.25 A4:1 G4:1 D5:1 C5:2 G4:.75 G4:.25 G5:1 E5:1 C5:1 B4:1 A4:2 F5:.75 F5:.25 E5:1 C5:1 D5:1 C5:2'),
  ('Le Printemps', 'Antonio Vivaldi', 112, 'E4:1 G#4:1 G#4:1 G#4:1 F#4:.5 E4:.5 B4:3 B4:.5 A4:.5 G#4:1 G#4:1 G#4:1 F#4:.5 E4:.5 B4:3'),
  ('Une petite musique de nuit', 'Wolfgang Amadeus Mozart', 138, 'G4:1 R:.5 D4:.5 G4:1 R:.5 D4:.5 G4:.5 D4:.5 G4:.5 B4:.5 D5:2 C5:1 R:.5 A4:.5 C5:1 R:.5 A4:.5 C5:.5 A4:.5 F#4:.5 A4:.5 D4:2'),
  ('Sur le pont d’Avignon', 'Chanson traditionnelle', 132, 'G4:1 G4:1 G4:2 A4:1 A4:1 A4:2 B4:1 C5:1 D5:1 G4:1 F#4:1 G4:1 A4:1 D4:1 G4:1 G4:1 G4:2 A4:1 A4:1 A4:2 B4:1 C5:1 D5:1 G4:1 A4:1 F#4:1 G4:2'),
  ('Alouette', 'Chanson traditionnelle', 126, 'F4:1.5 G4:.5 A4:1 A4:1 G4:.5 F4:.5 G4:.5 A4:.5 F4:1 C4:1 F4:1.5 G4:.5 A4:1 A4:1 G4:.5 F4:.5 G4:.5 A4:.5 F4:2'),
  ('Dans l’antre du roi de la montagne', 'Edvard Grieg', 138, 'B3:.5 C#4:.5 D4:.5 E4:.5 F#4:.5 D4:.5 F#4:1 F4:.5 C#4:.5 F4:1 E4:.5 C4:.5 E4:1 B3:.5 C#4:.5 D4:.5 E4:.5 F#4:.5 D4:.5 F#4:.5 B4:.5 A4:.5 F#4:.5 D4:.5 F#4:.5 A4:2')
) AS songs(title, artist, tempo, melody);

COMMIT;
