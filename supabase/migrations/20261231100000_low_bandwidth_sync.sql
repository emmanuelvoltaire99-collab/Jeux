-- PYJAMA PARTY
-- Lot 10 : réseau lent (2G/EDGE), moins d'allers-retours et une seule connexion temps réel.
--
-- 1. `get_room_state` et `get_game_state` lisent l'état d'une salle ou d'une partie en un seul appel,
--    au lieu de 3 et 5 requêtes. Ce sont des fonctions SECURITY INVOKER : elles lisent avec les droits
--    et la RLS du joueur, exactement comme les lectures directes qu'elles remplacent (mêmes colonnes,
--    `secret_data` jamais lue). Elles renvoient une empreinte `v` de l'état ; si le téléphone envoie
--    l'empreinte qu'il connaît déjà et que rien n'a changé, la réponse ne contient que `v`.
-- 2. Les changements de salle (`rooms`, `room_members`) et de discussion (`room_messages`) envoient le
--    même signal sans contenu que les parties, sur le canal privé `pyjama-game:<salle>` : un seul
--    canal par joueur au lieu de trois. Le signal ne porte que le nom de la table.
--    Les tables restent publiées : un onglet resté sur l'ancienne version continue de fonctionner.
--
-- Aucune table créée ou supprimée, aucune donnée modifiée, aucune règle RLS changée.

BEGIN;

-- 1. Lectures groupées -------------------------------------------------------------------------

CREATE FUNCTION public.get_room_state(p_room_id uuid, p_known text DEFAULT NULL)
  RETURNS jsonb
  LANGUAGE plpgsql
  STABLE
  SECURITY INVOKER
  SET search_path TO 'public'
AS $function$
DECLARE
  v_room jsonb;
  v_data jsonb;
  v_version text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT jsonb_build_object(
    'id', r.id, 'host_id', r.host_id, 'name', r.name, 'visibility', r.visibility, 'status', r.status,
    'max_players', r.max_players, 'game_ids', r.game_ids, 'play_mode', r.play_mode, 'is_adult', r.is_adult,
    'language', r.language, 'created_at', r.created_at, 'started_at', r.started_at, 'finished_at', r.finished_at)
  INTO v_room
  FROM public.rooms r
  WHERE r.id = p_room_id;

  IF v_room IS NULL THEN
    RAISE EXCEPTION 'Cette salle n’existe plus ou tu n’en fais plus partie.';
  END IF;

  v_data := jsonb_build_object(
    'room', v_room,
    'members', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'id', m.id, 'room_id', m.room_id, 'user_id', m.user_id, 'nickname', m.nickname,
        'avatar_key', m.avatar_key, 'status', m.status, 'joined_at', m.joined_at, 'last_seen_at', m.last_seen_at)
        ORDER BY m.joined_at, m.id)
      FROM public.room_members m
      WHERE m.room_id = p_room_id AND m.status = 'active'), '[]'::jsonb),
    'session_id', (
      SELECT s.id FROM public.game_sessions s
      WHERE s.room_id = p_room_id AND s.status = 'active'
      ORDER BY s.created_at DESC
      LIMIT 1));

  v_version := md5(v_data::text);
  IF p_known IS NOT DISTINCT FROM v_version THEN
    RETURN jsonb_build_object('v', v_version);
  END IF;
  RETURN jsonb_build_object('v', v_version, 'data', v_data);
END;
$function$;

CREATE FUNCTION public.get_game_state(p_session_id uuid, p_known text DEFAULT NULL)
  RETURNS jsonb
  LANGUAGE plpgsql
  STABLE
  SECURITY INVOKER
  SET search_path TO 'public'
