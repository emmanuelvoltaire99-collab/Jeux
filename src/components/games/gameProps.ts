import type { GameAnswerRow, GameVoteRow, Json, RoomMemberRow } from '../../services/supabase/database.types'
import type { PublicGameRoundRow } from '../../services/supabase/games'

/** Exécute une action serveur, puis recharge la partie. */
export type RunAction = (action: () => Promise<unknown>) => void

/** Une vue de jeu est affichée tant que la manche n'est ni révélée ni passée. */
export type GameProps = {
  roomId: string
  round: PublicGameRoundRow
  members: RoomMemberRow[]
  currentMember: RoomMemberRow | null
  currentPlayer: RoomMemberRow | null
  isCurrentPlayer: boolean
  isHost: boolean
  /** Salle « uniquement en ligne » : tout se joue par écrit. */
  isOnline: boolean
  isAdult: boolean
  /** Niveaux choisis par l'hôte ; vide si le jeu n'en a pas. */
  levels: string[]
  myAnswer: GameAnswerRow | null
  myVote: GameVoteRow | null
  isAction: boolean
  onAction: RunAction
  /** Recharge la partie sans rien modifier. */
  onRefresh: () => void
}

export function readField(data: Json | undefined, key: string): Json | undefined {
  return data !== null && typeof data === 'object' && !Array.isArray(data) ? data[key] : undefined
}

export function readText(data: Json | undefined, key: string): string | null {
  const value = readField(data, key)
  return typeof value === 'string' && value ? value : null
}

export function readNumber(data: Json | undefined, key: string): number {
  const value = readField(data, key)
  return typeof value === 'number' ? value : 0
}

export function readList(data: Json | undefined, key: string): string[] {
  const value = readField(data, key)
  return Array.isArray(value) ? value.filter((item) => typeof item === 'string') : []
}
