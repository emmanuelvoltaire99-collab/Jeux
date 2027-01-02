import { ensureAnonymousSession, getSupabaseClient } from './client'
import type { RoomMemberRow, RoomRow } from './database.types'

export interface RoomSnapshot {
  room: RoomRow
  members: RoomMemberRow[]
  currentUserId: string
}

export interface CreateRoomInput {
  name: string
  visibility: 'private' | 'public'
  maxPlayers: number
  gameIds: string[]
  nickname: string
  playMode: RoomRow['play_mode']
  isAdult: boolean
  language: RoomRow['language']
}

export interface PublicRoom {
  id: string
  name: string
  max_players: number
  member_count: number
  host_nickname: string
  created_at: string
  play_mode: RoomRow['play_mode']
  is_adult: boolean
  language: RoomRow['language']
  /** waiting : salle d'attente ; sinon la partie est lancée et l'arrivant joue à la manche suivante. */
  status: RoomRow['status']
}

/** Vrai si la salle attend une confirmation de majorité (voir join_room_internal). */
export function isAdultConfirmationError(error: unknown): boolean {
  return typeof error === 'object' && error !== null && 'code' in error && error.code === 'PJ018'
}

export interface RoomState {
  version: string
  /** `null` : rien n'a changé depuis l'empreinte connue. */
  data: { snapshot: RoomSnapshot, sessionId: string | null } | null
}

/**
 * Salle, membres actifs et partie en cours en un seul appel (`get_room_state`, lu avec les droits
 * du joueur). Avec l'empreinte `known` de l'état déjà affiché, le serveur ne renvoie que
 * l'empreinte si rien n'a changé. L'identifiant du joueur vient de la session locale.
 */
export async function loadRoomState(roomId: string, known: string | null = null): Promise<RoomState> {
  const userId = await ensureAnonymousSession()
  const { data, error } = await (await getSupabaseClient()).rpc('get_room_state', { p_room_id: roomId, p_known: known ?? undefined })
  if (error) throw error
  const result = data as unknown as { v: string, data?: { room: RoomRow, members: RoomMemberRow[], session_id: string | null } }
  if (!result.data) return { version: result.v, data: null }
  return {
    version: result.v,
    data: {
      snapshot: { room: result.data.room, members: result.data.members, currentUserId: userId },
      sessionId: result.data.session_id,
    },
  }
}

async function loadRoom(roomId: string): Promise<RoomSnapshot> {
  const state = await loadRoomState(roomId)
  if (!state.data) throw new Error('Cette salle n’existe plus ou tu n’en fais plus partie.')
  return state.data.snapshot
}

export async function createRoom(
  input: CreateRoomInput,
): Promise<{ snapshot: RoomSnapshot; joinCode: string }> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('create_room', {
    p_name: input.name.trim(),
    p_visibility: input.visibility,
    p_max_players: input.maxPlayers,
    p_game_ids: input.gameIds,
    p_nickname: input.nickname.trim(),
    p_avatar_key: 'moon',
    p_play_mode: input.playMode,
    p_is_adult: input.isAdult,
    p_language: input.language,
  })

  if (error) throw error
  const created = data[0]
  if (!created) throw new Error('Supabase n’a pas renvoyé le code de la nouvelle salle.')

  return {
    snapshot: await loadRoom(created.room_id),
    joinCode: created.join_code,
  }
}

export async function joinRoomByCode(
  code: string,
  nickname: string,
  isAdultConfirmed: boolean,
): Promise<RoomSnapshot> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data: roomId, error } = await supabase.rpc('join_room_by_code', {
    p_code: code.trim().toUpperCase(),
    p_nickname: nickname.trim(),
    p_avatar_key: 'moon',
    p_adult_confirmed: isAdultConfirmed,
  })

  if (error) throw error
  if (!roomId) {
    throw new Error('Ce code ne correspond à aucune salle. Vérifie-le et réessaie.')
  }
  return loadRoom(roomId)
}

export async function joinPublicRoom(
  roomId: string,
  nickname: string,
  isAdultConfirmed: boolean,
): Promise<RoomSnapshot> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data: joinedRoomId, error } = await supabase.rpc('join_public_room', {
    p_room_id: roomId,
    p_nickname: nickname.trim(),
    p_avatar_key: 'moon',
    p_adult_confirmed: isAdultConfirmed,
  })

  if (error) throw error
  return loadRoom(joinedRoomId)
}

export async function listPublicRooms(): Promise<PublicRoom[]> {
  await ensureAnonymousSession()
  const supabase = await getSupabaseClient()
  const { data, error } = await supabase.rpc('list_public_rooms')
  if (error) throw error
  return data
}

/** Code d'invitation de la salle, lisible par ses membres (hôte et participants). */
export async function getRoomJoinCode(roomId: string): Promise<string | null> {
  await ensureAnonymousSession()
  const { data, error } = await (await getSupabaseClient()).rpc('get_room_join_code', { p_room_id: roomId })
  if (error) throw error
  return data
}

export async function leaveRoom(roomId: string): Promise<void> {
  const supabase = await getSupabaseClient()
  const { error } = await supabase.rpc('leave_room', { p_room_id: roomId })
  if (error) throw error
}

/**
 * Recharge une salle mémorisée ; `null` si elle n'existe plus ou si le joueur n'en fait plus partie.
 * Une coupure réseau lève une erreur : l'appelant peut alors afficher l'état gardé sur le téléphone.
 */
export async function restoreRoom(roomId: string): Promise<RoomState | null> {
  try {
    const state = await loadRoomState(roomId)
    const userId = state.data?.snapshot.currentUserId
    return state.data?.snapshot.members.some((member) => member.user_id === userId) ? state : null
  } catch (error: unknown) {
    const message = typeof error === 'object' && error !== null && 'message' in error ? String(error.message) : ''
    if (message.includes('n’existe plus')) return null
    throw error
  }
}
