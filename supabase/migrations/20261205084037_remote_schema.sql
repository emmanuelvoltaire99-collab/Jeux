SET local check_function_bodies = off;

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON SEQUENCES FROM "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON SEQUENCES FROM "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON SEQUENCES FROM "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON FUNCTIONS FROM "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON FUNCTIONS FROM "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON FUNCTIONS FROM "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON TABLES FROM "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON TABLES FROM "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" REVOKE ALL ON TABLES FROM "service_role";

CREATE TABLE "public"."game_answers" (
  "id"           uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "round_id"     uuid                     NOT NULL,
  "member_id"    uuid                     NOT NULL,
  "answer_text"  text,
  "answer_data"  jsonb                    NOT NULL DEFAULT '{}'::jsonb,
  "submitted_at" timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"   timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "game_answers_has_content" CHECK (((answer_text IS NOT NULL) OR (answer_data <> '{}'::jsonb))),
  CONSTRAINT "game_answers_one_per_player" UNIQUE (round_id, member_id),
  CONSTRAINT "game_answers_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."game_answers"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."game_answers" FROM "anon", "authenticated";

CREATE TABLE "public"."game_content" (
  "id"                   uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "game_id"              text                     NOT NULL,
  "content_type"         text                     NOT NULL,
  "source"               text                     NOT NULL DEFAULT 'built_in'::text,
  "language"             text                     NOT NULL DEFAULT 'fr'::text,
  "difficulty"           text,
  "room_id"              uuid,
  "created_by_member_id" uuid,
  "payload"              jsonb                    NOT NULL DEFAULT '{}'::jsonb,
  "approval_status"      text                     NOT NULL DEFAULT 'approved'::text,
  "is_active"            boolean                  NOT NULL DEFAULT true,
  "created_at"           timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at"           timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "game_content_difficulty" CHECK (((difficulty IS NULL) OR (difficulty = ANY (ARRAY['easy'::text, 'medium'::text, 'hard'::text])))),
  CONSTRAINT "game_content_pkey" PRIMARY KEY (id),
  CONSTRAINT "game_content_source_scope"
    CHECK ((((source = 'built_in'::text) AND (room_id IS NULL) AND (created_by_member_id IS NULL)) OR ((source = 'custom'::text) AND (room_id IS NOT NULL)))),
  CONSTRAINT "game_content_valid_approval" CHECK ((approval_status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]))),
  CONSTRAINT "game_content_valid_game"
    CHECK
    ((game_id = ANY (ARRAY['photo-mystery'::text, 'lucky-wheel'::text, 'never-have-i-ever'::text, 'word-guess'::text, 'best-friends-quiz'::text, 'music-quiz'::text,
    'most-likely'::text, 'truth-or-dare'::text]))),
  CONSTRAINT "game_content_valid_source" CHECK ((source = ANY (ARRAY['built_in'::text, 'custom'::text])))
);

ALTER TABLE "public"."game_content"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."game_content" FROM "anon", "authenticated";

CREATE TABLE "public"."game_rounds" (
  "id"                uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "session_game_id"   uuid                     NOT NULL,
  "round_number"      integer                  NOT NULL,
  "status"            text                     NOT NULL DEFAULT 'ready'::text,
  "current_player_id" uuid,
  "content_id"        uuid,
  "round_data"        jsonb                    NOT NULL DEFAULT '{}'::jsonb,
  "secret_data"       jsonb                    NOT NULL DEFAULT '{}'::jsonb,
  "started_at"        timestamp with time zone,
  "locked_at"         timestamp with time zone,
  "revealed_at"       timestamp with time zone,
  "finished_at"       timestamp with time zone,
  "created_at"        timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "game_rounds_number" CHECK (((round_number >= 1) AND (round_number <= 5))),
  CONSTRAINT "game_rounds_pkey" PRIMARY KEY (id),
  CONSTRAINT "game_rounds_unique" UNIQUE (session_game_id, round_number),
  CONSTRAINT "game_rounds_valid_status" CHECK ((status = ANY (ARRAY['ready'::text, 'active'::text, 'locked'::text, 'revealed'::text, 'skipped'::text])))
);

ALTER TABLE "public"."game_rounds"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."game_rounds" FROM "anon", "authenticated";

CREATE TABLE "public"."game_session_games" (
  "id"                    uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "session_id"            uuid                     NOT NULL,
  "game_id"               text                     NOT NULL,
  "round_count"           integer                  NOT NULL DEFAULT 5,
  "status"                text                     NOT NULL DEFAULT 'pending'::text,
  "settings"              jsonb                    NOT NULL DEFAULT '{}'::jsonb,
  "selected_by_member_id" uuid,
  "started_at"            timestamp with time zone,
  "finished_at"           timestamp with time zone,
  "created_at"            timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "game_session_games_pkey" PRIMARY KEY (id),
  CONSTRAINT "game_session_games_round_count" CHECK (((round_count >= 1) AND (round_count <= 5))),
  CONSTRAINT "game_session_games_unique" UNIQUE (session_id, game_id),
  CONSTRAINT "game_session_games_valid_game"
    CHECK
    ((game_id = ANY (ARRAY['photo-mystery'::text, 'lucky-wheel'::text, 'never-have-i-ever'::text, 'word-guess'::text, 'best-friends-quiz'::text, 'music-quiz'::text,
    'most-likely'::text, 'truth-or-dare'::text]))),
  CONSTRAINT "game_session_games_valid_status" CHECK ((status = ANY (ARRAY['pending'::text, 'active'::text, 'completed'::text, 'skipped'::text])))
);

ALTER TABLE "public"."game_session_games"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."game_session_games" FROM "anon", "authenticated";

