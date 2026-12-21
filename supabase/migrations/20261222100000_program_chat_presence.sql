-- PYJAMA PARTY
-- Lot 1 : programme de la soirée, discussion de salle et reprise de l'animation.
--
-- * Un catalogue côté serveur (`game_catalog`) remplace les listes de jeux
--   recopiées dans les contraintes et les fonctions.
-- * Le programme (`game_session_games`) accepte plusieurs parties du même jeu,
--   un ordre (`position`) et le statut `cancelled` (retiré ou abandonné). Rejouer
--   crée une nouvelle ligne : les parties précédentes restent intactes.
-- * Les jeux ne sont plus limités à 5 manches : chaque jeu a son maximum.
-- * `room_messages` : discussion de salle, lisible par les membres actifs.
-- * `room_presence` : dernier signe de vie de chaque joueur, jamais lisible
--   directement ; un joueur reprend l'animation si l'hôte ne répond plus.
--
-- Aucune donnée existante n'est supprimée. Les nouveaux paramètres ont une
-- valeur par défaut : un client déjà déployé continue de fonctionner.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Catalogue des jeux
-- ---------------------------------------------------------------------------
CREATE TABLE public.game_catalog (
  id           text PRIMARY KEY,
  mode         text NOT NULL CONSTRAINT game_catalog_mode_check
                 CHECK (mode IN ('round_based', 'turn_based', 'collective', 'continuous', 'phase_based')),
  min_players  integer NOT NULL CHECK (min_players BETWEEN 2 AND 30),
  max_players  integer NOT NULL CHECK (max_players BETWEEN 2 AND 30),
  max_rounds   integer NOT NULL CHECK (max_rounds BETWEEN 1 AND 100),
  -- Jeu qui peut tourner pendant les autres (Killer, lot 3).
  is_background boolean NOT NULL DEFAULT false,
  is_available boolean NOT NULL DEFAULT true,
  sort_order   integer NOT NULL DEFAULT 0,
  CONSTRAINT game_catalog_players CHECK (min_players <= max_players)
);

INSERT INTO public.game_catalog (id, mode, min_players, max_players, max_rounds, sort_order) VALUES
  ('photo-mystery',     'round_based', 2, 30, 30, 1),
  ('lucky-wheel',       'turn_based',  2, 30, 60, 2),
  ('never-have-i-ever', 'round_based', 2, 30, 30, 3),
  ('word-guess',        'round_based', 2, 30, 30, 4),
  ('best-friends-quiz', 'round_based', 2, 30, 30, 5),
  ('music-quiz',        'round_based', 2, 30, 30, 6),
  ('most-likely',       'round_based', 2, 30, 30, 7),
  ('truth-or-dare',     'turn_based',  2, 30, 60, 8);

ALTER TABLE public.game_catalog ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.game_catalog FROM anon, authenticated;
GRANT SELECT ON TABLE public.game_catalog TO authenticated;
CREATE POLICY "Players can read the catalog" ON public.game_catalog
  FOR SELECT TO authenticated USING (true);

ALTER TABLE public.game_content DROP CONSTRAINT game_content_valid_game;
ALTER TABLE public.game_content
  ADD CONSTRAINT game_content_game_fk FOREIGN KEY (game_id) REFERENCES public.game_catalog (id);

-- ---------------------------------------------------------------------------
-- 2. Programme : plusieurs parties d'un même jeu, ordre, retrait
-- ---------------------------------------------------------------------------
ALTER TABLE public.game_session_games DROP CONSTRAINT game_session_games_unique;
ALTER TABLE public.game_session_games DROP CONSTRAINT game_session_games_valid_game;
ALTER TABLE public.game_session_games
  ADD CONSTRAINT game_session_games_game_fk FOREIGN KEY (game_id) REFERENCES public.game_catalog (id);

ALTER TABLE public.game_session_games DROP CONSTRAINT game_session_games_valid_status;
ALTER TABLE public.game_session_games ADD CONSTRAINT game_session_games_valid_status
  CHECK (status IN ('pending', 'active', 'completed', 'skipped', 'cancelled'));

