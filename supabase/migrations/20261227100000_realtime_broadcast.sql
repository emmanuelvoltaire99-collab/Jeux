-- Lot 6 : temps réel des parties par diffusion (Broadcast) au lieu de Postgres Changes.
--
-- Mesure locale à 30 joueurs : avec Postgres Changes, chaque changement est relu pour chaque abonné
-- (vérification RLS par joueur), un cœur de la base reste à 100 % et une révélation arrive 7 à 11 s
-- après coup. Ici, chaque changement d'une partie envoie un seul message, sans contenu, sur un canal
-- privé de la salle ; le serveur Realtime le relaie aux membres, qui relisent l'état par les accès
-- habituels (RLS et RPC inchangés). Aucune donnée de partie ne transite par ce canal.
--
-- Les tables restent publiées : un onglet resté sur l'ancienne version continue de fonctionner.

BEGIN;

-- Signal envoyé après tout changement d'une table de partie. Il ne porte que le nom de la table.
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

  IF TG_TABLE_NAME = 'game_sessions' THEN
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

  -- Suppression en cascade : la salle n'existe plus, personne n'écoute.
  IF v_room_id IS NOT NULL THEN
    PERFORM realtime.send(jsonb_build_object('table', TG_TABLE_NAME), 'change', 'pyjama-game:' || v_room_id::text, true);
  END IF;
  RETURN NULL;
END;
$function$;

REVOKE ALL ON FUNCTION public.broadcast_game_change_internal() FROM PUBLIC, anon, authenticated, service_role;

CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.game_sessions
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();
CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.game_session_games
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();
CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.game_rounds
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();
CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.game_answers
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();
CREATE TRIGGER broadcast_game_change AFTER INSERT OR UPDATE OR DELETE ON public.game_votes
  FOR EACH ROW EXECUTE FUNCTION public.broadcast_game_change_internal();

-- Qui peut écouter un canal « pyjama-game:<salle> » : un membre actif de cette salle.
CREATE OR REPLACE FUNCTION public.can_receive_room_broadcast(p_topic text)
  RETURNS boolean
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public'
  SET row_security TO 'off'
AS $function$
BEGIN
  IF p_topic IS NULL OR p_topic !~ '^pyjama-game:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    RETURN false;
  END IF;
  RETURN EXISTS (
    SELECT 1 FROM public.room_members
    WHERE room_id = substr(p_topic, 13)::uuid
      AND user_id = auth.uid()
      AND status = 'active'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.can_receive_room_broadcast(text) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.can_receive_room_broadcast(text) TO authenticated;

-- Lecture seulement : aucun joueur ne peut émettre sur ces canaux (pas de politique INSERT).
CREATE POLICY "Membres : signaux de la partie"
  ON realtime.messages
  FOR SELECT
  TO authenticated
  USING (
    realtime.messages.extension = 'broadcast'
    AND public.can_receive_room_broadcast(realtime.topic())
  );

COMMIT;
