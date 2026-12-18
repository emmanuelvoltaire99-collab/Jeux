import { useEffect, useState, type CSSProperties } from 'react'
import { getLabel, wheelCategories } from '../../data/gameOptions'
import { runRoundAction } from '../../services/supabase/games'
import { readField, readList, readText, type GameProps } from './gameProps'

const spinDuration = 2600
const sectorColors: Record<string, string> = {
  action: '#b8a9ce',
  truth: '#d6afc0',
  imitation: '#e8c987',
  question: '#a9c5ce',
  group: '#b9cea9',
}

export function LuckyWheelGame({ round, currentPlayer, isCurrentPlayer, isAction, onAction }: GameProps) {
  const categories = readList(round.round_data, 'categories')
  const category = readText(round.round_data, 'category')
  const text = readText(round.round_data, 'text')
  const hasPassed = Boolean(readField(round.round_data, 'passed'))
  const playerName = currentPlayer?.nickname ?? 'Le joueur désigné'

  // Sans animation si le résultat existait déjà à l'ouverture de la page.
  const [isSettled, setIsSettled] = useState(category !== null)
  useEffect(() => {
    if (!category || isSettled) return
    const timer = window.setTimeout(() => setIsSettled(true), spinDuration)
    return () => window.clearTimeout(timer)
  }, [category, isSettled])

  const sector = 360 / categories.length
  const rotation = category ? 1440 - (categories.indexOf(category) + 0.5) * sector : 0
  const background = `conic-gradient(${categories.map((id, index) => `${sectorColors[id]} ${index * sector}deg ${(index + 1) * sector}deg`).join(', ')})`

  return (
    <>
      <div className="wheel" aria-hidden="true">
        <div className="wheel-disc" style={{ background, transform: `rotate(${rotation}deg)`, transitionDuration: `${spinDuration}ms` }}>
          {categories.map((id, index) => (
            <span key={id} style={{ '--angle': `${(index + 0.5) * sector}deg` } as CSSProperties}>{getLabel(wheelCategories, id)}</span>
          ))}
        </div>
      </div>

      {hasPassed && <p className="role-note" role="status">{isCurrentPlayer ? 'Tu passes ton tour. Aucun souci !' : `${playerName} passe son tour.`}</p>}
      {!hasPassed && !category && <p className="role-note">{isCurrentPlayer ? 'C’est ton tour de lancer la roue.' : `${playerName} doit lancer la roue.`}</p>}
      {!hasPassed && category && !isSettled && <p className="role-note">La roue tourne…</p>}
      {!hasPassed && category && isSettled && (
        <>
          <p className="role-note">{isCurrentPlayer ? 'À toi de jouer' : `Pour ${playerName}`} : <strong>{getLabel(wheelCategories, category)}</strong></p>
          <h3 className="round-prompt" role="status">{text}</h3>
        </>
      )}

      {isCurrentPlayer && !hasPassed && (
        <div className="choice-action-list">
          {!category && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('spin_wheel', round.id))}>Lancer la roue</button>}
          {(!category || isSettled) && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('pass_challenge', round.id))}>Passer</button>}
        </div>
      )}
    </>
  )
}