CREATE TABLE "public"."game_sessions" (
  "id"          uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "room_id"     uuid                     NOT NULL,
  "status"      text                     NOT NULL DEFAULT 'active'::text,
  "created_at"  timestamp with time zone NOT NULL DEFAULT now(),
  "finished_at" timestamp with time zone,
  CONSTRAINT "game_sessions_pkey" PRIMARY KEY (id),
  CONSTRAINT "game_sessions_status_check" CHECK ((status = ANY (ARRAY['active'::text, 'finished'::text])))
);

ALTER TABLE "public"."game_sessions"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."game_sessions" FROM "anon", "authenticated";

CREATE TABLE "public"."game_votes" (
  "id"               uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "round_id"         uuid                     NOT NULL,
  "voter_member_id"  uuid                     NOT NULL,
  "target_member_id" uuid                     NOT NULL,
  "created_at"       timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "game_votes_no_self_vote" CHECK ((voter_member_id <> target_member_id)),
  CONSTRAINT "game_votes_one_per_player" UNIQUE (round_id, voter_member_id),
  CONSTRAINT "game_votes_pkey" PRIMARY KEY (id)
);

ALTER TABLE "public"."game_votes"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."game_votes" FROM "anon", "authenticated";

CREATE TABLE "public"."room_members" (
  "id"           uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "room_id"      uuid                     NOT NULL,
  "user_id"      uuid                     NOT NULL,
  "nickname"     text                     NOT NULL,
  "avatar_key"   text                     NOT NULL DEFAULT 'moon'::text,
  "status"       text                     NOT NULL DEFAULT 'active'::text,
  "joined_at"    timestamp with time zone NOT NULL DEFAULT now(),
  "last_seen_at" timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "room_members_nickname_check" CHECK (((char_length(TRIM(BOTH FROM nickname)) >= 2) AND (char_length(TRIM(BOTH FROM nickname)) <= 24))),
  CONSTRAINT "room_members_pkey" PRIMARY KEY (id),
  CONSTRAINT "room_members_room_id_user_id_key" UNIQUE (room_id, user_id),
  CONSTRAINT "room_members_status_check" CHECK ((status = ANY (ARRAY['active'::text, 'left'::text, 'kicked'::text])))
);

ALTER TABLE "public"."room_members"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."room_members" FROM "anon";

CREATE TABLE "public"."room_secrets" (
  "room_id"   uuid NOT NULL,
  "join_code" text NOT NULL,
  CONSTRAINT "room_secrets_join_code_key" UNIQUE (join_code),
  CONSTRAINT "room_secrets_pkey" PRIMARY KEY (room_id)
);

ALTER TABLE "public"."room_secrets"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."room_secrets" FROM "anon", "authenticated";

CREATE TABLE "public"."rooms" (
  "id"          uuid                     NOT NULL DEFAULT gen_random_uuid(),
  "host_id"     uuid                     NOT NULL,
  "name"        text                     NOT NULL,
  "visibility"  text                     NOT NULL,
  "status"      text                     NOT NULL DEFAULT 'waiting'::text,
  "max_players" integer                  NOT NULL,
  "game_ids"    text[]                   NOT NULL DEFAULT '{}'::text[],
  "created_at"  timestamp with time zone NOT NULL DEFAULT now(),
  "started_at"  timestamp with time zone,
  "finished_at" timestamp with time zone,
  CONSTRAINT "rooms_max_players_check" CHECK ((max_players = ANY (ARRAY[2, 4, 6, 8, 10, 12, 16]))),
  CONSTRAINT "rooms_name_check" CHECK (((char_length(TRIM(BOTH FROM name)) >= 2) AND (char_length(TRIM(BOTH FROM name)) <= 48))),
  CONSTRAINT "rooms_pkey" PRIMARY KEY (id),
  CONSTRAINT "rooms_status_check" CHECK ((status = ANY (ARRAY['waiting'::text, 'starting'::text, 'playing'::text, 'voting'::text, 'revealing'::text, 'finished'::text]))),
  CONSTRAINT "rooms_visibility_check" CHECK ((visibility = ANY (ARRAY['private'::text, 'public'::text])))
);

ALTER TABLE "public"."rooms"
  ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE "public"."rooms" FROM "anon";

