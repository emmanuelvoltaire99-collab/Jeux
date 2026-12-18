import type { RealtimeChannel } from '@supabase/supabase-js'
import { ensureAnonymousSession, getSupabaseClient } from './client'
import type {
  GameAnswerRow,
  GameRoundRow,
  GameSessionGameRow,
  GameSessionRow,
  GameVoteRow,
  Json,
} from './database.types'

export async function configureSessionGames(
  sessionId: string,
  gameIds: string[],
  roundCount = 3,
): Promise<GameSessionGameRow[]> {
  await ensureAnonymousSession()

  const supabase = getSupabaseClient()

  const { data, error } = await supabase.rpc('configure_session_games', {
    p_session_id: sessionId,
    p_game_ids: gameIds,
    p_round_count: roundCount,
  })

  if (error) throw error

  return data
}

export async function selectNextGame(
  sessionId: string,
  sessionGameId: string,
): Promise<GameSessionGameRow> {
  await ensureAnonymousSession()

  const supabase = getSupabaseClient()

  const { data, error } = await supabase.rpc('select_next_game', {
    p_session_id: sessionId,
    p_session_game_id: sessionGameId,
  })

  if (error) throw error

  return data
}

export type PublicGameRoundRow = Omit<GameRoundRow, 'secret_data'>

export interface GameSnapshot {
  session: GameSessionRow
  games: GameSessionGameRow[]
  rounds: PublicGameRoundRow[]
  answers: GameAnswerRow[]
  votes: GameVoteRow[]
}

export async function getActiveSessionId(roomId: string): Promise<string | null> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase
    .from('game_sessions')
    .select('id')
    .eq('room_id', roomId)
    .eq('status', 'active')
    .order('created_at', { ascending: false })
    .limit(1)
    .maybeSingle()

  if (error) throw error
  return data?.id ?? null
}

export async function loadGameSnapshot(sessionId: string): Promise<GameSnapshot> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()

  const [sessionResult, gamesResult] = await Promise.all([
    supabase.from('game_sessions').select('*').eq('id', sessionId).single(),
    supabase.from('game_session_games').select('*').eq('session_id', sessionId).order('created_at').order('id'),
  ])

  if (sessionResult.error) throw sessionResult.error
  if (gamesResult.error) throw gamesResult.error

  const gameIds = gamesResult.data.map((game) => game.id)
  if (gameIds.length === 0) {
    return { session: sessionResult.data, games: [], rounds: [], answers: [], votes: [] }
  }

  const roundsResult = await supabase
    .from('game_rounds')
    .select('id,session_game_id,round_number,status,current_player_id,content_id,round_data,started_at,locked_at,revealed_at,finished_at,created_at')
    .in('session_game_id', gameIds)
    .order('round_number')
  if (roundsResult.error) throw roundsResult.error

  const roundIds = roundsResult.data.map((round) => round.id)
  if (roundIds.length === 0) {
    return { session: sessionResult.data, games: gamesResult.data, rounds: [], answers: [], votes: [] }
  }

  const [answersResult, votesResult] = await Promise.all([
    supabase.from('game_answers').select('*').in('round_id', roundIds),
    supabase.from('game_votes').select('*').in('round_id', roundIds),
  ])
  if (answersResult.error) throw answersResult.error
  if (votesResult.error) throw votesResult.error

  return {
    session: sessionResult.data,
    games: gamesResult.data,
    rounds: roundsResult.data,
    answers: answersResult.data,
    votes: votesResult.data,
  }
}

export function subscribeToGameRoom(
  sessionId: string,
  onChange: () => void,
  onError: (message: string) => void,
): () => void {
  const supabase = getSupabaseClient()
  const channel: RealtimeChannel = supabase
    .channel(`game-room:${sessionId}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'game_sessions', filter: `id=eq.${sessionId}` }, onChange)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'game_session_games', filter: `session_id=eq.${sessionId}` }, onChange)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'game_rounds' }, onChange)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'game_answers' }, onChange)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'game_votes' }, onChange)
    // Postgres n'est écouté qu'après ce message, parfois bien après SUBSCRIBED :
    // on recharge alors l'état pour rattraper les changements manqués.
    .on('system', {}, (message: { extension?: string, status?: string }) => {
      if (message.extension === 'postgres_changes' && message.status === 'ok') onChange()
    })
    .subscribe((status, error) => {
      if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
        onError(error?.message ?? 'La connexion temps réel à la partie a été interrompue.')
      }
    })

  return () => {
    void supabase.removeChannel(channel)
  }
}

export async function startRound(
  sessionGameId: string,
  options: {
    currentPlayerId?: string | null
    contentId?: string | null
    roundData?: Json
    secretData?: Json
  } = {},
): Promise<GameRoundRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('start_round', {
    p_session_game_id: sessionGameId,
    p_current_player_id: options.currentPlayerId ?? null,
    p_content_id: options.contentId ?? null,
    p_round_data: options.roundData ?? {},
    p_secret_data: options.secretData ?? {},
  })
  if (error) throw error
  return data
}

export async function submitAnswer(
  roundId: string,
  answerText: string | null = null,
  answerData: Json = {},
): Promise<GameAnswerRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('submit_answer', {
    p_round_id: roundId,
    p_answer_text: answerText,
    p_answer_data: answerData,
  })
  if (error) throw error
  return data
}

export async function submitVote(roundId: string, targetMemberId: string): Promise<GameVoteRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('submit_vote', {
    p_round_id: roundId,
    p_target_member_id: targetMemberId,
  })
  if (error) throw error
  return data
}

export async function lockRound(roundId: string): Promise<GameRoundRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('lock_round', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function revealRound(roundId: string): Promise<GameRoundRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('reveal_round', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function skipRound(roundId: string): Promise<GameRoundRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('skip_round', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function finishGame(sessionGameId: string): Promise<GameSessionGameRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('finish_game', { p_session_game_id: sessionGameId })
  if (error) throw error
  return data
}

export async function finishSession(sessionId: string): Promise<GameSessionRow> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('finish_session', { p_session_id: sessionId })
  if (error) throw error
  return data
}

export async function spinWheel(roundId: string): Promise<Json> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('spin_wheel', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function getRoundSecret(roundId: string): Promise<Json> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('get_round_secret', { p_round_id: roundId })
  if (error) throw error
  return data
}

export type RoundResultsData = {
  round: { secret_data: Json }
  answers: { member_id: string, nickname: string, answer_text: string | null, answer_data: Json }[]
  votes: { voter_member_id: string, target_member_id: string, target_nickname: string }[]
}

export async function getRoundResults(roundId: string): Promise<RoundResultsData> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('get_round_results', { p_round_id: roundId })
  if (error) throw error
  return data as unknown as RoundResultsData
}
