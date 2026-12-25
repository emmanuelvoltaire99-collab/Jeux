-- Killer et Imposteur sur place comme en ligne.
--
-- Killer
--   1. Missions faisables sur place (à voix haute) ou en ligne (en appel ou dans la discussion).
--   2. Une élimination se réclame en racontant comment la mission a été réussie, et où
--      (sur place ou en ligne). La cible voit ce récit avant de confirmer, l'hôte aussi s'il
--      doit trancher, et tout le monde à la fin, dans le récit de la partie.
-- Imposteur
--   3. Réglage « clue_mode » : indices à voix haute (spoken, par défaut sur place) ou écrits
--      (written, par défaut en ligne).
--   4. À voix haute : le joueur, ou l'hôte, note que l'indice a été dit ; l'hôte peut enregistrer
--      un vote à main levée ; la dernière chance se tente à l'oral et un autre joueur la juge.

BEGIN;

-- ---------------------------------------------------------------------------
-- 1. Missions sur place ou en ligne
-- ---------------------------------------------------------------------------
INSERT INTO public.game_content (game_id, content_type, language, is_adult, modes, payload)
SELECT 'killer', 'mission', m.language, m.is_adult, ARRAY['in_person', 'online'], jsonb_build_object('text', m.text, 'ways', jsonb_build_array('in_person', 'online'))
FROM (VALUES
  ('fr', false, 'Fais dire ou écrire « parasol » à ta cible.'),
  ('en', false, 'Get your target to say or write “sunshade”.'),
  ('fr', false, 'Fais dire ou écrire « girafe » à ta cible.'),
  ('en', false, 'Get your target to say or write “giraffe”.'),
  ('fr', false, 'Fais dire ou écrire « tornade » à ta cible.'),
  ('en', false, 'Get your target to say or write “tornado”.'),
  ('fr', false, 'Fais dire ou écrire « croissant » à ta cible.'),
  ('en', false, 'Get your target to say or write “croissant”.'),
  ('fr', false, 'Fais dire ou écrire « karaoké » à ta cible.'),
  ('en', false, 'Get your target to say or write “karaoke”.'),
  ('fr', false, 'Fais dire ou écrire « licorne » à ta cible.'),
  ('en', false, 'Get your target to say or write “unicorn”.'),
  ('fr', false, 'Fais dire ou écrire « pirate » à ta cible.'),
  ('en', false, 'Get your target to say or write “pirate”.'),
  ('fr', false, 'Fais dire ou écrire « astronaute » à ta cible.'),
  ('en', false, 'Get your target to say or write “astronaut”.'),
  ('fr', false, 'Fais dire ou écrire « volcan » à ta cible.'),
  ('en', false, 'Get your target to say or write “volcano”.'),
  ('fr', false, 'Fais dire ou écrire « ananas » à ta cible.'),
  ('en', false, 'Get your target to say or write “pineapple”.'),
  ('fr', false, 'Fais dire ou écrire « trampoline » à ta cible.'),
  ('en', false, 'Get your target to say or write “trampoline”.'),
  ('fr', false, 'Fais dire ou écrire « moustache » à ta cible.'),
  ('en', false, 'Get your target to say or write “moustache”.'),
  ('fr', false, 'Fais dire ou écrire « sirène » à ta cible.'),
  ('en', false, 'Get your target to say or write “mermaid”.'),
  ('fr', false, 'Fais dire ou écrire « boomerang » à ta cible.'),
  ('en', false, 'Get your target to say or write “boomerang”.'),
  ('fr', false, 'Fais dire ou écrire « igloo » à ta cible.'),
  ('en', false, 'Get your target to say or write “igloo”.'),
  ('fr', false, 'Fais dire ou écrire « cactus » à ta cible.'),
  ('en', false, 'Get your target to say or write “cactus”.'),
  ('fr', false, 'Fais dire ou écrire « papillon » à ta cible.'),
  ('en', false, 'Get your target to say or write “butterfly”.'),
  ('fr', false, 'Fais dire ou écrire « saxophone » à ta cible.'),
  ('en', false, 'Get your target to say or write “saxophone”.'),
  ('fr', false, 'Fais dire ou écrire « hamac » à ta cible.'),
  ('en', false, 'Get your target to say or write “hammock”.'),
  ('fr', false, 'Fais dire ou écrire « kangourou » à ta cible.'),
  ('en', false, 'Get your target to say or write “kangaroo”.'),
  ('fr', false, 'Fais en sorte que ta cible te recommande une série.'),
  ('en', false, 'Get your target to recommend a TV series to you.'),
  ('fr', false, 'Fais en sorte que ta cible te dise quel super-pouvoir elle choisirait.'),
  ('en', false, 'Get your target to tell you which superpower they would pick.'),
  ('fr', false, 'Fais en sorte que ta cible cite trois fruits d’affilée.'),
  ('en', false, 'Get your target to name three fruits in a row.'),
  ('fr', false, 'Fais en sorte que ta cible te raconte ce qu’elle a mangé aujourd’hui.'),
  ('en', false, 'Get your target to tell you what they ate today.'),
  ('fr', false, 'Fais en sorte que ta cible te demande « Tu es sûr ? ».'),
  ('en', false, 'Get your target to ask you “Are you sure?”.'),
  ('fr', false, 'Fais en sorte que ta cible prononce ou écrive ton pseudo deux fois.'),
  ('en', false, 'Get your target to say or write your nickname twice.'),
  ('fr', false, 'Fais en sorte que ta cible donne une note sur 10 à quelque chose.'),
  ('en', false, 'Get your target to rate something out of 10.'),
  ('fr', false, 'Fais en sorte que ta cible te dise sa saison préférée.'),
  ('en', false, 'Get your target to tell you their favourite season.'),
  ('fr', false, 'Fais en sorte que ta cible épelle un mot, lettre par lettre.'),
  ('en', false, 'Get your target to spell a word, letter by letter.'),
  ('fr', false, 'Fais en sorte que ta cible compte à rebours de 5 à 1.'),
  ('en', false, 'Get your target to count down from 5 to 1.'),
  ('fr', false, 'Fais en sorte que ta cible te cite une ville où elle rêve d’aller.'),
  ('en', false, 'Get your target to name a city they dream of visiting.'),
  ('fr', false, 'Fais en sorte que ta cible essaie de répondre à une devinette que tu lui poses.'),
  ('en', false, 'Get your target to try to answer a riddle you ask them.'),
  ('fr', false, 'Fais en sorte que ta cible te cite un plat qu’elle n’aime pas.'),
  ('en', false, 'Get your target to name a dish they don’t like.'),
  ('fr', false, 'Fais en sorte que ta cible imite le cri d’un animal, à voix haute ou par écrit.'),
  ('en', false, 'Get your target to imitate an animal sound, out loud or in writing.'),
  ('fr', false, 'Fais en sorte que ta cible dise ou écrive une phrase en anglais.'),
  ('en', false, 'Get your target to say or write a sentence in French.'),
  ('fr', false, 'Fais en sorte que ta cible décrive son humeur avec un seul mot.'),
  ('en', false, 'Get your target to describe their mood in a single word.'),
  ('fr', false, 'Fais en sorte que ta cible te pose une question qui commence par « Et si… ».'),
  ('en', false, 'Get your target to ask you a question starting with “What if…”.'),
  ('fr', false, 'Fais en sorte que ta cible termine une phrase que tu as commencée.'),
  ('en', false, 'Get your target to finish a sentence you started.'),
  ('fr', false, 'Fais en sorte que ta cible choisisse entre deux options que tu lui proposes.'),
  ('en', false, 'Get your target to choose between two options you offer them.'),
  ('fr', false, 'Fais en sorte que ta cible te souhaite bonne chance.'),
  ('en', false, 'Get your target to wish you good luck.'),
  ('fr', true, 'Fais dire ou écrire « charmant » à ta cible.'),
  ('en', true, 'Get your target to say or write “charming”.'),
  ('fr', true, 'Fais dire ou écrire « rendez-vous » à ta cible.'),
  ('en', true, 'Get your target to say or write “date”.'),
  ('fr', true, 'Fais dire ou écrire « séduction » à ta cible.'),
  ('en', true, 'Get your target to say or write “seduction”.'),
  ('fr', true, 'Fais dire ou écrire « clin d’œil » à ta cible.'),
  ('en', true, 'Get your target to say or write “wink”.'),
  ('fr', true, 'Fais en sorte que ta cible te raconte un premier rendez-vous raté (le sien ou celui d’un film).'),
  ('en', true, 'Get your target to tell you about a failed first date (theirs or one from a film).'),
  ('fr', true, 'Fais en sorte que ta cible te donne sa meilleure phrase de drague.'),
  ('en', true, 'Get your target to give you their best pick-up line.'),
  ('fr', true, 'Fais en sorte que ta cible te dise ce qu’elle trouve le plus séduisant chez quelqu’un.'),
  ('en', true, 'Get your target to tell you what they find most attractive in someone.'),
  ('fr', true, 'Fais en sorte que ta cible complimente ton sourire.'),
  ('en', true, 'Get your target to compliment your smile.'),
  ('fr', true, 'Fais en sorte que ta cible te cite son film romantique préféré.'),
  ('en', true, 'Get your target to name their favourite romantic film.'),
  ('fr', true, 'Fais en sorte que ta cible te cite une célébrité qu’elle trouve irrésistible.'),
  ('en', true, 'Get your target to name a celebrity they find irresistible.')
) AS m(language, is_adult, text);

