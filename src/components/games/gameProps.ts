import type { GameAnswerRow, GameVoteRow, Json, RoomMemberRow } from '../../services/supabase/database.types'
import type { PublicGameRoundRow } from '../../services/supabase/games'

/** Une vue de jeu n'est affichée que pendant une manche active ou verrouillée. */
export type GameProps = {
  round: PublicGameRoundRow
  members: RoomMemberRow[]
  currentMember: RoomMemberRow | null
  currentPlayer: RoomMemberRow | null
  isCurrentPlayer: boolean
  isHost: boolean
  myAnswer: GameAnswerRow | null
  myVote: GameVoteRow | null
  isAction: boolean
  onAnswer: (text: string | null, data: Json) => void
  onVote: (memberId: string) => void
  onSpin: () => void
}

export function readField(data: Json | undefined, key: string): Json | undefined {
  return data !== null && typeof data === 'object' && !Array.isArray(data) ? data[key] : undefined
}

export function readText(data: Json | undefined, key: string): string | null {
  const value = readField(data, key)
  return typeof value === 'string' && value ? value : null
}
