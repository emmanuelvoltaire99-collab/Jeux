-- Rejoindre une salle déjà lancée, et voir le code d'invitation pendant la partie.
--
-- 1. On peut entrer dans une salle tant qu'elle n'est pas terminée (avant : salle d'attente seulement).
-- 2. Un joueur arrivé pendant une manche y assiste sans y participer : ses réponses et ses votes
--    sont refusés, on ne peut pas voter pour lui, et Deux vérités n'attend pas son vote.
--    Il joue dès la manche suivante (les jeux à phases fixent déjà leurs joueurs au départ).
-- 3. get_room_join_code : le code de la salle, pour ses membres actifs (hôte et participants).
-- 4. list_public_rooms indique si la salle est déjà lancée.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Entrée dans une salle en cours
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.join_room_internal (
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

  -- Salle en attente ou déjà lancée : l'arrivant joue dès la manche suivante.
  if not found or v_room.status = 'finished' then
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

-- ---------------------------------------------------------------------------
-- 2. Arrivée pendant une manche
-- ---------------------------------------------------------------------------
-- Vrai si le membre est entré dans la salle après le début de la manche.
CREATE FUNCTION public.joined_after_round_internal(p_round_id uuid, p_member_id uuid)
  RETURNS boolean
  LANGUAGE sql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
  SELECT COALESCE(rm.joined_at > COALESCE(gr.started_at, gr.created_at), false)
  FROM public.game_rounds gr, public.room_members rm
  WHERE gr.id = p_round_id AND rm.id = p_member_id;
$function$;

REVOKE ALL ON FUNCTION public.joined_after_round_internal(uuid, uuid) FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.refuse_late_entry_internal()
  RETURNS trigger
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  AS $function$
BEGIN
  IF TG_TABLE_NAME = 'game_answers' THEN
    IF public.joined_after_round_internal(NEW.round_id, NEW.member_id) THEN
      RAISE EXCEPTION 'Tu as rejoint la salle pendant cette manche : tu joueras dès la prochaine.';
    END IF;
  ELSE
    IF public.joined_after_round_internal(NEW.round_id, NEW.voter_member_id) THEN
      RAISE EXCEPTION 'Tu as rejoint la salle pendant cette manche : tu joueras dès la prochaine.';
    END IF;
    IF public.joined_after_round_internal(NEW.round_id, NEW.target_member_id) THEN
      RAISE EXCEPTION 'Ce joueur vient d’arriver : il jouera dès la prochaine manche.';
    END IF;
  END IF;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.refuse_late_entry_internal() FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER refuse_late_entry BEFORE INSERT OR UPDATE ON public.game_answers
  FOR EACH ROW EXECUTE FUNCTION public.refuse_late_entry_internal();
CREATE TRIGGER refuse_late_entry BEFORE INSERT OR UPDATE ON public.game_votes
  FOR EACH ROW EXECUTE FUNCTION public.refuse_late_entry_internal();

-- Deux vérités : la révélation automatique n'attend pas les joueurs arrivés pendant la manche.
CREATE OR REPLACE FUNCTION public.vote_two_truths (p_round_id uuid, p_choice integer)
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

  -- Tous les joueurs présents depuis le début de la manche ont voté : révélation immédiate.
  IF NOT EXISTS (
    SELECT 1 FROM public.room_members rm
    JOIN public.room_members me ON me.id = c.member_id
    WHERE rm.room_id = me.room_id AND rm.status = 'active'
      AND rm.id IS DISTINCT FROM v_presenter AND NOT v_voted ? rm.id::text
      AND NOT public.joined_after_round_internal(p_round_id, rm.id)
  ) THEN
    PERFORM public.reveal_two_truths_internal(p_round_id);
  END IF;
END;
$function$;

-- Passer : réservé aux joueurs de la manche (passer ne crée pas de réponse).
CREATE OR REPLACE FUNCTION public.pass_answer (p_round_id uuid)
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
  IF public.joined_after_round_internal(p_round_id, c.member_id) THEN
    RAISE EXCEPTION 'Tu as rejoint la salle pendant cette manche : tu joueras dès la prochaine.';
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
-- 3. Code d'invitation pour les membres
-- ---------------------------------------------------------------------------
CREATE FUNCTION public.get_room_join_code(p_room_id uuid)
  RETURNS text
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_code text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.room_members
    WHERE room_id = p_room_id AND user_id = auth.uid() AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Tu ne participes pas à cette salle.';
  END IF;
  SELECT join_code INTO v_code FROM public.room_secrets WHERE room_id = p_room_id;
  RETURN v_code;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_room_join_code(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_room_join_code(uuid) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Salles publiques : en attente ou déjà lancées
-- ---------------------------------------------------------------------------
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
    is_adult      boolean,
    language      text,
    status        text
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
    r.is_adult,
    r.language,
    r.status
  from public.rooms r
  left join public.room_members h
    on h.room_id = r.id
    and h.user_id = r.host_id
    and h.status = 'active'
  left join public.room_members m
    on m.room_id = r.id
    and m.status = 'active'
  where r.visibility = 'public'
    and r.status <> 'finished'
  group by r.id, h.nickname
  order by r.status = 'waiting' desc, r.created_at desc
  limit 50;
$function$;
REVOKE ALL ON FUNCTION public.list_public_rooms() FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.list_public_rooms() TO authenticated;

COMMIT;
