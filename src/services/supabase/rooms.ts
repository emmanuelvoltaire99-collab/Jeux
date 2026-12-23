import type { RealtimeChannel } from '@supabase/supabase-js'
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

async function loadRoom(roomId: string): Promise<RoomSnapshot> {
  const supabase = getSupabaseClient()
  const [roomResult, memberResult] = await Promise.all([
    supabase
      .from('rooms')
      .select('id,host_id,name,visibility,status,max_players,game_ids,play_mode,is_adult,language,created_at,started_at,finished_at')
      .eq('id', roomId)
      .single(),
    supabase
      .from('room_members')
      .select('id,room_id,user_id,nickname,avatar_key,status,joined_at,last_seen_at')
      .eq('room_id', roomId)
      .eq('status', 'active')
      .order('joined_at'),
  ])

  if (roomResult.error) throw roomResult.error
  if (memberResult.error) throw memberResult.error
  const { data: userData, error: userError } = await supabase.auth.getUser()
  if (userError) throw userError
  if (!userData.user) throw new Error('Ta session invitée a expiré.')
  return {
    room: roomResult.data,
    members: memberResult.data,
    currentUserId: userData.user.id,
  }
}

export async function createRoom(
  input: CreateRoomInput,
): Promise<{ snapshot: RoomSnapshot; joinCode: string }> {
  await ensureAnonymousSession()
  const supabase = getSupabaseClient()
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
  const supabase = getSupabaseClient()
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
  const supabase = getSupabaseClient()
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
  const supabase = getSupabaseClient()
  const { data, error } = await supabase.rpc('list_public_rooms')
  if (error) throw error
  return data
}

/** Code d'invitation de la salle, lisible par ses membres (hôte et participants). */
export async function getRoomJoinCode(roomId: string): Promise<string | null> {
  await ensureAnonymousSession()
  const { data, error } = await getSupabaseClient().rpc('get_room_join_code', { p_room_id: roomId })
  if (error) throw error
  return data
}

export async function leaveRoom(roomId: string): Promise<void> {
  const supabase = getSupabaseClient()
  const { error } = await supabase.rpc('leave_room', { p_room_id: roomId })
  if (error) throw error
}

export async function refreshRoom(roomId: string): Promise<RoomSnapshot> {
  return loadRoom(roomId)
}

/** Recharge une salle mémorisée ; `null` si elle n'existe plus ou si le joueur n'en fait plus partie. */
export async function restoreRoom(roomId: string): Promise<RoomSnapshot | null> {
  const userId = await ensureAnonymousSession()
  const { data, error } = await getSupabaseClient()
    .from('room_members')
    .select('id')
    .eq('room_id', roomId)
    .eq('user_id', userId)
    .eq('status', 'active')
    .maybeSingle()
  if (error) throw error
  return data ? loadRoom(roomId) : null
}

export function subscribeToRoom(
  roomId: string,
  onChange: () => void,
  onError: (message: string) => void,
): () => void {
  const supabase = getSupabaseClient()
  const channel: RealtimeChannel = supabase
    .channel(`room:${roomId}`)
    .on(
      'postgres_changes',
      { event: '*', schema: 'public', table: 'rooms', filter: `id=eq.${roomId}` },
      onChange,
    )
    .on(
      'postgres_changes',
      {
        event: '*',
        schema: 'public',
        table: 'room_members',
        filter: `room_id=eq.${roomId}`,
      },
      onChange,
    )
    // Postgres n'est écouté qu'après ce message, parfois bien après SUBSCRIBED :
    // on recharge alors l'état pour rattraper les changements manqués.
    .on('system', {}, (message: { extension?: string, status?: string }) => {
      if (message.extension === 'postgres_changes' && message.status === 'ok') onChange()
    })
    .subscribe((status) => {
      if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT') {
        onError('Connexion instable : la partie se met à jour un peu moins vite.')
      }
    })

  return () => {
    void supabase.removeChannel(channel)
  }
}
