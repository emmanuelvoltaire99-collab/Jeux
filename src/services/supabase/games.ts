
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

export interface GameSnapshot {
  session: GameSessionRow
  games: GameSessionGameRow[]
  rounds: GameRoundRow[]
  answers: GameAnswerRow[]
  votes: GameVoteRow[]
}

export async function loadGameSnapshot(sessionId: string): Promise<GameSnapshot> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()

  const [sessionResult, gamesResult] = await Promise.all([
    supabase.from('game_sessions').select('*').eq('id', sessionId).single(),
    supabase.from('game_session_games').select('*').eq('session_id', sessionId).order('created_at'),
  ])

  if (sessionResult.error) throw sessionResult.error
  if (gamesResult.error) throw gamesResult.error

  const gameIds = gamesResult.data.map((game) => game.id)
  if (gameIds.length === 0) {
    return { session: sessionResult.data, games: [], rounds: [], answers: [], votes: [] }
  }

  const [roundsResult, answersResult, votesResult] = await Promise.all([
    supabase.from('game_rounds').select('*').in('session_game_id', gameIds).order('round_number'),
    supabase.from('game_answers').select('*'),
    supabase.from('game_votes').select('*'),
  ])

  if (roundsResult.error) throw roundsResult.error
  if (answersResult.error) throw answersResult.error
  if (votesResult.error) throw votesResult.error

  const roundIds = roundsResult.data.map((round) => round.id)
  const answers = roundIds.length
    ? answersResult.data.filter((answer) => roundIds.includes(answer.round_id))
    : []
  const votes = roundIds.length
    ? votesResult.data.filter((vote) => roundIds.includes(vote.round_id))
    : []

  return {
    session: sessionResult.data,
    games: gamesResult.data,
    rounds: roundsResult.data,
    answers,
    votes,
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

export async function getRoundResults(roundId: string): Promise<Json> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('get_round_results', { p_round_id: roundId })
  if (error) throw error
  return data
}
