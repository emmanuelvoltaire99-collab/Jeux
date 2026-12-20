import { useEffect, useRef, useState, type CSSProperties } from 'react'
import { Drama, Eye, HelpCircle, Swords, UsersRound, Zap, type LucideIcon } from 'lucide-react'
import { getLabel, wheelCategories } from '../../data/gameOptions'
import { enableSound, playWheelTicks } from '../../services/gameAudio'
import { runRoundAction } from '../../services/supabase/games'
import { ChallengeResponses } from './ChallengeResponses'
import { readField, readList, readNumber, readText, type GameProps } from './gameProps'
import { t } from '../../i18n'

const turnsPerSpin = 6
const fullSpinDuration = 4200

const sectors: Record<string, { color: string, ink: string, icon: LucideIcon }> = {
  action: { color: '#b8a9ce', ink: '#292238', icon: Zap },
  truth: { color: '#d6afc0', ink: '#292238', icon: Eye },
  imitation: { color: '#292238', ink: '#f8f6f2', icon: Drama },
  question: { color: '#a7a2ad', ink: '#292238', icon: HelpCircle },
  group: { color: '#f3e6eb', ink: '#292238', icon: UsersRound },
  duel: { color: '#6b5a8a', ink: '#f8f6f2', icon: Swords },
}

/** Une animation réduite si l'appareil le demande. */
function getSpinDuration(): number {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches ? 200 : fullSpinDuration
}

export function LuckyWheelGame(props: GameProps) {
  const { round, currentPlayer, isCurrentPlayer, isAction, onAction } = props
  const categories = readList(round.round_data, 'categories').filter((id) => id in sectors)
  const category = readText(round.round_data, 'category')
  const text = readText(round.round_data, 'text') ?? ''
  const hasPassed = Boolean(readField(round.round_data, 'passed'))
  const respinsLeft = readNumber(round.round_data, 'respins_left')
  const spins = category ? Math.max(1, readNumber(round.round_data, 'spins')) : 0
  const playerName = currentPlayer?.nickname ?? t('Le joueur désigné')

  // Sans animation si le résultat existait déjà à l'ouverture de la page.
  const [settledSpins, setSettledSpins] = useState(spins)
  const isSettled = settledSpins === spins
  useEffect(() => {
    if (isSettled) return
    const duration = getSpinDuration()
    const stopTicks = playWheelTicks(duration / 1000)
    const timer = window.setTimeout(() => {
      setSettledSpins(spins)
      navigator.vibrate?.(60)
    }, duration)
    return () => {
      window.clearTimeout(timer)
      stopTicks()
    }
  }, [isSettled, spins])

  // Sur téléphone, le défi se trouve sous la roue : on l'amène à l'écran.
  const result = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (isSettled) result.current?.scrollIntoView({ block: 'nearest', behavior: 'smooth' })
  }, [isSettled])

  // Chaque catégorie revient plusieurs fois, pour une roue d'au moins huit cases.
  const repeats = Math.ceil(8 / Math.max(1, categories.length))
  const cells = Array.from({ length: repeats }, () => categories).flat()
  const size = 360 / cells.length
  const background = `conic-gradient(${cells.map((id, index) => (
    `${sectors[id].color} ${index * size}deg ${(index + 1) * size - 0.8}deg, #fff ${(index + 1) * size - 0.8}deg ${(index + 1) * size}deg`
  )).join(', ')})`

  // Tout le monde voit la même case : elle se déduit du résultat, pas d'un tirage local.
  let rotation = 0
  if (category) {
    const cell = categories.indexOf(category) + categories.length * (text.length % repeats)
    const offset = ((text.length * 37) % 100) / 100 - 0.5
    rotation = spins * turnsPerSpin * 360 - (cell + 0.5 + offset * 0.7) * size
  }

  function spin() {
    void enableSound().catch(() => undefined)
    onAction(() => runRoundAction('spin_wheel', round.id))
  }

  return (
    <>
      <div className={isSettled ? 'wheel' : 'wheel is-spinning'} aria-hidden="true">
        <div className="wheel-disc" style={{ background, transform: `rotate(${rotation}deg)`, transitionDuration: `${fullSpinDuration}ms` }}>
          {cells.map((id, index) => {
            const Icon = sectors[id].icon
            return <span key={index} style={{ '--angle': `${(index + 0.5) * size}deg`, color: sectors[id].ink } as CSSProperties}><Icon size={24} /></span>
          })}
        </div>
        <div className="wheel-hub" />
      </div>
      {!(category && isSettled) && <ul className="wheel-legend">
        {categories.map((id) => {
          const Icon = sectors[id].icon
          return <li key={id} style={{ '--sector': sectors[id].color, color: sectors[id].ink } as CSSProperties}><Icon size={14} aria-hidden="true" /> {getLabel(wheelCategories, id)}</li>
        })}
      </ul>}

      {hasPassed && <p className="role-note" role="status">{isCurrentPlayer ? t('Tu passes ton tour. Aucun souci !') : t('{name} passe son tour.', { name: playerName })}</p>}
      {!hasPassed && !category && <p className="role-note">{isCurrentPlayer ? t('C’est ton tour de lancer la roue.') : t('{name} doit lancer la roue.', { name: playerName })}</p>}
      {!hasPassed && category && !isSettled && <p className="role-note">{t('La roue tourne…')}</p>}
      {!hasPassed && category && isSettled && (
        <div className="wheel-result" ref={result} key={spins} style={{ '--sector': sectors[category]?.color } as CSSProperties}>
          <p className="role-note">{isCurrentPlayer ? t('À toi de jouer :') : t('Pour {name} :', { name: playerName })} <strong>{getLabel(wheelCategories, category)}</strong></p>
          <h3 className="round-prompt" role="status">{text}</h3>
          <ChallengeResponses {...props} />
        </div>
      )}

      {isCurrentPlayer && !hasPassed && isSettled && (
        <div className="choice-action-list">
          {!category && <button className="start-button" type="button" disabled={isAction} onClick={spin}>{t('Lancer la roue')}</button>}
          {category && respinsLeft > 0 && <button className="leave-button" type="button" disabled={isAction} onClick={spin}>{t('Relancer la roue ({count})', { count: respinsLeft })}</button>}
          <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('pass_challenge', round.id))}>{t('Passer')}</button>
        </div>
      )}
    </>
  )
}
