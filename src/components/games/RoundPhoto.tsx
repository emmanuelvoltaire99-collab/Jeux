import { useEffect, useState } from 'react'
import { downloadPhoto } from '../../services/supabase/photos'
import { t } from '../../i18n'

type RoundPhotoProps = { roomId: string, roundId: string, stage: number, alt: string }

export function RoundPhoto({ roomId, roundId, stage, alt }: RoundPhotoProps) {
  const [url, setUrl] = useState<string | null>(null)
  const [hasError, setHasError] = useState(false)
  const [attempt, setAttempt] = useState(0)

  useEffect(() => {
    let active = true
    downloadPhoto(roomId, roundId, stage)
      .then((blob) => {
        if (!active) return
        setUrl(URL.createObjectURL(blob))
        setHasError(false)
      })
      .catch(() => {
        if (active) setHasError(true)
      })
    return () => {
      active = false
    }
  }, [roomId, roundId, stage, attempt])

  useEffect(() => () => {
    if (url) URL.revokeObjectURL(url)
  }, [url])

  return (
    <div className="round-photo">
      {url ? <img src={url} alt={alt} /> : !hasError && <p>{t('Chargement de la photo…')}</p>}
      {hasError && (
        <p role="alert">{t('La photo n’a pas pu être chargée.')} <button className="leave-button" type="button" onClick={() => setAttempt(attempt + 1)}>{t('Réessayer')}</button></p>
      )}
    </div>
  )
}
