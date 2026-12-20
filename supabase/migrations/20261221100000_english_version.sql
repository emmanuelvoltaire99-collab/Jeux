-- PYJAMA PARTY
-- Version anglaise : chaque salle a une langue, choisie à la création. Tous les
-- joueurs d'une salle reçoivent la même question ; l'interface, elle, suit le
-- choix de chaque appareil.
--
-- Les nouveaux paramètres ont une valeur par défaut : un client déjà déployé
-- continue de créer des salles en français.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Langue de la salle et des contenus
-- ---------------------------------------------------------------------------
ALTER TABLE public.rooms
  ADD COLUMN language text NOT NULL DEFAULT 'fr'
    CONSTRAINT rooms_language_check CHECK (language IN ('fr', 'en'));
GRANT SELECT (language) ON public.rooms TO authenticated;

DROP FUNCTION public.create_room(text, text, integer, text[], text, text, text, boolean);
CREATE FUNCTION public.create_room (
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
    language      text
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
    r.language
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
-- 2. Tirage et chansons dans la langue de la salle
--    Les ajouts des joueurs sont proposés quelle que soit leur langue.
-- ---------------------------------------------------------------------------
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

DROP FUNCTION public.prepare_song_internal(jsonb, timestamptz);
CREATE FUNCTION public.prepare_song_internal (
  p_payload jsonb, p_ends_at timestamptz, p_language text, OUT public_data jsonb, OUT secret_data jsonb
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
    (0.20, 'clue', CASE p_language WHEN 'en' THEN 'Country: ' ELSE 'Pays : ' END || (p_payload ->> 'country')),
    (0.35, 'mask', regexp_replace(v_title, '[^ ’''-]', '_', 'g')),
    (0.50, 'clue', CASE p_language WHEN 'en' THEN 'Release year: ' ELSE 'Année de sortie : ' END || (p_payload ->> 'year')),
    (0.65, 'clue', CASE p_language WHEN 'en' THEN 'Artist: ' ELSE 'Artiste : ' END || (p_payload ->> 'artist')),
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

-- ---------------------------------------------------------------------------
-- 3. Droits d'exécution
-- ---------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.prepare_song_internal(jsonb, timestamptz, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.create_room(text, text, integer, text[], text, text, text, boolean, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.create_room(text, text, integer, text[], text, text, text, boolean, text) TO authenticated;
REVOKE ALL ON FUNCTION public.list_public_rooms() FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.list_public_rooms() TO authenticated;

-- ---------------------------------------------------------------------------
-- 4. Bibliothèque anglaise
--    Chaque traduction reprend le jeu, le niveau et les modes de l'original.
-- ---------------------------------------------------------------------------
INSERT INTO public.game_content (game_id, content_type, difficulty, modes, is_adult, language, payload)
SELECT gc.game_id, gc.content_type, gc.difficulty, gc.modes, gc.is_adult, 'en',
       gc.payload || jsonb_build_object('text', library.english)
FROM public.game_content gc
JOIN (VALUES
  ('Que fais-tu en premier le matin ?', 'What do you do first thing in the morning?'),
  ('Que ferais-tu en premier si tu gagnais au loto ?', 'What is the first thing you would do if you won the lottery?'),
  ('Quel animal aimerais-tu être ?', 'Which animal would you like to be?'),
  ('Quel est ton dessert préféré ?', 'What is your favourite dessert?'),
  ('Quel métier rêvais-tu de faire enfant ?', 'What job did you dream of as a child?'),
  ('Quel plat refuses-tu de manger ?', 'Which dish do you refuse to eat?'),
  ('Quel super-pouvoir choisirais-tu ?', 'Which superpower would you choose?'),
  ('Quelle application utilises-tu le plus ?', 'Which app do you use the most?'),
  ('Quelle chanson chantes-tu sous la douche ?', 'Which song do you sing in the shower?'),
  ('Quelle est ta couleur préférée ?', 'What is your favourite colour?'),
  ('Quelle est ta destination de rêve ?', 'What is your dream destination?'),
  ('Quelle est ta petite manie la plus connue ?', 'What is your best-known little quirk?'),
  ('Quelle est ta plus grande peur ?', 'What is your biggest fear?'),
  ('Quelle est ta saison préférée ?', 'What is your favourite season?'),
  ('Quelle série regarderais-tu en boucle ?', 'Which series could you watch on repeat?'),
  ('À côté de qui préfères-tu t’asseoir ce soir ?', 'Who do you want to sit next to tonight?'),
  ('À quelle heure voudras-tu rentrer ce soir ?', 'What time will you want to go home tonight?'),
  ('Quel objet de cette pièce emporterais-tu chez toi ?', 'Which object in this room would you take home?'),
  ('Qui t’a le plus fait rire depuis ton arrivée ?', 'Who has made you laugh the most since you arrived?'),
  ('Dans quelle pièce joues-tu en ce moment ?', 'Which room are you playing in right now?'),
  ('Qu’as-tu sur ton fond d’écran ?', 'What is on your wallpaper?'),
  ('Que vois-tu juste derrière ton écran ?', 'What can you see right behind your screen?'),
  ('Quel emoji utilises-tu le plus ?', 'Which emoji do you use the most?'),
  ('Construis la plus haute tour possible avec trois objets proches.', 'Build the tallest tower you can with three objects nearby.'),
  ('Dessine un animal les yeux fermés et montre-le.', 'Draw an animal with your eyes closed, then show it.'),
  ('Fais dix pas de danse de ton invention.', 'Do ten dance steps of your own invention.'),
  ('Fais le tour de la pièce comme un mannequin sur un podium.', 'Walk around the room like a model on a catwalk.'),
  ('Invente une poignée de main avec ton voisin.', 'Invent a handshake with the person next to you.'),
  ('Parle en chuchotant jusqu’à la prochaine manche.', 'Whisper until the next round.'),
  ('Tiens en équilibre sur un pied pendant trente secondes.', 'Balance on one foot for thirty seconds.'),
  ('Décris ce que tu vois autour de toi comme un agent immobilier.', 'Describe what you see around you like an estate agent.'),
  ('Écris un message de vœux pour un événement qui n’existe pas.', 'Write a greeting card for an event that does not exist.'),
  ('Écris une phrase où chaque mot commence par la première lettre de ton pseudo.', 'Write a sentence where every word starts with the first letter of your nickname.'),
  ('Écris une phrase uniquement avec la touche du milieu de ton clavier prédictif.', 'Write a sentence using only the middle suggestion of your predictive keyboard.'),
  ('Invente le nom et le slogan d’une boutique tenue par {joueur}.', 'Invent the name and slogan of a shop run by {joueur}.'),
  ('Invente une règle absurde pour cette soirée.', 'Invent an absurd rule for tonight.'),
  ('Duel de danse avec {joueur} : vingt secondes chacun.', 'Dance-off with {joueur}: twenty seconds each.'),
  ('Duel de grimaces avec {joueur} : le groupe choisit sa préférée.', 'Funny-face duel with {joueur}: the group picks its favourite.'),
  ('Duel de regards avec {joueur} : le premier qui rit s’arrête.', 'Staring contest with {joueur}: the first to laugh stops.'),
  ('Pierre-feuille-ciseaux contre {joueur}, en trois manches.', 'Rock, paper, scissors against {joueur}, best of three.'),
  ('Toi et {joueur}, citez des fruits à tour de rôle sans hésiter.', 'You and {joueur}, take turns naming fruits without hesitating.'),
  ('Toi et {joueur}, tenez sur un pied le plus longtemps possible.', 'You and {joueur}, stand on one foot for as long as you can.'),
  ('Toi et {joueur}, décrivez-vous l’un l’autre en trois mots.', 'You and {joueur}, describe each other in three words.'),
  ('Toi et {joueur}, écrivez chacun la blague la plus nulle possible.', 'You and {joueur}, each write the worst joke possible.'),
  ('Toi et {joueur}, écrivez chacun une rime en « -ama ».', 'You and {joueur}, each write a rhyme ending in “-ation”.'),
  ('Toi et {joueur}, inventez chacun un super-héros inutile.', 'You and {joueur}, each invent a useless superhero.'),
  ('Toi et {joueur}, racontez un film connu avec trois emojis.', 'You and {joueur}, tell the story of a famous film in three emojis.'),
  ('Toi et {joueur}, trouvez la meilleure excuse pour sécher une réunion.', 'You and {joueur}, find the best excuse for skipping a meeting.'),
  ('Inventez une histoire : chacun ajoute un mot.', 'Make up a story: everyone adds one word.'),
  ('Chantez tous ensemble la même comptine.', 'Everyone sing the same nursery rhyme together.'),
  ('Le dernier à toucher son nez raconte une blague.', 'The last one to touch their nose tells a joke.'),
  ('Le groupe fait une ola en commençant par toi.', 'The group does a Mexican wave, starting with you.'),
  ('Tout le monde échange de place en moins de dix secondes.', 'Everyone swap places in under ten seconds.'),
  ('Tout le monde prend une photo de groupe ridicule.', 'Everyone take a ridiculous group photo.'),
  ('Chacun écrit le premier mot qui lui vient en pensant à {joueur}.', 'Everyone write the first word that comes to mind about {joueur}.'),
  ('Chacun écrit un animal : y aura-t-il deux réponses identiques ?', 'Everyone write an animal: will two answers match?'),
  ('Chacun propose un titre de film pour raconter cette soirée.', 'Everyone suggest a film title for tonight.'),
  ('Chacun résume sa semaine en trois emojis.', 'Everyone sum up their week in three emojis.'),
  ('Chacun révèle l’objet le plus étrange posé près de lui.', 'Everyone reveal the strangest object within reach.'),
  ('Imite {joueur} jusqu’à ce que le groupe devine de qui il s’agit.', 'Imitate {joueur} until the group guesses who it is.'),
  ('Imite un animal : le groupe doit deviner lequel.', 'Imitate an animal: the group has to guess which one.'),
  ('Imite un chef étoilé qui goûte un plat raté.', 'Imitate a star chef tasting a ruined dish.'),
  ('Imite un commentateur sportif qui décrit la pièce.', 'Imitate a sports commentator describing the room.'),
  ('Imite un robot dont la batterie se vide.', 'Imitate a robot whose battery is dying.'),
  ('Imite un touriste complètement perdu.', 'Imitate a completely lost tourist.'),
  ('Annonce une pause pipi dans le style d’un roi du Moyen Âge.', 'Announce a bathroom break in the style of a medieval king.'),
  ('Commente cette partie comme un journaliste sportif.', 'Commentate on this game like a sports journalist.'),
  ('Demande un verre d’eau comme un pirate.', 'Ask for a glass of water like a pirate.'),
  ('Écris un avis de restaurant comme un critique très déçu.', 'Write a restaurant review like a very disappointed critic.'),
  ('Écris un message comme l’enverrait {joueur}.', 'Write a message the way {joueur} would send it.'),
  ('Explique Internet comme le ferait une personne de l’an 1800.', 'Explain the Internet like someone from the year 1800.'),
  ('Avec quel personnage dînerais-tu ce soir ?', 'Which fictional character would you have dinner with tonight?'),
  ('Quel objet emporterais-tu sur la Lune ?', 'What object would you take to the Moon?'),
  ('Quel plat mangerais-tu toute ta vie ?', 'Which dish could you eat for the rest of your life?'),
  ('Quelle époque aimerais-tu visiter ?', 'Which era would you like to visit?'),
  ('Quelle loi amusante inventerais-tu ?', 'What funny law would you invent?'),
  ('De quoi es-tu le plus fier cette année ?', 'What are you most proud of this year?'),
  ('Quel est ton plaisir coupable ?', 'What is your guilty pleasure?'),
  ('Quel mensonge innocent racontes-tu souvent ?', 'Which harmless lie do you tell often?'),
  ('Quelle est la dernière chose que tu as perdue ?', 'What is the last thing you lost?'),
  ('Quelle est ta plus belle gaffe ?', 'What is your greatest blunder?'),
  ('Qui adopterait dix chats d’un coup ?', 'Who would adopt ten cats at once?'),
  ('Qui arriverait en retard à sa propre fête ?', 'Who would be late to their own party?'),
  ('Qui deviendrait célèbre par accident ?', 'Who would become famous by accident?'),
  ('Qui ferait le meilleur président ?', 'Who would make the best president?'),
  ('Qui gagnerait un concours de danse improvisé ?', 'Who would win an impromptu dance contest?'),
  ('Qui garderait le mieux un secret ?', 'Who is best at keeping a secret?'),
  ('Qui mangerait la dernière part sans demander ?', 'Who would eat the last slice without asking?'),
  ('Qui oublierait son téléphone pendant les vacances ?', 'Who would forget their phone on holiday?'),
  ('Qui parlerait à tous les inconnus de la soirée ?', 'Who would talk to every stranger at the party?'),
  ('Qui partirait en voyage sur un coup de tête ?', 'Who would leave on a trip on a whim?'),
  ('Qui pleurerait devant un dessin animé ?', 'Who would cry at a cartoon?'),
  ('Qui répondrait à un message trois semaines plus tard ?', 'Who would reply to a message three weeks later?'),
  ('Qui s’endormirait en premier ce soir ?', 'Who will fall asleep first tonight?'),
  ('Qui se perdrait même avec un GPS ?', 'Who would get lost even with a GPS?'),
  ('Qui survivrait le plus longtemps sur une île déserte ?', 'Who would survive the longest on a desert island?'),
  ('Qui a déjà repéré les meilleurs en-cas de la pièce ?', 'Who has already spotted the best snacks in the room?'),
  ('Qui finira la soirée debout sur le canapé ?', 'Who will end the night standing on the sofa?'),
  ('Qui oubliera quelque chose ici en partant ?', 'Who will forget something here when leaving?'),
  ('Qui partira sans aider à ranger ?', 'Who will leave without helping to tidy up?'),
  ('Qui tiendrait le plus longtemps sans parler, là, maintenant ?', 'Who could stay silent the longest, right here, right now?'),
  ('Qui a cent onglets ouverts en ce moment ?', 'Who has a hundred tabs open right now?'),
  ('Qui enverrait un message vocal de dix minutes ?', 'Who would send a ten-minute voice note?'),
  ('Qui oublierait de couper son micro au pire moment ?', 'Who would forget to mute their mic at the worst moment?'),
  ('Qui répondrait « mdr » sans avoir souri ?', 'Who would reply “lol” without even smiling?'),
  ('Qui tomberait dans le piège d’un faux concours en ligne ?', 'Who would fall for a fake online giveaway?'),
  ('Je n’ai jamais chanté devant un public.', 'Never have I ever sung in front of an audience.'),
  ('Je n’ai jamais dormi à la belle étoile.', 'Never have I ever slept under the stars.'),
  ('Je n’ai jamais envoyé un message à la mauvaise personne.', 'Never have I ever sent a message to the wrong person.'),
  ('Je n’ai jamais mangé un dessert avant le plat.', 'Never have I ever eaten dessert before the main course.'),
  ('Je n’ai jamais oublié un anniversaire important.', 'Never have I ever forgotten an important birthday.'),
  ('Je n’ai jamais parlé à un animal comme à un humain.', 'Never have I ever talked to an animal like a human.'),
  ('Je n’ai jamais raté un train ou un bus de quelques secondes.', 'Never have I ever missed a train or a bus by a few seconds.'),
  ('Je ne me suis jamais endormi au cinéma.', 'Never have I ever fallen asleep at the cinema.'),
  ('Je n’ai jamais dormi chez quelqu’un de ce groupe.', 'Never have I ever slept at the home of someone in this group.'),
  ('Je n’ai jamais vidé le frigo de quelqu’un ici présent.', 'Never have I ever emptied the fridge of someone here.'),
  ('Je n’ai jamais fait une visio en bas de pyjama.', 'Never have I ever done a video call in pyjama bottoms.'),
  ('Je n’ai jamais parlé pendant une minute avec le micro coupé.', 'Never have I ever talked for a full minute while on mute.'),
  ('Je n’ai jamais déclaré ma flamme en premier.', 'Never have I ever been the first to confess my feelings.'),
  ('Je n’ai jamais embrassé quelqu’un dès le premier soir.', 'Never have I ever kissed someone on the first night.'),
  ('Je n’ai jamais envoyé un message que j’ai regretté le lendemain.', 'Never have I ever sent a message I regretted the next day.'),
  ('Je n’ai jamais eu le béguin pour l’ami d’un ami.', 'Never have I ever had a crush on a friend of a friend.'),
  ('Je n’ai jamais fait semblant d’aimer un cadeau de ma moitié.', 'Never have I ever pretended to like a gift from my partner.'),
  ('Je n’ai jamais menti sur mon âge.', 'Never have I ever lied about my age.'),
  ('Je n’ai jamais quitté un rendez-vous plus tôt que prévu.', 'Never have I ever left a date earlier than planned.'),
  ('Je n’ai jamais relu les messages d’un ex.', 'Never have I ever re-read messages from an ex.'),
  ('Je n’ai jamais parlé dans son dos d’une personne présente ce soir.', 'Never have I ever talked behind the back of someone here tonight.'),
  ('Je n’ai jamais aimé par erreur une très vieille photo de quelqu’un.', 'Never have I ever accidentally liked someone’s very old photo.'),
  ('Je n’ai jamais fait semblant de connaître une chanson.', 'Never have I ever pretended to know a song.'),
  ('Je n’ai jamais fait semblant de dormir pour éviter une corvée.', 'Never have I ever pretended to be asleep to avoid a chore.'),
  ('Je n’ai jamais inventé une excuse pour annuler une sortie.', 'Never have I ever made up an excuse to cancel plans.'),
  ('Je n’ai jamais mangé en cachette ce qui appartenait à un autre.', 'Never have I ever secretly eaten something that belonged to someone else.'),
  ('Je n’ai jamais offert un cadeau que j’avais moi-même reçu.', 'Never have I ever regifted a present.'),
  ('Je n’ai jamais passé une journée entière en pyjama.', 'Never have I ever spent a whole day in pyjamas.'),
  ('Je n’ai jamais ri au pire moment possible.', 'Never have I ever laughed at the worst possible moment.'),
  ('Je n’ai jamais salué quelqu’un qui ne me saluait pas.', 'Never have I ever waved back at someone who was not waving at me.'),
  ('Je n’ai jamais emprunté un vêtement à quelqu’un ici sans le rendre.', 'Never have I ever borrowed clothes from someone here without giving them back.'),
  ('Je n’ai jamais fait semblant d’aimer un plat préparé par quelqu’un ici.', 'Never have I ever pretended to like a dish cooked by someone here.'),
  ('Je n’ai jamais prétendu avoir une mauvaise connexion pour raccrocher.', 'Never have I ever faked a bad connection to hang up.'),
  ('Je n’ai jamais supprimé un message avant que l’autre le lise.', 'Never have I ever deleted a message before the other person read it.'),
  ('Fais un compliment sincère à chaque joueur.', 'Give every player a sincere compliment.'),
  ('Invente un slogan pour l’objet le plus proche de toi.', 'Invent a slogan for the object closest to you.'),
  ('Présente la météo de demain comme à la télévision.', 'Present tomorrow’s weather like on television.'),
  ('Raconte ta journée façon bande-annonce de film.', 'Tell us about your day like a film trailer.'),
  ('Chante le refrain de ton choix avec une voix d’opéra.', 'Sing the chorus of your choice in an opera voice.'),
  ('Danse sans musique pendant vingt secondes.', 'Dance without music for twenty seconds.'),
  ('Échange ta place avec {joueur} et imite sa façon de s’asseoir.', 'Swap places with {joueur} and copy the way they sit.'),
  ('Fais découvrir au groupe un bruit étrange avec ta bouche.', 'Make a strange noise with your mouth for the group.'),
  ('Fais deviner un film à {joueur} uniquement en mimant.', 'Get {joueur} to guess a film using only mime.'),
  ('Imite ton personnage préféré pendant trente secondes.', 'Imitate your favourite character for thirty seconds.'),
  ('Joue une statue pendant trente secondes sans rire.', 'Be a statue for thirty seconds without laughing.'),
  ('Mime un métier jusqu’à ce que quelqu’un le devine.', 'Mime a job until someone guesses it.'),
  ('Parle comme un présentateur télé jusqu’à la prochaine manche.', 'Talk like a TV presenter until the next round.'),
  ('Récite l’alphabet à l’envers le plus loin possible.', 'Recite the alphabet backwards as far as you can.'),
  ('Décris {joueur} comme un personnage de jeu vidéo.', 'Describe {joueur} as a video game character.'),
  ('Écris un avis cinq étoiles sur {joueur}.', 'Write a five-star review of {joueur}.'),
  ('Écris un poème de quatre vers sur {joueur}.', 'Write a four-line poem about {joueur}.'),
  ('Écris une petite annonce pour vendre l’objet à ta gauche.', 'Write a classified ad to sell the object on your left.'),
  ('Écris une phrase avec les yeux fermés et envoie-la sans la corriger.', 'Write a sentence with your eyes closed and send it uncorrected.'),
  ('Invente une excuse absurde pour un retard de trois jours.', 'Invent an absurd excuse for being three days late.'),
  ('Raconte ton dernier repas uniquement avec des emojis.', 'Describe your last meal using only emojis.'),
  ('Résume ton film préféré en cinq mots seulement.', 'Sum up your favourite film in just five words.'),
  ('Qu’est-ce qui t’a fait rire aux larmes récemment ?', 'What made you cry with laughter recently?'),
  ('Quel compliment t’a le plus marqué ?', 'Which compliment has stayed with you the most?'),
  ('Quel est le cadeau le plus étrange que tu aies reçu ?', 'What is the strangest gift you have ever received?'),
  ('Quel est ton souvenir de vacances le plus drôle ?', 'What is your funniest holiday memory?'),
  ('Quel film fais-tu semblant d’avoir vu ?', 'Which film do you pretend to have seen?'),
  ('Quel personnage de fiction te ressemble le plus ?', 'Which fictional character is most like you?'),
  ('Quel talent inutile possèdes-tu ?', 'What useless talent do you have?'),
  ('Quelle chanson as-tu honte d’adorer ?', 'Which song are you ashamed to love?'),
  ('Quelle est ta peur la plus amusante ?', 'What is your funniest fear?'),
  ('Quelle est ta pire expérience en cuisine ?', 'What is your worst kitchen experience?'),
  ('Quelle habitude aimerais-tu perdre ?', 'Which habit would you like to lose?'),
  ('Quelle mode as-tu suivie puis regrettée ?', 'Which trend did you follow and then regret?'),
  ('Avec qui ici partirais-tu en vacances demain ?', 'Who here would you go on holiday with tomorrow?'),
  ('Quelle a été ta première impression de {joueur} ?', 'What was your first impression of {joueur}?'),
  ('Quelle qualité envies-tu à {joueur} ?', 'Which of {joueur}’s qualities do you envy?'),
  ('Combien de messages non lus as-tu en ce moment ?', 'How many unread messages do you have right now?'),
  ('Que fais-tu vraiment pendant les appels ennuyeux ?', 'What do you really do during boring calls?'),
  ('Quelle est la dernière recherche que tu as faite sur Internet ?', 'What is the last thing you searched for online?'),
  ('Qu’est-ce qui te fait craquer en premier chez quelqu’un ?', 'What makes you fall for someone first?'),
  ('Quel est ton meilleur atout de séduction ?', 'What is your best seduction asset?'),
  ('Lumière allumée ou éteinte ?', 'Lights on or off?'),
  ('Au bout de combien de rendez-vous embrasses-tu ?', 'After how many dates do you kiss?'),
  ('Où rêverais-tu de passer une nuit torride ?', 'Where do you dream of spending a steamy night?'),
  ('Quelle chanson mets-tu pour un moment à deux ?', 'Which song do you play for a moment for two?'),
  ('Quel est ton plus gros tue-l’amour ?', 'What is your biggest turn-off?'),
  ('Quelle tenue te rend irrésistible ?', 'Which outfit makes you irresistible?'),
  ('Quelle célébrité inviterais-tu pour une nuit ?', 'Which celebrity would you invite over for a night?'),
  ('Quel est ton type de personne idéal ?', 'What is your ideal type of person?'),
  ('Écris ta biographie de séducteur ou de séductrice en une phrase.', 'Write your seducer’s biography in one sentence.'),
  ('Compose un compliment très osé, mais élégant, pour {joueur}.', 'Write a very daring but elegant compliment for {joueur}.'),
  ('Invente un cocktail aphrodisiaque : nom, recette et effet.', 'Invent an aphrodisiac cocktail: name, recipe and effect.'),
  ('Écris le message le plus torride possible sans un seul mot osé.', 'Write the steamiest message possible without a single naughty word.'),
  ('Écris trois phrases banales en ajoutant « au lit » à la fin.', 'Write three ordinary sentences and add “in bed” at the end.'),
  ('Danse vingt secondes comme dans un clip très caliente.', 'Dance for twenty seconds like in a very steamy music video.'),
  ('Enlève une chaussette comme dans un spectacle de cabaret.', 'Take off one sock like in a cabaret show.'),
  ('Ajoute « au lit » à la fin de tes phrases jusqu’à la prochaine manche.', 'Add “in bed” to the end of your sentences until the next round.'),
  ('Murmure un compliment osé à l’oreille de {joueur}, avec son accord.', 'Whisper a daring compliment in {joueur}’s ear, if they agree.'),
  ('Fais ta démarche la plus sensuelle jusqu’à la porte et reviens.', 'Do your most sensual walk to the door and back.'),
  ('Toi et {joueur}, écrivez chacun le pire texto d’après-rendez-vous.', 'You and {joueur}, each write the worst morning-after text.'),
  ('Toi et {joueur}, écrivez chacun un titre de film coquin.', 'You and {joueur}, each write a naughty film title.'),
  ('Toi et {joueur}, inventez chacun un fantasme complètement absurde.', 'You and {joueur}, each invent a completely absurd fantasy.'),
  ('Toi et {joueur}, rendez le mot « aspirateur » sensuel en une phrase.', 'You and {joueur}, make the word “vacuum cleaner” sensual in one sentence.'),
  ('Duel de séduction avec {joueur} : le groupe désigne le regard le plus troublant.', 'Seduction duel with {joueur}: the group picks the most unsettling gaze.'),
  ('Toi et {joueur}, improvisez une scène de rupture très dramatique.', 'You and {joueur}, improvise a very dramatic break-up scene.'),
  ('Toi et {joueur}, improvisez un premier rendez-vous catastrophique.', 'You and {joueur}, improvise a disastrous first date.'),
  ('Duel de voix sensuelle avec {joueur} : dites « aspirateur ».', 'Sensual voice duel with {joueur}: say “vacuum cleaner”.'),
  ('Toi et {joueur}, échangez des compliments osés : le premier qui rit s’arrête.', 'You and {joueur}, trade daring compliments: the first to laugh stops.'),
  ('Toi et {joueur}, écrivez chacun la meilleure phrase d’accroche.', 'You and {joueur}, each write the best pick-up line.'),
  ('Chacun mime sa meilleure technique de drague.', 'Everyone mime their best flirting move.'),
  ('Chacun note sa dernière relation avec un titre de film.', 'Everyone rate their last relationship with a film title.'),
  ('Chacun invente un titre de roman érotique.', 'Everyone invent an erotic novel title.'),
  ('Chacun avoue son plus gros tue-l’amour.', 'Everyone confess their biggest turn-off.'),
  ('Chacun décrit sa vie amoureuse avec trois emojis.', 'Everyone describe their love life in three emojis.'),
  ('Chacun écrit sa pire phrase de drague.', 'Everyone write their worst pick-up line.'),
  ('Chacun dit « bonjour » de la façon la plus sensuelle possible.', 'Everyone say “hello” in the most sensual way possible.'),
  ('Inventez une histoire coquine : chacun ajoute une phrase.', 'Make up a naughty story: everyone adds one sentence.'),
  ('Chacun avoue son dernier coup de cœur, sans donner de nom.', 'Everyone confess their latest crush, without naming names.'),
  ('À trois, tout le monde pointe la personne la plus séductrice.', 'On three, everyone point to the most seductive person.'),
  ('Imite quelqu’un qui drague très mal dans un bar.', 'Imitate someone flirting very badly in a bar.'),
  ('Écris une recette de crêpes façon roman érotique.', 'Write a pancake recipe like an erotic novel.'),
  ('Imite un masseur beaucoup trop sûr de lui.', 'Imitate a massage therapist who is far too confident.'),
  ('Imite {joueur} en plein rendez-vous galant.', 'Imitate {joueur} on a romantic date.'),
  ('Lis un texto ordinaire comme dans un film érotique.', 'Read an ordinary text message like in an erotic film.'),
  ('Imite une voix de téléphone rose qui vend des assurances.', 'Imitate a phone-sex voice selling insurance.'),
  ('Écris une déclaration d’amour dans le style d’un contrôleur des impôts.', 'Write a declaration of love in the style of a tax inspector.'),
  ('Écris une phrase de drague digne d’un vampire.', 'Write a pick-up line worthy of a vampire.'),
  ('Commente un premier baiser comme un match de football.', 'Commentate on a first kiss like a football match.'),
  ('Écris comme {joueur} en plein flirt.', 'Write like {joueur} in full flirting mode.'),
  ('Une nuit parfaite ou dix bons rendez-vous ?', 'One perfect night or ten good dates?'),
  ('Une nuit avec une célébrité : laquelle ?', 'A night with a celebrity: which one?'),
  ('Quel accessoire trouves-tu le plus sexy ?', 'Which accessory do you find sexiest?'),
  ('Renoncer aux baisers ou au chocolat pendant un an ?', 'Give up kissing or chocolate for a year?'),
  ('Quel personnage de fiction te fait fantasmer ?', 'Which fictional character do you fantasise about?'),
  ('As-tu déjà menti sur ton nombre de conquêtes ?', 'Have you ever lied about how many people you have been with?'),
  ('Quelle est la chose la plus folle que tu aies faite par amour ?', 'What is the craziest thing you have done for love?'),
  ('Quel est ton plaisir coupable le plus inavouable ?', 'What is your most unspeakable guilty pleasure?'),
  ('Quel est ton souvenir amoureux le plus embarrassant ?', 'What is your most embarrassing romantic memory?'),
  ('Quelle partie du corps regardes-tu en premier ?', 'Which part of the body do you look at first?'),
  ('Qui a le passé amoureux le plus mouvementé ?', 'Who has the most eventful love life so far?'),
  ('Qui se tromperait de conversation avec un message coquin ?', 'Who would send a naughty message to the wrong chat?'),
  ('Qui a le regard le plus séducteur ce soir ?', 'Who has the most seductive gaze tonight?'),
  ('Qui a le tiroir secret le mieux rempli ?', 'Who has the best-stocked secret drawer?'),
  ('Qui oserait un strip-tease pour un pari ?', 'Who would dare to do a striptease for a bet?'),
  ('Qui écrirait le meilleur roman érotique ?', 'Who would write the best erotic novel?'),
  ('Qui séduirait quelqu’un uniquement avec sa voix ?', 'Who could seduce someone with their voice alone?'),
  ('Qui finirait sur une plage naturiste sans l’avoir prévu ?', 'Who would end up on a nudist beach by accident?'),
  ('Qui cache le mieux ses fantasmes ?', 'Who hides their fantasies best?'),
  ('Qui recontacterait un ex à deux heures du matin ?', 'Who would text an ex at two in the morning?'),
  ('Qui embrasserait un inconnu dès le premier soir ?', 'Who would kiss a stranger on the first night?'),
  ('Je n’ai jamais trouvé une personne de cette pièce très attirante.', 'Never have I ever found someone in this room very attractive.'),
  ('Je n’ai jamais envoyé une photo très suggestive de moi.', 'Never have I ever sent a very suggestive photo of myself.'),
  ('Je n’ai jamais rêvé d’embrasser quelqu’un ici présent.', 'Never have I ever dreamt of kissing someone here.'),
  ('Je n’ai jamais flirté avec deux personnes en même temps par message.', 'Never have I ever flirted with two people at once by text.'),
  ('Je n’ai jamais envoyé un message torride à la mauvaise personne.', 'Never have I ever sent a steamy message to the wrong person.'),
  ('Je n’ai jamais eu une aventure d’un soir.', 'Never have I ever had a one-night stand.'),
  ('Je n’ai jamais embrassé deux personnes le même soir.', 'Never have I ever kissed two people in one evening.'),
  ('Je n’ai jamais recouché avec un ex.', 'Never have I ever slept with an ex again.'),
  ('Je n’ai jamais craqué pour un collègue.', 'Never have I ever had a crush on a colleague.'),
  ('Je n’ai jamais pris un bain de minuit sans maillot.', 'Never have I ever gone skinny-dipping at night.'),
  ('Je n’ai jamais failli me faire surprendre dans un moment intime.', 'Never have I ever nearly been caught in an intimate moment.'),
  ('Je n’ai jamais oublié le prénom de la personne à mon réveil.', 'Never have I ever forgotten the name of the person I woke up with.'),
  ('Je n’ai jamais simulé.', 'Never have I ever faked it.'),
  ('Avoue un fantasme en trois mots, et laisse les autres imaginer la suite.', 'Confess a fantasy in three words and let the others imagine the rest.'),
  ('Écris ton annonce de rencontre la plus provocante, en deux phrases.', 'Write your most provocative dating ad, in two sentences.'),
  ('Raconte une nuit torride uniquement avec des emojis.', 'Describe a steamy night using only emojis.'),
  ('Décris une pizza comme dans un roman érotique.', 'Describe a pizza like an erotic novel.'),
  ('Écris à {joueur} ta meilleure phrase d’accroche.', 'Write your best pick-up line to {joueur}.'),
  ('Mime ta technique de drague et laisse le groupe la commenter.', 'Mime your flirting technique and let the group comment.'),
  ('Mange quelque chose de la façon la plus séduisante possible.', 'Eat something in the most seductive way possible.'),
  ('Soutiens le regard de {joueur} pendant vingt secondes sans rire.', 'Hold {joueur}’s gaze for twenty seconds without laughing.'),
  ('Défile devant le groupe comme dans une publicité pour un parfum très sensuel.', 'Strut in front of the group like in a very sensual perfume ad.'),
  ('Fais ta plus belle déclaration d’amour à {joueur}, un genou à terre.', 'Make your finest declaration of love to {joueur}, down on one knee.'),
  ('Si {joueur} est d’accord, masse-lui les épaules pendant trente secondes.', 'If {joueur} agrees, massage their shoulders for thirty seconds.'),
  ('Si {joueur} est d’accord, dansez un slow pendant trente secondes.', 'If {joueur} agrees, slow dance together for thirty seconds.'),
  ('Dis une phrase banale à {joueur} avec ta voix la plus sensuelle.', 'Say an ordinary sentence to {joueur} in your most sensual voice.'),
  ('Invente le titre du film coquin inspiré de ta vie.', 'Invent the title of the naughty film inspired by your life.'),
  ('Décris le rendez-vous parfait que tu proposerais à {joueur}.', 'Describe the perfect date you would offer {joueur}.'),
  ('Rends une notice de meuble en kit aussi sensuelle que possible.', 'Make flat-pack furniture instructions as sensual as possible.'),
  ('Qu’est-ce qui t’attire immédiatement chez quelqu’un ?', 'What instantly attracts you to someone?'),
  ('Quel message coquin as-tu déjà regretté d’avoir envoyé ?', 'Which naughty message have you regretted sending?'),
  ('Quelle est ta technique de séduction la plus efficace ?', 'What is your most effective seduction technique?'),
  ('As-tu déjà craqué pour l’ex d’un ami ?', 'Have you ever fallen for a friend’s ex?'),
  ('Qu’aimerais-tu oser au lit sans l’avoir jamais demandé ?', 'What would you like to dare in bed but have never asked for?'),
  ('Quelle est ta plus grande gêne dans un moment intime ?', 'What embarrasses you most in an intimate moment?'),
  ('Qui ici embrasserais-tu si tu devais choisir ?', 'Who here would you kiss if you had to choose?'),
  ('Quel est ton fantasme le plus avouable ?', 'What is the fantasy you find easiest to admit?'),
  ('Quel est l’endroit le plus insolite où tu as embrassé quelqu’un ?', 'What is the most unusual place you have kissed someone?'),
  ('Quel a été ton pire rendez-vous amoureux ?', 'What was your worst date?'),
  ('Je n’ai jamais stalké le nouveau partenaire de mon ex.', 'Never have I ever stalked my ex’s new partner online.'),
  ('Je n’ai jamais dit « je t’aime » sans le penser.', 'Never have I ever said “I love you” without meaning it.'),
  ('Je n’ai jamais eu un faible pour le partenaire d’un ami.', 'Never have I ever had a soft spot for a friend’s partner.'),
  ('Je n’ai jamais enregistré quelqu’un sous un faux nom dans mon téléphone.', 'Never have I ever saved someone under a fake name in my phone.'),
  ('Je n’ai jamais quitté quelqu’un en ayant déjà la suite prévue.', 'Never have I ever left someone with the next one already lined up.'),
  ('Je n’ai jamais fouillé le téléphone de mon partenaire.', 'Never have I ever gone through my partner’s phone.'),
  ('Je n’ai jamais dragué quelqu’un uniquement pour rendre jaloux.', 'Never have I ever flirted with someone just to make another person jealous.'),
  ('Je n’ai jamais créé un faux compte pour surveiller quelqu’un.', 'Never have I ever created a fake account to keep an eye on someone.'),
  ('Je n’ai jamais ghosté quelqu’un que je risquais de recroiser le lendemain.', 'Never have I ever ghosted someone I was bound to run into the next day.'),
  ('Je n’ai jamais menti sur mon âge ou mon métier pour plaire à quelqu’un.', 'Never have I ever lied about my age or my job to impress someone.'),
  ('Je n’ai jamais eu un coup de cœur pour quelqu’un de marié.', 'Never have I ever had a crush on someone married.'),
  ('Je n’ai jamais pleuré devant les photos d’un ex.', 'Never have I ever cried over photos of an ex.'),
  ('Je n’ai jamais relu dix fois un message avant de l’envoyer à quelqu’un qui me plaît.', 'Never have I ever re-read a message ten times before sending it to someone I like.'),
  ('Je n’ai jamais choisi ma tenue en pensant à quelqu’un de cette pièce.', 'Never have I ever chosen my outfit with someone in this room in mind.'),
  ('Je n’ai jamais supprimé une conversation avant que mon partenaire tombe dessus.', 'Never have I ever deleted a chat before my partner could find it.'),
  ('Je n’ai jamais « liké » par erreur une vieille photo de quelqu’un que j’espionnais.', 'Never have I ever accidentally liked an old photo of someone I was spying on.'),
  ('Je n’ai jamais couché avec quelqu’un dont je ne supportais pas la personnalité.', 'Never have I ever slept with someone whose personality I could not stand.'),
  ('Je n’ai jamais fait l’amour ailleurs que dans une chambre, au risque d’être surpris.', 'Never have I ever had sex outside a bedroom, at the risk of being caught.'),
  ('Je n’ai jamais utilisé un sextoy à deux.', 'Never have I ever used a sex toy with a partner.'),
  ('Je n’ai jamais gardé une relation secrète pendant plus d’un mois.', 'Never have I ever kept a relationship secret for more than a month.'),
  ('Je n’ai jamais annulé un engagement important pour rester au lit avec quelqu’un.', 'Never have I ever cancelled something important to stay in bed with someone.'),
  ('Je n’ai jamais fait l’amour dans une voiture.', 'Never have I ever had sex in a car.'),
  ('Je n’ai jamais fait l’amour sous la douche.', 'Never have I ever had sex in the shower.'),
  ('Je n’ai jamais eu un rêve érotique avec quelqu’un que je connais bien.', 'Never have I ever had an erotic dream about someone I know well.'),
  ('Je n’ai jamais ri au pire moment, au lit.', 'Never have I ever laughed at the worst moment in bed.'),
  ('Je n’ai jamais fantasmé sur un professeur de sport, un médecin ou un patron.', 'Never have I ever fantasised about a personal trainer, a doctor or a boss.'),
  ('Je n’ai jamais porté de sous-vêtements sexy en espérant que quelqu’un les voie.', 'Never have I ever worn sexy underwear hoping someone would see it.'),
  ('Je n’ai jamais quitté un lit au petit matin sans faire de bruit.', 'Never have I ever sneaked out of someone’s bed at dawn.'),
  ('Je n’ai jamais parlé cru à quelqu’un au lit.', 'Never have I ever talked dirty to someone in bed.'),
  ('Je n’ai jamais couché avec un ami en jurant que ça ne changerait rien.', 'Never have I ever slept with a friend, swearing it would change nothing.'),
  ('Je n’ai jamais eu envie d’embrasser quelqu’un pendant une soirée comme celle-ci.', 'Never have I ever wanted to kiss someone on a night like this one.'),
  ('Je n’ai jamais fait monter la température toute une nuit par messages.', 'Never have I ever turned up the heat all night by text.'),
  ('Je n’ai jamais eu un appel très chaud avec quelqu’un à distance.', 'Never have I ever had a very steamy long-distance call with someone.'),
  ('Je n’ai jamais fait un plan à trois.', 'Never have I ever had a threesome.'),
  ('Je n’ai jamais couché avec deux personnes différentes en moins de 24 heures.', 'Never have I ever slept with two different people within 24 hours.'),
  ('Je n’ai jamais crié le mauvais prénom.', 'Never have I ever screamed the wrong name.'),
  ('Je n’ai jamais testé le bondage.', 'Never have I ever tried bondage.'),
  ('Je n’ai jamais eu envie de coucher avec quelqu’un qui joue ce soir.', 'Never have I ever wanted to sleep with someone who is playing tonight.'),
  ('Je n’ai jamais couché avec quelqu’un en pensant à une autre personne du début à la fin.', 'Never have I ever thought about someone else from start to finish during sex.'),
  ('Je n’ai jamais eu envie d’aller dans un club libertin.', 'Never have I ever wanted to go to a swingers’ club.'),
  ('Je n’ai jamais filmé mes ébats, avec l’accord de tout le monde.', 'Never have I ever filmed myself having sex, with everyone’s consent.'),
  ('Je n’ai jamais aimé donner ou recevoir une fessée.', 'Never have I ever enjoyed giving or receiving a spanking.'),
  ('Je n’ai jamais cassé un lit, ou un meuble, en pleine action.', 'Never have I ever broken a bed, or other furniture, in the heat of the action.'),
  ('Je n’ai jamais eu envie d’essayer avec un sexe qui ne m’attire pas d’habitude.', 'Never have I ever wanted to try with a gender I am not usually attracted to.'),
  ('Je n’ai jamais joué un rôle au lit, costume compris.', 'Never have I ever role-played in bed, costume included.'),
  ('Je n’ai jamais été interrompu par un voisin venu se plaindre du bruit.', 'Never have I ever been interrupted by a neighbour complaining about the noise.'),
  ('Je n’ai jamais couché avec l’ex d’un ami.', 'Never have I ever slept with a friend’s ex.'),
  ('Je n’ai jamais eu un orgasme assez bruyant pour réveiller quelqu’un.', 'Never have I ever had an orgasm loud enough to wake someone up.'),
  ('Je n’ai jamais regardé un film X avec quelqu’un.', 'Never have I ever watched porn with someone.'),
  ('Je n’ai jamais fait durer une nuit jusqu’à ne plus pouvoir marcher droit.', 'Never have I ever kept going all night until I could not walk straight.'),
  ('Qui dit « c’est juste un ami » alors que personne n’y croit ?', 'Who says “we’re just friends” when nobody believes it?'),
  ('Qui a encore des photos de son ex bien cachées ?', 'Who still has well-hidden photos of their ex?'),
  ('Qui tomberait amoureux après une seule nuit ?', 'Who would fall in love after a single night?'),
  ('Qui a déjà deux rendez-vous prévus le même week-end ?', 'Who already has two dates planned for the same weekend?'),
  ('Qui ferait une scène de jalousie pour un simple « j’aime » ?', 'Who would make a jealous scene over a simple “like”?'),
  ('Qui mènerait l’enquête digne d’un détective sur son partenaire ?', 'Who would investigate their partner like a detective?'),
  ('Qui obtient un numéro de téléphone le plus vite ?', 'Who gets a phone number the fastest?'),
  ('Qui retournerait avec son ex pour la cinquième fois ?', 'Who would go back to their ex for the fifth time?'),
  ('Qui cache une relation au groupe en ce moment ?', 'Who is hiding a relationship from the group right now?'),
  ('Qui flirte sans s’en rendre compte ?', 'Who flirts without even noticing?'),
  ('Qui utiliserait ses larmes pour obtenir un rendez-vous ?', 'Who would use tears to get a date?'),
  ('Qui craque toujours pour la mauvaise personne ?', 'Who always falls for the wrong person?'),
  ('Qui répond « je suis en route » depuis le lit de quelqu’un ?', 'Who replies “I’m on my way” from someone else’s bed?'),
  ('Qui supporterait le moins de croiser son ex bien accompagné ?', 'Who would cope worst with meeting their ex with someone gorgeous?'),
  ('Qui a déjà échangé un regard de trop ce soir ?', 'Who has already shared one look too many tonight?'),
  ('Qui a le plus de conversations archivées à cacher ?', 'Who has the most archived chats to hide?'),
  ('Qui a l’historique de navigation le plus compromettant ?', 'Who has the most compromising browsing history?'),
  ('Qui réveille les voisins ?', 'Who wakes up the neighbours?'),
  ('Qui donne les meilleurs conseils au lit sans les appliquer ?', 'Who gives the best sex advice without following it?'),
  ('Qui coucherait le premier soir, et l’assumerait fièrement au petit-déjeuner ?', 'Who would sleep with someone on the first night, and be proud of it at breakfast?'),
  ('Qui transformerait un massage innocent en tout autre chose ?', 'Who would turn an innocent massage into something else entirely?'),
  ('Qui a déjà pensé à un scénario très précis avec un collègue ?', 'Who has already imagined a very precise scenario with a colleague?'),
  ('Qui prend toujours les commandes au lit ?', 'Who always takes charge in bed?'),
  ('Qui s’endort juste après, sans un mot ?', 'Who falls asleep right after, without a word?'),
  ('Qui craquerait pour un uniforme ?', 'Who would fall for a uniform?'),
  ('Qui porte la plus belle lingerie sous des vêtements très sages ?', 'Who wears the best lingerie under very sensible clothes?'),
  ('Qui mettrait une liste de lecture spéciale et la couperait au mauvais moment ?', 'Who would put on a special playlist and cut it at the wrong moment?'),
  ('Qui oserait le faire dans un lieu public ?', 'Who would dare to do it in a public place?'),
  ('Qui embrasse le mieux, d’après sa réputation ou son assurance ?', 'Who is the best kisser, judging by reputation or confidence?'),
  ('Qui a eu une aventure dont personne ici n’est au courant ?', 'Who has had a fling nobody here knows about?'),
  ('Qui ferait monter la température rien qu’en dansant ?', 'Who would turn up the heat just by dancing?'),
  ('Qui envoie les messages les plus brûlants après minuit ?', 'Who sends the hottest messages after midnight?'),
  ('Qui proposerait un plan à trois avec le plus grand naturel ?', 'Who would suggest a threesome as if it were nothing?'),
  ('Qui a le fantasme qui choquerait tout le groupe ?', 'Who has the fantasy that would shock the whole group?'),
  ('Qui tiendrait le moins longtemps sans sexe ?', 'Who would last the shortest time without sex?'),
  ('Qui a déjà simulé avec un talent digne d’un César ?', 'Who has faked it with Oscar-worthy talent?'),
  ('Qui aurait le plus de succès dans un club libertin ?', 'Who would be the most popular at a swingers’ club?'),
  ('Qui tient une liste de ses conquêtes, avec des notes ?', 'Who keeps a list of their conquests, with ratings?'),
  ('Qui est le plus doué avec sa langue, et pas seulement pour parler ?', 'Who is most gifted with their tongue, and not just for talking?'),
  ('Qui possède le plus de sextoys ?', 'Who owns the most sex toys?'),
  ('Qui aime les mots les plus crus au lit ?', 'Who likes the dirtiest talk in bed?'),
  ('Qui aimerait se faire attacher ?', 'Who would like to be tied up?'),
  ('Qui aimerait regarder plutôt que participer ?', 'Who would rather watch than join in?'),
  ('Qui ferait une pause en pleine action pour répondre au téléphone ?', 'Who would stop in the middle of it to answer the phone?'),
  ('Qui recommencerait trois fois dans la même nuit ?', 'Who would go again three times in one night?'),
  ('Qui donnerait une note à son partenaire juste après ?', 'Who would give their partner a score right afterwards?'),
  ('Qui passerait la nuit avec quelqu’un de ce groupe sans hésiter ?', 'Who would spend the night with someone in this group without hesitating?'),
  ('Qui coucherait avec son ex ce soir si le téléphone sonnait ?', 'Who would sleep with their ex tonight if the phone rang?'),
  ('Qui a testé le plus de positions ?', 'Who has tried the most positions?'),
  ('Qui tournerait dans un film X sous un pseudonyme ridicule ?', 'Who would star in a porn film under a ridiculous stage name?'),
  ('Quel défaut pardonnes-tu toujours à quelqu’un de très beau ?', 'Which flaw do you always forgive in someone gorgeous?'),
  ('Combien de temps attends-tu avant de répondre à quelqu’un qui te plaît ?', 'How long do you wait before replying to someone you like?'),
  ('Quel comportement te rend immédiatement jaloux ou jalouse ?', 'What behaviour makes you jealous straight away?'),
  ('Infidélité : tu pardonnes, tu pars ou tu te venges ?', 'Cheating: do you forgive, leave or take revenge?'),
  ('Avec quel ex accepterais-tu de dîner demain ? Un surnom suffit.', 'Which ex would you have dinner with tomorrow? A nickname will do.'),
  ('Quel mensonge dis-tu le plus souvent en début de relation ?', 'Which lie do you tell most often at the start of a relationship?'),
  ('Barbe, parfum, voix ou sourire : qu’est-ce qui t’achève ?', 'Beard, perfume, voice or smile: what finishes you off?'),
  ('Sur combien de personnes as-tu craqué cette année ?', 'How many people have you had a crush on this year?'),
  ('Quel est le vrai motif de ta dernière rupture ?', 'What was the real reason for your last break-up?'),
  ('Quel est ton lieu idéal pour un rendez-vous qui finit tard ?', 'What is your ideal place for a date that ends late?'),
  ('Que ferais-tu si tu trouvais un message suspect : en parler, enquêter ou te taire ?', 'If you found a suspicious message: talk about it, investigate or keep quiet?'),
  ('Quel métier trouves-tu le plus sexy ?', 'Which job do you find the sexiest?'),
  ('Argent, beauté ou humour : lequel abandonnes-tu chez un partenaire ?', 'Money, looks or humour: which would you give up in a partner?'),
  ('Qu’est-ce que ton partenaire ne doit jamais voir dans ton téléphone ?', 'What must your partner never see on your phone?'),
  ('Qui fait le premier pas : toi, l’autre ou l’alcool ?', 'Who makes the first move: you, the other person or the alcohol?'),
  ('Quelle note sur dix donnes-tu à ton dernier ex ?', 'What mark out of ten would you give your last ex?'),
  ('Matin, sieste ou nuit : quand as-tu le plus envie ?', 'Morning, afternoon or night: when do you want it most?'),
  ('Quel endroit de ton corps te fait craquer quand on l’embrasse ?', 'Where on your body do you melt when you are kissed?'),
  ('Au lit, plutôt dominer, te laisser faire ou alterner ?', 'In bed: take control, let go or take turns?'),
  ('Quel scénario de jeu de rôle te tenterait le plus ?', 'Which role-play scenario tempts you the most?'),
  ('Quel est le détail qui te coupe l’envie en une seconde ?', 'Which detail kills the mood in one second?'),
  ('Quel lieu interdit te fait fantasmer ?', 'Which forbidden place do you fantasise about?'),
  ('Quelle pièce de lingerie ou quel sous-vêtement te fait le plus d’effet ?', 'Which piece of lingerie or underwear has the most effect on you?'),
  ('Longs préliminaires ou passage direct à l’action ?', 'Long foreplay or straight to the action?'),
  ('Lit, douche, cuisine ou voiture : ton endroit favori ?', 'Bed, shower, kitchen or car: your favourite spot?'),
  ('Que fais-tu juste après : câlin, douche, sommeil ou frigo ?', 'What do you do right after: cuddle, shower, sleep or fridge?'),
  ('Quel accessoire accepterais-tu d’essayer ce mois-ci ?', 'Which accessory would you agree to try this month?'),
  ('Quelle est la durée idéale, préliminaires compris ?', 'What is the ideal duration, foreplay included?'),
  ('Quel geste simple suffit à te faire monter en température ?', 'Which simple gesture is enough to turn you on?'),
  ('Musique, silence ou bruit des voisins ?', 'Music, silence or the sound of the neighbours?'),
  ('Au bout de combien de rendez-vous passes-tu au lit ?', 'After how many dates do you sleep with someone?'),
  ('Quel est le rêve érotique qui revient le plus souvent ?', 'Which erotic dream comes back most often?'),
  ('De quoi es-tu le plus fier ou la plus fière au lit ?', 'What are you most proud of in bed?'),
  ('Quelle est ta position préférée ?', 'What is your favourite position?'),
  ('Combien de fois par semaine, dans ta vie idéale ?', 'How many times a week, in your ideal life?'),
  ('Quelle pratique refuses-tu catégoriquement ?', 'Which practice do you flatly refuse?'),
  ('Que préfères-tu entendre : des mots doux, des mots crus ou le silence ?', 'What do you prefer to hear: sweet words, dirty words or silence?'),
  ('Sexe génial sans amour, ou grand amour sans étincelle au lit ?', 'Amazing sex without love, or great love with no spark in bed?'),
  ('Plan à trois : jamais, peut-être ou quand tu veux ?', 'Threesome: never, maybe or whenever you like?'),
  ('Plutôt donner ou recevoir ?', 'Do you prefer giving or receiving?'),
  ('Quelle est ta plus longue période sans sexe depuis tes dix-huit ans ?', 'What is your longest time without sex since you turned eighteen?'),
  ('À quelle fréquence regardes-tu du contenu pour adultes ?', 'How often do you watch adult content?'),
  ('Quelle est la chose la plus osée que tu aies faite avec quelqu’un ?', 'What is the most daring thing you have done with someone?'),
  ('Attacher, être attaché ou surtout pas ?', 'Tie someone up, be tied up or absolutely not?'),
  ('Combien de fois as-tu déjà simulé : jamais, parfois ou souvent ?', 'How many times have you faked it: never, sometimes or often?'),
  ('Quel sextoy emporterais-tu sur une île déserte ?', 'Which sex toy would you take to a desert island?'),
  ('Qu’est-ce qui te fait jouir à coup sûr ? Un mot suffit.', 'What makes you come every time? One word is enough.'),
  ('Être regardé, regarder ou fermer la porte à clé ?', 'Be watched, watch or lock the door?'),
  ('Quel mot cru te fait le plus d’effet ?', 'Which dirty word turns you on the most?'),
  ('Un partenaire fou de sexe ou un partenaire qui n’y pense jamais ?', 'A partner who is crazy about sex or one who never thinks about it?'),
  ('Quel est le dernier mensonge que tu as dit à quelqu’un qui te plaisait ?', 'What is the last lie you told someone you liked?'),
  ('As-tu déjà fouillé le téléphone d’un partenaire, et qu’as-tu trouvé ?', 'Have you ever gone through a partner’s phone, and what did you find?'),
  ('Qui, dans ce groupe, te rendrait jaloux ou jalouse en arrivant à ton bras ?', 'Who in this group would make you jealous by arriving with someone on their arm?'),
  ('Quel message rêves-tu encore d’envoyer à ton ex ?', 'Which message do you still dream of sending your ex?'),
  ('As-tu déjà été l’autre personne dans une histoire, sans le savoir ou en le sachant ?', 'Have you ever been the other person in a relationship, knowingly or not?'),
  ('Quelle personne de ce groupe aurais-tu pu aimer dans une autre vie ?', 'Who in this group could you have loved in another life?'),
  ('Quelle est la pire chose que tu aies faite par jalousie ?', 'What is the worst thing you have done out of jealousy?'),
  ('Pour quelle raison honteuse as-tu déjà quitté quelqu’un ?', 'What shameful reason have you had for leaving someone?'),
  ('Quel fantasme n’as-tu jamais avoué à un partenaire, par peur de sa réaction ?', 'Which fantasy have you never told a partner, for fear of their reaction?'),
  ('Qu’est-ce qu’on t’a déjà fait au lit que tu voudrais revivre ce soir ?', 'What has someone done to you in bed that you would like again tonight?'),
  ('As-tu déjà pensé à quelqu’un d’autre en plein acte ?', 'Have you ever thought about someone else during sex?'),
  ('Quel est l’endroit le plus risqué où tu as fait l’amour ?', 'What is the riskiest place you have had sex?'),
  ('Raconte ton dernier rêve érotique, sans donner de nom.', 'Describe your last erotic dream, without naming names.'),
  ('Qu’est-ce que tu portes quand tu sais que la nuit sera longue ?', 'What do you wear when you know it will be a long night?'),
  ('Quelle remarque entendue au lit n’as-tu jamais digérée ?', 'Which remark in bed have you never got over?'),
  ('Quelle est la situation la plus gênante qui t’ait excité ?', 'What is the most embarrassing situation that has turned you on?'),
  ('As-tu déjà couché avec quelqu’un pour les mauvaises raisons ? Lesquelles ?', 'Have you ever slept with someone for the wrong reasons? Which ones?'),
  ('Quelle est la chose la plus crue que tu aimes entendre au lit ?', 'What is the dirtiest thing you like to hear in bed?'),
  ('Raconte ton pire fiasco sexuel, du début à la fin.', 'Tell us about your worst sexual disaster, from start to finish.'),
  ('Avec qui, dans ce groupe, passerais-tu la nuit si personne ne devait jamais le savoir ?', 'Who in this group would you spend the night with if nobody ever found out?'),
  ('Quelle pratique as-tu essayée et ne referas jamais ?', 'Which practice have you tried and will never do again?'),
  ('Quelle pratique as-tu découverte et ne veux plus arrêter ?', 'Which practice have you discovered and never want to stop?'),
  ('À quoi penses-tu quand tu te fais plaisir ?', 'What do you think about when you pleasure yourself?'),
  ('Combien de partenaires as-tu eus, sans arrondir dans le sens qui t’arrange ?', 'How many partners have you had, without rounding in your favour?'),
  ('Plan à trois avec deux personnes de ce groupe : tu refuses, tu négocies ou tu choisis ?', 'A threesome with two people from this group: refuse, negotiate or choose?'),
  ('Qu’est-ce qui te fait perdre le contrôle à chaque fois ?', 'What makes you lose control every single time?'),
  ('Drague {joueur} en te faisant passer pour son pire ex.', 'Flirt with {joueur} while pretending to be their worst ex.'),
  ('Présente ta bande-annonce d’amant ou d’amante, façon cinéma.', 'Present the trailer for yourself as a lover, film style.'),
  ('Fais une scène de jalousie à {joueur} parce qu’il reste une seule part de pizza.', 'Make a jealous scene at {joueur} because there is only one slice of pizza left.'),
  ('Compose l’annonce de vente de ton dernier ex : état, défauts, prix.', 'Write the ad to sell your last ex: condition, flaws, price.'),
  ('Donne trois raisons de sortir avec toi, et une raison de fuir.', 'Give three reasons to date you, and one reason to run away.'),
  ('Demande le numéro de {joueur} comme si vous veniez de vous rencontrer.', 'Ask {joueur} for their number as if you had just met.'),
  ('Joue la personne qui découvre un cheveu suspect sur la veste de {joueur}.', 'Play someone who finds a suspicious hair on {joueur}’s jacket.'),
  ('Écris le premier message que tu enverrais à {joueur} sur une application de rencontre.', 'Write the first message you would send {joueur} on a dating app.'),
  ('Écris le message d’excuses que ton ex aurait dû t’envoyer.', 'Write the apology your ex should have sent you.'),
  ('Raconte, sans donner de nom, la nuit que tu n’as jamais oubliée.', 'Describe, without naming names, the night you have never forgotten.'),
  ('Donne ton mode d’emploi au lit en trois étapes, comme une notice.', 'Give your user manual in bed in three steps.'),
  ('Propose à {joueur} un scénario de jeu de rôle complètement ridicule.', 'Offer {joueur} a completely ridiculous role-play scenario.'),
  ('Décris ta tenue de séduction idéale comme un commentateur de défilé.', 'Describe your ideal seduction outfit like a fashion show commentator.'),
  ('Donne un avis cinq étoiles sur ta dernière nuit à deux, comme pour un hôtel.', 'Give your last night for two a five-star review, as if it were a hotel.'),
  ('Ferme les yeux et décris à voix basse le baiser parfait, sans rire.', 'Close your eyes and softly describe the perfect kiss, without laughing.'),
  ('Danse trente secondes comme si le loyer en dépendait, vêtements compris.', 'Dance for thirty seconds as if your rent depended on it, clothes on.'),
  ('Écris le début d’un message brûlant et arrête-toi juste avant le pire.', 'Write the beginning of a scorching message and stop just before the worst part.'),
  ('Écris l’annonce d’un rendez-vous très coquin, en style petite annonce de voiture.', 'Write an ad for a very naughty date, in the style of a used car listing.'),
  ('Annonce ce qui te fait perdre la tête au lit, sur le ton d’un journal télévisé.', 'Announce what drives you wild in bed, like a news presenter.'),
  ('Classe tes trois positions préférées et défends ton numéro un comme un avocat.', 'Rank your three favourite positions and defend number one like a lawyer.'),
  ('Donne à chaque joueur un surnom de star du X, en restant gentil.', 'Give every player a porn star name, and keep it kind.'),
  ('Raconte ta dernière nuit torride en remplaçant chaque mot sensible par un légume.', 'Describe your last steamy night, replacing every sensitive word with a vegetable.'),
  ('Avoue trois fantasmes, dont un faux. Le groupe cherche le menteur.', 'Confess three fantasies, one of them fake. The group looks for the lie.'),
  ('Imite ton visage au meilleur moment. Le groupe juge la sincérité.', 'Show us your face at the best moment. The group judges how sincere it is.'),
  ('Mime ta position préférée en solo, sans te déshabiller, jusqu’à ce que le groupe la trouve.', 'Mime your favourite position on your own, clothes on, until the group gets it.'),
  ('Décris ta position préférée en emojis. Le groupe doit la trouver.', 'Describe your favourite position in emojis. The group has to guess it.'),
  ('Écris la phrase la plus crue que tu oserais dire au lit.', 'Write the dirtiest sentence you would dare to say in bed.'),
  ('Lis l’étiquette ou le message le plus proche comme une invitation très coquine.', 'Read the nearest label or message as a very naughty invitation.'),
  ('Donne trois règles de politesse à respecter au lit.', 'Give three rules of good manners in bed.'),
  ('Décris ton corps comme une annonce immobilière : atouts, vue et exposition.', 'Describe your body like a property listing: features, view and aspect.'),
  ('Explique en trois phrases comment te rendre fou ou folle de plaisir.', 'Explain in three sentences how to drive you wild with pleasure.'),
  ('Invente la pire phrase d’accroche possible et adresse-la à {joueur}.', 'Invent the worst pick-up line possible and use it on {joueur}.'),
  ('Remercie ton ex comme si tu recevais un prix de cinéma.', 'Thank your ex as if you were accepting a film award.'),
  ('Dis à {joueur} ce que son charme a de plus dangereux.', 'Tell {joueur} what is most dangerous about their charm.'),
  ('Annonce ta prochaine rupture comme un bulletin météo.', 'Announce your next break-up like a weather forecast.'),
  ('Vends une nuit avec toi en vingt secondes, comme au téléachat.', 'Sell a night with you in twenty seconds, like a shopping channel.'),
  ('Commente tes préliminaires comme une recette de cuisine.', 'Commentate on your foreplay like a cooking recipe.'),
  ('Donne le titre et le résumé du film érotique dont tu es la vedette.', 'Give the title and plot of the erotic film you star in.'),
  ('Décris, sans le nommer, la personne la plus attirante du groupe.', 'Describe the most attractive person in the group, without naming them.'),
  ('Raconte ta dernière nuit torride en remplaçant chaque mot sensible par un fruit.', 'Describe your last steamy night, replacing every sensitive word with a fruit.'),
  ('Donne ton palmarès au lit comme un sportif en interview d’après-match.', 'Give your track record in bed like an athlete in a post-match interview.'),
  ('Invente la notice de sécurité à lire avant de coucher avec toi.', 'Invent the safety instructions to read before sleeping with you.'),
  ('Résume ton fantasme le plus fort en cinq mots exactement.', 'Sum up your strongest fantasy in exactly five words.'),
  ('Quelle est la personne que tu n’aurais jamais dû quitter ?', 'Who is the person you should never have left?'),
  ('De qui as-tu été amoureux sans jamais le dire ?', 'Who have you been in love with without ever saying so?'),
  ('Quel est ton geste le plus ridicule commis par jalousie ?', 'What is the most ridiculous thing you have done out of jealousy?'),
  ('Quel secret amoureux ton meilleur ami ignore-t-il encore ?', 'Which love secret does your best friend still not know?'),
  ('Quel bruit, quelle odeur ou quel mot réveille ton désir ?', 'Which sound, smell or word awakens your desire?'),
  ('Quelle a été ta nuit la plus inattendue ?', 'What was your most unexpected night?'),
  ('Quel fantasme as-tu déjà réalisé, et valait-il le coup ?', 'Which fantasy have you already lived out, and was it worth it?'),
  ('Qu’est-ce que tu n’oses toujours pas demander au lit ?', 'What do you still not dare to ask for in bed?'),
  ('Qu’est-ce que tu fais au lit mieux que la plupart des gens ?', 'What do you do in bed better than most people?'),
  ('Quel est ton record en une nuit, et qui peut en témoigner sans être nommé ?', 'What is your record in one night, and who could confirm it without being named?'),
  ('Plutôt lumière, miroir ou yeux bandés, et pourquoi ?', 'Lights, mirror or blindfold, and why?'),
  ('Quelle est la dernière fois que tu t’es fait plaisir, et avec quelle idée en tête ?', 'When did you last pleasure yourself, and what was on your mind?'),
  ('Quel fantasme garderais-tu secret même sous serment ?', 'Which fantasy would you keep secret even under oath?'),
  ('Savoir tout du passé amoureux de ton partenaire, ou ne rien savoir du tout ?', 'Know everything about your partner’s past loves, or nothing at all?'),
  ('Un partenaire trop jaloux ou un partenaire jamais jaloux ?', 'A partner who is too jealous or one who is never jealous?'),
  ('Lire dans les pensées de ton ex ou dans celles de ton crush ?', 'Read your ex’s mind or your crush’s mind?'),
  ('Épouser ton meilleur ami ou vivre une passion de six mois ?', 'Marry your best friend or live a six-month passion?'),
  ('Faire l’amour au lever du soleil ou au milieu de la nuit ?', 'Sex at sunrise or in the middle of the night?'),
  ('Un partenaire trop bruyant ou totalement silencieux ?', 'A partner who is too loud or completely silent?'),
  ('Baisers dans le cou ou mots murmurés à l’oreille ?', 'Kisses on the neck or words whispered in your ear?'),
  ('Être surpris par tes voisins ou par tes beaux-parents ?', 'Be caught by your neighbours or by your in-laws?'),
  ('Un an sans sexe, ou un an avec la même position ?', 'A year without sex, or a year with the same position?'),
  ('Un partenaire très endurant ou un partenaire très imaginatif ?', 'A partner with great stamina or great imagination?'),
  ('Un plan à trois avec deux inconnus ou avec deux amis ?', 'A threesome with two strangers or with two friends?'),
  ('Renoncer à l’orgasme ou aux préliminaires pour toujours ?', 'Give up orgasms or foreplay forever?'),
  ('Que ton groupe voie ton historique ou entende ta nuit la plus bruyante ?', 'Let your group see your history or hear your loudest night?'),
  ('Imite {joueur} qui tente une approche irrésistible à deux heures du matin.', 'Imitate {joueur} trying an irresistible move at two in the morning.'),
  ('Imite quelqu’un qui cherche ses sous-vêtements dans le noir.', 'Imitate someone looking for their underwear in the dark.'),
  ('Imite un conseiller clientèle qui gère une panne au lit.', 'Imitate a customer service agent handling a breakdown in bed.'),
  ('Imite deux personnes au lit quand les colocataires rentrent plus tôt que prévu.', 'Imitate two people in bed when the flatmates come home early.'),
  ('Imite quelqu’un qui lit « vu à 22 h 14 » et n’a toujours pas de réponse.', 'Imitate someone reading “seen at 10:14 pm” and still waiting for a reply.'),
  ('Imite un ex qui revient « juste pour récupérer un pull ».', 'Imitate an ex who comes back “just to pick up a jumper”.'),
  ('Imite {joueur} qui découvre que son crush est en ligne.', 'Imitate {joueur} discovering that their crush is online.'),
  ('Imite quelqu’un qui ment très mal sur l’endroit où il a dormi.', 'Imitate someone lying very badly about where they slept.'),
  ('Joue un GPS qui guide un amant perdu.', 'Be a GPS guiding a lost lover.'),
  ('Imite un commentateur de football devant des préliminaires interminables.', 'Imitate a football commentator watching endless foreplay.'),
  ('Imite un vendeur de lingerie beaucoup trop passionné.', 'Imitate a lingerie seller who is far too passionate.'),
  ('Imite deux personnes qui font semblant de dormir après une nuit agitée.', 'Imitate two people pretending to sleep after a busy night.'),
  ('Imite un orgasme simulé par une très mauvaise actrice de série.', 'Imitate an orgasm faked by a terrible soap opera actress.'),
  ('Imite un professeur très sérieux qui explique la levrette à un jury.', 'Imitate a very serious professor explaining doggy style to a jury.'),
  ('Imite quelqu’un qui se bloque le dos en pleine acrobatie.', 'Imitate someone whose back gives out in the middle of an acrobatic move.'),
  ('Imite le voisin du dessous pendant la nuit la plus chaude de l’année.', 'Imitate the downstairs neighbour on the hottest night of the year.'),
  ('Chacun vote à voix haute ou par écrit : le métier le plus excitant au monde.', 'Everyone vote, out loud or in writing: the sexiest job in the world.'),
  ('Chacun avoue l’excuse qu’il donne quand il n’a pas envie.', 'Everyone confess the excuse they use when they are not in the mood.'),
  ('Chacun raconte sa pire panne ou son pire fou rire au lit, en une phrase.', 'Everyone describe their worst failure or giggling fit in bed, in one sentence.'),
  ('Chacun répond en même temps : donner ou recevoir ?', 'Everyone answer at the same time: give or receive?'),
  ('Chacun donne son pire critère de sélection, celui qu’il n’avoue jamais.', 'Everyone share their worst selection criterion, the one they never admit.'),
  ('Chacun résume sa pire rupture en cinq mots.', 'Everyone sum up their worst break-up in five words.'),
  ('Chacun dit quel joueur ferait le meilleur complice pour draguer.', 'Everyone say which player would make the best wingman or wingwoman.'),
  ('Chacun avoue le surnom le plus gênant qu’un partenaire lui a donné.', 'Everyone confess the most embarrassing nickname a partner gave them.'),
  ('Chacun révèle un fantasme ou en invente un. Le groupe devine lesquels sont vrais.', 'Everyone reveal a fantasy or make one up. The group guesses which are true.'),
  ('Chacun nomme l’endroit le plus insolite où il aimerait faire l’amour.', 'Everyone name the most unusual place where they would like to have sex.'),
  ('Chacun donne le morceau à ne jamais passer pendant l’amour.', 'Everyone name the song that must never be played during sex.'),
  ('Chacun révèle ce qui l’excite et qui n’a rien de sexuel.', 'Everyone reveal something that turns them on and is not sexual at all.'),
  ('À trois, chacun montre ou écrit sa note sur dix : sa vie sexuelle du moment.', 'On three, everyone show or write a mark out of ten: their sex life right now.'),
  ('Chacun complète : « Au lit, je ne dis jamais non à… »', 'Everyone complete: “In bed, I never say no to…”'),
  ('Chacun donne sa position préférée en la décrivant comme un sport olympique.', 'Everyone describe their favourite position as an Olympic sport.'),
  ('Chacun avoue une pratique qui l’intrigue, sans avoir à se justifier.', 'Everyone confess a practice that intrigues them, no explanation needed.'),
  ('Toi et {joueur}, faites chacun une promesse coquine digne d’une campagne électorale.', 'You and {joueur}, each make a naughty promise worthy of an election campaign.'),
  ('Toi et {joueur}, écrivez ou jouez le pire dialogue d’oreiller.', 'You and {joueur}, write or act out the worst pillow talk.'),
  ('Toi et {joueur}, commentez chacun une nuit torride comme un match en prolongation.', 'You and {joueur}, each commentate on a steamy night like a match in extra time.'),
  ('Toi et {joueur}, avouez chacun un fantasme. Le groupe désigne le plus audacieux.', 'You and {joueur}, each confess a fantasy. The group picks the most daring.'),
  ('Toi et {joueur}, trouvez chacun la meilleure excuse pour fuir un mauvais rendez-vous.', 'You and {joueur}, each find the best excuse to escape a bad date.'),
  ('Toi et {joueur}, racontez chacun votre pire râteau. Le groupe désigne le plus cruel.', 'You and {joueur}, each describe your worst rejection. The group picks the cruellest.'),
  ('Toi et {joueur}, dites chacun ce qui vous plairait chez l’autre.', 'You and {joueur}, each say what you would like about the other.'),
  ('Toi et {joueur}, jouez un couple qui se dispute pour un prénom inconnu dans un téléphone.', 'You and {joueur}, play a couple arguing about an unknown name in a phone.'),
  ('Toi et {joueur}, décrivez chacun la nuit idéale. Le groupe choisit où il irait.', 'You and {joueur}, each describe the ideal night. The group chooses where it would go.'),
  ('Toi et {joueur}, inventez chacun un scénario pour pimenter un couple de retraités.', 'You and {joueur}, each invent a scenario to spice up a retired couple’s life.'),
  ('Toi et {joueur}, trouvez chacun le meilleur nom de code pour « ce soir, j’ai envie ».', 'You and {joueur}, each find the best code name for “I’m in the mood tonight”.'),
  ('Toi et {joueur}, rendez la phrase « il faut sortir les poubelles » la plus torride possible.', 'You and {joueur}, make “we need to take the bins out” as steamy as possible.'),
  ('Toi et {joueur}, donnez chacun trois choses que vous aimez au lit, dont une fausse.', 'You and {joueur}, each name three things you like in bed, one of them false.'),
  ('Toi et {joueur}, citez des positions à tour de rôle. Le premier à court s’incline.', 'You and {joueur}, take turns naming positions. The first to run out bows down.'),
  ('Toi et {joueur}, défendez chacun une cause : « lumière allumée » contre « lumière éteinte ».', 'You and {joueur}, each defend a cause: “lights on” versus “lights off”.'),
  ('Toi et {joueur}, inventez chacun le sextoy du futur : nom, fonction et slogan.', 'You and {joueur}, each invent the sex toy of the future: name, function and slogan.')
) AS library(french, english) ON gc.payload ->> 'text' = library.french
WHERE gc.source = 'built_in' AND gc.language = 'fr' AND gc.content_type <> 'word';

INSERT INTO public.game_content (game_id, content_type, difficulty, modes, is_adult, language, payload)
SELECT gc.game_id, gc.content_type, gc.difficulty, gc.modes, gc.is_adult, 'en',
       gc.payload || jsonb_build_object(
         'text', library.word, 'category', library.category,
         'clues', jsonb_build_array(library.vague, library.precise))
FROM public.game_content gc
JOIN (VALUES
  ('Téléphone', 'Phone', 'Object', 'You check it as soon as you wake up', 'It rings and takes pictures'),
  ('Poubelle', 'Bin', 'Object', 'You take it out regularly', 'You throw rubbish in it'),
  ('Parapluie', 'Umbrella', 'Object', 'You often leave it behind somewhere', 'You open it when it rains'),
  ('Miroir', 'Mirror', 'Object', 'You face it every morning', 'It sends back your reflection'),
  ('Valise', 'Suitcase', 'Object', 'It is always too full', 'It rolls behind travellers'),
  ('Oreiller', 'Pillow', 'Object', 'It is soft', 'You rest your head on it to sleep'),
  ('Échelle', 'Ladder', 'Object', 'It helps you gain height', 'You climb its rungs'),
  ('Réveil', 'Alarm clock', 'Object', 'Few people like it', 'It rings in the morning'),
  ('Chocolat', 'Chocolate', 'Food', 'It melts easily', 'Dark, milk or white'),
  ('Pastèque', 'Watermelon', 'Food', 'Mostly eaten in summer', 'Green outside, red inside'),
  ('Crêpe', 'Pancake', 'Food', 'You toss it in the air', 'Flat, round and cooked in a pan'),
  ('Piment', 'Chilli', 'Food', 'Handle it with care', 'It sets your mouth on fire'),
  ('Fromage', 'Cheese', 'Food', 'France has hundreds of them', 'Cheddar is one of them'),
  ('Pizza', 'Pizza', 'Food', 'You share it in slices', 'It comes from Naples'),
  ('Girafe', 'Giraffe', 'Animal', 'It sees everything from high up', 'It has a huge neck'),
  ('Pingouin', 'Penguin', 'Animal', 'It loves the cold', 'It seems to wear a dinner jacket'),
  ('Crocodile', 'Crocodile', 'Animal', 'It hides in the water', 'A reptile with huge jaws'),
  ('Papillon', 'Butterfly', 'Animal', 'It has had another life', 'It used to be a caterpillar'),
  ('Hérisson', 'Hedgehog', 'Animal', 'It mostly comes out at night', 'It rolls into a spiky ball'),
  ('Perroquet', 'Parrot', 'Animal', 'It is very colourful', 'The bird that repeats everything'),
  ('Astronaute', 'Astronaut', 'Job', 'The office is very far away', 'Neil Armstrong was one'),
  ('Pompier', 'Firefighter', 'Job', 'Always arrives in a hurry', 'Puts out blazes'),
  ('Boulanger', 'Baker', 'Job', 'Gets up very early', 'Kneads dough and makes bread'),
  ('Magicien', 'Magician', 'Job', 'Always hiding something', 'Pulls a rabbit out of a hat'),
  ('Dentiste', 'Dentist', 'Job', 'You often put off the visit', 'Treats cavities'),
  ('Pyjama', 'Pyjamas', 'Clothing', 'Perfect for tonight', 'You wear them to sleep'),
  ('Chaussette', 'Sock', 'Clothing', 'It often loses its twin', 'It goes inside a shoe'),
  ('Écharpe', 'Scarf', 'Clothing', 'It comes out in winter', 'It wraps around your neck'),
  ('Plage', 'Beach', 'Place', 'You go there with a towel', 'Sand by the sea'),
  ('Volcan', 'Volcano', 'Place', 'It can sleep for centuries', 'It spits out lava'),
  ('Bibliothèque', 'Library', 'Place', 'People whisper there', 'You borrow books there'),
  ('Aéroport', 'Airport', 'Place', 'You wait there a lot', 'Planes take off from it'),
  ('Football', 'Football', 'Leisure', 'It brings billions of people together', 'Eleven players and a round ball'),
  ('Camping', 'Camping', 'Leisure', 'You sleep close to nature', 'You pitch a tent'),
  ('Karaoké', 'Karaoke', 'Leisure', 'You need the courage to start', 'You sing along to the words on screen'),
  ('Anniversaire', 'Birthday', 'Event', 'It comes back every year', 'You blow out candles'),
  ('Mariage', 'Wedding', 'Event', 'Everyone dresses up', 'Two people exchange rings'),
  ('Orage', 'Thunderstorm', 'Nature', 'It scares some animals', 'Lightning and loud rumbles'),
  ('Arc-en-ciel', 'Rainbow', 'Nature', 'It disappears quickly', 'Seven colours after a shower'),
  ('Désert', 'Desert', 'Nature', 'You meet few people there', 'Sand, dunes and camels'),
  ('Trampoline', 'Trampoline', 'Leisure', 'It makes children laugh a lot', 'You jump and bounce on it'),
  ('Sous-marin', 'Submarine', 'Transport', 'It travels without seeing the sun', 'It sails deep under the sea'),
  ('Fantôme', 'Ghost', 'Imaginary', 'Nobody knows if it exists', 'It haunts old castles under a sheet'),
  ('Tatouage', 'Tattoo', 'Body', 'You think about it for a long time', 'An ink drawing on the skin'),
  ('Toboggan', 'Slide', 'Leisure', 'First you have to climb up', 'You go down it at the park'),
  ('Moustique', 'Mosquito', 'Animal', 'It ruins summer nights', 'It bites and goes bzzz'),
  ('Casserole', 'Saucepan', 'Object', 'It often gets hot', 'You boil pasta water in it'),
  ('Guirlande', 'Tinsel', 'Object', 'It comes out once a year', 'It sparkles on the Christmas tree'),
  ('Séduction', 'Seduction', 'Charm', 'It is all in the eyes', 'The art of charming someone'),
  ('Lingerie', 'Lingerie', 'Charm', 'You choose it with care', 'Lace worn under your clothes'),
  ('Strip-tease', 'Striptease', 'Show', 'It is done to music', 'Clothes come off one by one'),
  ('Menottes', 'Handcuffs', 'Accessory', 'The police have some too', 'They hold your wrists together'),
  ('Suçon', 'Hickey', 'Body', 'You hide it under a scarf', 'A mark left on the neck'),
  ('Kamasutra', 'Kamasutra', 'Book', 'It comes from ancient India', 'A book famous for its positions'),
  ('Aphrodisiaque', 'Aphrodisiac', 'Charm', 'Oysters are said to be one', 'It awakens desire'),
  ('Nudiste', 'Nudist', 'Person', 'Travels light', 'Sunbathes without a swimsuit'),
  ('Infidélité', 'Cheating', 'Love', 'It usually comes out in the end', 'Being unfaithful to your partner'),
  ('Massage', 'Massage', 'Relaxation', 'It is often done with oil', 'Hands that relax your back'),
  ('Célibataire', 'Single', 'Love', 'Some people love being it', 'No partner on Valentine’s Day'),
  ('Nuisette', 'Negligee', 'Clothing', 'It is light and short', 'Satin nightwear'),
  ('Orgasme', 'Orgasm', 'Intimacy', 'Some people fake it', 'The French call it the little death'),
  ('Préservatif', 'Condom', 'Intimacy', 'Better to carry one', 'It protects you during sex'),
  ('Râteau', 'Rejection', 'Seduction', 'You get it without wanting it', 'Being turned down by someone you like'),
  ('Crush', 'Crush', 'Attraction', 'You look more than you talk', 'A secret soft spot for someone'),
  ('Jalousie', 'Jealousy', 'Love', 'It reads other people’s messages', 'The green-eyed monster'),
  ('Friendzone', 'Friend zone', 'Seduction', 'You enter full of hope', '“I like you, but…”'),
  ('Rencard', 'Date', 'Seduction', 'It often starts with someone being late', 'A romantic meeting, or a day on the calendar'),
  ('Rupture', 'Break-up', 'Love', 'It is sometimes done by text', 'The end of a story for two'),
  ('Ghosting', 'Ghosting', 'Seduction', 'No sign of life any more', 'Vanishing without an explanation'),
  ('Amant', 'Lover', 'Love', 'Knows the husband’s schedule', 'Ends up hiding in the wardrobe'),
  ('Maîtresse', 'Mistress', 'Love', 'She spends the holidays alone', 'She is waiting for him to leave his wife'),
  ('Baiser volé', 'Stolen kiss', 'Love', 'It always comes as a surprise', 'Lips touched before you saw it coming'),
  ('Ex', 'Ex', 'Love', 'Comes back when everything is going well', 'Two letters for an old flame'),
  ('Saint-Valentin', 'Valentine’s Day', 'Event', 'Flowers cost twice as much', '14 February'),
  ('Coup de foudre', 'Love at first sight', 'Love', 'One look is enough', 'It happens the second you meet'),
  ('Lune de miel', 'Honeymoon', 'Love', 'It comes after the party', 'The newlyweds’ trip'),
  ('Décolleté', 'Cleavage', 'Body', 'You try not to stare', 'A low neckline shows it'),
  ('Bas résille', 'Fishnets', 'Clothing', 'They are full of holes on purpose', 'Tights made of mesh'),
  ('Préliminaires', 'Foreplay', 'In bed', 'Often too short', 'The starter before the main course'),
  ('Porte-jarretelles', 'Suspender belt', 'Clothing', 'It holds without hands', 'It keeps stockings up'),
  ('Sexto', 'Sext', 'Seduction', 'Mind who you send it to', 'A very hot message'),
  ('Libido', 'Libido', 'Desire', 'It goes up and down without warning', 'Freud wrote a lot about it'),
  ('Quickie', 'Quickie', 'In bed', 'It fits in a lunch break', 'Express sex'),
  ('String', 'Thong', 'Clothing', 'It hides very little', 'Underwear with a string at the back'),
  ('Corset', 'Corset', 'Clothing', 'It takes your breath away', 'It squeezes the waist with laces'),
  ('Pole dance', 'Pole dancing', 'Show', 'You need strong arms', 'You spin around a metal bar'),
  ('Fantasme', 'Fantasy', 'Desire', 'It mostly happens in your head', 'A scenario you do not always admit'),
  ('Film érotique', 'Erotic film', 'Show', 'The plot hardly matters', 'It used to be on late at night'),
  ('Bain moussant', 'Bubble bath', 'Relaxation', 'With two people, it overflows', 'Hot water and foam'),
  ('Langue', 'Tongue', 'Body', 'It has many talents', 'It is used for talking and tasting'),
  ('Téton', 'Nipple', 'Body', 'It stands up in the cold', 'At the tip of the breast'),
  ('Nuit blanche', 'All-nighter', 'In bed', 'You regret it at the office', 'You do not sleep at all'),
  ('Voyeur', 'Voyeur', 'Desire', 'Prefers to watch', 'Likes keyholes'),
  ('Dominatrice', 'Dominatrix', 'Role', 'People enjoy obeying her', 'She wears leather and carries a whip'),
  ('Fessée', 'Spanking', 'In bed', 'It makes a slapping sound', 'A hand meets a backside'),
  ('Vibromasseur', 'Vibrator', 'Accessory', 'It needs a good battery', 'An intimate toy that buzzes'),
  ('Levrette', 'Doggy style', 'Position', 'It is named after an animal', 'A position on all fours'),
  ('Échangisme', 'Swinging', 'Practice', 'It takes at least four people', 'Couples mix and match'),
  ('Point G', 'G-spot', 'Body', 'People look for it without a map', 'One letter is enough to name it'),
  ('Soixante-neuf', 'Sixty-nine', 'Position', 'It reads the same upside down', 'A number, head to toe'),
  ('Missionnaire', 'Missionary', 'Position', 'Travelled to spread the faith', 'The most classic position'),
  ('Éjaculation', 'Ejaculation', 'Body', 'Sometimes it comes too early', 'The male grand finale'),
  ('Fellation', 'Blowjob', 'Practice', 'Better keep your teeth out of it', 'Oral pleasure given to a man'),
  ('Cunnilingus', 'Cunnilingus', 'Practice', 'A Latin word that is hard to spell', 'Oral pleasure given to a woman'),
  ('Clitoris', 'Clitoris', 'Body', 'It has only one mission: pleasure', 'Thousands of nerve endings'),
  ('Érection', 'Erection', 'Body', 'It sometimes comes at the wrong time', 'The male salute'),
  ('Lubrifiant', 'Lubricant', 'Accessory', 'It helps everything slide', 'In a tube, in the bedside table'),
  ('Masturbation', 'Masturbation', 'Practice', 'You do not need anyone', 'Solo pleasure'),
  ('Plan à trois', 'Threesome', 'Practice', 'You need a big bed', 'A couple and a guest'),
  ('Bondage', 'Bondage', 'Practice', 'Sailors would be good at it', 'Ropes and knots in bed'),
  ('Sodomie', 'Anal sex', 'Practice', 'It uses the back door', 'The other way in'),
  ('Orgie', 'Orgy', 'Practice', 'The Romans were known for it', 'A party where everyone gets tangled up'),
  ('Andromaque', 'Cowgirl', 'Position', 'It sounds like a rodeo', 'The woman is on top')
) AS library(french, word, category, vague, precise) ON gc.payload ->> 'text' = library.french
WHERE gc.source = 'built_in' AND gc.language = 'fr' AND gc.content_type = 'word';

-- Les titres ne se traduisent pas, seulement les indices.
INSERT INTO public.game_content (game_id, content_type, difficulty, modes, is_adult, language, payload)
SELECT gc.game_id, gc.content_type, gc.difficulty, gc.modes, gc.is_adult, 'en',
       gc.payload || jsonb_build_object(
         'clue', CASE WHEN gc.is_adult THEN library.adult_clue ELSE library.clue END,
         'artist', replace(gc.payload ->> 'artist', ' et ', ' and '),
         'country', COALESCE(countries.english, gc.payload ->> 'country'))
FROM public.game_content gc
JOIN (VALUES
  ('Coller la petite', 'A very close dance the whole country copied', 'On the dance floor, no space left between you'),
  ('Calée', 'Well settled in, she will not move again', 'She has taken over your whole bed'),
  ('Jusqu’à la gare', 'A love that walks you a very long way', 'They see you off, then miss the last train on purpose'),
  ('Supporter', 'Never misses a match in your life', 'They shout your name, and not only at the stadium'),
  ('Jamais Jamais', 'A refusal, said twice to be clear', 'What you swear to your ex before calling back'),
  ('Hein Père', 'A very Cameroonian question for dad', 'What the father-in-law asks when he finds you in the bedroom'),
  ('Anita', 'A five-letter woman’s name', 'The name that started more than one lovers’ quarrel'),
  ('Do le dab', 'A move, with your face hidden in your elbow', 'The victory move after a successful night'),
  ('Argent', 'They say it cannot buy happiness', 'Without it, some dates end at dessert'),
  ('Mimbayeur', 'In Cameroon, someone who loves to show off', 'Promises ten rounds and falls asleep after the first'),
  ('La Sauce', 'It goes with rice and couscous', 'The spicier it is, the more you want'),
  ('Ça sort comme ça sort', 'No filter, no preparation', 'At the grand finale, nothing left to hold back'),
  ('People', 'Human beings, in English', 'The ones who gossip about your sex life'),
  ('Chacun sa chance', 'Everyone will get their turn one day', 'The rules of a well-organised threesome'),
  ('Tchapeu Tchapeu', 'A mbolé song whose title is said twice', 'Two strokes, and always the same sound'),
  ('Credit Alert', 'A bank notification that makes you happy', 'The most exciting message, and it comes from the bank'),
  ('Wule Bang Bang', 'The title ends with two gunshots', 'Two bangs at the end, and the neighbours are counting'),
  ('Yélélé', 'Three syllables, and the same vowel everywhere', 'Three little cries, each happier than the last'),
  ('Soul Makossa', 'A saxophone that became famous worldwide', 'Powerful breath and agile fingers'),
  ('Le ventre et le bas-ventre', 'An anatomy lesson, bikutsi style', 'Two floors, and everything happens downstairs'),
  ('Coucou', 'Two syllables to say hello in French', 'The innocent message sent at one in the morning'),
  ('Le gars là est laid', 'A merciless opinion about a man’s looks', 'Ugly by day, irreplaceable by night'),
  ('Ça a cuit', 'The dish is ready, and so is the situation', 'After foreplay on a low heat, it is ready'),
  ('Bollo c’est bollo', 'A small job is still work', 'No job is beneath you, even under the duvet'),
  ('Balancé', 'A movement from left to right', 'The hip movement you are asked to do again'),
  ('Ascenseur', 'You step in to change floors', 'It goes up, it goes down, and you stop it between floors'),
  ('Pala Pala Woman', 'The name of a traditional wrestling style, and a lady', 'She pins you down, and you ask for a rematch'),
  ('Kidnappé', 'Taken away by love', 'An abduction with no ransom demand'),
  ('Ma Moitié', 'Fifty per cent of a couple', 'Fifty per cent of the couple, a hundred per cent of the complaints'),
  ('Mon ex', 'Someone from a past love life', 'Blocked on Monday, unblocked on Friday'),
  ('Under My Bed', 'Where monsters hide', 'The hiding place when the husband gets home early'),
  ('Paye Ma Chose', 'Someone wants what they are owed', 'After the pleasure, the bill'),
  ('Sans caleçon', NULL, 'He forgot some underwear, and not by accident'),
  ('Mouiller maillot', 'Giving your all, like an athlete', 'Giving your all until you are soaked'),
  ('Premier gaou', 'You can be fooled once, not twice', 'The first time love fools you, the one you forgive'),
  ('Last Last', 'One word repeated, about the end', 'You swear it is the final time, every time'),
  ('Calm Down', 'You are being asked to relax', 'What you whisper to a partner in too much of a hurry'),
  ('Fall', 'What happens when you trip', 'In love, or out of bed'),
  ('Essence', 'A person’s scent, or fuel in French', 'The smell left on the pillow'),
  ('Water', 'It runs from the tap', 'When things heat up, you need it everywhere'),
  ('Jerusalema', 'A holy city and a worldwide dance challenge', 'Even the best-behaved people moved their hips to it'),
  ('Eloko Oyo', '“That thing there”, in Lingala', 'That thing there, the one nobody names'),
  ('Yo Pe', '“You too”, in Lingala', 'Two words of Lingala for a shared desire'),
  ('Love Nwantiti', 'A feeling in English, then an Igbo word', 'A little bit of affection, whispered under the sheets'),
  ('Rush', 'When there is no time to lose', 'The surge of adrenaline just before'),
  ('7 Seconds', 'A duet and a very short countdown', 'How long you lasted, and you will never admit it'),
  ('Alingo', 'A duo of twins and a dance move', 'Twins, so twice the temptation'),
  ('Okeninkpin', 'A coupé-décalé track that is hard to spell', 'A hip move that gives you ideas for the night'),
  ('Gratitude', 'Being thankful', 'What your partner owes you after last night'),
  ('Je n’aime que toi', 'A completely exclusive declaration', 'A promise sent to three contacts'),
  ('Doucement', 'No rush and no noise, in French', 'The advice you give a lover in too much of a hurry'),
  ('STRIP', NULL, 'The less fabric there is, the better it pays'),
  ('Dedans', 'The opposite of outside, in French', 'Neither in front nor behind'),
  ('Chambre d’hôtel', 'You sleep there when you travel', 'You pay for the night and use it for two hours'),
  ('Vive la monnaie', 'Three cheers for coins and notes', 'The favourite aphrodisiac of gold diggers'),
  ('Djadja', 'The nickname of a man who makes things up', 'He says he slept with you, and he is lying'),
  ('Tchiki', 'Two syllables for the hit of summer 2026', 'Two syllables that make hips roll'),
  ('Kongolese sous BBL', 'A nationality and bottom surgery', 'Surgically enhanced curves, and proud of them'),
  ('Reine', 'The king’s wife, in French', 'In bed, she is the one wearing the crown'),
  ('Le temps', 'It flies, and we are always chasing it', 'Take yours, nobody likes a fast finisher'),
  ('Ramenez la coupe à la maison', 'What France asked its world champions to do', 'A trophy you would like to see in your bedroom'),
  ('4 Kampé', 'A number and a Creole word', 'Number, then standing: tired or not, you hold the position'),
  ('Papaoutai', 'A child’s question written as one word', 'We are looking for the father, and there are several candidates'),
  ('Waka Waka', 'The anthem of the World Cup in South Africa', 'She proves once more that her hips tell the truth'),
  ('Despacito', '“Slowly”, in Spanish', 'In Spanish, the right speed for undressing someone'),
  ('Shape of You', 'A redhead in love with a silhouette', 'He loves your body, and he tells everyone'),
  ('Flowers', 'You can buy them for yourself', 'When you know how to please yourself'),
  ('APT.', 'A Korean drinking game, in three letters', 'You are invited up, just for one drink'),
  ('Espresso', 'A small, strong coffee', 'Short and intense, and it keeps you awake'),
  ('Birds of a Feather', 'They flock together, says the proverb', 'Two lovers in one nest, with nothing on'),
  ('Drunk in Love', NULL, 'Two glasses too many and you end up in the kitchen'),
  ('Let’s Get It On', NULL, 'The classic you play when words are no longer enough'),
  ('Je t’aime… moi non plus', NULL, 'A duet of sighs banned from the radio in several countries'),
  ('S&M', NULL, 'Two initials, a whip and a lot of leather')
) AS library(title, clue, adult_clue) ON gc.payload ->> 'title' = library.title
LEFT JOIN (VALUES
  ('Cameroun', 'Cameroon'),
  ('Cameroun et États-Unis', 'Cameroon and United States'),
  ('Côte d’Ivoire', 'Ivory Coast'),
  ('Afrique du Sud', 'South Africa'),
  ('RDC', 'DR Congo'),
  ('Sénégal', 'Senegal'),
  ('France et Haïti', 'France and Haiti'),
  ('Belgique', 'Belgium'),
  ('Colombie', 'Colombia'),
  ('Porto Rico', 'Puerto Rico'),
  ('Royaume-Uni', 'United Kingdom'),
  ('États-Unis', 'United States'),
  ('Corée du Sud', 'South Korea'),
  ('Barbade', 'Barbados')
) AS countries(french, english) ON gc.payload ->> 'country' = countries.french
WHERE gc.source = 'built_in' AND gc.language = 'fr' AND gc.content_type = 'song';

INSERT INTO public.game_content (game_id, content_type, modes, language, payload)
SELECT gc.game_id, gc.content_type, gc.modes, 'en',
       gc.payload || jsonb_build_object(
         'title', COALESCE(library.english, gc.payload ->> 'title'),
         'artist', CASE gc.payload ->> 'artist'
           WHEN 'Chanson traditionnelle' THEN 'Traditional song'
           ELSE replace(gc.payload ->> 'artist', ' et ', ' and ') END)
FROM public.game_content gc
LEFT JOIN (VALUES
  ('Ode à la joie', 'Ode to Joy'),
  ('Ah ! vous dirai-je, maman', 'Twinkle, Twinkle, Little Star'),
  ('Vive le vent', 'Jingle Bells'),
  ('La Lettre à Élise', 'Für Elise'),
  ('Joyeux anniversaire', 'Happy Birthday'),
  ('Le Printemps', 'Spring'),
  ('Une petite musique de nuit', 'Eine kleine Nachtmusik'),
  ('Dans l’antre du roi de la montagne', 'In the Hall of the Mountain King')
) AS library(french, english) ON gc.payload ->> 'title' = library.french
WHERE gc.source = 'built_in' AND gc.language = 'fr' AND gc.content_type = 'melody';

COMMIT;
