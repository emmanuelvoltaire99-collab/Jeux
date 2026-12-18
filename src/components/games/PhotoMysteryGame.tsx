import { useEffect, useState, type FormEvent } from 'react'
import { photoLibrary } from '../../data/gameOptions'
import { runRoundAction } from '../../services/supabase/games'
import { finalStage, renderEmoji, sendPhoto } from '../../services/supabase/photos'
import { AnswerForm } from './AnswerForm'
import { RoundPhoto } from './RoundPhoto'
import { readNumber, type GameProps } from './gameProps'

function PhotoPicker({ roomId, round, isAction, onAction }: GameProps) {
  const [image, setImage] = useState<Blob | null>(null)
  const [preview, setPreview] = useState<string | null>(null)
  const [answer, setAnswer] = useState('')

  useEffect(() => () => {
    if (preview) URL.revokeObjectURL(preview)
  }, [preview])

  function selectImage(selected: Blob) {
    setImage(selected)
    setPreview(URL.createObjectURL(selected))
  }

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (image) onAction(() => sendPhoto(roomId, round.id, image, answer))
  }

  return (
    <form className="photo-picker" onSubmit={handleSubmit}>
      <p className="role-note">Choisis une photo que tu as le droit de partager. Les autres n’en verront d’abord qu’une version très floue.</p>
      <label className="file-button">
        Choisir une photo
        <input type="file" accept="image/*" disabled={isAction} onChange={(event) => { const file = event.target.files?.[0]; if (file) selectImage(file) }} />
      </label>
      <fieldset className="photo-library">
        <legend>Ou pioche dans la bibliothèque</legend>
        {photoLibrary.map((item) => (
          <button
            type="button"
            key={item.emoji}
            aria-label={item.answer}
            disabled={isAction}
            onClick={() => onAction(async () => {
              selectImage(await renderEmoji(item.emoji))
              setAnswer(item.answer)
            })}
          >
            {item.emoji}
          </button>
        ))}
      </fieldset>
      {preview && <div className="round-photo"><img src={preview} alt="Aperçu de ta photo" /></div>}
      <div className="answer-control">
        <label htmlFor="photo-answer">Réponse secrète</label>
        <div>
          <input id="photo-answer" value={answer} onChange={(event) => setAnswer(event.target.value)} minLength={2} maxLength={120} required placeholder="Que montre la photo ?" autoComplete="off" />
          <button className="start-button" type="submit" disabled={isAction || !image || answer.trim().length < 2}>{isAction ? 'Envoi…' : 'Envoyer la photo'}</button>
        </div>
      </div>
    </form>
  )
}

export function PhotoMysteryGame(props: GameProps) {
  const { roomId, round, currentPlayer, isCurrentPlayer, isHost, isAction, onAction } = props
  const stage = readNumber(round.round_data, 'stage')

  if (round.status === 'ready') {
    return isCurrentPlayer
      ? <PhotoPicker {...props} />
      : <p className="role-note">{currentPlayer?.nickname ?? 'Le présentateur'} prépare sa photo…</p>
  }

  return (
    <>
      <RoundPhoto roomId={roomId} roundId={round.id} stage={stage} alt="Photo mystère, volontairement floue" />
      {(isHost || isCurrentPlayer) && stage < finalStage - 1 && (
        <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('sharpen_photo', round.id))}>Dévoiler un peu plus</button>
      )}
      {isCurrentPlayer
        ? <p className="role-note">C’est ta photo : laisse les autres deviner.</p>
        : <AnswerForm {...props} label="Ta proposition" placeholder="Que montre la photo ?" />}
    </>
  )
}
