import { ensureAnonymousSession, getSupabaseClient } from './client'
import { sendOrQueue } from '../pendingActions'
import type {
  GameAnswerRow,
  GameContentRow,
  GameRoundRow,
  GameSessionGameRow,
  GameSessionRow,
  GameVoteRow,
  Json,
} from './database.types'

export type PublicGameRoundRow = Omit<GameRoundRow, 'secret_data'>

export interface GameSnapshot {
  session: GameSessionRow
  games: GameSessionGameRow[]
  rounds: PublicGameRoundRow[]
  answers: GameAnswerRow[]
  votes: GameVoteRow[]
}

/**
 * État de la partie en un seul appel (`get_game_state`, lu avec les droits du joueur). Avec
 * l'empreinte `known` de l'état déjà affiché, le serveur ne renvoie rien si rien n'a changé :
 * `snapshot` vaut alors `null`.
 */
export async function loadGameState(sessionId: string, known: string | null): Promise<{ version: string, snapshot: GameSnapshot | null }> {
  await ensureAnonymousSession()
  const { data, error } = await (await getSupabaseClient()).rpc('get_game_state', { p_session_id: sessionId, p_known: known ?? undefined })
  if (error) throw error
  const result = data as unknown as { v: string, data?: GameSnapshot }
  return { version: result.v, snapshot: result.data ?? null }
}

/** Réponse écrite ou choix. Sans réseau, elle est gardée et part au retour de la connexion. */
export async function submitAnswer(
  roundId: string,
  answerText: string | null = null,
  answerData: Json = {},
): Promise<void> {
  await sendOrQueue('answer', roundId, { answerText, answerData })
}

/** Vote. Sans réseau, il est gardé et part au retour de la connexion. */
export async function submitVote(roundId: string, targetMemberId: string): Promise<void> {
  await sendOrQueue('vote', roundId, { targetMemberId })
}

export async function lockRound(roundId: string): Promise<GameRoundRow> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('lock_round', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function revealRound(roundId: string): Promise<GameRoundRow> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('reveal_round', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function skipRound(roundId: string): Promise<GameRoundRow> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('skip_round', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function finishGame(sessionGameId: string): Promise<GameSessionGameRow> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('finish_game', { p_session_game_id: sessionGameId })
  if (error) throw error
  return data
}

export async function finishSession(sessionId: string): Promise<GameSessionRow> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('finish_session', { p_session_id: sessionId })
  if (error) throw error
  return data
}

export async function getRoundSecret(roundId: string): Promise<Json> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('get_round_secret', { p_round_id: roundId })
  if (error) throw error
  return data
}

export type RoundResultsData = {
  round: { secret_data: Json }
  answers: { member_id: string, nickname: string, answer_text: string | null, answer_data: Json }[]
  votes: { voter_member_id: string, voter_nickname: string, target_member_id: string, target_nickname: string }[]
}

export async function getRoundResults(roundId: string): Promise<RoundResultsData> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('get_round_results', { p_round_id: roundId })
  if (error) throw error
  return data as unknown as RoundResultsData
}

type RoundAction =
  | 'close_round'
  | 'spin_wheel'
  | 'pass_challenge'
  | 'pass_word'
  | 'pass_answer'
  | 'confirm_word_found'
  | 'reveal_word_hint'
  | 'play_clip'
  | 'sharpen_photo'

/** Actions de manche sans paramètre : le serveur vérifie le rôle de l'appelant. */
export async function runRoundAction(action: RoundAction, roundId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc(action, { p_round_id: roundId })
  if (error) throw error
}

export async function drawTruthOrDare(roundId: string, choice: 'truth' | 'dare'): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('draw_truth_or_dare', { p_round_id: roundId, p_choice: choice })
  if (error) throw error
}

/** Indice écrit par le présentateur ; refusé s'il contient le mot. */
export async function sendWordClue(roundId: string, text: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('send_word_clue', { p_round_id: roundId, p_text: text })
  if (error) throw error
}

/** Réponse écrite à une vérité ou à un défi, visible de tous dès l'envoi. */
export async function submitChallengeResponse(roundId: string, text: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('submit_challenge_response', { p_round_id: roundId, p_text: text })
  if (error) throw error
}

/** Crée la session et ses jeux ; l'hôte choisit ensuite le premier. */
export async function startSession(roomId: string, roundCount: number): Promise<string> {
  const { data, error } = await (await getSupabaseClient()).rpc('start_session', { p_room_id: roomId, p_round_count: roundCount })
  if (error) throw error
  return data
}

