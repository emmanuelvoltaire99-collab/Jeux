import { useEffect, useState } from 'react'
import { Volume2 } from 'lucide-react'
import { enableSound, isSoundReady, playMelody } from '../../services/gameAudio'
import { getClockOffset, runRoundAction } from '../../services/supabase/games'
import { AnswerForm } from './AnswerForm'
import { readNumber, readText, type GameProps } from './gameProps'

export function MusicQuizGame(props: GameProps) {
  const { round, isHost, isAction, onAction } = props
  const [isReady, setIsReady] = useState(isSoundReady)
  const [error, setError] = useState('')
  const melody = readText(round.round_data, 'melody')
  const tempo = readNumber(round.round_data, 'tempo')
  const playAt = readText(round.round_data, 'play_at')

  useEffect(() => {
    if (!isReady || !playAt || !melody || round.status !== 'active') return
    let active = true
    let stop: (() => void) | undefined
    getClockOffset()
      .then((offset) => {
        if (!active) return
        stop = playMelody(melody, tempo, (Date.parse(playAt) - Date.now() - offset) / 1000)
        setError('')
      })
      .catch(() => {
        if (active) setError('L’extrait n’a pas pu être lu. Demande à l’hôte de le relancer.')
      })
    return () => {
      active = false
      stop?.()
    }
  }, [isReady, playAt, melody, tempo, round.status])

  function handleEnableSound() {
    enableSound()
      .then(() => {
        setIsReady(true)
        setError('')
      })
      .catch(() => setError('Le son est bloqué. Vérifie le volume et les réglages du navigateur.'))
  }

  return (
    <>
      <p className="role-note">
        {playAt ? 'Écoute l’extrait, puis propose le titre ou l’artiste.' : 'Active le son : l’hôte lancera l’extrait pour tout le monde.'}
      </p>
      <div className="choice-action-list">
        {!isReady && <button className="start-button" type="button" onClick={handleEnableSound}><Volume2 size={16} /> Activer le son</button>}
        {isHost && round.status === 'active' && (
          <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('play_clip', round.id))}>{playAt ? 'Rejouer l’extrait' : 'Lancer l’extrait'}</button>
        )}
      </div>
      {error && <p className="form-error" role="alert">{error}</p>}
      <AnswerForm {...props} label="Ta proposition" placeholder="Titre ou artiste" />
    </>
  )
}
