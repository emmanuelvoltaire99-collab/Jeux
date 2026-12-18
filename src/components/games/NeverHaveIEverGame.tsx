import { submitAnswer } from '../../services/supabase/games'
import { readText, type GameProps } from './gameProps'

const choices = [
  { id: 'done', label: 'Je l’ai déjà fait' },
  { id: 'never', label: 'Je ne l’ai jamais fait' },
]

export function NeverHaveIEverGame({ round, myAnswer, isAction, onAction }: GameProps) {
  const selected = readText(myAnswer?.answer_data, 'choice')

  return (
    <div className="choice-action-list">
      {choices.map((choice) => (
        <button
          className={selected === choice.id ? 'start-button' : 'leave-button'}
          type="button"
          key={choice.id}
          aria-pressed={selected === choice.id}
          disabled={isAction || round.status !== 'active'}
          onClick={() => onAction(() => submitAnswer(round.id, null, { choice: choice.id }))}
        >
          {choice.label}
        </button>
      ))}
    </div>
  )
}
