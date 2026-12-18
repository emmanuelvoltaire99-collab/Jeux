import { Check, Hourglass } from 'lucide-react'
import type { RoomMemberRow } from '../../services/supabase/database.types'

type RoundProgressProps = { members: RoomMemberRow[], answeredIds: string[] }

export function RoundProgress({ members, answeredIds }: RoundProgressProps) {
  const answeredCount = members.filter((member) => answeredIds.includes(member.id)).length

  return (
    <div className="round-progress">
      <span role="status">{answeredCount} / {members.length} ont répondu</span>
      <ul>
        {members.map((member) => {
          const hasAnswered = answeredIds.includes(member.id)
          return (
            <li key={member.id} className={hasAnswered ? 'is-done' : undefined}>
              {hasAnswered ? <Check size={13} aria-label="Réponse envoyée" /> : <Hourglass size={13} aria-label="En attente" />}
              {member.nickname}
            </li>
          )
        })}
      </ul>
    </div>
  )
}
