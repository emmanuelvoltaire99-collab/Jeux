import { Check, Hourglass } from 'lucide-react'
import type { RoomMemberRow } from '../../services/supabase/database.types'
import { t } from '../../i18n'

type RoundProgressProps = { members: RoomMemberRow[], answeredIds: string[], passedIds: string[] }

export function RoundProgress({ members, answeredIds, passedIds }: RoundProgressProps) {
  const answeredCount = members.filter((member) => answeredIds.includes(member.id)).length

  return (
    <div className="round-progress">
      <span role="status">{t('{count} / {total} ont répondu', { count: answeredCount, total: members.length })}</span>
      <ul>
        {members.map((member) => {
          const hasAnswered = answeredIds.includes(member.id)
          return (
            <li key={member.id} className={hasAnswered ? 'is-done' : undefined}>
              {hasAnswered ? <Check size={13} aria-label={t('Réponse envoyée')} /> : <Hourglass size={13} aria-label={t('En attente')} />}
              {passedIds.includes(member.id) ? t('{name} a passé', { name: member.nickname }) : member.nickname}
            </li>
          )
        })}
      </ul>
    </div>
  )
}
