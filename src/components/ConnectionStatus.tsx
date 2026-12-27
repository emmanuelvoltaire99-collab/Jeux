import { useEffect, useState } from 'react'
import { CloudOff, Loader2, RefreshCw, SignalLow, Wifi } from 'lucide-react'
import { useConnection } from '../services/connection'
import { dropPendingAction, retryPendingAction, usePendingActions } from '../services/pendingActions'
import { t, translate, type Message } from '../i18n'

type Status = 'online' | 'slow' | 'syncing' | 'offline' | 'reconnecting' | 'pending'

const labels: Record<Status, Message> = {
  online: 'Connecté',
  slow: 'Connexion faible',
  syncing: 'Synchronisation…',
  offline: 'Hors ligne',
  reconnecting: 'Reconnexion…',
  pending: 'Action en attente',
}

/** Vrai seulement si `active` dure plus de `delay` ms : pas de clignotement ni d'alerte pour un rien. */
function useLasting(active: boolean, delay: number) {
  const [isLong, setIsLong] = useState(false)
  useEffect(() => {
    if (!active) return
    const timer = window.setTimeout(() => setIsLong(true), delay)
    return () => {
      window.clearTimeout(timer)
      setIsLong(false)
    }
  }, [active, delay])
  return active && isLong
}

/**
 * Indicateur discret de connexion, dans la barre du haut. Hors d'une salle, il n'apparaît que
 * sans réseau ; dans une salle, il montre toujours l'état (connecté, faible, hors ligne…).
 */
export function ConnectionStatus({ inRoom }: { inRoom: boolean }) {
  const connection = useConnection()
  const isLongSync = useLasting(connection.syncing, 900)
  // Une connexion du canal prend un instant à chaque entrée : « Reconnexion » seulement si elle traîne.
  const isLongReconnect = useLasting(inRoom && (connection.realtime === 'down' || connection.realtime === 'connecting'), 2500)
  let status: Status = 'online'
  if (!connection.online) status = 'offline'
  else if (connection.pending > 0) status = 'pending'
  else if (isLongReconnect) status = 'reconnecting'
  else if (isLongSync) status = 'syncing'
  else if (connection.slow) status = 'slow'

  if (!inRoom && status !== 'offline') return null
  const Icon = { online: Wifi, slow: SignalLow, syncing: Loader2, offline: CloudOff, reconnecting: RefreshCw, pending: CloudOff }[status]
  return (
    <span className={`connection-status is-${status}`} role="status" aria-live="polite" title={t(labels[status])}>
      <Icon size={14} aria-hidden="true" />
      <span className="connection-label">{t(labels[status])}</span>
      {status === 'pending' && connection.pending > 1 && <span className="connection-count">{connection.pending}</span>}
    </span>
  )
}

/** Actions gardées sur le téléphone : en attente de réseau, ou refusées avec la raison et un nouvel essai. */
export function PendingActions() {
  const actions = usePendingActions()
  const connection = useConnection()
  const waiting = actions.filter((action) => action.status === 'pending')
  const failed = actions.filter((action) => action.status === 'failed')
  if (!waiting.length && !failed.length) return null

  return (
    <div className="pending-actions" role="status">
      {waiting.length > 0 && (
        <p>
          <CloudOff size={15} aria-hidden="true" />{' '}
          {waiting.length === 1 ? t('1 action en attente de connexion.') : t('{count} actions en attente de connexion.', { count: waiting.length })}{' '}
          {connection.online ? t('Envoi en cours…') : t('Elle partira dès le retour du réseau.')}
        </p>
      )}
      {failed.map((action) => (
        <div className="pending-failed" key={action.id} role="alert">
          <p>
            <strong>{action.kind === 'vote' ? t('Ton vote n’a pas été enregistré.') : t('Ta réponse n’a pas été enregistrée.')}</strong>{' '}
            {translate(action.error ?? '')}
          </p>
          <div>
            <button className="leave-button" type="button" onClick={() => void retryPendingAction(action.id)}>{t('Réessayer')}</button>
            <button className="leave-button" type="button" onClick={() => void dropPendingAction(action.id)}>{t('Abandonner')}</button>
          </div>
        </div>
      ))}
    </div>
  )
}
