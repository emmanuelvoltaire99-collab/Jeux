import { useEffect, useState } from 'react'
import { getClockOffset } from '../../services/supabase/games'

/** Secondes restantes avant `endsAt`, à l'heure du serveur ; `null` avant la première mesure. */
export function useSecondsLeft(endsAt: string): number | null {
  const [secondsLeft, setSecondsLeft] = useState<number | null>(null)

  useEffect(() => {
    let timer: number | undefined
    let active = true
    void getClockOffset().catch(() => 0).then((offset) => {
      if (!active) return
      const tick = () => {
        const left = Math.max(0, Math.ceil((Date.parse(endsAt) - Date.now() - offset) / 1000))
        setSecondsLeft(left)
        if (left === 0) window.clearInterval(timer)
      }
      timer = window.setInterval(tick, 250)
      tick()
    })
    return () => {
      active = false
      window.clearInterval(timer)
    }
  }, [endsAt])

  return secondsLeft
}
