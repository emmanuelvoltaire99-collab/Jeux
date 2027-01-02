import { getSupabaseClient } from './client'

/** Où la mission a été réussie. */
export type KillerChannel = 'in_person' | 'online'

/** Comment la mission a été réussie, raconté par le tueur. */
export type KillerStory = { how: string | null, channel: KillerChannel | null }

export type KillerClaim = { id: string, status: 'pending' | 'disputed' } & KillerStory

/** Carte de ce joueur. Sa cible et sa mission ne sont jamais lisibles par les autres. */
export type KillerCard =
  | { role: 'alive', target_member_id: string | null, mission: string, changes_left: number, my_claim: KillerClaim | null, claim_against_me: (KillerClaim & { killer_member_id: string, mission: string }) | null }
  | { role: 'eliminated', reason: 'killed' | 'quit' | 'left' }
  | { role: 'spectator' }
  | { role: 'ended' }

/** Demande que l'hôte doit trancher : contestée, ou sans réponse depuis 5 minutes. */
export type KillerReview = {
  id: string
  status: 'pending' | 'disputed'
  killer_member_id: string
  victim_member_id: string
  mission: string
  created_at: string
} & KillerStory

export type KillerResults = {
  winner: string | null
  ended: 'winner' | 'stopped' | null
  kills: ({ killer_member_id: string, victim_member_id: string, mission: string, at: string } & KillerStory)[]
  survivors: { member_id: string, target_member_id: string | null, mission: string }[]
}

type GameFunction = 'get_my_killer_card' | 'cancel_killer_claim' | 'change_killer_mission'
  | 'quit_killer' | 'stop_killer' | 'get_killer_admin' | 'get_killer_results'

async function callGame(name: GameFunction, gameId: string): Promise<unknown> {
  const { data, error } = await (await getSupabaseClient()).rpc(name, { p_session_game_id: gameId })
  if (error) throw error
  return data
}

async function callClaim(name: 'answer_killer_claim' | 'resolve_killer_claim', claimId: string, accept: boolean): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc(name, { p_claim_id: claimId, p_accept: accept })
  if (error) throw error
}

export const getKillerCard = async (gameId: string) => await callGame('get_my_killer_card', gameId) as KillerCard
export const getKillerReviews = async (gameId: string) => await callGame('get_killer_admin', gameId) as KillerReview[]
export const getKillerResults = async (gameId: string) => await callGame('get_killer_results', gameId) as KillerResults
/** Réclame l'élimination de sa cible en racontant comment, et où, la mission a été réussie. */
export async function claimKillerKill(gameId: string, how: string, channel: KillerChannel): Promise<void> {
  const { error } = await (await getSupabaseClient()).rpc('claim_killer_kill', { p_session_game_id: gameId, p_how: how, p_channel: channel })
  if (error) throw error
}
export const cancelKillerClaim = (gameId: string) => callGame('cancel_killer_claim', gameId)
export const changeKillerMission = (gameId: string) => callGame('change_killer_mission', gameId)
export const quitKiller = (gameId: string) => callGame('quit_killer', gameId)
export const stopKiller = (gameId: string) => callGame('stop_killer', gameId)
/** La cible confirme (`true`) ou conteste. */
export const answerKillerClaim = (claimId: string, accept: boolean) => callClaim('answer_killer_claim', claimId, accept)
/** L'hôte valide (`true`) ou rejette. */
export const resolveKillerClaim = (claimId: string, accept: boolean) => callClaim('resolve_killer_claim', claimId, accept)