export async function startGame(sessionGameId: string, roundCount: number, settings: Json): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('start_game', {
    p_session_game_id: sessionGameId,
    p_round_count: roundCount,
    p_settings: settings,
  })
  if (error) throw error
}

/** Programme de la soirée : réservé à l'hôte, vérifié par le serveur. */
export async function addProgramGame(sessionId: string, gameId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('add_program_game', { p_session_id: sessionId, p_game_id: gameId })
  if (error) throw error
}

/** Nouvelle partie du même jeu ; l'ancienne reste dans l'historique. */
export async function replayGame(sessionGameId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('replay_game', { p_session_game_id: sessionGameId })
  if (error) throw error
}

/** Retire un jeu en attente ou abandonne la partie en cours. */
export async function cancelGame(sessionGameId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('cancel_game', { p_session_game_id: sessionGameId })
  if (error) throw error
}

export async function reorderProgram(sessionId: string, sessionGameIds: string[]): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('reorder_program', { p_session_id: sessionId, p_session_game_ids: sessionGameIds })
  if (error) throw error
}

export async function startNextRound(sessionGameId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('start_next_round', { p_session_game_id: sessionGameId })
  if (error) throw error
}

let clockOffset: Promise<number> | undefined

/** Écart en millisecondes entre l'horloge du serveur et celle de l'appareil. */
export function getClockOffset(): Promise<number> {
  clockOffset ??= measureClockOffset().catch((error: unknown) => {
    clockOffset = undefined
    throw error
  })
  return clockOffset
}

async function measureClockOffset(): Promise<number> {
  let best = { roundTrip: Infinity, offset: 0 }
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const sentAt = Date.now()
    const { data, error } = await (await getSupabaseClient()).rpc('server_now')
    if (error) throw error
    const roundTrip = Date.now() - sentAt
    if (roundTrip < best.roundTrip) best = { roundTrip, offset: Date.parse(data) - (sentAt + roundTrip / 2) }
  }
  return best.offset
}

export async function listCustomContent(roomId: string): Promise<GameContentRow[]> {
  const { data, error } = await (await getSupabaseClient())
    .from('game_content')
    .select('*')
    .eq('room_id', roomId)
    .order('created_at')
  if (error) throw error
  return data
}

export async function addCustomContent(
  roomId: string,
  content: { gameId: string, type: string, text: string, level: string | null },
): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('add_custom_content', {
    p_room_id: roomId,
    p_game_id: content.gameId,
    p_content_type: content.type,
    p_text: content.text,
    p_level: content.level,
  })
  if (error) throw error
}

export async function deleteCustomContent(contentId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('delete_custom_content', { p_content_id: contentId })
  if (error) throw error
}

export type ImpostorCard = { role: 'player' | 'impostor' | 'spectator', word?: string }

/** Carte de ce joueur : le mot, ou seulement son rôle d'imposteur. */
export async function getImpostorCard(roundId: string): Promise<ImpostorCard> {
  const { data, error } = await (await getSupabaseClient()).rpc('get_impostor_card', { p_round_id: roundId })
  if (error) throw error
  return data
}

export async function submitImpostorClue(roundId: string, text: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('submit_impostor_clue', { p_round_id: roundId, p_text: text })
  if (error) throw error
}

export async function voteImpostor(roundId: string, targetMemberId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('vote_impostor', { p_round_id: roundId, p_target_member_id: targetMemberId })
  if (error) throw error
}

export async function guessImpostorWord(roundId: string, text: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('guess_impostor_word', { p_round_id: roundId, p_text: text })
  if (error) throw error
}

/** Hôte : passe le tour d'un absent, ouvre ou clôt le vote, termine la dernière chance. */
/** Indices à voix haute : le joueur dont c'est le tour, ou l'hôte, note que l'indice a été dit. */
export async function markImpostorClueSpoken(roundId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('mark_impostor_clue_spoken', { p_round_id: roundId })
  if (error) throw error
}

/** Vote à main levée : l'hôte enregistre le joueur désigné par le groupe. */
export async function designateImpostorSuspect(roundId: string, memberId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('designate_impostor_suspect', { p_round_id: roundId, p_member_id: memberId })
  if (error) throw error
}

/** Dernière chance à l'oral : un autre joueur dit si l'imposteur a trouvé le mot. */
export async function judgeImpostorGuess(roundId: string, found: boolean): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('judge_impostor_guess', { p_round_id: roundId, p_found: found })
  if (error) throw error
}