CREATE OR REPLACE FUNCTION public.configure_session_games (
  p_session_id  uuid,
  p_game_ids    text[],
  p_round_count integer DEFAULT 3
)
  RETURNS SETOF public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_room_id uuid;
  v_host_id uuid;
  v_session_status text;
  v_room_status text;
  v_game_id text;
  v_allowed_games text[] := ARRAY[
    'photo-mystery',
    'lucky-wheel',
    'never-have-i-ever',
    'word-guess',
    'best-friends-quiz',
    'music-quiz',
    'most-likely',
    'truth-or-dare'
  ];
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  IF p_game_ids IS NULL
     OR cardinality(p_game_ids) = 0 THEN
    RAISE EXCEPTION 'Sélectionne au moins un jeu.';
  END IF;

  IF p_round_count IS NULL
     OR p_round_count < 1
     OR p_round_count > 5 THEN
    RAISE EXCEPTION 'Le nombre de manches doit être compris entre 1 et 5.';
  END IF;

  IF cardinality(p_game_ids) <>
     (SELECT count(DISTINCT g) FROM unnest(p_game_ids) AS g) THEN
    RAISE EXCEPTION 'Un même jeu ne peut pas être sélectionné plusieurs fois.';
  END IF;

  FOREACH v_game_id IN ARRAY p_game_ids LOOP
    IF NOT (v_game_id = ANY(v_allowed_games)) THEN
      RAISE EXCEPTION 'Identifiant de jeu invalide : %', v_game_id;
    END IF;
  END LOOP;

  SELECT
    gs.room_id,
    gs.status,
    r.host_id,
    r.status
  INTO
    v_room_id,
    v_session_status,
    v_host_id,
    v_room_status
  FROM public.game_sessions gs
  JOIN public.rooms r ON r.id = gs.room_id
  WHERE gs.id = p_session_id
  FOR UPDATE OF gs, r;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session introuvable.';
  END IF;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut configurer les jeux.';
  END IF;

  IF v_session_status <> 'active' THEN
    RAISE EXCEPTION 'Cette session n’est plus active.';
  END IF;

  IF v_room_status <> 'playing' THEN
    RAISE EXCEPTION 'La salle doit être démarrée pour configurer les jeux.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.game_session_games
    WHERE session_id = p_session_id
      AND status <> 'pending'
  ) THEN
    RAISE EXCEPTION 'La configuration ne peut plus être modifiée après le début d’un jeu.';
  END IF;

  DELETE FROM public.game_session_games
  WHERE session_id = p_session_id;

  INSERT INTO public.game_session_games (
    session_id,
    game_id,
    round_count,
    status,
    settings,
    selected_by_member_id
  )
  SELECT
    p_session_id,
    selected.game_id,
    p_round_count,
    'pending',
    '{}'::jsonb,
    rm.id
  FROM unnest(p_game_ids) WITH ORDINALITY
    AS selected(game_id, position)
  JOIN public.room_members rm
    ON rm.room_id = v_room_id
   AND rm.user_id = v_user_id
   AND rm.status = 'active'
  ORDER BY selected.position;

  RETURN QUERY
  SELECT *
  FROM public.game_session_games
  WHERE session_id = p_session_id
  ORDER BY created_at, id;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."configure_session_games"(uuid, text[], integer) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.create_room (
  p_name        text,
  p_visibility  text,
  p_max_players integer,
  p_game_ids    text[],
  p_nickname    text,
  p_avatar_key  text    DEFAULT 'moon'::text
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

  if p_max_players not in (2, 4, 6, 8, 10, 12, 16) then
    raise exception 'Capacité de salle invalide.';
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
    host_id, name, visibility, max_players, game_ids
  )
  values (
    v_user_id, trim(p_name), p_visibility, p_max_players, v_game_ids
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

REVOKE ALL ON FUNCTION "public"."create_room"(text, text, integer, text[], text, text) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.finish_game (
  p_session_game_id uuid
)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_session_status text;
  v_game public.game_session_games;
  v_round_count integer;
  v_completed_count integer;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT r.host_id, s.status
  INTO v_host_id, v_session_status
  FROM public.game_session_games sg
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  WHERE sg.id = p_session_game_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut terminer ce jeu.';
  END IF;

  IF v_session_status <> 'active' THEN
    RAISE EXCEPTION 'La session n’est plus active.';
  END IF;

  SELECT *
  INTO v_game
  FROM public.game_session_games
  WHERE id = p_session_game_id
  FOR UPDATE;

  IF v_game.status <> 'active' THEN
    RAISE EXCEPTION 'Ce jeu n’est pas actif.';
  END IF;

  SELECT COUNT(*)
  INTO v_round_count
  FROM public.game_rounds
  WHERE session_game_id = p_session_game_id;

  SELECT COUNT(*)
  INTO v_completed_count
  FROM public.game_rounds
  WHERE session_game_id = p_session_game_id
    AND status IN ('revealed', 'skipped');

  IF v_round_count <> v_game.round_count
     OR v_completed_count <> v_game.round_count THEN
    RAISE EXCEPTION 'Tous les tours doivent être terminés ou passés avant de clôturer ce jeu.';
  END IF;

  UPDATE public.game_session_games
  SET status = 'completed',
      finished_at = now()
  WHERE id = p_session_game_id
  RETURNING * INTO v_game;

  RETURN v_game;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."finish_game"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.finish_session (
  p_session_id uuid
)
  RETURNS public.game_sessions
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_room_id uuid;
  v_host_id uuid;
  v_session public.game_sessions;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT room_id
  INTO v_room_id
  FROM public.game_sessions
  WHERE id = p_session_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session introuvable.';
  END IF;

  SELECT *
  INTO v_session
  FROM public.game_sessions
  WHERE id = p_session_id
  FOR UPDATE;

  SELECT host_id
  INTO v_host_id
  FROM public.rooms
  WHERE id = v_room_id
  FOR UPDATE;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut terminer la session.';
  END IF;

  IF v_session.status <> 'active' THEN
    RAISE EXCEPTION 'Cette session est déjà terminée.';
  END IF;

  UPDATE public.game_rounds gr
  SET status = 'skipped',
      finished_at = now()
  FROM public.game_session_games sg
  WHERE gr.session_game_id = sg.id
    AND sg.session_id = p_session_id
    AND gr.status IN ('ready', 'active', 'locked');

  UPDATE public.game_session_games
  SET status = 'skipped',
      finished_at = now()
  WHERE session_id = p_session_id
    AND status IN ('pending', 'active');

  UPDATE public.game_sessions
  SET status = 'finished',
      finished_at = now()
  WHERE id = p_session_id
  RETURNING * INTO v_session;

  UPDATE public.rooms
  SET status = 'finished',
      finished_at = now()
  WHERE id = v_room_id;

  RETURN v_session;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."finish_session"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.get_round_results (
  p_round_id uuid
)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_room_id uuid;
  v_round_status text;
  v_member_id uuid;
  v_result jsonb;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT s.room_id, gr.status
  INTO v_room_id, v_round_status
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  WHERE gr.id = p_round_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tour introuvable.';
  END IF;

  IF v_round_status <> 'revealed' THEN
    RAISE EXCEPTION 'Les résultats ne sont pas encore disponibles.';
  END IF;

  SELECT id
  INTO v_member_id
  FROM public.room_members
  WHERE room_id = v_room_id
    AND user_id = v_user_id
    AND status = 'active';

  IF v_member_id IS NULL THEN
    RAISE EXCEPTION 'Vous ne participez pas à cette salle.';
  END IF;

  SELECT jsonb_build_object(
    'round',
    jsonb_build_object(
      'id', gr.id,
      'round_number', gr.round_number,
      'game_id', sg.game_id,
      'status', gr.status,
      'round_data', gr.round_data,
      'secret_data', gr.secret_data,
      'revealed_at', gr.revealed_at
    ),
    'content',
    (
      SELECT jsonb_build_object(
        'id', gc.id,
        'content_type', gc.content_type,
        'payload', gc.payload,
        'language', gc.language
      )
      FROM public.game_content gc
      WHERE gc.id = gr.content_id
    ),
    'answers',
    COALESCE(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'member_id', ga.member_id,
            'nickname', rm.nickname,
            'answer_text', ga.answer_text,
            'answer_data', ga.answer_data,
            'submitted_at', ga.submitted_at
          )
          ORDER BY ga.submitted_at
        )
        FROM public.game_answers ga
        JOIN public.room_members rm ON rm.id = ga.member_id
        WHERE ga.round_id = gr.id
      ),
      '[]'::jsonb
    ),
    'votes',
    COALESCE(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'voter_member_id', gv.voter_member_id,
            'voter_nickname', voter.nickname,
            'target_member_id', gv.target_member_id,
            'target_nickname', target.nickname,
            'created_at', gv.created_at
          )
          ORDER BY gv.created_at
        )
        FROM public.game_votes gv
        JOIN public.room_members voter
          ON voter.id = gv.voter_member_id
        JOIN public.room_members target
          ON target.id = gv.target_member_id
        WHERE gv.round_id = gr.id
      ),
      '[]'::jsonb
    )
  )
  INTO v_result
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  WHERE gr.id = p_round_id;

  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."get_round_results"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.is_active_room_member (
  p_room_id uuid
)
  RETURNS boolean
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
  SET row_security TO 'off'
  AS $function$
  select exists (
    select 1
    from public.room_members
    where room_id = p_room_id
      and user_id = auth.uid()
      and status = 'active'
  );
