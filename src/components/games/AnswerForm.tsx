import { useState, type FormEvent } from 'react'
import { submitAnswer } from '../../services/supabase/games'
import type { GameProps } from './gameProps'

type AnswerFormProps = Pick<GameProps, 'round' | 'myAnswer' | 'isAction' | 'onAction'> & {
  label: string
  placeholder: string
}

export function AnswerForm({ round, myAnswer, isAction, onAction, label, placeholder }: AnswerFormProps) {
  const [text, setText] = useState('')

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (text.trim()) onAction(() => submitAnswer(round.id, text.trim()))
  }

  return (
    <>
      {round.status === 'active' && (
        <form className="answer-control" onSubmit={handleSubmit}>
          <label htmlFor="game-answer">{label}</label>
          <div>
            <input id="game-answer" value={text} onChange={(event) => setText(event.target.value)} maxLength={120} placeholder={placeholder} autoComplete="off" />
            <button className="start-button" type="submit" disabled={isAction || !text.trim()}>{myAnswer ? 'Modifier' : 'Envoyer'}</button>
          </div>
        </form>
      )}
      {myAnswer?.answer_text && <p className="role-note" role="status">Réponse envoyée : <strong>{myAnswer.answer_text}</strong>{round.status === 'active' && ' (modifiable jusqu’au verrouillage)'}</p>}
    </>
  )
}
