import { runRoundAction } from '../../services/supabase/games'
import { readList, type GameProps } from './gameProps'
import { t } from '../../i18n'

/** Ne pas répondre, sans pénalité. Répondre ensuite annule ce choix. */
export function PassAnswer({ round, currentMember, isAction, onAction }: Pick<GameProps, 'round' | 'currentMember' | 'isAction' | 'onAction'>) {
  if (currentMember && readList(round.round_data, 'passed_by').includes(currentMember.id)) {
    return <p className="role-note" role="status">{t('Tu passes cette manche. Aucun souci !')}{round.status === 'active' && ` ${t('Tu peux encore changer d’avis.')}`}</p>
  }
  if (round.status !== 'active') return null
  return <button className="leave-button pass-answer" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('pass_answer', round.id))}>{t('Je préfère passer')}</button>
}
