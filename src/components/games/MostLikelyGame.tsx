import { submitVote } from '../../services/supabase/games'
import type { GameProps } from './gameProps'
import { HandVotes } from './InPersonTools'
import { t } from '../../i18n'

export function MostLikelyGame({ round, members, currentMember, myVote, isHost, isOnline, isAction, onAction }: GameProps) {
  return (
    <>
    <div className="vote-control">
      <span>{t('Vote pour un autre joueur')}</span>
      <div>
        {members.filter((member) => member.id !== currentMember?.id).map((member) => {
          const isSelected = myVote?.target_member_id === member.id
          return (
            <button
              className={isSelected ? 'start-button' : 'leave-button'}
              type="button"
              key={member.id}
              aria-pressed={isSelected}
              disabled={isAction || round.status !== 'active'}
              onClick={() => onAction(() => submitVote(round.id, member.id))}
            >
              {member.nickname}
            </button>
          )
        })}
      </div>
    </div>
    {!isOnline && <p className="role-note">{t('Sur place : vote sur ton téléphone, en secret, ou à main levée si l’hôte l’enregistre.')}</p>}
    {!isOnline && isHost && round.status === 'active' && <HandVotes round={round} members={members} isAction={isAction} onAction={onAction} />}
    </>
  )
}
