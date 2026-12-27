import { deleteLocal, readLocal, writeLocal } from './localStore'
import type { RoomSnapshot } from './supabase/rooms'
import type { GameSnapshot } from './supabase/games'

/**
 * Dernier état de la salle et de la partie vu par ce joueur, gardé sur le téléphone pour réafficher
 * l'écran après un rechargement sans réseau. Uniquement ce que le serveur a déjà montré à ce joueur
 * (RLS) : jamais de rôle secret, de clé ni de réponse cachée. Ce n'est qu'un affichage : toute
 * action repasse par le serveur, qui seul valide.
 */
interface OfflineRoom {
  room: RoomSnapshot
  sessionId: string | null
  savedAt: number
}

/** Identifiant du joueur lu dans la session enregistrée, sans réseau. */
function storedUserId(): string | null {
  try {
    for (let index = 0; index < localStorage.length; index += 1) {
      const key = localStorage.key(index)
      if (!key?.startsWith('sb-') || !key.endsWith('-auth-token')) continue
      const session = JSON.parse(localStorage.getItem(key) ?? 'null') as { user?: { id?: string } } | null
      if (session?.user?.id) return session.user.id
    }
  } catch {
    // Stockage illisible : pas d'état hors ligne.
  }
  return null
}

const roomKey = (userId: string, roomId: string) => `${userId}:room:${roomId}`
const gameKey = (userId: string, sessionId: string) => `${userId}:game:${sessionId}`

export async function keepRoomOffline(room: RoomSnapshot, sessionId: string | null) {
  const value: OfflineRoom = { room, sessionId, savedAt: Date.now() }
  await writeLocal('state', roomKey(room.currentUserId, room.room.id), value)
}

export async function keepGameOffline(userId: string, game: GameSnapshot) {
  await writeLocal('state', gameKey(userId, game.session.id), game)
}

/** État gardé pour cette salle, s'il appartient au joueur de cette session. */
export async function readRoomOffline(roomId: string): Promise<{ room: RoomSnapshot, sessionId: string | null, game: GameSnapshot | null } | null> {
  const userId = storedUserId()
  if (!userId) return null
  const saved = await readLocal<OfflineRoom>('state', roomKey(userId, roomId))
  if (!saved || saved.room.currentUserId !== userId) return null
  const game = saved.sessionId ? await readLocal<GameSnapshot>('state', gameKey(userId, saved.sessionId)) ?? null : null
  return { room: saved.room, sessionId: saved.sessionId, game }
}

export async function forgetRoomOffline(roomId: string, sessionId: string | null) {
  const userId = storedUserId()
  if (!userId) return
  await deleteLocal('state', roomKey(userId, roomId))
  if (sessionId) await deleteLocal('state', gameKey(userId, sessionId))
}