ALTER TABLE public.game_session_games DROP CONSTRAINT game_session_games_round_count;
ALTER TABLE public.game_session_games ADD CONSTRAINT game_session_games_round_count
  CHECK (round_count BETWEEN 1 AND 100);

ALTER TABLE public.game_rounds DROP CONSTRAINT game_rounds_number;
ALTER TABLE public.game_rounds ADD CONSTRAINT game_rounds_number
  CHECK (round_number BETWEEN 1 AND 1000);

ALTER TABLE public.game_session_games ADD COLUMN position integer NOT NULL DEFAULT 0;
UPDATE public.game_session_games sg
SET position = ordered.n
FROM (
  SELECT id, row_number() OVER (PARTITION BY session_id ORDER BY created_at, id) AS n
  FROM public.game_session_games
) AS ordered
WHERE ordered.id = sg.id;
CREATE INDEX game_session_games_position_idx ON public.game_session_games (session_id, position);
GRANT SELECT (position) ON public.game_session_games TO authenticated;

-- Hôte d'une session active, ou erreur. Verrouille la session.
CREATE FUNCTION public.session_host_internal (p_session_id uuid)
  RETURNS uuid
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_member_id uuid;
  v_host_id uuid;
  v_status text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT r.host_id, s.status, rm.id INTO v_host_id, v_status, v_member_id
  FROM public.game_sessions s
  JOIN public.rooms r ON r.id = s.room_id
  LEFT JOIN public.room_members rm
    ON rm.room_id = r.id AND rm.user_id = auth.uid() AND rm.status = 'active'
  WHERE s.id = p_session_id
  FOR UPDATE OF s;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Session introuvable.';
  END IF;
  IF v_host_id <> auth.uid() OR v_member_id IS NULL THEN
    RAISE EXCEPTION 'Seul l’hôte peut modifier le programme.';
  END IF;
  IF v_status <> 'active' THEN
    RAISE EXCEPTION 'Cette session n’est plus active.';
  END IF;
  RETURN v_member_id;
END;
$function$;

-- Ajoute un jeu à la fin du programme, à tout moment de la soirée.
CREATE FUNCTION public.add_program_game (p_session_id uuid, p_game_id text)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_member_id uuid := public.session_host_internal(p_session_id);
  v_catalog public.game_catalog;
  v_game public.game_session_games;
BEGIN
  SELECT * INTO v_catalog FROM public.game_catalog WHERE id = p_game_id AND is_available;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Un ou plusieurs jeux sélectionnés sont inconnus.';
  END IF;

  INSERT INTO public.game_session_games (session_id, game_id, round_count, status, selected_by_member_id, position)
  SELECT p_session_id, p_game_id, LEAST(3, v_catalog.max_rounds), 'pending', v_member_id,
         COALESCE(MAX(position), 0) + 1
  FROM public.game_session_games WHERE session_id = p_session_id
  RETURNING * INTO v_game;
  RETURN v_game;
END;
$function$;

-- Rejoue un jeu : nouvelle partie en tête du programme, mêmes réglages.
-- La partie d'origine et ses manches ne sont jamais modifiées.
CREATE FUNCTION public.replay_game (p_session_game_id uuid)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_source public.game_session_games;
  v_member_id uuid;
  v_game public.game_session_games;
BEGIN
  SELECT * INTO v_source FROM public.game_session_games WHERE id = p_session_game_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;
  v_member_id := public.session_host_internal(v_source.session_id);

  IF v_source.status NOT IN ('completed', 'skipped', 'cancelled') THEN
    RAISE EXCEPTION 'Seul un jeu terminé peut être rejoué.';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.game_catalog WHERE id = v_source.game_id AND is_available) THEN
    RAISE EXCEPTION 'Ce jeu n’est plus disponible.';
  END IF;

  INSERT INTO public.game_session_games (session_id, game_id, round_count, status, settings, selected_by_member_id, position)
  SELECT v_source.session_id, v_source.game_id, v_source.round_count, 'pending', v_source.settings, v_member_id,
         COALESCE(MIN(position) FILTER (WHERE status = 'pending'), MAX(position) + 1, 1) - 1
  FROM public.game_session_games WHERE session_id = v_source.session_id
  RETURNING * INTO v_game;
  RETURN v_game;
