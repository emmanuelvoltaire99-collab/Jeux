-- PYJAMA PARTY
-- Une salle accueille désormais de 2 à 30 joueurs, sans valeur imposée.

BEGIN;

ALTER TABLE public.rooms DROP CONSTRAINT rooms_max_players_check;
ALTER TABLE public.rooms
  ADD CONSTRAINT rooms_max_players_check CHECK (max_players BETWEEN 2 AND 30);

-- Seul le contrôle de capacité change par rapport à la version précédente.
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

COMMIT;
