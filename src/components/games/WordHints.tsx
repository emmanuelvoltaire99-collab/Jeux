import { useEffect } from 'react'
import { Lightbulb } from 'lucide-react'
import { runRoundAction, type PublicGameRoundRow } from '../../services/supabase/games'
import { readField, readList, readText } from './gameProps'
import { useSecondsLeft } from './useSecondsLeft'
import { t, type Message } from '../../i18n'

const defaultHelp: Message = 'Les indices arrivent avec le temps : nombre de lettres, description, puis lettres du mot.'
const separators = ' -’\''

/** Demande l'indice à l'heure prévue. Le serveur refuse de le donner en avance. */
function NextHint({ roundId, at, onRefresh }: { roundId: string, at: string, onRefresh: () => void }) {
  const secondsLeft = useSecondsLeft(at)
  const isDue = secondsLeft === 0

  useEffect(() => {
    if (!isDue) return
    const ask = () => runRoundAction('reveal_word_hint', roundId).catch(() => undefined)
    // Décalage aléatoire : à 30 joueurs, un seul appel suffit le plus souvent.
    const first = window.setTimeout(() => void ask(), 100 + Math.random() * 500)
    // Toujours rien : le temps réel a pu manquer l'indice, on recharge la manche,
    // de plus en plus espacé (2 s, 4 s, 8 s… jusqu'à 30 s) pour ménager les réseaux lents.
    let retry: number | undefined
    let wait = 2000
    const again = () => {
      retry = window.setTimeout(() => {
        void ask().then(onRefresh)
        wait = Math.min(wait * 2, 30_000)
        again()
      }, wait)
    }
    again()
    return () => {
      window.clearTimeout(first)
      window.clearTimeout(retry)
    }
  }, [isDue, roundId, onRefresh])

  if (secondsLeft === null) return null
  return <span>{isDue ? t('Nouvel indice…') : t('Prochain indice dans {count} s', { count: secondsLeft })}</span>
}

export function WordHints({ round, onRefresh }: { round: PublicGameRoundRow, onRefresh: () => void }) {
  const times = readList(round.round_data, 'hint_times')
  const clues = readList(round.round_data, 'clues')
  const published = readField(round.round_data, 'hints')
  const hints = Array.isArray(published) ? published : []
  const mask = hints.filter((hint) => readText(hint, 'kind') === 'mask').map((hint) => readText(hint, 'text')).at(-1)
  const automaticClues = hints.filter((hint) => readText(hint, 'kind') === 'clue').map((hint) => readText(hint, 'text'))
  const nextAt = times[hints.length]

  if (times.length === 0 && clues.length === 0) return null

  return (
    <section className="word-hints" aria-label={t('Indices')}>
      <header>
        <strong><Lightbulb size={15} aria-hidden="true" /> {t('Indices {count} / {total}', { count: hints.length, total: times.length })}</strong>
        {round.status === 'active' && nextAt && <NextHint key={nextAt} roundId={round.id} at={nextAt} onRefresh={onRefresh} />}
      </header>
      {mask && (
        <p className="word-mask" aria-label={t('{count} lettres : {letters}', {
          count: [...mask].filter((letter) => !separators.includes(letter)).length,
          letters: [...mask].map((letter) => letter === '_' ? t('inconnue') : letter).join(', '),
        })}>
          {[...mask].map((letter, index) => (
            <span key={index} className={separators.includes(letter) ? 'is-separator' : undefined}>{letter === '_' ? '' : letter}</span>
          ))}
        </p>
      )}
      <ul role="log">
        {automaticClues.map((clue) => <li key={clue}>{clue}</li>)}
        {clues.map((clue, index) => <li key={index} className="is-presenter">{clue}</li>)}
      </ul>
      {hints.length === 0 && clues.length === 0 && <p>{t(defaultHelp)}</p>}
    </section>
  )
}
