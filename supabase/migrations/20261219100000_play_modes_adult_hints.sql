-- PYJAMA PARTY
-- Mode de jeu de la salle (sur place ou à distance), version adulte,
-- indices progressifs de « Devine le mot » et nouvelle version de La Roue.
--
-- Les nouveaux paramètres ont tous une valeur par défaut : un client déjà
-- déployé continue de fonctionner pendant la mise à jour.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Réglages de la salle et ciblage des contenus
-- ---------------------------------------------------------------------------
ALTER TABLE public.rooms
  ADD COLUMN play_mode text NOT NULL DEFAULT 'in_person'
    CONSTRAINT rooms_play_mode_check CHECK (play_mode IN ('in_person', 'online')),
  ADD COLUMN is_adult boolean NOT NULL DEFAULT false;

ALTER TABLE public.game_content
  ADD COLUMN modes text[] NOT NULL DEFAULT '{in_person,online}'
    CONSTRAINT game_content_modes_check
    CHECK (cardinality(modes) > 0 AND modes <@ ARRAY['in_person', 'online']),
  ADD COLUMN is_adult boolean NOT NULL DEFAULT false;

-- ---------------------------------------------------------------------------
-- 2. Création et accès : le mode et la version adulte appartiennent à la salle
-- ---------------------------------------------------------------------------
DROP FUNCTION public.create_room(text, text, integer, text[], text, text);
CREATE FUNCTION public.create_room (
  p_name        text,
  p_visibility  text,
  p_max_players integer,
  p_game_ids    text[],
  p_nickname    text,
  p_avatar_key  text    DEFAULT 'moon'::text,
  p_play_mode   text    DEFAULT 'in_person'::text,
  p_is_adult    boolean DEFAULT false
)
  RETURNS TABLE (
    room_id   uuid,
    join_code text
  )
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
declare
  v_user_id uuid := auth.uid();
  v_room_id uuid;
  v_code text;
  v_alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  v_game_ids text[];
begin
  if v_user_id is null then
    raise exception 'Une session joueur est nécessaire.';
  end if;

  if char_length(trim(p_name)) not between 2 and 48 then
    raise exception 'Le nom de la salle doit contenir entre 2 et 48 caractères.';
  end if;

  if char_length(trim(p_nickname)) not between 2 and 24 then
    raise exception 'Le pseudo doit contenir entre 2 et 24 caractères.';
  end if;

  if p_visibility not in ('private', 'public') then
    raise exception 'Type de salle invalide.';
  end if;

  if coalesce(p_play_mode, '') not in ('in_person', 'online') then
    raise exception 'Mode de jeu invalide.';
  end if;

  if p_max_players is null or p_max_players not between 2 and 30 then
    raise exception 'Une salle accueille de 2 à 30 joueurs.';
  end if;

  if p_game_ids is null or cardinality(p_game_ids) = 0 then
    raise exception 'Sélectionne au moins un jeu.';
  end if;

  if not (p_game_ids <@ array[
    'photo-mystery',
    'lucky-wheel',
    'never-have-i-ever',
    'word-guess',
    'best-friends-quiz',
    'music-quiz',
    'most-likely',
    'truth-or-dare'
  ]::text[]) then
    raise exception 'Un ou plusieurs jeux sélectionnés sont inconnus.';
  end if;

  select array_agg(distinct game_id)
  into v_game_ids
  from unnest(p_game_ids) as game_id;

  loop
    v_code := '';
    for i in 1..6 loop
      v_code := v_code ||
        substr(v_alphabet, floor(random() * length(v_alphabet))::integer + 1, 1);
    end loop;

    exit when not exists (
      select 1
      from public.room_secrets rs
      where rs.join_code = v_code
    );
  end loop;

  insert into public.rooms (
    host_id, name, visibility, max_players, game_ids, play_mode, is_adult
  )
  values (
    v_user_id, trim(p_name), p_visibility, p_max_players, v_game_ids,
    p_play_mode, coalesce(p_is_adult, false)
  )
  returning id into v_room_id;

  insert into public.room_secrets as rs (room_id, join_code)
  values (v_room_id, v_code);

  insert into public.room_members (
    room_id, user_id, nickname, avatar_key
  )
  values (
    v_room_id, v_user_id, trim(p_nickname),
    coalesce(nullif(trim(p_avatar_key), ''), 'moon')
  );

  return query select v_room_id, v_code;
end;
$function$;

DROP FUNCTION public.join_room_by_code(text, text, text);
DROP FUNCTION public.join_public_room(uuid, text, text);
DROP FUNCTION public.join_room_internal(uuid, text, text, boolean);