END;
$function$;

-- Retire un jeu en attente, ou abandonne la partie en cours.
-- Les manches déjà jouées sont conservées ; celles en cours sont passées.
CREATE FUNCTION public.cancel_game (p_session_game_id uuid)
  RETURNS public.game_session_games
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_game public.game_session_games;
BEGIN
  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Jeu introuvable.';
  END IF;
  PERFORM public.session_host_internal(v_game.session_id);

  SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id FOR UPDATE;
  IF v_game.status NOT IN ('pending', 'active') THEN
    RAISE EXCEPTION 'Ce jeu est déjà terminé.';
  END IF;

  UPDATE public.game_rounds
  SET status = 'skipped', finished_at = now()
  WHERE session_game_id = p_session_game_id AND status IN ('ready', 'active', 'locked');

  UPDATE public.game_session_games
  SET status = 'cancelled', finished_at = now()
  WHERE id = p_session_game_id
  RETURNING * INTO v_game;
  RETURN v_game;
END;
$function$;

-- Nouvel ordre des jeux en attente : la liste doit les contenir tous, une fois.
CREATE FUNCTION public.reorder_program (p_session_id uuid, p_session_game_ids uuid[])
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_first integer;
BEGIN
  PERFORM public.session_host_internal(p_session_id);

  IF p_session_game_ids IS NULL
     OR cardinality(p_session_game_ids) <> (SELECT count(DISTINCT id) FROM unnest(p_session_game_ids) AS id)
     OR ARRAY(SELECT id FROM public.game_session_games
              WHERE session_id = p_session_id AND status = 'pending' ORDER BY id)
        <> ARRAY(SELECT id FROM unnest(p_session_game_ids) AS id ORDER BY id) THEN
    RAISE EXCEPTION 'Le programme a changé. Recharge et réessaie.';
  END IF;

  SELECT COALESCE(MIN(position), 1) INTO v_first
  FROM public.game_session_games WHERE session_id = p_session_id AND status = 'pending';

  UPDATE public.game_session_games sg
  SET position = v_first + ordered.n - 1
  FROM unnest(p_session_game_ids) WITH ORDINALITY AS ordered(id, n)
  WHERE sg.id = ordered.id;
END;
$function$;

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
     OR p_round_count > 100 THEN
    RAISE EXCEPTION 'Le nombre de manches doit être compris entre 1 et 100.';
  END IF;

  IF cardinality(p_game_ids) <>
     (SELECT count(DISTINCT g) FROM unnest(p_game_ids) AS g) THEN
    RAISE EXCEPTION 'Un même jeu ne peut pas être sélectionné plusieurs fois.';
  END IF;

  FOREACH v_game_id IN ARRAY p_game_ids LOOP
    IF NOT EXISTS (SELECT 1 FROM public.game_catalog c WHERE c.id = v_game_id AND c.is_available) THEN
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
    selected_by_member_id,
    position
  )
  SELECT
    p_session_id,
    selected.game_id,
    LEAST(p_round_count, c.max_rounds),
    'pending',
    '{}'::jsonb,
    rm.id,
    selected.position
  FROM unnest(p_game_ids) WITH ORDINALITY
    AS selected(game_id, position)
  JOIN public.game_catalog c ON c.id = selected.game_id
  JOIN public.room_members rm
    ON rm.room_id = v_room_id
   AND rm.user_id = v_user_id
   AND rm.status = 'active'
  ORDER BY selected.position;

  RETURN QUERY
  SELECT *
  FROM public.game_session_games
  WHERE session_id = p_session_id
  ORDER BY position, created_at, id;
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

