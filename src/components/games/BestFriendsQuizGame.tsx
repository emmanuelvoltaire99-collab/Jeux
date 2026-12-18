import { AnswerForm } from './AnswerForm'
import type { GameProps } from './gameProps'

export function BestFriendsQuizGame(props: GameProps) {
  return (
    <>
      <p className="role-note">
        {props.isCurrentPlayer
          ? 'Tu es la personne ciblée. Réponds secrètement : les autres devineront ta réponse.'
          : `Devine la réponse de ${props.currentPlayer?.nickname ?? 'la personne ciblée'}.`}
      </p>
      <AnswerForm
        {...props}
        label={props.isCurrentPlayer ? 'Ta réponse secrète' : 'Ta supposition'}
        placeholder={props.isCurrentPlayer ? 'Écris ta réponse' : 'Écris ta supposition'}
      />
    </>
  )
}