CREATE FUNCTION public.join_room_internal (
  p_room_id        uuid,
  p_nickname       text,
  p_avatar_key     text,
  p_require_public boolean,
  p_adult_confirmed boolean
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
declare
  v_user_id uuid := auth.uid();
  v_room public.rooms%rowtype;
  v_count integer;
begin
  if v_user_id is null then
    raise exception 'Une session joueur est nécessaire.';
  end if;

  if char_length(trim(p_nickname)) not between 2 and 24 then
    raise exception 'Le pseudo doit contenir entre 2 et 24 caractères.';
  end if;

  select * into v_room
  from public.rooms
  where id = p_room_id
  for update;

  if not found or v_room.status <> 'waiting' then
    raise exception 'Cette salle est indisponible.';
  end if;

  if p_require_public and v_room.visibility <> 'public' then
    raise exception 'Cette salle n’est pas publique.';
  end if;

  if exists (
    select 1 from public.room_members
    where room_id = p_room_id
      and user_id = v_user_id
      and status = 'active'
  ) then
    update public.room_members
    set nickname = trim(p_nickname),
        last_seen_at = now()
    where room_id = p_room_id
      and user_id = v_user_id;

    return p_room_id;
  end if;

  -- Code PJ018 : le client demande alors de confirmer la majorité.
  if v_room.is_adult and p_adult_confirmed is not true then
    raise exception 'Cette salle est réservée aux adultes. Confirme que tu as 18 ans ou plus.'
      using errcode = 'PJ018';
  end if;

  select count(*) into v_count
  from public.room_members
  where room_id = p_room_id
    and status = 'active';

  if v_count >= v_room.max_players then
    raise exception 'Cette salle est complète.';
  end if;

  insert into public.room_members (
    room_id, user_id, nickname, avatar_key, status
  )
  values (
    p_room_id, v_user_id, trim(p_nickname),
    coalesce(nullif(trim(p_avatar_key), ''), 'moon'), 'active'
  )
  on conflict (room_id, user_id)
  do update set
    nickname = excluded.nickname,
    avatar_key = excluded.avatar_key,
    status = 'active',
    joined_at = now(),
    last_seen_at = now();

  return p_room_id;
end;
$function$;

CREATE FUNCTION public.join_room_by_code (
  p_code       text,
  p_nickname   text,
  p_avatar_key text DEFAULT 'moon'::text,
  p_adult_confirmed boolean DEFAULT false
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
declare
  v_room_id uuid;
begin
  select room_id into v_room_id
  from public.room_secrets
  where join_code = upper(trim(p_code));

  if v_room_id is null then
    return null;
  end if;

  return public.join_room_internal(
    v_room_id, p_nickname, p_avatar_key, false, p_adult_confirmed
  );
end;
$function$;

CREATE FUNCTION public.join_public_room (
  p_room_id    uuid,
  p_nickname   text,
  p_avatar_key text DEFAULT 'moon'::text,
  p_adult_confirmed boolean DEFAULT false
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
begin
  return public.join_room_internal(
    p_room_id, p_nickname, p_avatar_key, true, p_adult_confirmed
  );
end;
$function$;

DROP FUNCTION public.list_public_rooms();
CREATE FUNCTION public.list_public_rooms()
  RETURNS TABLE (
    id            uuid,
    name          text,
    max_players   integer,
    member_count  integer,
    host_nickname text,
    created_at    timestamp with time zone,
    play_mode     text,
    is_adult      boolean
  )
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  select
    r.id,
    r.name,
    r.max_players,
    count(m.id)::integer,
    coalesce(h.nickname, 'Hôte'),
    r.created_at,
    r.play_mode,
    r.is_adult
  from public.rooms r
  left join public.room_members h
    on h.room_id = r.id
    and h.user_id = r.host_id
    and h.status = 'active'
  left join public.room_members m
    on m.room_id = r.id
    and m.status = 'active'
  where r.visibility = 'public'
    and r.status = 'waiting'
  group by r.id, h.nickname
  order by r.created_at desc
  limit 50;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Tirage : le contenu suit le mode de la salle et la version choisie
-- ---------------------------------------------------------------------------

-- Priorités : jamais vu, ajouté par la salle, version adulte, puis hasard.
-- Un contenu propre au mode de la salle sort plus souvent qu'un contenu commun.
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
    AND (v_room.is_adult OR NOT gc.is_adult)
    AND (p_content_type IS NULL OR gc.content_type = p_content_type)
    AND (p_levels IS NULL OR gc.difficulty = ANY (p_levels) OR gc.is_adult)
  ORDER BY gc.id = ANY (v_used), gc.source = 'custom' DESC, gc.is_adult DESC,
           random() * CASE WHEN cardinality(gc.modes) = 1 THEN 0.5 ELSE 1 END
  LIMIT 1;

  IF v_content.id IS NULL THEN
    RAISE EXCEPTION 'Aucun contenu disponible pour ce jeu.';
  END IF;
  RETURN v_content;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Fonctions internes des jeux
-- ---------------------------------------------------------------------------

-- Remplace {joueur} par un autre participant, tiré au hasard.
CREATE FUNCTION public.name_player_internal (p_text text, p_room_id uuid, p_member_id uuid)
  RETURNS text
  LANGUAGE sql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  SELECT CASE WHEN p_text LIKE '%{joueur}%' THEN replace(p_text, '{joueur}', COALESCE((
    SELECT nickname FROM public.room_members
    WHERE room_id = p_room_id AND status = 'active' AND id <> p_member_id
    ORDER BY random() LIMIT 1
  ), 'quelqu’un')) ELSE p_text END;
$function$;

-- Prépare un mot : les indices restent secrets, seuls leurs horaires sont publics.
CREATE FUNCTION public.prepare_word_internal (
  p_payload jsonb, p_ends_at timestamptz, OUT public_data jsonb, OUT secret_data jsonb
)
  LANGUAGE plpgsql
  SET search_path TO 'public'
  AS $function$
DECLARE
  v_word text := p_payload ->> 'text';
  v_hints jsonb;
  v_times jsonb;
BEGIN
  SELECT jsonb_agg(jsonb_build_object('kind', kind, 'text', hint) ORDER BY progress),
         jsonb_agg(now() + (p_ends_at - now()) * progress ORDER BY progress)
  INTO v_hints, v_times
  FROM (VALUES
    (0.15::float8, 'mask', regexp_replace(v_word, '[^ ’''-]', '_', 'g')),
    (0.35, 'clue', p_payload #>> '{clues,0}'),
    (0.50, 'mask', left(v_word, 1) || regexp_replace(substr(v_word, 2), '[^ ’''-]', '_', 'g')),
    (0.65, 'clue', p_payload #>> '{clues,1}'),
    (0.80, 'mask', (
      SELECT string_agg(CASE WHEN position % 2 = 1 OR letter IN (' ', '’', '''', '-') THEN letter ELSE '_' END, '' ORDER BY position)
      FROM regexp_split_to_table(v_word, '') WITH ORDINALITY AS letters(letter, position)
    ))
  ) AS plan(progress, kind, hint)
  WHERE hint IS NOT NULL;

  public_data := jsonb_build_object(
    'category', p_payload ->> 'category', 'hints', '[]'::jsonb, 'hint_times', v_times, 'clues', '[]'::jsonb);
  secret_data := jsonb_build_object('word', v_word, 'hints', v_hints);
END;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Jeux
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
    v_content := public.pick_content_internal(
      p_session_game_id,
      NULL,
      CASE WHEN v_game.game_id = 'never-have-i-ever'
        THEN ARRAY(SELECT jsonb_array_elements_text(v_game.settings -> 'levels')) END
    );
  END IF;

  CASE v_game.game_id
    WHEN 'never-have-i-ever' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text', 'level',
        CASE WHEN v_content.is_adult THEN 'adult' ELSE v_content.difficulty END);
    WHEN 'most-likely', 'best-friends-quiz' THEN
      v_public := jsonb_build_object('prompt', v_content.payload ->> 'text');
    WHEN 'word-guess' THEN
      v_ends_at := now() + make_interval(secs => (v_game.settings ->> 'duration')::integer);
      SELECT word.public_data, word.secret_data INTO v_public, v_secret
      FROM public.prepare_word_internal(v_content.payload, v_ends_at) AS word;
      v_public := v_public || jsonb_build_object(
        'passes_left', (v_game.settings ->> 'max_passes')::integer, 'ends_at', v_ends_at);
    WHEN 'music-quiz' THEN
      v_secret := jsonb_build_object('title', v_content.payload ->> 'title', 'artist', v_content.payload ->> 'artist');
      v_public := jsonb_build_object('melody', v_content.payload ->> 'melody', 'tempo', v_content.payload -> 'tempo');
    WHEN 'lucky-wheel' THEN
      v_public := jsonb_build_object(
        'categories', v_game.settings -> 'categories', 'spins', 0,
        'respins_left', COALESCE((v_game.settings ->> 'max_respins')::integer, 0));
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
        'respins_left', v_respins, 'responses', '{}'::jsonb)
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
        'answered', '[]'::jsonb, 'solved_by', '[]'::jsonb)
  WHERE id = p_round_id;
END;
$function$;

-- Publie les indices dont l'heure est passée. Sans effet si elle est appelée trop tôt :
-- n'importe quel joueur peut la déclencher, seule l'horloge du serveur décide.
CREATE FUNCTION public.reveal_word_hint (p_round_id uuid)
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
  IF c.game_id <> 'word-guess' OR c.status <> 'active' OR NOT c.is_open THEN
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

-- Indice écrit par le présentateur, pour les joueurs à distance.
CREATE FUNCTION public.send_word_clue (p_round_id uuid, p_text text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_text text := regexp_replace(trim(COALESCE(p_text, '')), '\s+', ' ', 'g');
  v_clues jsonb;
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id <> 'word-guess' OR NOT c.is_player THEN
    RAISE EXCEPTION 'Seul le présentateur peut envoyer un indice.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open OR now() > (c.round_data ->> 'ends_at')::timestamptz THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;
  IF char_length(v_text) NOT BETWEEN 2 AND 80 THEN
    RAISE EXCEPTION 'Un indice contient entre 2 et 80 caractères.';
  END IF;
  IF position(public.normalize_answer_internal(c.secret_data ->> 'word')
       IN public.normalize_answer_internal(v_text)) > 0 THEN
    RAISE EXCEPTION 'Ton indice contient le mot secret. Trouve une autre formulation.';
  END IF;
  v_clues := COALESCE(c.round_data -> 'clues', '[]'::jsonb);
  IF jsonb_array_length(v_clues) >= 10 THEN
    RAISE EXCEPTION 'Tu as déjà envoyé dix indices pour ce mot.';
  END IF;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('clues', v_clues || to_jsonb(v_text))
  WHERE id = p_round_id;
END;
$function$;

-- À distance, une vérité ou un défi se relève par écrit. La réponse est publique
-- dès l'envoi et reste modifiable jusqu'à la fin de la manche.
CREATE FUNCTION public.submit_challenge_response (p_round_id uuid, p_text text)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_text text := trim(COALESCE(p_text, ''));
BEGIN
  SELECT * INTO c FROM public.round_context_internal(p_round_id);
  IF c.game_id NOT IN ('lucky-wheel', 'truth-or-dare') THEN
    RAISE EXCEPTION 'Ce jeu n’utilise pas de réponse publique.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open OR c.round_data ? 'passed' OR NOT c.round_data ? 'text' THEN
    RAISE EXCEPTION 'Cette manche n’accepte pas de réponse.';
  END IF;
  IF NOT c.is_player AND COALESCE(c.round_data ->> 'category', '') NOT IN ('group', 'duel') THEN
    RAISE EXCEPTION 'Seul le joueur désigné peut répondre.';
  END IF;
  IF char_length(v_text) NOT BETWEEN 1 AND 280 THEN
    RAISE EXCEPTION 'La réponse doit contenir entre 1 et 280 caractères.';
  END IF;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('responses',
    COALESCE(c.round_data -> 'responses', '{}'::jsonb) || jsonb_build_object(c.member_id, v_text))
  WHERE id = p_round_id;
END;
$function$;

CREATE OR REPLACE FUNCTION public.add_custom_content (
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
    WHEN 'lucky-wheel' THEN p_content_type IN ('action', 'truth', 'imitation', 'question', 'group', 'duel')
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

-- ---------------------------------------------------------------------------
-- 6. Droits d'exécution
-- ---------------------------------------------------------------------------
DO $block$
DECLARE
  f regprocedure;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.join_room_internal(uuid,text,text,boolean,boolean)',
    'public.name_player_internal(text,uuid,uuid)',
    'public.prepare_word_internal(jsonb,timestamptz)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated, service_role', f);
  END LOOP;

  FOREACH f IN ARRAY ARRAY[
    'public.create_room(text,text,integer,text[],text,text,text,boolean)',
    'public.join_room_by_code(text,text,text,boolean)',
    'public.join_public_room(uuid,text,text,boolean)',
    'public.list_public_rooms()',
    'public.reveal_word_hint(uuid)',
    'public.send_word_clue(uuid,text)',
    'public.submit_challenge_response(uuid,text)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$block$;

-- ---------------------------------------------------------------------------
-- 7. Bibliothèque : ce qui existait déjà
-- ---------------------------------------------------------------------------

-- Défis à voix haute ou avec le corps : réservés aux joueurs réunis.
UPDATE public.game_content
SET modes = '{in_person}'
WHERE source = 'built_in'
  AND (game_id, content_type) IN (
    ('truth-or-dare', 'dare'), ('lucky-wheel', 'action'), ('lucky-wheel', 'imitation'), ('lucky-wheel', 'group'))
  AND payload ->> 'text' NOT IN (
    'Invente un slogan pour l’objet le plus proche de toi.',
    'Raconte ta journée façon bande-annonce de film.',
    'Fais un compliment sincère à chaque joueur.',
    'Présente la météo de demain comme à la télévision.',
    'Inventez une histoire : chacun ajoute un mot.');

-- Deux indices par mot, du plus vague au plus précis.
UPDATE public.game_content gc
SET payload = gc.payload || jsonb_build_object('clues', jsonb_build_array(library.vague, library.precise)),
    updated_at = now()
FROM (VALUES
  ('Téléphone', 'On le consulte dès le réveil', 'Il sonne et il prend des photos'),
  ('Poubelle', 'On la sort régulièrement', 'On y jette les déchets'),
  ('Parapluie', 'On l’oublie souvent quelque part', 'On l’ouvre quand il pleut'),
  ('Miroir', 'On lui fait face chaque matin', 'Il renvoie ton reflet'),
  ('Valise', 'Elle est toujours trop pleine', 'Elle roule derrière les voyageurs'),
  ('Oreiller', 'Il est moelleux', 'On y pose la tête pour dormir'),
  ('Échelle', 'Elle aide à prendre de la hauteur', 'On grimpe sur ses barreaux'),
  ('Réveil', 'Peu de gens l’aiment', 'Il sonne le matin'),
  ('Chocolat', 'Il fond facilement', 'Noir, au lait ou blanc'),
  ('Pastèque', 'On la mange surtout en été', 'Verte dehors, rouge dedans'),
  ('Crêpe', 'On la fait sauter', 'La star de la Chandeleur'),
  ('Piment', 'Il faut s’en méfier', 'Il met la bouche en feu'),
  ('Fromage', 'La France en a des centaines', 'Le camembert en est un'),
  ('Pizza', 'On la partage en parts', 'Elle vient de Naples'),
  ('Girafe', 'Elle voit tout de très haut', 'Elle a un cou immense'),
  ('Pingouin', 'Il aime le grand froid', 'Il semble porter un smoking'),
  ('Crocodile', 'Il se cache dans l’eau', 'Reptile aux grandes mâchoires'),
  ('Papillon', 'Il a connu une autre vie', 'C’est une ancienne chenille'),
  ('Hérisson', 'Il sort surtout la nuit', 'Il se roule en boule piquante'),
  ('Perroquet', 'Il est très coloré', 'L’oiseau qui répète tout'),
  ('Astronaute', 'Son bureau est très loin', 'Thomas Pesquet en est un'),
  ('Pompier', 'Il arrive toujours en urgence', 'Il éteint les incendies'),
  ('Boulanger', 'Il se lève très tôt', 'Il pétrit la pâte et cuit des baguettes'),
  ('Magicien', 'Il cache toujours quelque chose', 'Il sort un lapin de son chapeau'),
  ('Dentiste', 'On repousse souvent sa visite', 'Il soigne les caries'),
  ('Pyjama', 'Parfait pour cette soirée', 'On le porte pour dormir'),
  ('Chaussette', 'Elle perd souvent sa jumelle', 'Elle se glisse dans la chaussure'),
  ('Écharpe', 'On la sort en hiver', 'Elle s’enroule autour du cou'),
  ('Plage', 'On y va avec une serviette', 'Du sable au bord de la mer'),
  ('Volcan', 'Il peut dormir des siècles', 'Il crache de la lave'),
  ('Bibliothèque', 'On y chuchote', 'On y emprunte des livres'),
  ('Aéroport', 'On y attend beaucoup', 'Les avions y décollent'),
  ('Football', 'Il rassemble des milliards de gens', 'Onze joueurs et un ballon rond'),
  ('Camping', 'On y dort près de la nature', 'On y plante sa tente'),
  ('Karaoké', 'Il faut oser se lancer', 'On y chante en suivant les paroles'),
  ('Anniversaire', 'Il revient chaque année', 'On y souffle des bougies'),
  ('Mariage', 'On s’y habille très bien', 'On y échange des alliances'),
  ('Orage', 'Il fait peur à certains animaux', 'Des éclairs et du tonnerre'),
  ('Arc-en-ciel', 'Il disparaît vite', 'Sept couleurs après la pluie'),
  ('Désert', 'On y croise peu de monde', 'Du sable, des dunes et des chameaux')
) AS library(word, vague, precise)
WHERE gc.source = 'built_in' AND gc.game_id = 'word-guess' AND gc.payload ->> 'text' = library.word;

-- ---------------------------------------------------------------------------
-- 8. Bibliothèque : nouveaux contenus
--    mode : « both », « in_person » ou « online » (réalisable par écrit).
--    {joueur} est remplacé par un autre participant.
-- ---------------------------------------------------------------------------
INSERT INTO public.game_content (game_id, content_type, difficulty, modes, is_adult, payload)
SELECT game_id, content_type, difficulty,
       CASE mode WHEN 'both' THEN ARRAY['in_person', 'online'] ELSE ARRAY[mode] END,
       is_adult, jsonb_build_object('text', text)
FROM (VALUES
  -- Je n'ai jamais
  ('never-have-i-ever', 'prompt', 'easy', 'online', false, 'Je n’ai jamais parlé pendant une minute avec le micro coupé.'),
  ('never-have-i-ever', 'prompt', 'easy', 'online', false, 'Je n’ai jamais fait une visio en bas de pyjama.'),
  ('never-have-i-ever', 'prompt', 'medium', 'online', false, 'Je n’ai jamais prétendu avoir une mauvaise connexion pour raccrocher.'),
  ('never-have-i-ever', 'prompt', 'medium', 'online', false, 'Je n’ai jamais supprimé un message avant que l’autre le lise.'),
  ('never-have-i-ever', 'prompt', 'hard', 'online', false, 'Je n’ai jamais aimé par erreur une très vieille photo de quelqu’un.'),
  ('never-have-i-ever', 'prompt', 'easy', 'in_person', false, 'Je n’ai jamais vidé le frigo de quelqu’un ici présent.'),
  ('never-have-i-ever', 'prompt', 'easy', 'in_person', false, 'Je n’ai jamais dormi chez quelqu’un de ce groupe.'),
  ('never-have-i-ever', 'prompt', 'medium', 'in_person', false, 'Je n’ai jamais emprunté un vêtement à quelqu’un ici sans le rendre.'),
  ('never-have-i-ever', 'prompt', 'medium', 'in_person', false, 'Je n’ai jamais fait semblant d’aimer un plat préparé par quelqu’un ici.'),
  ('never-have-i-ever', 'prompt', 'hard', 'in_person', false, 'Je n’ai jamais parlé dans son dos d’une personne présente ce soir.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais eu une aventure d’un soir.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais envoyé un message torride à la mauvaise personne.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais embrassé deux personnes le même soir.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais recouché avec un ex.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais craqué pour un collègue.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais pris un bain de minuit sans maillot.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais failli me faire surprendre dans un moment intime.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais oublié le prénom de la personne à mon réveil.'),
  ('never-have-i-ever', 'prompt', 'hard', 'both', true, 'Je n’ai jamais simulé.'),
  ('never-have-i-ever', 'prompt', 'hard', 'in_person', true, 'Je n’ai jamais trouvé une personne de cette pièce très attirante.'),
  ('never-have-i-ever', 'prompt', 'hard', 'in_person', true, 'Je n’ai jamais rêvé d’embrasser quelqu’un ici présent.'),
  ('never-have-i-ever', 'prompt', 'hard', 'online', true, 'Je n’ai jamais envoyé une photo très suggestive de moi.'),
  ('never-have-i-ever', 'prompt', 'hard', 'online', true, 'Je n’ai jamais flirté avec deux personnes en même temps par message.'),

  -- Le plus susceptible
  ('most-likely', 'prompt', NULL, 'online', false, 'Qui enverrait un message vocal de dix minutes ?'),
  ('most-likely', 'prompt', NULL, 'online', false, 'Qui oublierait de couper son micro au pire moment ?'),
  ('most-likely', 'prompt', NULL, 'online', false, 'Qui répondrait « mdr » sans avoir souri ?'),
  ('most-likely', 'prompt', NULL, 'online', false, 'Qui a cent onglets ouverts en ce moment ?'),
  ('most-likely', 'prompt', NULL, 'online', false, 'Qui tomberait dans le piège d’un faux concours en ligne ?'),
  ('most-likely', 'prompt', NULL, 'in_person', false, 'Qui finira la soirée debout sur le canapé ?'),
  ('most-likely', 'prompt', NULL, 'in_person', false, 'Qui a déjà repéré les meilleurs en-cas de la pièce ?'),
  ('most-likely', 'prompt', NULL, 'in_person', false, 'Qui partira sans aider à ranger ?'),
  ('most-likely', 'prompt', NULL, 'in_person', false, 'Qui tiendrait le plus longtemps sans parler, là, maintenant ?'),
  ('most-likely', 'prompt', NULL, 'in_person', false, 'Qui oubliera quelque chose ici en partant ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui a le passé amoureux le plus mouvementé ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui embrasserait un inconnu dès le premier soir ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui recontacterait un ex à deux heures du matin ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui cache le mieux ses fantasmes ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui finirait sur une plage naturiste sans l’avoir prévu ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui séduirait quelqu’un uniquement avec sa voix ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui écrirait le meilleur roman érotique ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui oserait un strip-tease pour un pari ?'),
  ('most-likely', 'prompt', NULL, 'both', true, 'Qui a le tiroir secret le mieux rempli ?'),
  ('most-likely', 'prompt', NULL, 'in_person', true, 'Qui a le regard le plus séducteur ce soir ?'),
  ('most-likely', 'prompt', NULL, 'online', true, 'Qui se tromperait de conversation avec un message coquin ?'),

  -- Qui connaît mieux qui ?
  ('best-friends-quiz', 'prompt', NULL, 'online', false, 'Quel emoji utilises-tu le plus ?'),
  ('best-friends-quiz', 'prompt', NULL, 'online', false, 'Que vois-tu juste derrière ton écran ?'),
  ('best-friends-quiz', 'prompt', NULL, 'online', false, 'Qu’as-tu sur ton fond d’écran ?'),
  ('best-friends-quiz', 'prompt', NULL, 'online', false, 'Dans quelle pièce joues-tu en ce moment ?'),
  ('best-friends-quiz', 'prompt', NULL, 'in_person', false, 'Quel objet de cette pièce emporterais-tu chez toi ?'),
  ('best-friends-quiz', 'prompt', NULL, 'in_person', false, 'À côté de qui préfères-tu t’asseoir ce soir ?'),
  ('best-friends-quiz', 'prompt', NULL, 'in_person', false, 'À quelle heure voudras-tu rentrer ce soir ?'),
  ('best-friends-quiz', 'prompt', NULL, 'in_person', false, 'Qui t’a le plus fait rire depuis ton arrivée ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Qu’est-ce qui te fait craquer en premier chez quelqu’un ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Quel est ton type de personne idéal ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Quelle célébrité inviterais-tu pour une nuit ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Quelle tenue te rend irrésistible ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Quel est ton plus gros tue-l’amour ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Quelle chanson mets-tu pour un moment à deux ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Où rêverais-tu de passer une nuit torride ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Au bout de combien de rendez-vous embrasses-tu ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Lumière allumée ou éteinte ?'),
  ('best-friends-quiz', 'prompt', NULL, 'both', true, 'Quel est ton meilleur atout de séduction ?'),

  -- Action ou Vérité
  ('truth-or-dare', 'truth', NULL, 'online', false, 'Quelle est la dernière recherche que tu as faite sur Internet ?'),
  ('truth-or-dare', 'truth', NULL, 'online', false, 'Que fais-tu vraiment pendant les appels ennuyeux ?'),
  ('truth-or-dare', 'truth', NULL, 'online', false, 'Combien de messages non lus as-tu en ce moment ?'),
  ('truth-or-dare', 'truth', NULL, 'in_person', false, 'Quelle a été ta première impression de {joueur} ?'),
  ('truth-or-dare', 'truth', NULL, 'in_person', false, 'Avec qui ici partirais-tu en vacances demain ?'),
  ('truth-or-dare', 'truth', NULL, 'in_person', false, 'Quelle qualité envies-tu à {joueur} ?'),
  ('truth-or-dare', 'dare', NULL, 'in_person', false, 'Échange ta place avec {joueur} et imite sa façon de s’asseoir.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', false, 'Fais deviner un film à {joueur} uniquement en mimant.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Écris un poème de quatre vers sur {joueur}.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Raconte ton dernier repas uniquement avec des emojis.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Écris une phrase avec les yeux fermés et envoie-la sans la corriger.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Écris une petite annonce pour vendre l’objet à ta gauche.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Décris {joueur} comme un personnage de jeu vidéo.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Invente une excuse absurde pour un retard de trois jours.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Résume ton film préféré en cinq mots seulement.'),
  ('truth-or-dare', 'dare', NULL, 'online', false, 'Écris un avis cinq étoiles sur {joueur}.'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Quel est ton fantasme le plus avouable ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Quel est l’endroit le plus insolite où tu as embrassé quelqu’un ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Quel a été ton pire rendez-vous amoureux ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Qu’est-ce qui t’attire immédiatement chez quelqu’un ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Quel message coquin as-tu déjà regretté d’avoir envoyé ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Quelle est ta technique de séduction la plus efficace ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'As-tu déjà craqué pour l’ex d’un ami ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Qu’aimerais-tu oser au lit sans l’avoir jamais demandé ?'),
  ('truth-or-dare', 'truth', NULL, 'both', true, 'Quelle est ta plus grande gêne dans un moment intime ?'),
  ('truth-or-dare', 'truth', NULL, 'in_person', true, 'Qui ici embrasserais-tu si tu devais choisir ?'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Dis une phrase banale à {joueur} avec ta voix la plus sensuelle.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Si {joueur} est d’accord, dansez un slow pendant trente secondes.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Si {joueur} est d’accord, masse-lui les épaules pendant trente secondes.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Fais ta plus belle déclaration d’amour à {joueur}, un genou à terre.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Défile devant le groupe comme dans une publicité pour un parfum très sensuel.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Soutiens le regard de {joueur} pendant vingt secondes sans rire.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Mange quelque chose de la façon la plus séduisante possible.'),
  ('truth-or-dare', 'dare', NULL, 'in_person', true, 'Mime ta technique de drague et laisse le groupe la commenter.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Écris à {joueur} ta meilleure phrase d’accroche.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Décris une pizza comme dans un roman érotique.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Raconte une nuit torride uniquement avec des emojis.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Écris ton annonce de rencontre la plus provocante, en deux phrases.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Invente le titre du film coquin inspiré de ta vie.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Décris le rendez-vous parfait que tu proposerais à {joueur}.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Rends une notice de meuble en kit aussi sensuelle que possible.'),
  ('truth-or-dare', 'dare', NULL, 'online', true, 'Avoue un fantasme en trois mots, et laisse les autres imaginer la suite.'),

  -- La Roue : sur place
  ('lucky-wheel', 'action', NULL, 'in_person', false, 'Construis la plus haute tour possible avec trois objets proches.'),
  ('lucky-wheel', 'action', NULL, 'in_person', false, 'Fais le tour de la pièce comme un mannequin sur un podium.'),
  ('lucky-wheel', 'imitation', NULL, 'in_person', false, 'Imite {joueur} jusqu’à ce que le groupe devine de qui il s’agit.'),
  ('lucky-wheel', 'group', NULL, 'in_person', false, 'Tout le monde échange de place en moins de dix secondes.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', false, 'Pierre-feuille-ciseaux contre {joueur}, en trois manches.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', false, 'Duel de regards avec {joueur} : le premier qui rit s’arrête.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', false, 'Duel de danse avec {joueur} : vingt secondes chacun.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', false, 'Toi et {joueur}, tenez sur un pied le plus longtemps possible.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', false, 'Duel de grimaces avec {joueur} : le groupe choisit sa préférée.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', false, 'Toi et {joueur}, citez des fruits à tour de rôle sans hésiter.'),
  -- La Roue : à distance
  ('lucky-wheel', 'action', NULL, 'online', false, 'Écris une phrase uniquement avec la touche du milieu de ton clavier prédictif.'),
  ('lucky-wheel', 'action', NULL, 'online', false, 'Invente le nom et le slogan d’une boutique tenue par {joueur}.'),
  ('lucky-wheel', 'action', NULL, 'online', false, 'Écris un message de vœux pour un événement qui n’existe pas.'),
  ('lucky-wheel', 'action', NULL, 'online', false, 'Décris ce que tu vois autour de toi comme un agent immobilier.'),
  ('lucky-wheel', 'action', NULL, 'online', false, 'Écris une phrase où chaque mot commence par la première lettre de ton pseudo.'),
  ('lucky-wheel', 'action', NULL, 'online', false, 'Invente une règle absurde pour cette soirée.'),
  ('lucky-wheel', 'imitation', NULL, 'online', false, 'Écris un message comme l’enverrait {joueur}.'),
  ('lucky-wheel', 'imitation', NULL, 'online', false, 'Annonce une pause pipi dans le style d’un roi du Moyen Âge.'),
  ('lucky-wheel', 'imitation', NULL, 'online', false, 'Demande un verre d’eau comme un pirate.'),
  ('lucky-wheel', 'imitation', NULL, 'online', false, 'Commente cette partie comme un journaliste sportif.'),
  ('lucky-wheel', 'imitation', NULL, 'online', false, 'Écris un avis de restaurant comme un critique très déçu.'),
  ('lucky-wheel', 'imitation', NULL, 'online', false, 'Explique Internet comme le ferait une personne de l’an 1800.'),
  ('lucky-wheel', 'group', NULL, 'online', false, 'Chacun résume sa semaine en trois emojis.'),
  ('lucky-wheel', 'group', NULL, 'online', false, 'Chacun écrit le premier mot qui lui vient en pensant à {joueur}.'),
  ('lucky-wheel', 'group', NULL, 'online', false, 'Chacun propose un titre de film pour raconter cette soirée.'),
  ('lucky-wheel', 'group', NULL, 'online', false, 'Chacun écrit un animal : y aura-t-il deux réponses identiques ?'),
  ('lucky-wheel', 'group', NULL, 'online', false, 'Chacun révèle l’objet le plus étrange posé près de lui.'),
  ('lucky-wheel', 'duel', NULL, 'online', false, 'Toi et {joueur}, écrivez chacun la blague la plus nulle possible.'),
  ('lucky-wheel', 'duel', NULL, 'online', false, 'Toi et {joueur}, décrivez-vous l’un l’autre en trois mots.'),
  ('lucky-wheel', 'duel', NULL, 'online', false, 'Toi et {joueur}, inventez chacun un super-héros inutile.'),
  ('lucky-wheel', 'duel', NULL, 'online', false, 'Toi et {joueur}, trouvez la meilleure excuse pour sécher une réunion.'),
  ('lucky-wheel', 'duel', NULL, 'online', false, 'Toi et {joueur}, écrivez chacun une rime en « -ama ».'),
  ('lucky-wheel', 'duel', NULL, 'online', false, 'Toi et {joueur}, racontez un film connu avec trois emojis.'),
  -- La Roue : version adulte
  ('lucky-wheel', 'truth', NULL, 'both', true, 'Quelle est la chose la plus folle que tu aies faite par amour ?'),
  ('lucky-wheel', 'truth', NULL, 'both', true, 'Quel est ton plaisir coupable le plus inavouable ?'),
  ('lucky-wheel', 'truth', NULL, 'both', true, 'As-tu déjà menti sur ton nombre de conquêtes ?'),
  ('lucky-wheel', 'truth', NULL, 'both', true, 'Quel est ton souvenir amoureux le plus embarrassant ?'),
  ('lucky-wheel', 'truth', NULL, 'both', true, 'Quelle partie du corps regardes-tu en premier ?'),
  ('lucky-wheel', 'question', NULL, 'both', true, 'Une nuit avec une célébrité : laquelle ?'),
  ('lucky-wheel', 'question', NULL, 'both', true, 'Une nuit parfaite ou dix bons rendez-vous ?'),
  ('lucky-wheel', 'question', NULL, 'both', true, 'Quel personnage de fiction te fait fantasmer ?'),
  ('lucky-wheel', 'question', NULL, 'both', true, 'Renoncer aux baisers ou au chocolat pendant un an ?'),
  ('lucky-wheel', 'question', NULL, 'both', true, 'Quel accessoire trouves-tu le plus sexy ?'),
  ('lucky-wheel', 'action', NULL, 'in_person', true, 'Fais ta démarche la plus sensuelle jusqu’à la porte et reviens.'),
  ('lucky-wheel', 'action', NULL, 'in_person', true, 'Murmure un compliment osé à l’oreille de {joueur}, avec son accord.'),
  ('lucky-wheel', 'action', NULL, 'in_person', true, 'Ajoute « au lit » à la fin de tes phrases jusqu’à la prochaine manche.'),
  ('lucky-wheel', 'action', NULL, 'in_person', true, 'Enlève une chaussette comme dans un spectacle de cabaret.'),
  ('lucky-wheel', 'action', NULL, 'in_person', true, 'Danse vingt secondes comme dans un clip très caliente.'),
  ('lucky-wheel', 'action', NULL, 'online', true, 'Écris trois phrases banales en ajoutant « au lit » à la fin.'),
  ('lucky-wheel', 'action', NULL, 'online', true, 'Écris le message le plus torride possible sans un seul mot osé.'),
  ('lucky-wheel', 'action', NULL, 'online', true, 'Invente un cocktail aphrodisiaque : nom, recette et effet.'),
  ('lucky-wheel', 'action', NULL, 'online', true, 'Écris ta biographie de séducteur ou de séductrice en une phrase.'),
  ('lucky-wheel', 'action', NULL, 'online', true, 'Compose un compliment très osé, mais élégant, pour {joueur}.'),
  ('lucky-wheel', 'imitation', NULL, 'in_person', true, 'Imite une voix de téléphone rose qui vend des assurances.'),
  ('lucky-wheel', 'imitation', NULL, 'in_person', true, 'Imite quelqu’un qui drague très mal dans un bar.'),
  ('lucky-wheel', 'imitation', NULL, 'in_person', true, 'Lis un texto ordinaire comme dans un film érotique.'),
  ('lucky-wheel', 'imitation', NULL, 'in_person', true, 'Imite {joueur} en plein rendez-vous galant.'),
  ('lucky-wheel', 'imitation', NULL, 'in_person', true, 'Imite un masseur beaucoup trop sûr de lui.'),
  ('lucky-wheel', 'imitation', NULL, 'online', true, 'Écris une recette de crêpes façon roman érotique.'),
  ('lucky-wheel', 'imitation', NULL, 'online', true, 'Écris comme {joueur} en plein flirt.'),
  ('lucky-wheel', 'imitation', NULL, 'online', true, 'Écris une déclaration d’amour dans le style d’un contrôleur des impôts.'),
  ('lucky-wheel', 'imitation', NULL, 'online', true, 'Écris une phrase de drague digne d’un vampire.'),
  ('lucky-wheel', 'imitation', NULL, 'online', true, 'Commente un premier baiser comme un match de football.'),
  ('lucky-wheel', 'group', NULL, 'in_person', true, 'Chacun mime sa meilleure technique de drague.'),
  ('lucky-wheel', 'group', NULL, 'in_person', true, 'À trois, tout le monde pointe la personne la plus séductrice.'),
  ('lucky-wheel', 'group', NULL, 'in_person', true, 'Chacun avoue son dernier coup de cœur, sans donner de nom.'),
  ('lucky-wheel', 'group', NULL, 'in_person', true, 'Inventez une histoire coquine : chacun ajoute une phrase.'),
  ('lucky-wheel', 'group', NULL, 'in_person', true, 'Chacun dit « bonjour » de la façon la plus sensuelle possible.'),
  ('lucky-wheel', 'group', NULL, 'online', true, 'Chacun écrit sa pire phrase de drague.'),
  ('lucky-wheel', 'group', NULL, 'online', true, 'Chacun décrit sa vie amoureuse avec trois emojis.'),
  ('lucky-wheel', 'group', NULL, 'online', true, 'Chacun avoue son plus gros tue-l’amour.'),
  ('lucky-wheel', 'group', NULL, 'online', true, 'Chacun invente un titre de roman érotique.'),
  ('lucky-wheel', 'group', NULL, 'online', true, 'Chacun note sa dernière relation avec un titre de film.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', true, 'Duel de séduction avec {joueur} : le groupe désigne le regard le plus troublant.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', true, 'Toi et {joueur}, improvisez une scène de rupture très dramatique.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', true, 'Toi et {joueur}, improvisez un premier rendez-vous catastrophique.'),
  ('lucky-wheel', 'duel', NULL, 'in_person', true, 'Duel de voix sensuelle avec {joueur} : dites « aspirateur ».'),
  ('lucky-wheel', 'duel', NULL, 'in_person', true, 'Toi et {joueur}, échangez des compliments osés : le premier qui rit s’arrête.'),
  ('lucky-wheel', 'duel', NULL, 'online', true, 'Toi et {joueur}, écrivez chacun la meilleure phrase d’accroche.'),
  ('lucky-wheel', 'duel', NULL, 'online', true, 'Toi et {joueur}, écrivez chacun le pire texto d’après-rendez-vous.'),
  ('lucky-wheel', 'duel', NULL, 'online', true, 'Toi et {joueur}, rendez le mot « aspirateur » sensuel en une phrase.'),
  ('lucky-wheel', 'duel', NULL, 'online', true, 'Toi et {joueur}, inventez chacun un fantasme complètement absurde.'),
  ('lucky-wheel', 'duel', NULL, 'online', true, 'Toi et {joueur}, écrivez chacun un titre de film coquin.')
) AS library(game_id, content_type, difficulty, mode, is_adult, text);

INSERT INTO public.game_content (game_id, content_type, is_adult, payload)
SELECT 'word-guess', 'word', is_adult,
       jsonb_build_object('text', word, 'category', category, 'clues', jsonb_build_array(vague, precise))
FROM (VALUES
  (false, 'Trampoline', 'Loisir', 'Il fait beaucoup rire les enfants', 'On saute et on rebondit dessus'),
  (false, 'Sous-marin', 'Transport', 'Il voyage sans voir le soleil', 'Il navigue au fond de la mer'),
  (false, 'Fantôme', 'Imaginaire', 'On ne sait pas s’il existe', 'Il hante les vieux châteaux sous un drap'),
  (false, 'Tatouage', 'Corps', 'On y réfléchit longtemps', 'Un dessin à l’encre sur la peau'),
  (false, 'Toboggan', 'Loisir', 'Il faut d’abord monter', 'On glisse dessus au parc'),
  (false, 'Moustique', 'Animal', 'Il gâche les nuits d’été', 'Il pique et il fait bzzz'),
  (false, 'Casserole', 'Objet', 'Elle chauffe souvent', 'On y fait bouillir l’eau des pâtes'),
  (false, 'Guirlande', 'Objet', 'Elle sort une fois par an', 'Elle décore le sapin'),
  (true, 'Séduction', 'Charme', 'Tout est dans le regard', 'L’art de plaire à quelqu’un'),
  (true, 'Lingerie', 'Charme', 'On la choisit avec soin', 'Dentelle portée sous les vêtements'),
  (true, 'Strip-tease', 'Spectacle', 'Il se fait en musique', 'On y enlève ses habits un par un'),
  (true, 'Menottes', 'Accessoire', 'Les policiers en ont aussi', 'Elles attachent les poignets'),
  (true, 'Suçon', 'Corps', 'On le cache sous un foulard', 'Une marque laissée dans le cou'),
  (true, 'Kamasutra', 'Livre', 'Il vient de l’Inde ancienne', 'Un livre connu pour ses positions'),
  (true, 'Aphrodisiaque', 'Charme', 'Les huîtres auraient cette réputation', 'Il réveille le désir'),
  (true, 'Nudiste', 'Personne', 'Il voyage léger', 'Il bronze sans maillot'),
  (true, 'Infidélité', 'Amour', 'Elle finit souvent par se savoir', 'Tromper son partenaire'),
  (true, 'Massage', 'Détente', 'Il se fait souvent avec de l’huile', 'Des mains qui détendent le dos'),
  (true, 'Célibataire', 'Amour', 'Certains adorent l’être', 'Sans partenaire à la Saint-Valentin'),
  (true, 'Nuisette', 'Vêtement', 'Elle est légère et courte', 'Tenue de nuit en satin'),
  (true, 'Orgasme', 'Intimité', 'Certains le simulent', 'On l’appelle aussi la petite mort'),
  (true, 'Préservatif', 'Intimité', 'Mieux vaut en avoir un sur soi', 'Il protège pendant les rapports')
) AS words(is_adult, word, category, vague, precise);

COMMIT;