CREATE OR REPLACE FUNCTION public.create_room (
  p_name        text,
  p_visibility  text,
  p_max_players integer,
  p_game_ids    text[],
  p_nickname    text,
  p_avatar_key  text    DEFAULT 'moon'::text,
  p_play_mode   text    DEFAULT 'in_person'::text,
  p_is_adult    boolean DEFAULT false,
  p_language    text    DEFAULT 'fr'::text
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

  if coalesce(p_language, '') not in ('fr', 'en') then
    raise exception 'Langue invalide.';
  end if;

  if p_max_players is null or p_max_players not between 2 and 30 then
    raise exception 'Une salle accueille de 2 à 30 joueurs.';
  end if;

  if p_game_ids is null or cardinality(p_game_ids) = 0 then
    raise exception 'Sélectionne au moins un jeu.';
  end if;

  if exists (
    select 1 from unnest(p_game_ids) as selected(game_id)
    where not exists (
      select 1 from public.game_catalog c where c.id = selected.game_id and c.is_available
    )
  ) then
    raise exception 'Un ou plusieurs jeux sélectionnés sont inconnus.';
  end if;

  -- Sans doublon, dans l'ordre choisi par l'hôte.
  select array_agg(game_id order by first_position)
  into v_game_ids
  from (
    select game_id, min(position) as first_position
    from unnest(p_game_ids) with ordinality as selected(game_id, position)
    group by game_id
  ) as ordered;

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
    host_id, name, visibility, max_players, game_ids, play_mode, is_adult, language
  )
  values (
    v_user_id, trim(p_name), p_visibility, p_max_players, v_game_ids,
    p_play_mode, coalesce(p_is_adult, false), p_language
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

-- ---------------------------------------------------------------------------
-- 3. Discussion de salle
-- ---------------------------------------------------------------------------
CREATE TABLE public.room_messages (
  id         uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  room_id    uuid NOT NULL REFERENCES public.rooms (id) ON DELETE CASCADE,
  member_id  uuid NOT NULL REFERENCES public.room_members (id) ON DELETE CASCADE,
  body       text NOT NULL CONSTRAINT room_messages_body CHECK (char_length(body) BETWEEN 1 AND 300),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX room_messages_room_idx ON public.room_messages (room_id, created_at DESC);
CREATE INDEX room_messages_member_idx ON public.room_messages (member_id, created_at DESC);

ALTER TABLE public.room_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.room_messages FROM anon, authenticated;
GRANT SELECT ON TABLE public.room_messages TO authenticated;
CREATE POLICY "Room members can read messages" ON public.room_messages
  FOR SELECT TO authenticated USING (public.is_active_room_member(room_id));
ALTER PUBLICATION supabase_realtime ADD TABLE public.room_messages;

CREATE FUNCTION public.send_room_message (p_room_id uuid, p_body text)
  RETURNS public.room_messages
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_member_id uuid;
  v_body text := trim(regexp_replace(COALESCE(p_body, ''), '\s+', ' ', 'g'));
  v_message public.room_messages;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT rm.id INTO v_member_id
  FROM public.room_members rm JOIN public.rooms r ON r.id = rm.room_id
  WHERE rm.room_id = p_room_id AND rm.user_id = auth.uid() AND rm.status = 'active'
    AND r.status <> 'finished';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tu ne participes pas à cette salle.';
  END IF;

  IF char_length(v_body) NOT BETWEEN 1 AND 300 THEN
    RAISE EXCEPTION 'Un message contient de 1 à 300 caractères.';
  END IF;

  -- Pas plus de 5 messages en 10 secondes par joueur.
  IF (SELECT count(*) FROM public.room_messages
      WHERE member_id = v_member_id AND created_at > now() - interval '10 seconds') >= 5 THEN
    RAISE EXCEPTION 'Doucement : attends quelques secondes avant d’écrire à nouveau.';
  END IF;

  INSERT INTO public.room_messages (room_id, member_id, body)
  VALUES (p_room_id, v_member_id, v_body)
  RETURNING * INTO v_message;
  RETURN v_message;
END;
$function$;

-- L'auteur ou l'hôte retire un message.
CREATE FUNCTION public.delete_room_message (p_message_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  DELETE FROM public.room_messages m
  USING public.rooms r, public.room_members rm
  WHERE m.id = p_message_id
    AND r.id = m.room_id
    AND rm.id = m.member_id
    AND (r.host_id = auth.uid() OR (rm.user_id = auth.uid() AND rm.status = 'active'));
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tu ne peux pas supprimer ce message.';
  END IF;
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Présence et reprise de l'animation
-- ---------------------------------------------------------------------------
CREATE TABLE public.room_presence (
  member_id    uuid PRIMARY KEY REFERENCES public.room_members (id) ON DELETE CASCADE,
  room_id      uuid NOT NULL REFERENCES public.rooms (id) ON DELETE CASCADE,
  last_seen_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX room_presence_room_idx ON public.room_presence (room_id);
ALTER TABLE public.room_presence ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.room_presence FROM anon, authenticated;

-- Signe de vie du joueur. Renvoie depuis combien de secondes l'hôte est silencieux
-- (null si c'est l'appelant, ou si l'hôte n'a encore jamais donné signe de vie).
CREATE FUNCTION public.touch_presence (p_room_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_member_id uuid;
  v_host_id uuid;
  v_idle integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT rm.id, r.host_id INTO v_member_id, v_host_id
  FROM public.room_members rm JOIN public.rooms r ON r.id = rm.room_id
  WHERE rm.room_id = p_room_id AND rm.user_id = auth.uid() AND rm.status = 'active';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Tu ne participes pas à cette salle.';
  END IF;

  INSERT INTO public.room_presence (member_id, room_id) VALUES (v_member_id, p_room_id)
  ON CONFLICT (member_id) DO UPDATE SET last_seen_at = now();

  IF v_host_id <> auth.uid() THEN
    SELECT extract(epoch FROM now() - p.last_seen_at)::integer INTO v_idle
    FROM public.room_presence p JOIN public.room_members rm ON rm.id = p.member_id
    WHERE rm.room_id = p_room_id AND rm.user_id = v_host_id;
  END IF;
  RETURN jsonb_build_object('host_idle_seconds', v_idle);
END;
$function$;

-- Un joueur reprend l'animation quand l'hôte ne répond plus depuis 3 minutes.
CREATE FUNCTION public.claim_host (p_room_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_member_id uuid;
  v_room public.rooms;
  v_host_seen timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT * INTO v_room FROM public.rooms WHERE id = p_room_id FOR UPDATE;
  SELECT id INTO v_member_id FROM public.room_members
  WHERE room_id = p_room_id AND user_id = auth.uid() AND status = 'active';
  IF v_room.id IS NULL OR v_member_id IS NULL THEN
    RAISE EXCEPTION 'Tu ne participes pas à cette salle.';
  END IF;
  IF v_room.host_id = auth.uid() THEN
    RETURN;
  END IF;
  IF v_room.status = 'finished' THEN
    RAISE EXCEPTION 'Cette salle est terminée.';
  END IF;

  SELECT p.last_seen_at INTO v_host_seen
  FROM public.room_presence p JOIN public.room_members rm ON rm.id = p.member_id
  WHERE rm.room_id = p_room_id AND rm.user_id = v_room.host_id AND rm.status = 'active';
  IF v_host_seen IS NULL OR v_host_seen > now() - interval '3 minutes' THEN
    RAISE EXCEPTION 'L’hôte est toujours là.';
  END IF;

  UPDATE public.rooms SET host_id = auth.uid() WHERE id = p_room_id;
  INSERT INTO public.room_presence (member_id, room_id) VALUES (v_member_id, p_room_id)
  ON CONFLICT (member_id) DO UPDATE SET last_seen_at = now();
END;
$function$;

-- ---------------------------------------------------------------------------
-- 5. Droits d'exécution
-- ---------------------------------------------------------------------------
DO $block$
DECLARE
  f regprocedure;
BEGIN
  EXECUTE 'REVOKE ALL ON FUNCTION public.session_host_internal(uuid) FROM PUBLIC, anon, authenticated, service_role';

  FOREACH f IN ARRAY ARRAY[
    'public.add_program_game(uuid,text)', 'public.replay_game(uuid)', 'public.cancel_game(uuid)',
    'public.reorder_program(uuid,uuid[])', 'public.send_room_message(uuid,text)',
    'public.delete_room_message(uuid)', 'public.touch_presence(uuid)', 'public.claim_host(uuid)'
  ]::regprocedure[] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$block$;

COMMIT;