$function$;

REVOKE ALL ON FUNCTION "public"."is_active_room_member"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.join_public_room (
  p_room_id    uuid,
  p_nickname   text,
  p_avatar_key text DEFAULT 'moon'::text
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
begin
  return public.join_room_internal(
    p_room_id, p_nickname, p_avatar_key, true
  );
end;
$function$;

REVOKE ALL ON FUNCTION "public"."join_public_room"(uuid, text, text) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.join_room_by_code (
  p_code       text,
  p_nickname   text,
  p_avatar_key text DEFAULT 'moon'::text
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
    v_room_id, p_nickname, p_avatar_key, false
  );
end;
$function$;

REVOKE ALL ON FUNCTION "public"."join_room_by_code"(text, text, text) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.join_room_internal (
  p_room_id        uuid,
  p_nickname       text,
  p_avatar_key     text,
  p_require_public boolean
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

REVOKE ALL ON FUNCTION "public"."join_room_internal"(uuid, text, text, boolean) FROM PUBLIC, "anon", "authenticated", "service_role";

CREATE OR REPLACE FUNCTION public.leave_room (
  p_room_id uuid
)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
declare
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_next_host uuid;
begin
  if v_user_id is null then
    raise exception 'Une session joueur est nécessaire.';
  end if;

  select host_id into v_host_id
  from public.rooms
  where id = p_room_id
  for update;

  if not found then
    return;
  end if;

  update public.room_members
  set status = 'left',
      last_seen_at = now()
  where room_id = p_room_id
    and user_id = v_user_id
    and status = 'active';

  if v_host_id = v_user_id then
    select user_id into v_next_host
    from public.room_members
    where room_id = p_room_id
      and status = 'active'
    order by joined_at
    limit 1;

    if v_next_host is null then
      delete from public.rooms where id = p_room_id;
    else
      update public.rooms
      set host_id = v_next_host
      where id = p_room_id;
    end if;
  end if;
end;
$function$;

REVOKE ALL ON FUNCTION "public"."leave_room"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.list_public_rooms()
  RETURNS TABLE (
    id            uuid,
    name          text,
    max_players   integer,
    member_count  integer,
    host_nickname text,
    created_at    timestamp with time zone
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
    r.created_at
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

REVOKE ALL ON FUNCTION "public"."list_public_rooms"() FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.lock_round (
  p_round_id uuid
)
  RETURNS public.game_rounds
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_session_status text;
  v_game_status text;
  v_round public.game_rounds;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT r.host_id, s.status, sg.status
  INTO v_host_id, v_session_status, v_game_status
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  WHERE gr.id = p_round_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tour introuvable.';
  END IF;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut verrouiller ce tour.';
  END IF;

  SELECT *
  INTO v_round
  FROM public.game_rounds
  WHERE id = p_round_id
  FOR UPDATE;

  IF v_round.status <> 'active' THEN
    RAISE EXCEPTION 'Ce tour n’est pas actif.';
  END IF;

  IF v_session_status <> 'active' OR v_game_status <> 'active' THEN
    RAISE EXCEPTION 'La partie n’est plus active.';
  END IF;

  UPDATE public.game_rounds
  SET status = 'locked',
      locked_at = now()
  WHERE id = p_round_id
  RETURNING * INTO v_round;

  RETURN v_round;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."lock_round"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.reveal_round (
  p_round_id uuid
)
  RETURNS public.game_rounds
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_round public.game_rounds;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT r.host_id
  INTO v_host_id
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  WHERE gr.id = p_round_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tour introuvable.';
  END IF;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut révéler ce tour.';
  END IF;

  SELECT *
  INTO v_round
  FROM public.game_rounds
  WHERE id = p_round_id
  FOR UPDATE;

  IF v_round.status <> 'locked' THEN
    RAISE EXCEPTION 'Le tour doit être verrouillé avant sa révélation.';
  END IF;

  UPDATE public.game_rounds
  SET status = 'revealed',
      revealed_at = now(),
      finished_at = now()
  WHERE id = p_round_id
  RETURNING * INTO v_round;

  RETURN v_round;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."reveal_round"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.select_next_game (
  p_session_id      uuid,
  p_session_game_id uuid
)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_session_status text;
  v_room_status text;
  v_selected_game public.game_session_games%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT r.host_id, gs.status, r.status
  INTO v_host_id, v_session_status, v_room_status
  FROM public.game_sessions gs
  JOIN public.rooms r ON r.id = gs.room_id
  WHERE gs.id = p_session_id
  FOR UPDATE OF gs, r;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session introuvable.';
  END IF;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut choisir le prochain jeu.';
  END IF;

  IF v_session_status <> 'active' OR v_room_status <> 'playing' THEN
    RAISE EXCEPTION 'La session ou la salle n’est pas active.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.game_session_games
    WHERE session_id = p_session_id
      AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Un jeu est déjà en cours.';
  END IF;

  SELECT *
  INTO v_selected_game
  FROM public.game_session_games
  WHERE id = p_session_game_id
    AND session_id = p_session_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Ce jeu ne fait pas partie de cette session.';
  END IF;

  IF v_selected_game.status <> 'pending' THEN
    RAISE EXCEPTION 'Ce jeu n’est plus disponible.';
  END IF;

  UPDATE public.game_session_games
  SET status = 'active',
      started_at = now()
  WHERE id = p_session_game_id
  RETURNING * INTO v_selected_game;

  RETURN v_selected_game;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."select_next_game"(uuid, uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.skip_round (
  p_round_id uuid
)
  RETURNS public.game_rounds
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_round public.game_rounds;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT r.host_id
  INTO v_host_id
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  WHERE gr.id = p_round_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tour introuvable.';
  END IF;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut passer ce tour.';
  END IF;

  SELECT *
  INTO v_round
  FROM public.game_rounds
  WHERE id = p_round_id
  FOR UPDATE;

  IF v_round.status NOT IN ('ready', 'active', 'locked') THEN
    RAISE EXCEPTION 'Ce tour ne peut plus être passé.';
  END IF;

  UPDATE public.game_rounds
  SET status = 'skipped',
      finished_at = now()
  WHERE id = p_round_id
  RETURNING * INTO v_round;

  RETURN v_round;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."skip_round"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.start_room (
  p_room_id uuid
)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
declare
  v_user_id uuid := auth.uid();
  v_host_id uuid;
  v_status text;
  v_count integer;
  v_session_id uuid;
begin
  if v_user_id is null then
    raise exception 'Une session joueur est nécessaire.';
  end if;

  select host_id, status
  into v_host_id, v_status
  from public.rooms
  where id = p_room_id
  for update;

  if not found then
    raise exception 'Salle introuvable.';
  end if;

  if v_host_id <> v_user_id then
    raise exception 'Seul l’hôte peut démarrer la partie.';
  end if;

  if v_status <> 'waiting' then
    raise exception 'Cette salle ne peut pas être démarrée.';
  end if;

  select count(*) into v_count
  from public.room_members
  where room_id = p_room_id
    and status = 'active';

  if v_count < 2 then
    raise exception 'Il faut au moins deux joueurs pour démarrer.';
  end if;

  insert into public.game_sessions(room_id)
  values (p_room_id)
  returning id into v_session_id;

  update public.rooms
  set status = 'playing',
      started_at = now()
  where id = p_room_id;

  return v_session_id;
end;
$function$;

REVOKE ALL ON FUNCTION "public"."start_room"(uuid) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.start_round (
  p_session_game_id   uuid,
  p_current_player_id uuid  DEFAULT NULL::uuid,
  p_content_id        uuid  DEFAULT NULL::uuid,
  p_round_data        jsonb DEFAULT '{}'::jsonb,
  p_secret_data       jsonb DEFAULT '{}'::jsonb
)
  RETURNS public.game_rounds
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_session_id uuid;
  v_room_id uuid;
  v_host_id uuid;
  v_session_status text;
  v_room_status text;
  v_game_status text;
  v_round_count integer;
  v_next_round integer;
  v_round public.game_rounds%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT
    s.id,
    s.room_id,
    r.host_id,
    s.status,
    r.status,
    sg.status,
    sg.round_count
  INTO
    v_session_id,
    v_room_id,
    v_host_id,
    v_session_status,
    v_room_status,
    v_game_status,
    v_round_count
  FROM public.game_session_games sg
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  WHERE sg.id = p_session_game_id
  FOR UPDATE OF sg, s, r;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;

  IF v_host_id <> v_user_id THEN
    RAISE EXCEPTION 'Seul l’hôte peut démarrer une manche.';
  END IF;

  IF v_session_status <> 'active'
     OR v_room_status <> 'playing'
     OR v_game_status <> 'active' THEN
    RAISE EXCEPTION 'Le jeu ou la session n’est pas actif.';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM public.game_rounds
    WHERE session_game_id = p_session_game_id
      AND status IN ('ready', 'active', 'locked')
  ) THEN
    RAISE EXCEPTION 'Une manche précédente doit être terminée avant d’en démarrer une autre.';
  END IF;

  SELECT COALESCE(MAX(round_number), 0) + 1
  INTO v_next_round
  FROM public.game_rounds
  WHERE session_game_id = p_session_game_id;

  IF v_next_round > v_round_count THEN
    RAISE EXCEPTION 'Toutes les manches configurées ont déjà été utilisées.';
  END IF;

  IF p_current_player_id IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.room_members
    WHERE id = p_current_player_id
      AND room_id = v_room_id
      AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Le joueur désigné ne participe pas à cette salle.';
  END IF;

  IF p_content_id IS NOT NULL AND NOT EXISTS (
    SELECT 1
    FROM public.game_content
    WHERE id = p_content_id
      AND game_id = (
        SELECT game_id
        FROM public.game_session_games
        WHERE id = p_session_game_id
      )
      AND is_active = true
      AND approval_status = 'approved'
      AND (
        source = 'built_in'
        OR room_id = v_room_id
      )
  ) THEN
    RAISE EXCEPTION 'Le contenu sélectionné est invalide ou indisponible.';
  END IF;

  INSERT INTO public.game_rounds (
    session_game_id,
    round_number,
    status,
    current_player_id,
    content_id,
    round_data,
    secret_data,
    started_at
  )
  VALUES (
    p_session_game_id,
    v_next_round,
    'active',
    p_current_player_id,
    p_content_id,
    COALESCE(p_round_data, '{}'::jsonb),
    COALESCE(p_secret_data, '{}'::jsonb),
    now()
  )
  RETURNING * INTO v_round;

  RETURN v_round;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."start_round"(uuid, uuid, uuid, jsonb, jsonb) FROM PUBLIC, "anon", "service_role";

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
  v_user_id uuid := auth.uid();
  v_room_id uuid;
  v_game_id text;
  v_current_player_id uuid;
  v_round_status text;
  v_member_id uuid;
  v_answer public.game_answers%ROWTYPE;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  IF NULLIF(trim(COALESCE(p_answer_text, '')), '') IS NULL
     AND COALESCE(p_answer_data, '{}'::jsonb) = '{}'::jsonb THEN
    RAISE EXCEPTION 'La réponse ne peut pas être vide.';
  END IF;

  SELECT
    r.room_id,
    sg.game_id,
    gr.current_player_id,
    gr.status
  INTO
    v_room_id,
    v_game_id,
    v_current_player_id,
    v_round_status
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  WHERE gr.id = p_round_id
  FOR UPDATE OF gr;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Manche introuvable.';
  END IF;

  IF v_round_status <> 'active' THEN
    RAISE EXCEPTION 'Cette manche n’accepte plus de réponses.';
  END IF;

  SELECT id INTO v_member_id
  FROM public.room_members
  WHERE room_id = v_room_id
    AND user_id = v_user_id
    AND status = 'active';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tu ne participes pas à cette salle.';
  END IF;

  IF v_game_id IN ('photo-mystery', 'word-guess')
     AND v_current_player_id = v_member_id THEN
    RAISE EXCEPTION 'Le joueur désigné ne peut pas deviner son propre contenu.';
  END IF;

  INSERT INTO public.game_answers (
    round_id,
    member_id,
    answer_text,
    answer_data,
    submitted_at,
    updated_at
  )
  VALUES (
    p_round_id,
    v_member_id,
    NULLIF(trim(COALESCE(p_answer_text, '')), ''),
    COALESCE(p_answer_data, '{}'::jsonb),
    now(),
    now()
  )
  ON CONFLICT (round_id, member_id)
  DO UPDATE SET
    answer_text = EXCLUDED.answer_text,
    answer_data = EXCLUDED.answer_data,
    updated_at = now()
  RETURNING * INTO v_answer;

  RETURN v_answer;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."submit_answer"(uuid, text, jsonb) FROM PUBLIC, "anon", "service_role";

CREATE OR REPLACE FUNCTION public.submit_vote (
  p_round_id         uuid,
  p_target_member_id uuid
)
  RETURNS public.game_votes
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_user_id uuid := auth.uid();
  v_room_id uuid;
  v_game_id text;
  v_round_status text;
  v_session_status text;
  v_game_status text;
  v_voter_member_id uuid;
  v_vote public.game_votes;
BEGIN
  IF v_user_id IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT
    s.room_id,
    sg.game_id,
    gr.status,
    s.status,
    sg.status
  INTO
    v_room_id,
    v_game_id,
    v_round_status,
    v_session_status,
    v_game_status
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  WHERE gr.id = p_round_id
  FOR UPDATE OF gr;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tour introuvable.';
  END IF;

  IF v_game_id <> 'most-likely' THEN
    RAISE EXCEPTION 'Ce jeu ne permet pas les votes.';
  END IF;

  IF v_round_status <> 'active'
     OR v_session_status <> 'active'
     OR v_game_status <> 'active' THEN
    RAISE EXCEPTION 'Les votes sont fermés pour ce tour.';
  END IF;

  SELECT id
  INTO v_voter_member_id
  FROM public.room_members
  WHERE room_id = v_room_id
    AND user_id = v_user_id
    AND status = 'active';

  IF v_voter_member_id IS NULL THEN
    RAISE EXCEPTION 'Vous ne faites pas partie de cette salle.';
  END IF;

  IF p_target_member_id = v_voter_member_id THEN
    RAISE EXCEPTION 'Vous ne pouvez pas voter pour vous-même.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.room_members
    WHERE id = p_target_member_id
      AND room_id = v_room_id
      AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Le joueur choisi ne participe pas à cette salle.';
  END IF;

  INSERT INTO public.game_votes (
    round_id,
    voter_member_id,
    target_member_id
  )
  VALUES (
    p_round_id,
    v_voter_member_id,
    p_target_member_id
  )
  ON CONFLICT (round_id, voter_member_id)
  DO UPDATE SET
    target_member_id = EXCLUDED.target_member_id,
    created_at = now()
  RETURNING * INTO v_vote;

  RETURN v_vote;
END;
$function$;

REVOKE ALL ON FUNCTION "public"."submit_vote"(uuid, uuid) FROM PUBLIC, "anon", "service_role";

ALTER TABLE "public"."game_rounds"
  ADD CONSTRAINT "game_rounds_content_fk" FOREIGN KEY (content_id) REFERENCES public.game_content(id) ON DELETE SET NULL;

ALTER TABLE "public"."game_answers"
  ADD CONSTRAINT "game_answers_round_id_fkey" FOREIGN KEY (round_id) REFERENCES public.game_rounds(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_rounds"
  ADD CONSTRAINT "game_rounds_session_game_id_fkey" FOREIGN KEY (session_game_id) REFERENCES public.game_session_games(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_session_games"
  ADD CONSTRAINT "game_session_games_session_id_fkey" FOREIGN KEY (session_id) REFERENCES public.game_sessions(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_votes"
  ADD CONSTRAINT "game_votes_round_id_fkey" FOREIGN KEY (round_id) REFERENCES public.game_rounds(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_answers"
  ADD CONSTRAINT "game_answers_member_id_fkey" FOREIGN KEY (member_id) REFERENCES public.room_members(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_content"
  ADD CONSTRAINT "game_content_created_by_member_id_fkey" FOREIGN KEY (created_by_member_id) REFERENCES public.room_members(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_rounds"
  ADD CONSTRAINT "game_rounds_current_player_id_fkey" FOREIGN KEY (current_player_id) REFERENCES public.room_members(id) ON DELETE SET NULL;

ALTER TABLE "public"."game_session_games"
  ADD CONSTRAINT "game_session_games_selected_by_member_id_fkey" FOREIGN KEY (selected_by_member_id) REFERENCES public.room_members(id) ON DELETE SET NULL;

ALTER TABLE "public"."game_votes"
  ADD CONSTRAINT "game_votes_target_member_id_fkey" FOREIGN KEY (target_member_id) REFERENCES public.room_members(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_votes"
  ADD CONSTRAINT "game_votes_voter_member_id_fkey" FOREIGN KEY (voter_member_id) REFERENCES public.room_members(id) ON DELETE CASCADE;

ALTER TABLE "public"."room_members"
  ADD CONSTRAINT "room_members_user_id_fkey" FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE "public"."rooms"
  ADD CONSTRAINT "rooms_host_id_fkey" FOREIGN KEY (host_id) REFERENCES auth.users(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_content"
  ADD CONSTRAINT "game_content_room_id_fkey" FOREIGN KEY (room_id) REFERENCES public.rooms(id) ON DELETE CASCADE;

ALTER TABLE "public"."game_sessions"
  ADD CONSTRAINT "game_sessions_room_id_fkey" FOREIGN KEY (room_id) REFERENCES public.rooms(id) ON DELETE CASCADE;

ALTER TABLE "public"."room_members"
  ADD CONSTRAINT "room_members_room_id_fkey" FOREIGN KEY (room_id) REFERENCES public.rooms(id) ON DELETE CASCADE;

ALTER TABLE "public"."room_secrets"
  ADD CONSTRAINT "room_secrets_room_id_fkey" FOREIGN KEY (room_id) REFERENCES public.rooms(id) ON DELETE CASCADE;

CREATE INDEX game_sessions_room_idx ON public.game_sessions USING btree (room_id, created_at DESC);

CREATE INDEX idx_game_answers_round ON public.game_answers USING btree (round_id);

CREATE INDEX idx_game_content_available ON public.game_content USING btree (game_id, approval_status, is_active);

CREATE INDEX idx_game_content_game ON public.game_content USING btree (game_id, content_type);

CREATE INDEX idx_game_content_room ON public.game_content USING btree (room_id);

CREATE INDEX idx_game_rounds_current_player ON public.game_rounds USING btree (current_player_id);

CREATE INDEX idx_game_rounds_session_game ON public.game_rounds USING btree (session_game_id);

CREATE INDEX idx_game_rounds_status ON public.game_rounds USING btree (session_game_id, status);

CREATE INDEX idx_game_session_games_session ON public.game_session_games USING btree (session_id);

CREATE INDEX idx_game_session_games_status ON public.game_session_games USING btree (session_id, status);

CREATE INDEX idx_game_votes_round ON public.game_votes USING btree (round_id);

CREATE INDEX room_members_room_status_idx ON public.room_members USING btree (room_id, status);

CREATE INDEX room_members_user_idx ON public.room_members USING btree (user_id);

CREATE INDEX rooms_visibility_status_idx ON public.rooms USING btree (visibility, status, created_at DESC);

CREATE POLICY "Members can read room members" ON "public"."room_members"
  FOR SELECT
  TO "authenticated"
  USING (public.is_active_room_member(room_id));

CREATE POLICY "Room members can read their rooms" ON "public"."rooms"
  FOR SELECT
  TO "authenticated"
  USING (((host_id = auth.uid()) OR public.is_active_room_member(id)));

ALTER PUBLICATION "supabase_realtime" ADD TABLE "public"."room_members";

ALTER PUBLICATION "supabase_realtime" ADD TABLE "public"."rooms";

GRANT EXECUTE ON FUNCTION "public"."configure_session_games"(uuid, text[], integer) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."configure_session_games"(uuid, text[], integer) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."configure_session_games"(uuid, text[], integer) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."create_room"(text, text, integer, text[], text, text) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."create_room"(text, text, integer, text[], text, text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."create_room"(text, text, integer, text[], text, text) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."finish_game"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."finish_game"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."finish_game"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."finish_session"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."finish_session"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."finish_session"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_round_results"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."get_round_results"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."get_round_results"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."is_active_room_member"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."is_active_room_member"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."is_active_room_member"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."join_public_room"(uuid, text, text) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."join_public_room"(uuid, text, text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."join_public_room"(uuid, text, text) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."join_room_by_code"(text, text, text) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."join_room_by_code"(text, text, text) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."join_room_by_code"(text, text, text) TO "postgres";

REVOKE ALL ON FUNCTION "public"."join_room_internal"(uuid, text, text, boolean) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."join_room_internal"(uuid, text, text, boolean) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."leave_room"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."leave_room"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."leave_room"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."list_public_rooms"() TO "authenticated";

REVOKE ALL ON FUNCTION "public"."list_public_rooms"() FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."list_public_rooms"() TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."lock_round"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."lock_round"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."lock_round"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."reveal_round"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."reveal_round"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."reveal_round"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."select_next_game"(uuid, uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."select_next_game"(uuid, uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."select_next_game"(uuid, uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."skip_round"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."skip_round"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."skip_round"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."start_room"(uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."start_room"(uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."start_room"(uuid) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."start_round"(uuid, uuid, uuid, jsonb, jsonb) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."start_round"(uuid, uuid, uuid, jsonb, jsonb) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."start_round"(uuid, uuid, uuid, jsonb, jsonb) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."submit_answer"(uuid, text, jsonb) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."submit_answer"(uuid, text, jsonb) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."submit_answer"(uuid, text, jsonb) TO "postgres";

GRANT EXECUTE ON FUNCTION "public"."submit_vote"(uuid, uuid) TO "authenticated";

REVOKE ALL ON FUNCTION "public"."submit_vote"(uuid, uuid) FROM "postgres";

GRANT EXECUTE ON FUNCTION "public"."submit_vote"(uuid, uuid) TO "postgres";

REVOKE ALL ON TABLE "public"."game_answers" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."game_answers" TO "postgres";

REVOKE ALL ON TABLE "public"."game_answers" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."game_answers" TO "service_role";

REVOKE ALL ON TABLE "public"."game_content" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."game_content" TO "postgres";

REVOKE ALL ON TABLE "public"."game_content" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."game_content" TO "service_role";

REVOKE ALL ON TABLE "public"."game_rounds" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."game_rounds" TO "postgres";

REVOKE ALL ON TABLE "public"."game_rounds" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."game_rounds" TO "service_role";

REVOKE ALL ON TABLE "public"."game_session_games" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."game_session_games" TO "postgres";

REVOKE ALL ON TABLE "public"."game_session_games" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."game_session_games" TO "service_role";

REVOKE ALL ON TABLE "public"."game_sessions" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."game_sessions" TO "postgres";

REVOKE ALL ON TABLE "public"."game_sessions" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."game_sessions" TO "service_role";

REVOKE ALL ON TABLE "public"."game_votes" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."game_votes" TO "postgres";

REVOKE ALL ON TABLE "public"."game_votes" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."game_votes" TO "service_role";

REVOKE ALL ON TABLE "public"."room_members" FROM "authenticated";

REVOKE ALL ("avatar_key") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("avatar_key") ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ("id") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("id") ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ("joined_at") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("joined_at") ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ("last_seen_at") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("last_seen_at") ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ("nickname") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("nickname") ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ("room_id") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("room_id") ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ("status") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("status") ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ("user_id") ON TABLE "public"."room_members" FROM "authenticated";

GRANT SELECT ("user_id") ON TABLE "public"."room_members" TO "authenticated";

GRANT SELECT ON TABLE "public"."room_members" TO "authenticated";

REVOKE ALL ON TABLE "public"."room_members" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."room_members" TO "postgres";

REVOKE ALL ON TABLE "public"."room_members" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."room_members" TO "service_role";

REVOKE ALL ON TABLE "public"."room_secrets" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."room_secrets" TO "postgres";

REVOKE ALL ON TABLE "public"."room_secrets" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."room_secrets" TO "service_role";

REVOKE ALL ON TABLE "public"."rooms" FROM "authenticated";

REVOKE ALL ("created_at") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("created_at") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("finished_at") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("finished_at") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("host_id") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("host_id") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("id") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("id") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("max_players") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("max_players") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("name") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("name") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("started_at") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("started_at") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("status") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("status") ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ("visibility") ON TABLE "public"."rooms" FROM "authenticated";

GRANT SELECT ("visibility") ON TABLE "public"."rooms" TO "authenticated";

GRANT SELECT ON TABLE "public"."rooms" TO "authenticated";

REVOKE ALL ON TABLE "public"."rooms" FROM "postgres";

GRANT DELETE, INSERT, MAINTAIN, REFERENCES, SELECT, TRIGGER, TRUNCATE, UPDATE ON TABLE "public"."rooms" TO "postgres";

REVOKE ALL ON TABLE "public"."rooms" FROM "service_role";

GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLE "public"."rooms" TO "service_role";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLES TO "anon";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLES TO "authenticated";

ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT MAINTAIN, REFERENCES, TRIGGER, TRUNCATE ON TABLES TO "service_role";

