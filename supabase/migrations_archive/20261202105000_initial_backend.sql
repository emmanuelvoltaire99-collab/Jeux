create extension if not exists pgcrypto with schema extensions;
alter extension pgcrypto set schema extensions;
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table private.room_join_attempts (
  user_id uuid not null references auth.users (id) on delete cascade,
  attempted_at timestamptz not null default now()
);

create index room_join_attempts_user_time_idx
  on private.room_join_attempts (user_id, attempted_at desc);

create or replace function private.enforce_room_join_rate_limit()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := (select auth.uid());
  attempts integer;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(caller_id::text, 0)
  );

  delete from private.room_join_attempts
  where user_id = caller_id
    and attempted_at < now() - interval '1 minute';

  insert into private.room_join_attempts (user_id) values (caller_id);

  select count(*) into attempts
  from private.room_join_attempts
  where user_id = caller_id
    and attempted_at >= now() - interval '1 minute';

  return attempts <= 10;
end;
$$;

create table public.profiles (
  user_id uuid primary key references auth.users (id) on delete cascade,
  nickname text not null check (char_length(btrim(nickname)) between 2 and 24),
  avatar_key text not null default 'moon'
    check (avatar_key ~ '^[a-z0-9_-]{1,32}$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.games (
  id text primary key,
  name text not null,
  description text not null,
  enabled boolean not null default true,
  created_at timestamptz not null default now()
);

insert into public.games (id, name, description) values
  ('photo-mystery', 'Photo Mystère', 'Devinez à qui appartient chaque photo.'),
  ('lucky-wheel', 'La Roue des surprises', 'Laissez la roue choisir une surprise.'),
  ('never-have-i-ever', 'Je n''ai jamais', 'Répondez aux affirmations et découvrez les anecdotes.'),
  ('word-guess', 'Devine le mot', 'Faites deviner des mots à votre équipe.'),
  ('best-friends-quiz', 'Qui connaît le mieux qui ?', 'Testez vos connaissances sur vos amis.'),
  ('music-quiz', 'Devine la chanson', 'Retrouvez les titres à partir d''extraits autorisés.'),
  ('most-likely', 'Qui est le plus susceptible de… ?', 'Votez pour la personne qui correspond le mieux.'),
  ('truth-or-dare', 'Action ou Vérité', 'Choisissez un défi ou une question à votre rythme.')
on conflict (id) do update set
  name = excluded.name,
  description = excluded.description;

create table public.rooms (
  id uuid primary key default gen_random_uuid(),
  host_id uuid not null references auth.users (id),
  name text not null check (char_length(btrim(name)) between 2 and 48),
  visibility text not null check (visibility in ('private', 'public')),
  status text not null default 'waiting'
    check (status in ('waiting', 'starting', 'playing', 'voting', 'revealing', 'finished')),
  max_players smallint not null default 8 check (max_players between 2 and 16),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  started_at timestamptz,
  finished_at timestamptz
);

create index rooms_public_waiting_idx
  on public.rooms (created_at desc)
  where visibility = 'public' and status = 'waiting';

  create table public.room_access_codes (
    room_id uuid primary key references public.rooms (id) on delete cascade,
    code_hash text not null unique,
    created_at timestamptz not null default now()
  );

create table public.room_members (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  nickname text not null check (char_length(btrim(nickname)) between 2 and 24),
  avatar_key text not null default 'moon'
    check (avatar_key ~ '^[a-z0-9_-]{1,32}$'),
  status text not null default 'active'
    check (status in ('active', 'left', 'kicked')),
  joined_at timestamptz not null default now(),
  last_seen_at timestamptz not null default now(),
  unique (room_id, user_id)
);

create index room_members_active_idx
  on public.room_members (room_id, joined_at)
  where status = 'active';

create table public.room_games (
  room_id uuid not null references public.rooms (id) on delete cascade,
  game_id text not null references public.games (id),
  selected_order smallint not null check (selected_order > 0),
  primary key (room_id, game_id),
  unique (room_id, selected_order)
);

create table public.game_settings (
  room_id uuid not null,
  game_id text not null,
  settings jsonb not null default '{}'::jsonb
    check (jsonb_typeof(settings) = 'object'),
  updated_at timestamptz not null default now(),
  primary key (room_id, game_id),
  foreign key (room_id, game_id)
    references public.room_games (room_id, game_id) on delete cascade
);

create table public.questions (
  id uuid primary key default gen_random_uuid(),
  game_id text not null references public.games (id),
  language text not null default 'fr' check (language ~ '^[a-z]{2}(-[A-Z]{2})?$'),
  category text,
  content text not null check (char_length(content) between 1 and 500),
  forbidden_words text[] not null default '{}',
  difficulty text not null default 'fun'
    check (difficulty in ('soft', 'fun', 'challenge')),
  is_public boolean not null default false,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

create index questions_game_language_idx
  on public.questions (game_id, language, difficulty)
  where is_public;

create table public.rounds (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  game_id text not null references public.games (id),
  round_number integer not null check (round_number > 0),
  state text not null default 'playing'
    check (state in ('playing', 'voting', 'revealing', 'finished')),
  prompt jsonb not null default '{}'::jsonb
    check (jsonb_typeof(prompt) = 'object'),
  started_at timestamptz not null default now(),
  deadline_at timestamptz,
  ended_at timestamptz,
  unique (room_id, round_number),
  unique (id, room_id)
);

create index rounds_room_current_idx
  on public.rounds (room_id, round_number desc);

create table public.votes (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references public.rounds (id) on delete cascade,
  voter_user_id uuid not null references auth.users (id),
  target_user_id uuid references auth.users (id),
  choice jsonb not null default '{}'::jsonb
    check (jsonb_typeof(choice) = 'object'),
  created_at timestamptz not null default now(),
  unique (round_id, voter_user_id),
  check (target_user_id is null or target_user_id <> voter_user_id)
);

create table public.answers (
  id uuid primary key default gen_random_uuid(),
  round_id uuid not null references public.rounds (id) on delete cascade,
  user_id uuid not null references auth.users (id),
  answer jsonb not null check (jsonb_typeof(answer) in ('object', 'array', 'string', 'number', 'boolean')),
  created_at timestamptz not null default now(),
  unique (round_id, user_id)
);

create table public.scores (
  room_id uuid not null references public.rooms (id) on delete cascade,
  user_id uuid not null references auth.users (id),
  points integer not null default 0 check (points >= 0),
  wins integer not null default 0 check (wins >= 0),
  updated_at timestamptz not null default now(),
  primary key (room_id, user_id)
);

create table public.media (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  owner_id uuid not null references auth.users (id),
  storage_path text not null unique,
  media_type text not null check (media_type in ('image', 'audio')),
  mime_type text not null,
  byte_size bigint not null check (byte_size between 1 and 25000000),
  created_at timestamptz not null default now()
);

create table public.invitations (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.rooms (id) on delete cascade,
  token_hash text not null unique,
  created_by uuid not null references auth.users (id),
  expires_at timestamptz not null,
  max_uses smallint check (max_uses between 1 and 16),
  use_count smallint not null default 0 check (use_count >= 0),
  created_at timestamptz not null default now()
);

create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_touch_updated_at
before update on public.profiles
for each row execute function public.touch_updated_at();

create trigger rooms_touch_updated_at
before update on public.rooms
for each row execute function public.touch_updated_at();

create or replace function public.is_room_member(p_room_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.room_members as rm
    where rm.room_id = p_room_id
      and rm.user_id = (select auth.uid())
      and rm.status = 'active'
  );
$$;

create or replace function public.is_room_host(p_room_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.rooms as r
    where r.id = p_room_id
      and r.host_id = (select auth.uid())
  );
$$;

create or replace function public.generate_room_code()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  alphabet constant text := '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  random_bytes bytea := extensions.gen_random_bytes(10);
  code text := '';
  i integer;
begin
  for i in 0..9 loop
    code := code || substr(
      alphabet,
      (get_byte(random_bytes, i) % length(alphabet)) + 1,
      1
    );
  end loop;
  return code;
end;
$$;

create or replace function public.create_room(
  p_name text,
  p_visibility text,
  p_max_players integer,
  p_game_ids text[],
  p_nickname text,
  p_avatar_key text default 'moon'
)
returns table (room_id uuid, join_code text)
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := (select auth.uid());
  normalized_name text := btrim(p_name);
  normalized_nickname text := btrim(p_nickname);
  code text;
  new_room_id uuid;
  game_count integer;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if normalized_name is null or char_length(normalized_name) not between 2 and 48 then
    raise exception 'Room name must contain 2 to 48 characters' using errcode = '22023';
  end if;
  if normalized_nickname is null or char_length(normalized_nickname) not between 2 and 24 then
    raise exception 'Nickname must contain 2 to 24 characters' using errcode = '22023';
  end if;
  if p_visibility not in ('private', 'public') then
    raise exception 'Invalid room visibility' using errcode = '22023';
  end if;
  if p_max_players not between 2 and 16 then
    raise exception 'Maximum players must be between 2 and 16' using errcode = '22023';
  end if;
  if p_avatar_key !~ '^[a-z0-9_-]{1,32}$' then
    raise exception 'Invalid avatar key' using errcode = '22023';
  end if;
  if coalesce(cardinality(p_game_ids), 0) not between 1 and 8 then
    raise exception 'Select between 1 and 8 games' using errcode = '22023';
  end if;

  select count(distinct g.id)
  into game_count
  from public.games as g
  where g.enabled and g.id = any(p_game_ids);

  if game_count <> cardinality(p_game_ids) then
    raise exception 'Game selection contains unknown or duplicate games' using errcode = '22023';
  end if;

  insert into public.profiles (user_id, nickname, avatar_key)
  values (caller_id, normalized_nickname, p_avatar_key)
  on conflict (user_id) do update
    set nickname = excluded.nickname,
        avatar_key = excluded.avatar_key;

  loop
    code := public.generate_room_code();
    begin
      insert into public.rooms (host_id, name, visibility, max_players)
      values (
        caller_id,
        normalized_name,
        p_visibility,
        p_max_players
      )
      returning id into new_room_id;
      insert into public.room_access_codes (room_id, code_hash)
      values (
        new_room_id,
        encode(extensions.digest(code, 'sha256'), 'hex')
      );
      exit;
    exception when unique_violation then
      if exists (
        select 1 from public.room_access_codes
        where code_hash = encode(extensions.digest(code, 'sha256'), 'hex')
      ) then
        continue;
      end if;
      raise;
    end;
  end loop;

  insert into public.room_members (room_id, user_id, nickname, avatar_key)
  values (new_room_id, caller_id, normalized_nickname, p_avatar_key);

  insert into public.room_games (room_id, game_id, selected_order)
  select new_room_id, selected.id, selected.ordinality::smallint
  from unnest(p_game_ids) with ordinality as selected(id, ordinality);

  insert into public.game_settings (room_id, game_id)
  select new_room_id, selected.id
  from unnest(p_game_ids) as selected(id);

  return query select new_room_id, code;
end;
$$;

create or replace function public.join_room_by_code(
  p_code text,
  p_nickname text,
  p_avatar_key text default 'moon'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := (select auth.uid());
  normalized_nickname text := btrim(p_nickname);
  found_room public.rooms%rowtype;
  active_count integer;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if not private.enforce_room_join_rate_limit() then
    return null;
  end if;
  if normalized_nickname is null or char_length(normalized_nickname) not between 2 and 24 then
    raise exception 'Nickname must contain 2 to 24 characters' using errcode = '22023';
  end if;
  if p_avatar_key !~ '^[a-z0-9_-]{1,32}$' then
    raise exception 'Invalid avatar key' using errcode = '22023';
  end if;
  if p_code is null or p_code !~ '^[2-9A-HJ-NP-Z]{10}$' then
    return null;
  end if;

  select r.* into found_room
  from public.rooms as r
  join public.room_access_codes as access_code on access_code.room_id = r.id
  where access_code.code_hash = encode(extensions.digest(upper(p_code), 'sha256'), 'hex')
    and r.status = 'waiting'
  for update;

  if not found then
    return null;
  end if;

  select count(*) into active_count
  from public.room_members as rm
  where rm.room_id = found_room.id and rm.status = 'active';

  if active_count >= found_room.max_players
     and not exists (
       select 1 from public.room_members as rm
       where rm.room_id = found_room.id
         and rm.user_id = caller_id
         and rm.status = 'active'
     ) then
    raise exception 'Room is full' using errcode = 'P0001';
  end if;

  insert into public.profiles (user_id, nickname, avatar_key)
  values (caller_id, normalized_nickname, p_avatar_key)
  on conflict (user_id) do update
    set nickname = excluded.nickname,
        avatar_key = excluded.avatar_key;

  insert into public.room_members (room_id, user_id, nickname, avatar_key)
  values (found_room.id, caller_id, normalized_nickname, p_avatar_key)
  on conflict (room_id, user_id) do update
    set nickname = excluded.nickname,
        avatar_key = excluded.avatar_key,
        status = 'active',
        last_seen_at = now();

  return found_room.id;
end;
$$;

create or replace function public.join_public_room(
  p_room_id uuid,
  p_nickname text,
  p_avatar_key text default 'moon'
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := (select auth.uid());
  normalized_nickname text := btrim(p_nickname);
  found_room public.rooms%rowtype;
  active_count integer;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if normalized_nickname is null or char_length(normalized_nickname) not between 2 and 24 then
    raise exception 'Nickname must contain 2 to 24 characters' using errcode = '22023';
  end if;
  if p_avatar_key !~ '^[a-z0-9_-]{1,32}$' then
    raise exception 'Invalid avatar key' using errcode = '22023';
  end if;

  select r.* into found_room
  from public.rooms as r
  where r.id = p_room_id
    and r.visibility = 'public'
    and r.status = 'waiting'
  for update;

  if not found then
    raise exception 'Public room not found or no longer accepting players' using errcode = 'P0002';
  end if;

  select count(*) into active_count
  from public.room_members as rm
  where rm.room_id = found_room.id and rm.status = 'active';

  if active_count >= found_room.max_players
     and not exists (
       select 1 from public.room_members as rm
       where rm.room_id = found_room.id
         and rm.user_id = caller_id
         and rm.status = 'active'
     ) then
    raise exception 'Room is full' using errcode = 'P0001';
  end if;

  insert into public.profiles (user_id, nickname, avatar_key)
  values (caller_id, normalized_nickname, p_avatar_key)
  on conflict (user_id) do update
    set nickname = excluded.nickname,
        avatar_key = excluded.avatar_key;

  insert into public.room_members (room_id, user_id, nickname, avatar_key)
  values (found_room.id, caller_id, normalized_nickname, p_avatar_key)
  on conflict (room_id, user_id) do update
    set nickname = excluded.nickname,
        avatar_key = excluded.avatar_key,
        status = 'active',
        last_seen_at = now();

  return found_room.id;
end;
$$;

create or replace function public.list_public_rooms()
returns table (
  id uuid,
  name text,
  max_players smallint,
  member_count bigint,
  host_nickname text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    r.id,
    r.name,
    r.max_players,
    count(active_member.user_id) as member_count,
    host_member.nickname as host_nickname,
    r.created_at
  from public.rooms as r
  join public.room_members as host_member
    on host_member.room_id = r.id
   and host_member.user_id = r.host_id
   and host_member.status = 'active'
  left join public.room_members as active_member
    on active_member.room_id = r.id
   and active_member.status = 'active'
  where r.visibility = 'public'
    and r.status = 'waiting'
  group by r.id, r.name, r.max_players, host_member.nickname, r.created_at
  order by r.created_at desc
  limit 50;
$$;

create or replace function public.leave_room(p_room_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := (select auth.uid());
  current_host uuid;
  replacement_host uuid;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  select r.host_id into current_host
  from public.rooms as r
  where r.id = p_room_id
  for update;

  if not found then
    raise exception 'Room not found' using errcode = 'P0002';
  end if;

  update public.room_members
  set status = 'left'
  where room_id = p_room_id and user_id = caller_id and status = 'active';

  if not found then
    raise exception 'Active room membership required' using errcode = '42501';
  end if;

  if current_host = caller_id then
    select rm.user_id into replacement_host
    from public.room_members as rm
    where rm.room_id = p_room_id and rm.status = 'active'
    order by rm.joined_at
    limit 1;

    if replacement_host is null then
      update public.rooms
      set status = 'finished', finished_at = coalesce(finished_at, now())
      where id = p_room_id;
    else
      update public.rooms set host_id = replacement_host
      where id = p_room_id;
    end if;
  end if;
end;
$$;

create or replace function public.start_room(p_room_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  room_row public.rooms%rowtype;
  active_count integer;
  first_game_id text;
  new_round_id uuid;
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;

  select r.* into room_row
  from public.rooms as r
  where r.id = p_room_id
  for update;

  if not found or room_row.host_id <> (select auth.uid()) then
    raise exception 'Only the room host can start the game' using errcode = '42501';
  end if;
  if room_row.status <> 'waiting' then
    raise exception 'Room is not waiting' using errcode = '22023';
  end if;

  select count(*) into active_count
  from public.room_members as rm
  where rm.room_id = p_room_id and rm.status = 'active';
  if active_count < 2 then
    raise exception 'At least two players are required' using errcode = '22023';
  end if;

  select rg.game_id into first_game_id
  from public.room_games as rg
  where rg.room_id = p_room_id
  order by rg.selected_order
  limit 1;

  if first_game_id is null then
    raise exception 'The room has no selected games' using errcode = '22023';
  end if;

  insert into public.rounds (room_id, game_id, round_number)
  values (p_room_id, first_game_id, 1)
  returning id into new_round_id;

  update public.rooms
  set status = 'playing', started_at = now()
  where id = p_room_id;

  return new_round_id;
end;
$$;

create or replace function public.set_round_state(
  p_round_id uuid,
  p_next_state text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  round_row public.rounds%rowtype;
  next_room_state text;
begin
  if (select auth.uid()) is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if p_next_state not in ('voting', 'revealing') then
    raise exception 'Invalid round transition' using errcode = '22023';
  end if;

  select rd.* into round_row
  from public.rounds as rd
  where rd.id = p_round_id
  for update;

  if not found or not public.is_room_host(round_row.room_id) then
    raise exception 'Only the room host can change round state' using errcode = '42501';
  end if;
  if not (
    (round_row.state = 'playing' and p_next_state = 'voting')
    or (round_row.state = 'voting' and p_next_state = 'revealing')
  ) then
    raise exception 'Invalid round transition' using errcode = '22023';
  end if;

  update public.rounds
  set state = p_next_state,
      ended_at = case when p_next_state = 'revealing' then now() else ended_at end
  where id = p_round_id;

  next_room_state := p_next_state;
  update public.rooms set status = next_room_state where id = round_row.room_id;
end;
$$;

create or replace function public.submit_vote(
  p_round_id uuid,
  p_target_user_id uuid default null,
  p_choice jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := (select auth.uid());
  round_row public.rounds%rowtype;
  new_vote_id uuid;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if p_choice is null or jsonb_typeof(p_choice) <> 'object'
     or octet_length(p_choice::text) > 4000 then
    raise exception 'Invalid vote payload' using errcode = '22023';
  end if;

  select rd.* into round_row
  from public.rounds as rd
  where rd.id = p_round_id;

  if not found or round_row.state <> 'voting'
     or not public.is_room_member(round_row.room_id) then
    raise exception 'Voting is not open for this player' using errcode = '42501';
  end if;
  if p_target_user_id is not null and p_target_user_id = caller_id then
    raise exception 'Self-voting is not allowed' using errcode = '22023';
  end if;
  if p_target_user_id is not null and not exists (
    select 1 from public.room_members as rm
    where rm.room_id = round_row.room_id
      and rm.user_id = p_target_user_id
      and rm.status = 'active'
  ) then
    raise exception 'Vote target must be an active room member' using errcode = '22023';
  end if;

  insert into public.votes (round_id, voter_user_id, target_user_id, choice)
  values (p_round_id, caller_id, p_target_user_id, p_choice)
  returning id into new_vote_id;

  return new_vote_id;
end;
$$;

create or replace function public.submit_answer(
  p_round_id uuid,
  p_answer jsonb
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  caller_id uuid := (select auth.uid());
  round_row public.rounds%rowtype;
  new_answer_id uuid;
begin
  if caller_id is null then
    raise exception 'Authentication required' using errcode = '28000';
  end if;
  if p_answer is null
     or jsonb_typeof(p_answer) not in ('object', 'array', 'string', 'number', 'boolean')
     or octet_length(p_answer::text) > 5000 then
    raise exception 'Invalid answer payload' using errcode = '22023';
  end if;

  select rd.* into round_row
  from public.rounds as rd
  where rd.id = p_round_id;

  if not found or round_row.state <> 'playing'
     or not public.is_room_member(round_row.room_id) then
    raise exception 'This round is not accepting answers' using errcode = '42501';
  end if;

  insert into public.answers (round_id, user_id, answer)
  values (p_round_id, caller_id, p_answer)
  returning id into new_answer_id;

  return new_answer_id;
end;
$$;

alter table public.profiles enable row level security;
alter table public.games enable row level security;
alter table public.rooms enable row level security;
alter table public.room_access_codes enable row level security;
alter table public.room_members enable row level security;
alter table public.room_games enable row level security;
alter table public.game_settings enable row level security;
alter table public.questions enable row level security;
alter table public.rounds enable row level security;
alter table public.votes enable row level security;
alter table public.answers enable row level security;
alter table public.scores enable row level security;
alter table public.media enable row level security;
alter table public.invitations enable row level security;

create policy "Profiles are visible to their owner"
  on public.profiles for select to authenticated
  using (user_id = (select auth.uid()));

create policy "Profiles can be updated by their owner"
  on public.profiles for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy "Games are readable"
  on public.games for select to anon, authenticated
  using (enabled);

create policy "Public waiting rooms and member rooms are readable"
  on public.rooms for select to authenticated
  using (
    (visibility = 'public' and status = 'waiting')
    or public.is_room_member(id)
  );

create policy "Active room members are readable by room members"
  on public.room_members for select to authenticated
  using (public.is_room_member(room_id));

create policy "Selected games are readable by room members"
  on public.room_games for select to authenticated
  using (public.is_room_member(room_id));

create policy "Game settings are readable by room members"
  on public.game_settings for select to authenticated
  using (public.is_room_member(room_id));

create policy "Public questions and own questions are readable"
  on public.questions for select to authenticated
  using (
    is_public
    or created_by = (select auth.uid())
  );

create policy "Own questions can be created"
  on public.questions for insert to authenticated
  with check (created_by = (select auth.uid()) and not is_public);

create policy "Own questions can be updated"
  on public.questions for update to authenticated
  using (created_by = (select auth.uid()))
  with check (created_by = (select auth.uid()) and not is_public);

create policy "Rounds are readable by room members"
  on public.rounds for select to authenticated
  using (public.is_room_member(room_id));

create policy "Votes are visible to their owner and after reveal"
  on public.votes for select to authenticated
  using (
    voter_user_id = (select auth.uid())
    or exists (
      select 1
      from public.rounds as rd
      where rd.id = round_id
        and rd.state in ('revealing', 'finished')
        and public.is_room_member(rd.room_id)
    )
  );

create policy "Answers are visible to their owner and after reveal"
  on public.answers for select to authenticated
  using (
    user_id = (select auth.uid())
    or exists (
      select 1
      from public.rounds as rd
      where rd.id = round_id
        and rd.state in ('revealing', 'finished')
        and public.is_room_member(rd.room_id)
    )
  );

create policy "Scores are readable by room members"
  on public.scores for select to authenticated
  using (public.is_room_member(room_id));

create policy "Room media metadata is readable by room members"
  on public.media for select to authenticated
  using (public.is_room_member(room_id));

create policy "Room members can register their own media metadata"
  on public.media for insert to authenticated
  with check (
    owner_id = (select auth.uid())
    and public.is_room_member(room_id)
    and storage_path like room_id::text || '/' || (select auth.uid())::text || '/%'
  );

create policy "Owners can remove their own media metadata"
  on public.media for delete to authenticated
  using (owner_id = (select auth.uid()));

create policy "Room invitations are visible to the host"
  on public.invitations for select to authenticated
  using (public.is_room_host(room_id));

revoke all on all tables in schema public from anon, authenticated;
revoke all on all tables in schema private from public, anon, authenticated;

grant select on public.games to anon, authenticated;
grant select on public.rooms, public.room_members, public.room_games,
  public.game_settings, public.questions, public.rounds, public.votes,
  public.answers, public.scores, public.media, public.invitations,
  public.profiles to authenticated;
grant insert, update on public.questions to authenticated;
grant insert, delete on public.media to authenticated;
grant update on public.profiles to authenticated;

revoke all on function public.touch_updated_at() from public, anon, authenticated;
revoke all on function private.enforce_room_join_rate_limit() from public, anon, authenticated;
revoke all on function public.generate_room_code() from public, anon, authenticated;
revoke all on function public.is_room_member(uuid) from public, anon, authenticated;
revoke all on function public.is_room_host(uuid) from public, anon, authenticated;
revoke all on function public.create_room(text, text, integer, text[], text, text) from public, anon, authenticated;
revoke all on function public.join_room_by_code(text, text, text) from public, anon, authenticated;
revoke all on function public.join_public_room(uuid, text, text) from public, anon, authenticated;
revoke all on function public.list_public_rooms() from public, anon, authenticated;
revoke all on function public.leave_room(uuid) from public, anon, authenticated;
revoke all on function public.start_room(uuid) from public, anon, authenticated;
revoke all on function public.set_round_state(uuid, text) from public, anon, authenticated;
revoke all on function public.submit_vote(uuid, uuid, jsonb) from public, anon, authenticated;
revoke all on function public.submit_answer(uuid, jsonb) from public, anon, authenticated;

grant execute on function public.is_room_member(uuid) to authenticated;
grant execute on function public.is_room_host(uuid) to authenticated;
grant execute on function public.create_room(text, text, integer, text[], text, text) to authenticated;
grant execute on function public.join_room_by_code(text, text, text) to authenticated;
grant execute on function public.join_public_room(uuid, text, text) to authenticated;
grant execute on function public.list_public_rooms() to anon, authenticated;
grant execute on function public.leave_room(uuid) to authenticated;
grant execute on function public.start_room(uuid) to authenticated;
grant execute on function public.set_round_state(uuid, text) to authenticated;
grant execute on function public.submit_vote(uuid, uuid, jsonb) to authenticated;
grant execute on function public.submit_answer(uuid, jsonb) to authenticated;

insert into storage.buckets (
  id, name, public, file_size_limit, allowed_mime_types
)
values (
  'room-media',
  'room-media',
  false,
  25000000,
  array['image/jpeg', 'image/png', 'image/webp', 'audio/mpeg', 'audio/mp4', 'audio/ogg']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

create policy "Room members can read room media"
  on storage.objects for select to authenticated
  using (
    bucket_id = 'room-media'
    and public.is_room_member((storage.foldername(name))[1]::uuid)
  );

create policy "Room members can upload their own room media"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'room-media'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and public.is_room_member((storage.foldername(name))[1]::uuid)
  );

create policy "Owners can update their own room media"
  on storage.objects for update to authenticated
  using (
    bucket_id = 'room-media'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and public.is_room_member((storage.foldername(name))[1]::uuid)
  )
  with check (
    bucket_id = 'room-media'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and public.is_room_member((storage.foldername(name))[1]::uuid)
  );

create policy "Owners can delete their own room media"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'room-media'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and public.is_room_member((storage.foldername(name))[1]::uuid)
  );

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'rooms', 'room_members', 'room_games', 'rounds', 'votes', 'answers', 'scores'
  ] loop
    if not exists (
      select 1
      from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = table_name
    ) then
      execute format(
        'alter publication supabase_realtime add table public.%I',
        table_name
      );
    end if;
  end loop;
end;
$$;
