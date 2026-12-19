import { submitAnswer } from '../../services/supabase/games'
import { TextForm } from './TextForm'
import type { GameProps } from './gameProps'

type AnswerFormProps = Pick<GameProps, 'round' | 'myAnswer' | 'isAction' | 'onAction'> & {
  label: string
  placeholder: string
}

export function AnswerForm({ round, myAnswer, isAction, onAction, label, placeholder }: AnswerFormProps) {
  return (
    <>
      {round.status === 'active' && (
        <TextForm
          id="game-answer"
          label={label}
          placeholder={placeholder}
          button={myAnswer ? 'Modifier' : 'Envoyer'}
          maxLength={120}
          isDisabled={isAction}
          onSubmit={(text) => onAction(() => submitAnswer(round.id, text))}
        />
      )}
      {myAnswer?.answer_text && <p className="role-note" role="status">Réponse envoyée : <strong>{myAnswer.answer_text}</strong>{round.status === 'active' && ' (modifiable jusqu’au verrouillage)'}</p>}
    </>
  )
}
