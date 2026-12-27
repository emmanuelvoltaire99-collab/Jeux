import { useSyncExternalStore } from 'react'

/**
 * État de la connexion, partagé par toute l'application : réseau de l'appareil, canal temps réel,
 * lenteur mesurée sur les dernières requêtes, lectures en cours et actions en attente d'envoi.
 */
export interface ConnectionState {
  online: boolean
  realtime: 'idle' | 'connecting' | 'live' | 'down'
  slow: boolean
  syncing: boolean
  pending: number
  failed: number
}

/** Réglages du réseau lent, regroupés pour pouvoir les ajuster d'un seul endroit. */
export const networkConfig = {
  /** Délai maximal d'une requête HTTP avant abandon (2G : une réponse de 30 Ko prend déjà 5 s). */
  requestTimeoutMs: 40_000,
  /** Durée moyenne au-delà de laquelle la connexion est jugée faible. */
  slowRequestMs: 2_500,
  /** Relecture de secours quand le temps réel fonctionne (un signal a pu se perdre). */
  livePollMs: 60_000,
  /** Relecture quand le temps réel est coupé : de 8 s, ralentie jusqu'à 30 s tant que rien ne change. */
  degradedPollMs: 8_000,
  degradedPollMaxMs: 30_000,
  /** Reconnexion du temps réel et renvoi des actions : de 2 s à 60 s, avec une part de hasard. */
  retryMinMs: 2_000,
  retryMaxMs: 60_000,
}

/** Attente avant la tentative n° `attempt` (0, 1, 2…) : exponentielle plafonnée, ±30 % de hasard. */
export function backoff(attempt: number, min = networkConfig.retryMinMs, max = networkConfig.retryMaxMs): number {
  const base = Math.min(max, min * 2 ** attempt)
  return Math.round(base * (0.7 + Math.random() * 0.6))
}

let state: ConnectionState = {
  online: typeof navigator === 'undefined' ? true : navigator.onLine,
  realtime: 'idle',
  slow: isSlowLink(),
  syncing: false,
  pending: 0,
  failed: 0,
}
const listeners = new Set<() => void>()

function isSlowLink(): boolean {
  const link = typeof navigator === 'undefined' ? undefined
    : (navigator as Navigator & { connection?: { effectiveType?: string, saveData?: boolean } }).connection
  return link?.effectiveType === '2g' || link?.effectiveType === 'slow-2g'
}

export function getConnection(): ConnectionState {
  return state
}

export function updateConnection(patch: Partial<ConnectionState>) {
  const next = { ...state, ...patch }
  if ((Object.keys(patch) as (keyof ConnectionState)[]).every((key) => next[key] === state[key])) return
  state = next
  listeners.forEach((listener) => listener())
}

export function onConnectionChange(listener: () => void): () => void {
  listeners.add(listener)
  return () => {
    listeners.delete(listener)
  }
}

export function useConnection(): ConnectionState {
  return useSyncExternalStore(onConnectionChange, getConnection)
}

// Durées des dernières requêtes réussies : la moyenne décide de l'état « connexion faible ».
const durations: number[] = []
export function recordRequestDuration(ms: number) {
  durations.push(ms)
  if (durations.length > 6) durations.shift()
  const average = durations.reduce((sum, value) => sum + value, 0) / durations.length
  updateConnection({ slow: average > networkConfig.slowRequestMs || (average > networkConfig.slowRequestMs / 2 && isSlowLink()) })
}

if (typeof window !== 'undefined') {
  window.addEventListener('online', () => updateConnection({ online: true }))
  window.addEventListener('offline', () => updateConnection({ online: false }))
}

// Lectures en cours (salle, partie) : l'indicateur affiche « Synchronisation » si elles traînent.
let syncing = 0
export async function tracked<T>(work: Promise<T>): Promise<T> {
  syncing += 1
  updateConnection({ syncing: true })
  try {
    return await work
  } finally {
    syncing -= 1
    updateConnection({ syncing: syncing > 0 })
  }
}
