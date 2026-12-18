import { readText, type GameProps } from './gameProps'

const choices = [
  { id: 'truth', label: 'Vérité' },
  { id: 'dare', label: 'Action' },
  { id: 'pass', label: 'Passer' },
]

export function TruthOrDareGame({ round, currentPlayer, isCurrentPlayer, myAnswer, isAction, onAnswer }: GameProps) {
  if (!isCurrentPlayer) {
    return <p className="role-note">{currentPlayer?.nickname ?? 'Le joueur désigné'} choisit entre Action et Vérité.</p>
  }

  const selected = readText(myAnswer?.answer_data, 'choice')
  const prompt = selected ? readText(round.round_data, selected) : null

  if (selected) {
    return prompt
      ? <h3 className="round-prompt">{prompt}</h3>
      : <p className="role-note" role="status">Tu passes ton tour.</p>
  }

  return (
    <>
      <p className="role-note">C’est ton tour : fais ton choix.</p>
      <div className="choice-action-list">
        {choices.map((choice) => (
          <button className="leave-button" type="button" key={choice.id} disabled={isAction || round.status !== 'active'} onClick={() => onAnswer(null, { choice: choice.id })}>
            {choice.label}
          </button>
        ))}
      </div>
    </>
  )
}
