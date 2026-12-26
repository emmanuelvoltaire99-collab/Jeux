import { useState } from 'react'
import { Check, Hand, Mic } from 'lucide-react'
import { markFoundAloud, recordHandVotes } from '../../services/supabase/games'
import type { RoomMemberRow } from '../../services/supabase/database.types'
import { readList, type GameProps, type RunAction } from './gameProps'
import { t } from '../../i18n'

/** Présentiel : l'hôte (ou le présentateur) touche le nom de chaque joueur qui a trouvé à voix haute. */
export function FoundAloud({ round, members, canJudge, presenterId, isAction, onAction }: {
  round: GameProps['round']
  members: RoomMemberRow[]
  canJudge: boolean
  presenterId: string | null
  isAction: boolean
  onAction: RunAction
}) {
  const found = readList(round.round_data, 'found_aloud')
  const candidates = members.filter((member) => member.id !== presenterId || round.current_player_id === null)
  if (!canJudge) {
    return (
      <p className="role-note in-person-note"><Mic size={16} aria-hidden="true" /> {t('Sur place, tu peux aussi répondre à voix haute : l’hôte note les bonnes réponses.')}
        {found.length > 0 && <> {t('Déjà trouvé : {names}.', { names: members.filter((member) => found.includes(member.id)).map((member) => member.nickname).join(', ') })}</>}
      </p>
    )
  }
  return (
    <div className="vote-control in-person-tool">
      <span><Mic size={16} aria-hidden="true" /> {t('Qui a trouvé à voix haute ? Touche son nom (encore une fois pour corriger).')}</span>
      <div>
        {candidates.map((member) => {
          const isFound = found.includes(member.id)
          return (
            <button key={member.id} type="button" className={isFound ? 'start-button' : 'leave-button'} aria-pressed={isFound}
              disabled={isAction} onClick={() => onAction(() => markFoundAloud(round.id, member.id, !isFound))}>
              {isFound && <Check size={14} aria-hidden="true" />} {member.nickname}
            </button>
          )
        })}
      </div>
    </div>
  )
}

/** Présentiel : pour chaque joueur désigné, l'hôte coche les mains levées. Chaque vote reste nominatif. */
export function HandVotes({ round, members, isAction, onAction }: Pick<GameProps, 'round' | 'members' | 'isAction' | 'onAction'>) {
  const [target, setTarget] = useState<string | null>(null)
  const [voters, setVoters] = useState<string[]>([])
  const choose = (id: string) => {
    setTarget(id === target ? null : id)
    setVoters([])
  }
  const toggle = (id: string) => setVoters(voters.includes(id) ? voters.filter((voter) => voter !== id) : [...voters, id])
  const answered = readList(round.round_data, 'answered')
  return (
    <div className="vote-control in-person-tool">
      <span><Hand size={16} aria-hidden="true" /> {t('Vote à main levée : choisis un joueur, puis coche celles et ceux qui lèvent la main pour lui.')}</span>
      <div>
        {members.map((member) => (
          <button key={member.id} type="button" className={target === member.id ? 'start-button' : 'leave-button'} aria-pressed={target === member.id}
            disabled={isAction} onClick={() => choose(member.id)}>{member.nickname}</button>
        ))}
      </div>
      {target && (
        <>
          <span>{t('Mains levées pour {name} :', { name: members.find((member) => member.id === target)?.nickname ?? '' })}</span>
          <div>
            {members.filter((member) => member.id !== target).map((member) => (
              <label key={member.id} className="setting-check">
                <input type="checkbox" checked={voters.includes(member.id)} onChange={() => toggle(member.id)} /> {member.nickname}
              </label>
            ))}
          </div>
          <button className="start-button" type="button" disabled={isAction} onClick={() => {
            const id = target
            onAction(() => recordHandVotes(round.id, id, voters))
            setTarget(null)
            setVoters([])
          }}>{t('Enregistrer {count} vote(s) pour {name}', { count: voters.length, name: members.find((member) => member.id === target)?.nickname ?? '' })}</button>
        </>
      )}
      <small>{t('{count} / {total} ont voté', { count: answered.filter((id) => members.some((member) => member.id === id)).length, total: members.length })}</small>
    </div>
  )
}
