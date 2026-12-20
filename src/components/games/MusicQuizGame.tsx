import { useEffect, useState } from 'react'
import { Volume2 } from 'lucide-react'
import { enableSound, isSoundReady, playMelody } from '../../services/gameAudio'
import { getClockOffset, runRoundAction } from '../../services/supabase/games'
import { AnswerForm } from './AnswerForm'
import { WordHints } from './WordHints'
import { readList, readNumber, readText, type GameProps } from './gameProps'
import { t } from '../../i18n'

export function MusicQuizGame(props: GameProps) {
  const { round, members, currentMember, onRefresh } = props
  const solvedBy = readList(round.round_data, 'solved_by')
  const solvers = members.filter((member) => solvedBy.includes(member.id)).map((member) => member.nickname)

  return (
    <>
      {solvers.length > 0 && <p className="success-note" role="status">{t('Trouvé par {names} !', { names: solvers.join(', ') })}</p>}
      {readText(round.round_data, 'melody')
        ? <MelodyPlayer {...props} />
        : (
          <>
            <p className="role-note">{t('Retrouve le titre de la chanson. Les indices sont de plus en plus précis.')}</p>
            <WordHints round={round} onRefresh={onRefresh} />
          </>
        )}
      {currentMember && solvedBy.includes(currentMember.id)
        ? <p className="success-note">{t('Bravo, c’est le bon titre. Garde-le pour toi !')}</p>
        : <AnswerForm {...props} label={t('Ta proposition')} placeholder={t('Titre de la chanson')} />}
    </>
  )
}

/** Mélodie du domaine public, jouée au même moment sur tous les téléphones. */
function MelodyPlayer({ round, isHost, isAction, onAction }: GameProps) {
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
        if (active) setError(t('L’extrait n’a pas pu être lu. Demande à l’hôte de le relancer.'))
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
      .catch(() => setError(t('Le son est bloqué. Vérifie le volume et les réglages du navigateur.')))
  }

  return (
    <>
      <p className="role-note">
        {playAt ? t('Écoute l’extrait, puis propose le titre.') : t('Active le son : l’hôte lancera l’extrait pour tout le monde.')}
      </p>
      <div className="choice-action-list">
        {!isReady && <button className="start-button" type="button" onClick={handleEnableSound}><Volume2 size={16} /> {t('Activer le son')}</button>}
        {isHost && round.status === 'active' && (
          <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('play_clip', round.id))}>{playAt ? t('Rejouer l’extrait') : t('Lancer l’extrait')}</button>
        )}
      </div>
      {error && <p className="form-error" role="alert">{error}</p>}
    </>
  )
}