AS $function$
DECLARE
  v_session jsonb;
  v_data jsonb;
  v_version text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Une session joueur est nécessaire.';
  END IF;

  SELECT to_jsonb(s) INTO v_session FROM public.game_sessions s WHERE s.id = p_session_id;
  IF v_session IS NULL THEN
    RAISE EXCEPTION 'Cette partie n’existe plus ou tu n’en fais plus partie.';
  END IF;

  -- Réponses et votes du jeu en cours seulement : l'historique se lit manche par manche (get_round_results).
  WITH games AS (
    SELECT g.* FROM public.game_session_games g WHERE g.session_id = p_session_id
  ), rounds AS (
    SELECT r.id, r.session_game_id, r.round_number, r.status, r.current_player_id, r.content_id,
      r.round_data, r.started_at, r.locked_at, r.revealed_at, r.finished_at, r.created_at
    FROM public.game_rounds r
    WHERE r.session_game_id IN (SELECT id FROM games)
  ), live AS (
    SELECT r.id FROM rounds r JOIN games g ON g.id = r.session_game_id WHERE g.status = 'active'
  )
  SELECT jsonb_build_object(
    'session', v_session,
    'games', coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.position, g.created_at, g.id) FROM games g), '[]'::jsonb),
    'rounds', coalesce((SELECT jsonb_agg(to_jsonb(r) ORDER BY r.round_number, r.created_at, r.id) FROM rounds r), '[]'::jsonb),
    'answers', coalesce((SELECT jsonb_agg(to_jsonb(a) ORDER BY a.submitted_at, a.id) FROM public.game_answers a WHERE a.round_id IN (SELECT id FROM live)), '[]'::jsonb),
    'votes', coalesce((SELECT jsonb_agg(to_jsonb(v) ORDER BY v.created_at, v.id) FROM public.game_votes v WHERE v.round_id IN (SELECT id FROM live)), '[]'::jsonb))
  INTO v_data;

  v_version := md5(v_data::text);
  IF p_known IS NOT DISTINCT FROM v_version THEN
    RETURN jsonb_build_object('v', v_version);
  END IF;
  RETURN jsonb_build_object('v', v_version, 'data', v_data);
END;
$function$;

REVOKE ALL ON FUNCTION public.get_room_state(uuid, text) FROM PUBLIC, anon, service_role;
REVOKE ALL ON FUNCTION public.get_game_state(uuid, text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_room_state(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_game_state(uuid, text) TO authenticated;

-- 2. Signaux de salle et de discussion sur le canal de la partie ------------------------------

CREATE OR REPLACE FUNCTION public.broadcast_game_change_internal()
  RETURNS trigger
  LANGUAGE plpgsql
  SECURITY DEFINER
  SET search_path TO 'public'
  SET row_security TO 'off'
AS $function$
DECLARE
  v_row record;
  v_room_id uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN
    v_row := OLD;
  ELSE
    v_row := NEW;
  END IF;
  IF TG_TABLE_NAME = 'rooms' THEN
    v_room_id := v_row.id;
  ELSIF TG_TABLE_NAME IN ('room_members', 'room_messages') THEN
    -- Salle supprimée (cascade) : personne n'écoute plus.
    SELECT r.id INTO v_room_id FROM public.rooms r WHERE r.id = v_row.room_id;
  ELSIF TG_TABLE_NAME = 'game_sessions' THEN
    v_room_id := v_row.room_id;
  ELSIF TG_TABLE_NAME = 'game_session_games' THEN
    SELECT s.room_id INTO v_room_id FROM public.game_sessions s WHERE s.id = v_row.session_id;
  ELSIF TG_TABLE_NAME = 'game_rounds' THEN
    SELECT s.room_id INTO v_room_id
    FROM public.game_session_games g
    JOIN public.game_sessions s ON s.id = g.session_id
    WHERE g.id = v_row.session_game_id;
  ELSE
    SELECT s.room_id INTO v_room_id
    FROM public.game_rounds r
    JOIN public.game_session_games g ON g.id = r.session_game_id
    JOIN public.game_sessions s ON s.id = g.session_id
    WHERE r.id = v_row.round_id;
  END IF;
  IF v_room_id IS NOT NULL THEN
    PERFORM realtime.send(jsonb_build_object('table', TG_TABLE_NAME), 'change', 'pyjama-game:' || v_room_id::text, true);
  END IF;
  RETURN NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public.broadcast_game_change_internal() FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.rooms
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();
CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.room_members
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();
CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.room_messages
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();

COMMIT;
