
-- PYJAMA PARTY
-- Lobby / Game Room architecture
-- Secure read access and Realtime publication.
-- Existing tables and RPC bodies are not modified.

BEGIN;

-- 1. Read permissions for game session data.
GRANT SELECT ON TABLE public.game_sessions TO authenticated;
GRANT SELECT ON TABLE public.game_session_games TO authenticated;

-- 2. Game rounds: grant access only to non-secret columns.
-- secret_data is deliberately excluded.
GRANT SELECT (
  id,
  session_game_id,
  round_number,
  status,
  current_player_id,
  content_id,
  round_data,
  started_at,
  locked_at,
  revealed_at,
  finished_at,
  created_at
)
ON TABLE public.game_rounds
TO authenticated;

-- 3. Answers and votes can only be read after round reveal.
GRANT SELECT ON TABLE public.game_answers TO authenticated;
GRANT SELECT ON TABLE public.game_votes TO authenticated;

-- 4. Approved game content can be read by authorized members.
GRANT SELECT ON TABLE public.game_content TO authenticated;

-- 5. Game session policies.
CREATE POLICY "Room members can read active game sessions"
ON public.game_sessions
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.rooms r
    WHERE r.id = game_sessions.room_id
      AND public.is_active_room_member(r.id)
  )
);

CREATE POLICY "Room members can read configured games"
ON public.game_session_games
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.game_sessions gs
    JOIN public.rooms r ON r.id = gs.room_id
    WHERE gs.id = game_session_games.session_id
      AND public.is_active_room_member(r.id)
  )
);

-- 6. Round state policy.
CREATE POLICY "Room members can read non-secret round state"
ON public.game_rounds
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.game_session_games sg
    JOIN public.game_sessions gs ON gs.id = sg.session_id
    JOIN public.rooms r ON r.id = gs.room_id
    WHERE sg.id = game_rounds.session_game_id
      AND public.is_active_room_member(r.id)
  )
);

-- 7. Answers become readable only after reveal.
CREATE POLICY "Room members can read answers after reveal"
ON public.game_answers
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.game_rounds gr
    JOIN public.game_session_games sg ON sg.id = gr.session_game_id
    JOIN public.game_sessions gs ON gs.id = sg.session_id
    JOIN public.rooms r ON r.id = gs.room_id
    WHERE gr.id = game_answers.round_id
      AND gr.status = 'revealed'
      AND public.is_active_room_member(r.id)
  )
);

-- 8. Votes become readable only after reveal.
CREATE POLICY "Room members can read votes after reveal"
ON public.game_votes
FOR SELECT
TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.game_rounds gr
    JOIN public.game_session_games sg ON sg.id = gr.session_game_id
    JOIN public.game_sessions gs ON gs.id = sg.session_id
    JOIN public.rooms r ON r.id = gs.room_id
    WHERE gr.id = game_votes.round_id
      AND gr.status = 'revealed'
      AND public.is_active_room_member(r.id)
  )
);

-- 9. Approved game content policy.
CREATE POLICY "Room members can read approved game content"
ON public.game_content
FOR SELECT
TO authenticated
USING (
  approval_status = 'approved'
  AND is_active = true
  AND (
    source = 'built_in'
    OR (
      source = 'custom'
      AND room_id IS NOT NULL
      AND public.is_active_room_member(room_id)
    )
  )
);

-- 10. Add game tables to Realtime publication.
ALTER PUBLICATION supabase_realtime ADD TABLE public.game_sessions;
ALTER PUBLICATION supabase_realtime ADD TABLE public.game_session_games;
ALTER PUBLICATION supabase_realtime ADD TABLE public.game_rounds;
ALTER PUBLICATION supabase_realtime ADD TABLE public.game_answers;
ALTER PUBLICATION supabase_realtime ADD TABLE public.game_votes;

COMMIT;
