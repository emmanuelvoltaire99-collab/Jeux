import { useEffect, useRef } from 'react'
import { useSecondsLeft } from './useSecondsLeft'
import { t } from '../../i18n'

/** Compte à rebours de la manche. `onExpire` n'est appelé qu'une fois. */
export function Countdown({ endsAt, onExpire }: { endsAt: string, onExpire?: () => void }) {
  const secondsLeft = useSecondsLeft(endsAt)
  const expire = useRef(onExpire)
  useEffect(() => {
    expire.current = onExpire
  })

  const isExpired = secondsLeft === 0
  useEffect(() => {
    if (isExpired) expire.current?.()
  }, [isExpired])

  if (secondsLeft === null) return null
  return <span className="countdown" role="timer">{isExpired ? t('Temps écoulé') : `${secondsLeft} s`}</span>
}
