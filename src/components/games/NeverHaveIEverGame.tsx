import { submitAnswer } from '../../services/supabase/games'
import { t, type Message } from '../../i18n'
import { readText, type GameProps } from './gameProps'

const choices: { id: string, label: Message }[] = [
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
          {t(choice.label)}
        </button>
      ))}
    </div>
  )
}
