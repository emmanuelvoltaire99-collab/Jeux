import { useEffect, useState } from 'react'
import { Crown } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import { claimHost, touchPresence } from '../services/supabase/chat'
import { getErrorMessage } from '../services/errors'
import { t, translate } from '../i18n'

// Une minute : assez pour repérer un hôte absent (3 min), peu de données sur un réseau lent.
const beat = 60_000
/** Même seuil que `claim_host` côté serveur. */
const claimAfter = 180

/**
 * Signale régulièrement que ce joueur est là. Si l'hôte ne donne plus signe de vie,
 * propose aux autres de reprendre l'animation pour que la soirée continue.
 */
export function HostWatch({ room }: { room: RoomSnapshot }) {
  const roomId = room.room.id
  const isHost = room.room.host_id === room.currentUserId
  const [hostIdle, setHostIdle] = useState<number | null>(null)
  const [error, setError] = useState('')
  const [isClaiming, setIsClaiming] = useState(false)

  useEffect(() => {
    let active = true
    const touch = () => {
      if (document.hidden || !navigator.onLine) return
      void touchPresence(roomId)
        .then((idle) => { if (active) setHostIdle(idle) })
        .catch(() => undefined)
    }
    touch()
    const timer = window.setInterval(touch, beat)
    document.addEventListener('visibilitychange', touch)
    return () => {
      active = false
      window.clearInterval(timer)
      document.removeEventListener('visibilitychange', touch)
    }
  }, [roomId, isHost])

  if (isHost || hostIdle === null || hostIdle < claimAfter || room.room.status === 'finished') return null

  async function handleClaim() {
    setIsClaiming(true)
    try {
      await claimHost(roomId)
      setHostIdle(null)
    } catch (caught: unknown) {
      setError(translate(getErrorMessage(caught)))
    } finally {
      setIsClaiming(false)
    }
  }

  return (
    <div className="host-watch" role="status">
      <p>{t('L’hôte ne répond plus depuis {count} min.', { count: Math.floor(hostIdle / 60) })} {t('Quelqu’un peut reprendre l’animation pour continuer la soirée.')}</p>
      <button className="leave-button" type="button" disabled={isClaiming} onClick={() => void handleClaim()}>
        <Crown size={15} aria-hidden="true" /> {t('Reprendre l’animation')}
      </button>
      {error && <p role="alert">{error}</p>}
    </div>
  )
}
