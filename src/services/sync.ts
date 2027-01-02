import type { RealtimeChannel, SupabaseClient } from '@supabase/supabase-js'
import { backoff, getConnection, networkConfig, onConnectionChange, updateConnection } from './connection'
import { getSupabaseClient } from './supabase/client'

/** Ce qu'un signal demande de relire. `all` : tout, après une (re)connexion du canal. */
export type SignalScope = 'room' | 'game' | 'chat' | 'all'

function scopeOf(table: unknown): SignalScope {
  if (table === 'rooms' || table === 'room_members') return 'room'
  if (table === 'room_messages') return 'chat'
  return 'game'
}

/**
 * Un seul canal temps réel par salle (`pyjama-game:<salle>`, privé, réservé aux membres actifs).
 * La base y envoie un signal sans contenu, qui ne porte que le nom de la table modifiée ; on relit
 * alors seulement la partie concernée. En cas d'échec, nouvel essai avec une attente croissante
 * (2 s à 60 s, avec une part de hasard) ; la relecture de secours garde l'écran à jour entre-temps.
 */
export function openRoomSignals(roomId: string, onSignal: (scope: SignalScope) => void): () => void {
  // Le client est chargé à la demande : il est gardé ici une fois prêt, pour fermer le canal.
  let supabase: SupabaseClient | undefined
  let channel: RealtimeChannel | undefined
  let retry: ReturnType<typeof setTimeout> | undefined
  let attempt = 0
  let stopped = false

  const connect = () => {
    updateConnection({ realtime: 'connecting' })
    void getSupabaseClient().then(async (ready) => {
      supabase = ready
      // Le canal privé exige le jeton de la session : on le transmet avant de s'abonner.
      await ready.realtime.setAuth()
      if (stopped) return
      const current = ready
        .channel(`pyjama-game:${roomId}`, { config: { private: true } })
        .on('broadcast', { event: 'change' }, (message: { payload?: { table?: unknown } }) => onSignal(scopeOf(message.payload?.table)))
      channel = current
      current.subscribe((status) => {
        if (channel !== current) return
        if (status === 'SUBSCRIBED') {
          attempt = 0
          updateConnection({ realtime: 'live' })
          // Abonnement établi ou rétabli : on rattrape ce qui a pu changer entre-temps.
          onSignal('all')
        }
        if (status === 'CHANNEL_ERROR' || status === 'TIMED_OUT' || status === 'CLOSED') {
          updateConnection({ realtime: 'down' })
          // Un canal refusé qui réessaie sans fin ralentit la connexion : on le ferme et on retente.
          channel = undefined
          void ready.removeChannel(current)
          if (!stopped) retry = setTimeout(connect, backoff(attempt++))
        }
      })
    }).catch(() => {
      updateConnection({ realtime: 'down' })
      if (!stopped) retry = setTimeout(connect, backoff(attempt++))
    })
  }
  connect()

  // Retour du réseau : on n'attend pas la fin de l'attente en cours.
  const reconnectNow = () => {
    if (stopped || channel) return
    clearTimeout(retry)
    attempt = 0
    connect()
  }
  window.addEventListener('online', reconnectNow)

  return () => {
    stopped = true
    clearTimeout(retry)
    window.removeEventListener('online', reconnectNow)
    updateConnection({ realtime: 'idle' })
    if (channel && supabase) {
      const current = channel
      channel = undefined
      void supabase.removeChannel(current)
    }
  }
}

/**
 * Relecture de secours, adaptée à l'état de la connexion :
 * - temps réel actif : toutes les 60 s seulement (un signal a pu se perdre) ;
 * - temps réel coupé : 8 s, puis de plus en plus espacé (jusqu'à 30 s) tant que rien ne change ;
 * - hors ligne ou onglet caché : aucune requête ; relecture immédiate au retour.
 * `run` renvoie `true` si l'état a changé.
 */
export function adaptivePoll(run: () => Promise<boolean>, liveMs = networkConfig.livePollMs): () => void {
  let timer: ReturnType<typeof setTimeout> | undefined
  let degradedDelay = networkConfig.degradedPollMs
  let stopped = false

  const nextDelay = () => {
    if (getConnection().realtime === 'live') return liveMs
    return degradedDelay
  }
  const schedule = () => {
    clearTimeout(timer)
    if (stopped || !navigator.onLine || document.hidden) return
    const delay = nextDelay()
    timer = setTimeout(tick, Math.round(delay * (0.85 + Math.random() * 0.3)))
  }
  const tick = () => {
    if (stopped) return
    void run().then((changed) => {
      degradedDelay = changed ? networkConfig.degradedPollMs : Math.min(networkConfig.degradedPollMaxMs, Math.round(degradedDelay * 1.6))
    }, () => {
      degradedDelay = Math.min(networkConfig.degradedPollMaxMs, Math.round(degradedDelay * 1.6))
    }).finally(schedule)
  }
  const resume = () => {
    if (!navigator.onLine || document.hidden) {
      clearTimeout(timer)
      return
    }
    degradedDelay = networkConfig.degradedPollMs
    tick()
  }

  let lastRealtime = getConnection().realtime
  const stopWatching = onConnectionChange(() => {
    const realtime = getConnection().realtime
    if (realtime === lastRealtime) return
    lastRealtime = realtime
    // Passage temps réel actif ↔ coupé : on recale l'échéance.
    degradedDelay = networkConfig.degradedPollMs
    schedule()
  })
  document.addEventListener('visibilitychange', resume)
  window.addEventListener('online', resume)
  window.addEventListener('offline', resume)
  schedule()

  return () => {
    stopped = true
    clearTimeout(timer)
    stopWatching()
    document.removeEventListener('visibilitychange', resume)
    window.removeEventListener('online', resume)
    window.removeEventListener('offline', resume)
  }
}

/**
 * Une seule lecture à la fois : une demande reçue pendant une lecture en déclenche une seule
 * autre, juste après (les demandes intermédiaires sont regroupées). Renvoie la fonction de demande.
 */
export function singleFlight(load: () => Promise<boolean>): () => Promise<boolean> {
  let current: Promise<boolean> | undefined
  let queued: Promise<boolean> | undefined
  const request = (): Promise<boolean> => {
    if (!current) {
      current = load().finally(() => {
        current = undefined
      })
      return current
    }
    queued ??= current.catch(() => false).then(() => {
      queued = undefined
      return request()
    })
    return queued
  }
  return request
}

// Signaux de discussion : la discussion écoute le canal de la salle au lieu d'ouvrir le sien.
const chatListeners = new Set<() => void>()

export function onChatSignal(listener: () => void): () => void {
  chatListeners.add(listener)
  return () => {
    chatListeners.delete(listener)
  }
}

export function emitChatSignal() {
  chatListeners.forEach((listener) => listener())
}