-- ---------------------------------------------------------------------------
-- 2. Comment la mission a été réussie
-- ---------------------------------------------------------------------------
ALTER TABLE public.killer_claims
  ADD COLUMN how text CHECK (char_length(how) BETWEEN 3 AND 200),
  ADD COLUMN channel text CHECK (channel IN ('in_person', 'online'));

DROP FUNCTION public.claim_killer_kill(uuid);
CREATE FUNCTION public.claim_killer_kill (
  p_session_game_id uuid,
  p_how             text DEFAULT NULL,
  p_channel         text DEFAULT NULL
)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
  v_row public.killer_assignments;
  v_how text := regexp_replace(trim(COALESCE(p_how, '')), '\s+', ' ', 'g');
  v_channel text := p_channel;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF v_ctx.game_status <> 'active' THEN
    RAISE EXCEPTION 'Ce jeu n’est pas actif.';
  END IF;
  PERFORM public.killer_repair_internal(p_session_game_id);

  SELECT * INTO v_row FROM public.killer_assignments
  WHERE session_game_id = p_session_game_id AND member_id = v_ctx.member_id AND is_alive;
  IF NOT FOUND OR v_row.target_member_id IS NULL
     OR (SELECT status FROM public.game_session_games WHERE id = p_session_game_id) <> 'active' THEN
    RAISE EXCEPTION 'Tu n’es plus en jeu.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.killer_claims
    WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
      AND status IN ('pending', 'disputed')
  ) THEN
    RAISE EXCEPTION 'Ta demande est déjà en attente.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.killer_claims
    WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
      AND status = 'rejected' AND resolved_at > now() - interval '1 minute'
  ) THEN
    RAISE EXCEPTION 'Attends une minute avant une nouvelle demande.';
  END IF;

  IF char_length(v_how) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'Raconte en quelques mots comment tu as réussi ta mission (3 à 200 caractères).';
  END IF;
  -- Sans précision, le lieu suit le mode de la salle.
  IF v_channel IS NULL THEN
    SELECT CASE WHEN r.play_mode = 'online' THEN 'online' ELSE 'in_person' END INTO v_channel
    FROM public.game_session_games sg
    JOIN public.game_sessions s ON s.id = sg.session_id
    JOIN public.rooms r ON r.id = s.room_id
    WHERE sg.id = p_session_game_id;
  ELSIF v_channel NOT IN ('in_person', 'online') THEN
    RAISE EXCEPTION 'Indique si la mission a été réussie sur place ou en ligne.';
  END IF;

  INSERT INTO public.killer_claims (session_game_id, killer_member_id, victim_member_id, mission, how, channel)
  VALUES (p_session_game_id, v_ctx.member_id, v_row.target_member_id, v_row.mission, v_how, v_channel);
  PERFORM public.killer_touch_internal(p_session_game_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_killer_kill(uuid, text, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.claim_killer_kill(uuid, text, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_my_killer_card (p_session_game_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
  v_row public.killer_assignments;
  v_mine public.killer_claims;
  v_against public.killer_claims;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF v_ctx.game_status = 'active' THEN
    PERFORM public.killer_repair_internal(p_session_game_id);
  END IF;
  IF (SELECT status FROM public.game_session_games WHERE id = p_session_game_id) <> 'active' THEN
    RETURN jsonb_build_object('role', 'ended');
  END IF;

  SELECT * INTO v_row FROM public.killer_assignments
  WHERE session_game_id = p_session_game_id AND member_id = v_ctx.member_id;
  IF NOT FOUND THEN
    RETURN jsonb_build_object('role', 'spectator');
  END IF;
  IF NOT v_row.is_alive THEN
    RETURN jsonb_build_object('role', 'eliminated', 'reason', v_row.elimination_reason);
  END IF;

  SELECT * INTO v_mine FROM public.killer_claims
  WHERE session_game_id = p_session_game_id AND killer_member_id = v_ctx.member_id
    AND status IN ('pending', 'disputed');
  SELECT * INTO v_against FROM public.killer_claims
  WHERE session_game_id = p_session_game_id AND victim_member_id = v_ctx.member_id
    AND status IN ('pending', 'disputed');

  RETURN jsonb_build_object(
    'role', 'alive',
    'target_member_id', v_row.target_member_id,
    'mission', v_row.mission,
    'changes_left', v_row.changes_left,
    'my_claim', CASE WHEN v_mine.id IS NULL THEN NULL
      ELSE jsonb_build_object('id', v_mine.id, 'status', v_mine.status, 'how', v_mine.how, 'channel', v_mine.channel) END,
    'claim_against_me', CASE WHEN v_against.id IS NULL THEN NULL
      ELSE jsonb_build_object('id', v_against.id, 'status', v_against.status,
        'killer_member_id', v_against.killer_member_id, 'mission', v_against.mission,
        'how', v_against.how, 'channel', v_against.channel) END
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_killer_admin (p_session_game_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_ctx record;
BEGIN
  SELECT * INTO v_ctx FROM public.killer_context_internal(p_session_game_id);
  IF NOT v_ctx.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut trancher.';
  END IF;
  RETURN COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'id', id, 'status', status, 'killer_member_id', killer_member_id,
      'victim_member_id', victim_member_id, 'mission', mission, 'created_at', created_at,
      'how', how, 'channel', channel)
      ORDER BY created_at)
    FROM public.killer_claims
    WHERE session_game_id = p_session_game_id AND v_ctx.game_status = 'active'
      AND (status = 'disputed' OR (status = 'pending' AND created_at < now() - interval '5 minutes'))
  ), '[]'::jsonb);
END;
$function$;

CREATE OR REPLACE FUNCTION public.get_killer_results (p_session_game_id uuid)
  RETURNS jsonb
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_game public.game_session_games;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;
  SELECT sg.* INTO v_game FROM public.game_session_games sg
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.room_members rm ON rm.room_id = s.room_id AND rm.user_id = auth.uid() AND rm.status = 'active'
  WHERE sg.id = p_session_game_id AND sg.game_id = 'killer';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Vous ne faites pas partie de cette salle.';
  END IF;
  IF v_game.status NOT IN ('completed', 'skipped', 'cancelled') THEN
    RAISE EXCEPTION 'Le récit sera disponible à la fin de la partie.';
  END IF;

  RETURN jsonb_build_object(
    'winner', v_game.state -> 'winner',
    'ended', v_game.state -> 'ended',
    'kills', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'killer_member_id', killer_member_id, 'victim_member_id', victim_member_id,
        'mission', mission, 'at', resolved_at, 'how', how, 'channel', channel) ORDER BY resolved_at)
      FROM public.killer_claims
      WHERE session_game_id = p_session_game_id AND status = 'validated'), '[]'::jsonb),
    'survivors', COALESCE((
      SELECT jsonb_agg(jsonb_build_object(
        'member_id', member_id, 'target_member_id', target_member_id, 'mission', mission))
      FROM public.killer_assignments
      WHERE session_game_id = p_session_game_id AND is_alive), '[]'::jsonb)
  );
