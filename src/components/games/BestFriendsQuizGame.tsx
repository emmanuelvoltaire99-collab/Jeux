import { AnswerForm } from './AnswerForm'
import type { GameProps } from './gameProps'
import { t } from '../../i18n'

export function BestFriendsQuizGame(props: GameProps) {
  return (
    <>
      <p className="role-note">
        {props.isCurrentPlayer
          ? t('Tu es la personne ciblée. Réponds secrètement : les autres devineront ta réponse.')
          : t('Devine la réponse de {name}.', { name: props.currentPlayer?.nickname ?? t('la personne ciblée') })}
      </p>
      <AnswerForm
        {...props}
        label={props.isCurrentPlayer ? t('Ta réponse secrète') : t('Ta supposition')}
        placeholder={props.isCurrentPlayer ? t('Écris ta réponse') : t('Écris ta supposition')}
      />
    </>
  )
}
