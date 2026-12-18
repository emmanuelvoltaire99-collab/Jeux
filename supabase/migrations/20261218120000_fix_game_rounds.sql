-- PYJAMA PARTY
-- Corrige l'envoi des réponses et complète les mécaniques de manche.
-- Dépend de 20261205120000_game_room_realtime_rls.sql.

BEGIN;

-- 1. submit_answer lisait r.room_id, colonne absente de public.rooms :
--    chaque réponse échouait. La salle vient désormais de game_sessions.
--    La session et le jeu doivent être actifs, et seul le joueur désigné
--    répond dans « Action ou Vérité ».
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
  v_session_status text;
  v_game_status text;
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

  SELECT s.room_id, sg.game_id, gr.current_player_id, gr.status, s.status, sg.status
  INTO v_room_id, v_game_id, v_current_player_id, v_round_status, v_session_status, v_game_status
  FROM public.game_rounds gr
  JOIN public.game_session_games sg ON sg.id = gr.session_game_id
  JOIN public.game_sessions s ON s.id = sg.session_id
  WHERE gr.id = p_round_id
  FOR UPDATE OF gr;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Manche introuvable.';
  END IF;

  IF v_round_status <> 'active'
     OR v_session_status <> 'active'
     OR v_game_status <> 'active' THEN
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

  IF v_game_id = 'truth-or-dare'
     AND v_current_player_id IS DISTINCT FROM v_member_id THEN
    RAISE EXCEPTION 'Seul le joueur désigné peut choisir.';
  END IF;

  INSERT INTO public.game_answers (
    round_id, member_id, answer_text, answer_data, submitted_at, updated_at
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

-- 2. Le secret d'une manche n'est lisible que par le joueur désigné.
CREATE FUNCTION public.get_round_secret (
  p_round_id uuid
)
  RETURNS jsonb
  LANGUAGE plpgsql
  STABLE
  SECURITY DEFINER
  SET search_path TO 'public', 'auth'
  AS $function$
DECLARE
  v_secret jsonb;
BEGIN
  SELECT gr.secret_data
  INTO v_secret
  FROM public.game_rounds gr
  JOIN public.room_members rm ON rm.id = gr.current_player_id
  WHERE gr.id = p_round_id
    AND rm.user_id = auth.uid()
    AND rm.status = 'active';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Ce contenu est réservé au joueur désigné.';
  END IF;

  RETURN v_secret;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_round_secret(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.get_round_secret(uuid) TO authenticated;

-- 3. Tirage de la roue côté serveur, une seule fois par manche.
CREATE FUNCTION public.spin_wheel (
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
  v_host_id uuid;
  v_game_id text;
  v_session_status text;
  v_round public.game_rounds%ROWTYPE;
  v_options jsonb;
  v_result jsonb;
BEGIN
  SELECT * INTO v_round
  FROM public.game_rounds
  WHERE id = p_round_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Manche introuvable.';
  END IF;

  SELECT s.room_id, r.host_id, sg.game_id, s.status
  INTO v_room_id, v_host_id, v_game_id, v_session_status
  FROM public.game_session_games sg
  JOIN public.game_sessions s ON s.id = sg.session_id
  JOIN public.rooms r ON r.id = s.room_id
  WHERE sg.id = v_round.session_game_id;

  IF NOT EXISTS (
    SELECT 1
    FROM public.room_members
    WHERE room_id = v_room_id
      AND user_id = v_user_id
      AND status = 'active'
      AND (id = v_round.current_player_id OR user_id = v_host_id)
  ) THEN
    RAISE EXCEPTION 'Seul le joueur désigné ou l’hôte peut lancer la roue.';
  END IF;

  IF v_game_id <> 'lucky-wheel' THEN
    RAISE EXCEPTION 'Ce jeu n’utilise pas la roue.';
  END IF;

  IF v_round.status <> 'active' OR v_session_status <> 'active' THEN
    RAISE EXCEPTION 'Cette manche n’est plus active.';
  END IF;

  IF v_round.round_data ? 'result' THEN
    RAISE EXCEPTION 'La roue a déjà été lancée.';
  END IF;

  v_options := v_round.round_data -> 'options';
  IF v_options IS NULL
     OR jsonb_typeof(v_options) <> 'array'
     OR jsonb_array_length(v_options) = 0 THEN
    RAISE EXCEPTION 'La roue ne contient aucun défi.';
  END IF;

  v_result := v_options -> floor(random() * jsonb_array_length(v_options))::integer;

  UPDATE public.game_rounds
  SET round_data = round_data || jsonb_build_object('result', v_result)
  WHERE id = p_round_id;

  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.spin_wheel(uuid) FROM PUBLIC, anon, service_role;
GRANT EXECUTE ON FUNCTION public.spin_wheel(uuid) TO authenticated;

-- 4. Chacun peut relire sa propre réponse et son propre vote avant la révélation.
CREATE POLICY "Players can read their own answers"
ON public.game_answers
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.room_members rm
    WHERE rm.id = game_answers.member_id
      AND rm.user_id = (SELECT auth.uid())
  )
);

CREATE POLICY "Players can read their own votes"
ON public.game_votes
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.room_members rm
    WHERE rm.id = game_votes.voter_member_id
      AND rm.user_id = (SELECT auth.uid())
  )
);

COMMIT;
