import { readField, readText, type GameProps } from './gameProps'

export function LuckyWheelGame({ round, currentPlayer, isCurrentPlayer, isHost, isAction, onSpin }: GameProps) {
  const result = readField(round.round_data, 'result')
  const playerName = currentPlayer?.nickname ?? 'Le joueur désigné'

  if (result !== undefined) {
    return (
      <>
        <p className="role-note">{isCurrentPlayer ? 'À toi de jouer !' : `Défi pour ${playerName}`}</p>
        <h3 className="round-prompt" role="status">{readText(result, 'text')}</h3>
      </>
    )
  }

  return (
    <>
      <p className="role-note">{isCurrentPlayer ? 'C’est ton tour de lancer la roue.' : `${playerName} doit lancer la roue.`}</p>
      {(isCurrentPlayer || isHost) && (
        <button className="start-button" type="button" disabled={isAction || round.status !== 'active'} onClick={onSpin}>Lancer la roue</button>
      )}
    </>
  )
}
