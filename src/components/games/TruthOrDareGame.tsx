import { truthOrDareChoices, getLabel } from '../../data/gameOptions'
import { drawTruthOrDare, runRoundAction } from '../../services/supabase/games'
import { ChallengeResponses } from './ChallengeResponses'
import { readField, readNumber, readText, type GameProps } from './gameProps'

export function TruthOrDareGame(props: GameProps) {
  const { round, currentPlayer, isCurrentPlayer, isAction, onAction } = props
  const playerName = currentPlayer?.nickname ?? 'Le joueur désigné'
  const choice = readText(round.round_data, 'choice')
  const text = readText(round.round_data, 'text')
  const replacementsLeft = readNumber(round.round_data, 'replacements_left')
  const pass = () => onAction(() => runRoundAction('pass_challenge', round.id))

  if (readField(round.round_data, 'passed')) {
    return <p className="role-note" role="status">{isCurrentPlayer ? 'Tu passes ton tour. Aucun souci !' : `${playerName} passe son tour.`}</p>
  }

  if (!choice) {
    if (!isCurrentPlayer) return <p className="role-note">{playerName} choisit entre Action et Vérité.</p>
    return (
      <>
        <p className="role-note">C’est ton tour : fais ton choix.</p>
        <div className="choice-action-list">
          <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => drawTruthOrDare(round.id, 'truth'))}>Vérité</button>
          <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => drawTruthOrDare(round.id, 'dare'))}>Action</button>
          <button className="leave-button" type="button" disabled={isAction} onClick={pass}>Passer</button>
        </div>
      </>
    )
  }

  return (
    <>
      <p className="role-note">{isCurrentPlayer ? 'Tu as choisi' : `${playerName} a choisi`} : <strong>{getLabel(truthOrDareChoices, choice)}</strong></p>
      <h3 className="round-prompt" role="status">{text}</h3>
      <ChallengeResponses key={text} {...props} />
      {isCurrentPlayer && (
        <div className="choice-action-list">
          <button className="leave-button" type="button" disabled={isAction || replacementsLeft < 1} onClick={() => onAction(() => drawTruthOrDare(round.id, choice === 'truth' ? 'truth' : 'dare'))}>Remplacer ({replacementsLeft})</button>
          <button className="leave-button" type="button" disabled={isAction} onClick={pass}>Passer</button>
        </div>
      )}
    </>
  )
}