END;
$function$;

-- ---------------------------------------------------------------------------
-- 3. Imposteur : indices à voix haute ou écrits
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

  -- Vérifie l'hôte, la session et l'absence de jeu en cours (le Killer de soirée tourne à côté).
  PERFORM public.activate_game_internal(v_game.session_id, p_session_game_id,
    v_game.game_id = 'killer' AND p_settings ->> 'mode' = 'evening');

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
      'show_category', COALESCE((p_settings ->> 'show_category')::boolean, true),
      -- Sans choix de l'hôte, le mode de la salle décide (voir prepare_impostor_internal).
      'clue_mode', CASE WHEN p_settings ->> 'clue_mode' IN ('spoken', 'written') THEN p_settings ->> 'clue_mode' END
    );

  ELSIF v_game.game_id = 'killer' THEN
    v_settings := jsonb_build_object(
      'mode', CASE WHEN p_settings ->> 'mode' = 'evening' THEN 'evening' ELSE 'game' END,
      'mission_changes', LEAST(GREATEST(COALESCE((p_settings ->> 'mission_changes')::integer, 1), 0), 3)
    );

  ELSIF v_game.game_id = 'werewolf' THEN
    v_settings := jsonb_build_object(
      'wolves', LEAST(GREATEST(COALESCE((p_settings ->> 'wolves')::integer, 0), 0), 5),
      'seer', COALESCE((p_settings ->> 'seer')::boolean, true),
      'witch', COALESCE((p_settings ->> 'witch')::boolean, true)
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

  IF v_game.game_id = 'killer' THEN
    PERFORM public.setup_killer_internal(p_session_game_id);
    SELECT * INTO v_game FROM public.game_session_games WHERE id = p_session_game_id;
  END IF;
  RETURN v_game;
END;
$function$;

CREATE OR REPLACE FUNCTION public.prepare_impostor_internal (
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
    RAISE EXCEPTION 'Il faut au moins 3 joueurs pour Imposteur.';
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
    'clues', '[]'::jsonb, 'voted', '[]'::jsonb, 'impostor_count', v_count,
    'clue_mode', COALESCE(p_settings ->> 'clue_mode',
      (SELECT CASE WHEN play_mode = 'online' THEN 'written' ELSE 'spoken' END FROM public.rooms WHERE id = p_room_id))
  ) || CASE WHEN COALESCE((p_settings ->> 'show_category')::boolean, true)
       THEN jsonb_build_object('category', p_payload ->> 'category') ELSE '{}'::jsonb END;
  secret_data := jsonb_build_object('word', p_payload ->> 'text', 'impostors', to_jsonb(v_impostors));
END;
$function$;

-- ---------------------------------------------------------------------------
-- 4. Imposteur à voix haute
-- ---------------------------------------------------------------------------
-- L'indice a été dit à voix haute : le joueur dont c'est le tour, ou l'hôte, passe au suivant.
CREATE FUNCTION public.mark_impostor_clue_spoken (p_round_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
  v_order jsonb;
  v_speaker text;
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'clues' THEN
    RAISE EXCEPTION 'Ce n’est plus le moment des indices.';
  END IF;
  IF COALESCE(c.round_data ->> 'clue_mode', 'written') <> 'spoken' THEN
    RAISE EXCEPTION 'Dans cette partie, les indices s’écrivent.';
  END IF;
  v_order := c.round_data -> 'order';
  v_speaker := v_order ->> ((c.round_data ->> 'turn')::integer % jsonb_array_length(v_order));
  IF v_speaker <> c.member_id::text AND NOT c.is_host THEN
    RAISE EXCEPTION 'Ce n’est pas ton tour.';
  END IF;

  PERFORM public.next_impostor_turn_internal(p_round_id, c.round_data,
    jsonb_build_object('member_id', v_speaker, 'spoken', true));
END;
$function$;

-- Vote à main levée : l'hôte enregistre le joueur désigné par le groupe.
CREATE FUNCTION public.designate_impostor_suspect (p_round_id uuid, p_member_id uuid)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF NOT c.is_host THEN
    RAISE EXCEPTION 'Seul l’hôte peut enregistrer le vote du groupe.';
  END IF;
  IF c.status <> 'active' OR NOT c.is_open OR c.phase NOT IN ('discussion', 'vote') THEN
    RAISE EXCEPTION 'Le vote n’est pas ouvert.';
  END IF;
  IF COALESCE(c.round_data ->> 'clue_mode', 'written') <> 'spoken' THEN
    RAISE EXCEPTION 'Dans cette partie, chacun vote sur son écran.';
  END IF;
  IF NOT (c.round_data -> 'order') ? p_member_id::text OR NOT EXISTS (
    SELECT 1 FROM public.room_members WHERE id = p_member_id AND status = 'active'
  ) THEN
    RAISE EXCEPTION 'Ce joueur ne participe pas à la manche.';
  END IF;

  UPDATE public.game_rounds SET round_data = round_data || '{"hand_vote": true}'::jsonb WHERE id = p_round_id;
  IF (c.secret_data -> 'impostors') ? p_member_id::text THEN
    UPDATE public.game_rounds
    SET round_data = round_data || jsonb_build_object('phase', 'last_chance', 'accused', p_member_id)
    WHERE id = p_round_id;
  ELSE
    PERFORM public.finish_impostor_internal(p_round_id, 'impostors', 'wrong_accusation', p_member_id, NULL);
  END IF;
END;
$function$;

-- Dernière chance à l'oral : un autre joueur que l'imposteur démasqué dit s'il a trouvé le mot.
CREATE FUNCTION public.judge_impostor_guess (p_round_id uuid, p_found boolean)
  RETURNS void
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  c record;
BEGIN
  SELECT * INTO c FROM public.impostor_context_internal(p_round_id);
  IF c.status <> 'active' OR NOT c.is_open OR c.phase <> 'last_chance' THEN
    RAISE EXCEPTION 'Ce n’est pas le moment de deviner le mot.';
  END IF;
  IF COALESCE(c.round_data ->> 'clue_mode', 'written') <> 'spoken' THEN
    RAISE EXCEPTION 'Dans cette partie, l’imposteur écrit sa réponse.';
  END IF;
  IF c.round_data ->> 'accused' = c.member_id::text THEN
    RAISE EXCEPTION 'Un autre joueur doit juger ta réponse.';
  END IF;
  IF c.is_impostor THEN
    RAISE EXCEPTION 'Un imposteur ne peut pas juger la réponse de son complice.';
  END IF;
  IF NOT c.is_host AND NOT c.in_game THEN
    RAISE EXCEPTION 'Seuls les joueurs de la manche peuvent juger.';
  END IF;

  UPDATE public.game_rounds SET round_data = round_data || '{"spoken_guess": true}'::jsonb WHERE id = p_round_id;
  IF p_found THEN
    PERFORM public.finish_impostor_internal(p_round_id, 'impostors', 'word_guessed', (c.round_data ->> 'accused')::uuid, NULL);
  ELSE
    PERFORM public.finish_impostor_internal(p_round_id, 'players', 'found', (c.round_data ->> 'accused')::uuid, NULL);
  END IF;
END;
$function$;

DO $$
DECLARE
  f text;
BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.mark_impostor_clue_spoken(uuid)',
    'public.designate_impostor_suspect(uuid, uuid)',
    'public.judge_impostor_guess(uuid, boolean)'
  ] LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, service_role', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', f);
  END LOOP;
END;
$$;

COMMIT;