export async function advanceImpostor(roundId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('advance_impostor', { p_round_id: roundId })
  if (error) throw error
}

/** Le joueur désigné envoie ses trois affirmations et l'indice (0 à 2) du mensonge. */
export async function submitTwoTruths(roundId: string, statements: string[], lie: number): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('submit_two_truths', { p_round_id: roundId, p_statements: statements, p_lie: lie })
  if (error) throw error
}

/** Vote secret pour l'affirmation qu'on croit fausse, modifiable jusqu'à la révélation. */
export async function voteTwoTruths(roundId: string, choice: number): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('vote_two_truths', { p_round_id: roundId, p_choice: choice })
  if (error) throw error
}

export async function passTwoTruths(roundId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('pass_two_truths', { p_round_id: roundId })
  if (error) throw error
}

/** Hôte : révèle sans attendre les derniers votes. */
export async function revealTwoTruths(roundId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('reveal_two_truths', { p_round_id: roundId })
  if (error) throw error
}

export type WerewolfRole = 'werewolf' | 'seer' | 'witch' | 'villager'

/** Carte de ce joueur au Loup : son rôle et ce que son rôle lui apprend. */
export type WerewolfCard =
  | { role: 'spectator' }
  | {
    role: WerewolfRole
    alive: boolean
    my_vote?: string | null
    wolves?: string[]
    wolf_votes?: Record<string, string> | null
    victim?: string | null
    seer_log?: { target: string, role: WerewolfRole, day: number }[]
    done?: boolean
    potions?: { heal: boolean, poison: boolean }
    victim_locked?: boolean
  }

export async function getWerewolfCard(roundId: string): Promise<WerewolfCard> {
  const { data, error } = await (await getSupabaseClient()).rpc('get_werewolf_card', { p_round_id: roundId })
  if (error) throw error
  return data as WerewolfCard
}

export async function werewolfWolfVote(roundId: string, targetId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('werewolf_wolf_vote', { p_round_id: roundId, p_target_member_id: targetId })
  if (error) throw error
}

export async function werewolfSeerLook(roundId: string, targetId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('werewolf_seer_look', { p_round_id: roundId, p_target_member_id: targetId })
  if (error) throw error
}

/** Sorcière : sauver la victime, empoisonner un joueur (ou `null`), ou ne rien faire. */
export async function werewolfWitchAct(roundId: string, heal: boolean, poisonId: string | null): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('werewolf_witch_act', { p_round_id: roundId, p_heal: heal, p_poison_member_id: poisonId })
  if (error) throw error
}

export async function werewolfDayVote(roundId: string, targetId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('werewolf_day_vote', { p_round_id: roundId, p_target_member_id: targetId })
  if (error) throw error
}

/** Hôte : lever le jour, ouvrir ou clore le vote. */
export async function advanceWerewolf(roundId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('advance_werewolf', { p_round_id: roundId })
  if (error) throw error
}

/** Présentiel : l'hôte (ou le présentateur) note qui a trouvé à voix haute. */
export async function markFoundAloud(roundId: string, memberId: string, found: boolean): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('mark_found_aloud', { p_round_id: roundId, p_member_id: memberId, p_found: found })
  if (error) throw error
}

/** Présentiel : les mains levées pour un joueur, enregistrées par l'hôte. */
export async function recordHandVotes(roundId: string, targetId: string, voterIds: string[]): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('record_hand_votes', { p_round_id: roundId, p_target_member_id: targetId, p_voter_ids: voterIds })
  if (error) throw error
}

export type DlmColor = 'lavender' | 'rose' | 'neutral' | 'danger'

/** DANS LE MILLE : la grille secrète, pour les maîtres du jeu (pour tous à la fin). */
export async function getDlmKey(roundId: string): Promise<DlmColor[]> {
  const { data, error } = await (await getSupabaseClient()).rpc('get_dlm_key', { p_round_id: roundId })
  if (error) throw error
  return Array.isArray(data) ? data.filter((color): color is DlmColor => typeof color === 'string') : []
}

export async function giveDlmClue(roundId: string, word: string | null, count: number): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('give_dlm_clue', { p_round_id: roundId, p_word: word, p_number: count })
  if (error) throw error
}

export async function pickDlmCard(roundId: string, index: number): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('pick_dlm_card', { p_round_id: roundId, p_index: index })
  if (error) throw error
}

export async function endDlmTurn(roundId: string): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('end_dlm_turn', { p_round_id: roundId })
  if (error) throw error
}
