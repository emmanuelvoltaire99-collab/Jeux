import { useEffect, useRef, useState } from 'react'
import { getClockOffset } from '../../services/supabase/games'

/** Compte à rebours calé sur l'horloge du serveur. `onExpire` n'est appelé qu'une fois. */
export function Countdown({ endsAt, onExpire }: { endsAt: string, onExpire?: () => void }) {
  const [secondsLeft, setSecondsLeft] = useState<number | null>(null)
  const expire = useRef(onExpire)
  useEffect(() => {
    expire.current = onExpire
  })

  useEffect(() => {
    let timer: number | undefined
    let active = true
    void getClockOffset().catch(() => 0).then((offset) => {
      if (!active) return
      const tick = () => {
        const left = Math.max(0, Math.ceil((Date.parse(endsAt) - Date.now() - offset) / 1000))
        setSecondsLeft(left)
        if (left > 0) return
        window.clearInterval(timer)
        expire.current?.()
      }
      timer = window.setInterval(tick, 250)
      tick()
    })
    return () => {
      active = false
      window.clearInterval(timer)
    }
  }, [endsAt])

  if (secondsLeft === null) return null
  return <span className="countdown" role="timer">{secondsLeft > 0 ? `${secondsLeft} s` : 'Temps écoulé'}</span>
}
