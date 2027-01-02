import { useSyncExternalStore } from 'react'
import { backoff, updateConnection } from './connection'
import { getErrorMessage, isNetworkFailure } from './errors'
import { deleteLocal, listLocal, writeLocal } from './localStore'
import { ensureAnonymousSession, getSupabaseClient } from './supabase/client'
import type { Json } from './supabase/database.types'

/**
 * Actions gardées sur le téléphone quand le réseau manque : réponses écrites, choix et votes.
 *
 * Le serveur enregistre une seule réponse et un seul vote par joueur et par manche (contraintes
 * uniques, la dernière valeur remplace la précédente) : renvoyer la même action ne crée jamais de
 * doublon. Chaque action porte un identifiant (`id`, l'identifiant d'action côté client) ; une
 * nouvelle action sur la même manche remplace celle qui attendait encore (la dernière gagne, comme
 * sur le serveur). Rien n'est tenu pour validé avant la réponse du serveur, qui vérifie encore
 * droits, état et échéance de la manche : une réponse arrivée après la clôture est refusée, et
 * le joueur voit pourquoi.
 */
export type PendingKind = 'answer' | 'vote'

export interface PendingAction {
  id: string
  userId: string
  roundId: string
  kind: PendingKind
  args: { answerText?: string | null, answerData?: Json, targetMemberId?: string }
  createdAt: number
  status: 'pending' | 'failed'
  error?: string
}

/** Signale à l'écran qu'une action est gardée pour plus tard (ce n'est pas une erreur). */
export class PendingActionError extends Error {
  constructor() {
    super('Pas de réseau : ton action est gardée et partira dès le retour de la connexion.')
    this.name = 'PendingActionError'
  }
}

/** Au-delà, une action oubliée n'a plus de sens (la manche est finie depuis longtemps). */
const maxAgeMs = 6 * 60 * 60 * 1000

let actions: PendingAction[] = []
let loaded = false
const listeners = new Set<() => void>()
const syncedListeners = new Set<(action: PendingAction) => void>()

function publish(next: PendingAction[]) {
  actions = next
  updateConnection({
    pending: next.filter((action) => action.status === 'pending').length,
    failed: next.filter((action) => action.status === 'failed').length,
  })
  listeners.forEach((listener) => listener())
}

function keyOf(action: PendingAction) {
  return `${action.userId}:${action.id}`
}

async function load(userId: string) {
  const stored = await listLocal<PendingAction>('actions', `${userId}:`)
  const fresh = stored.filter((action) => Date.now() - action.createdAt < maxAgeMs)
  await Promise.all(stored.filter((action) => !fresh.includes(action)).map((action) => deleteLocal('actions', keyOf(action))))
  loaded = true
  publish(fresh.sort((a, b) => a.createdAt - b.createdAt))
}

async function send(action: PendingAction) {
  const supabase = await getSupabaseClient()
  const { error } = action.kind === 'answer'
    ? await supabase.rpc('submit_answer', { p_round_id: action.roundId, p_answer_text: action.args.answerText ?? null, p_answer_data: action.args.answerData ?? {} })
    : await supabase.rpc('submit_vote', { p_round_id: action.roundId, p_target_member_id: action.args.targetMemberId ?? '' })
  if (error) throw error
}

async function enqueue(kind: PendingKind, roundId: string, args: PendingAction['args']) {
  const userId = await ensureAnonymousSession()
  if (!loaded) await load(userId)
  const action: PendingAction = { id: crypto.randomUUID(), userId, roundId, kind, args, createdAt: Date.now(), status: 'pending' }
  const replaced = actions.filter((item) => item.userId === userId && item.roundId === roundId && item.kind === kind)
  await Promise.all(replaced.map((item) => deleteLocal('actions', keyOf(item))))
  await writeLocal('actions', keyOf(action), action)
  publish([...actions.filter((item) => !replaced.includes(item)), action])
  scheduleFlush(0)
}

/**
 * Envoie l'action ; si le réseau manque (hors ligne, coupure, délai dépassé), la garde pour plus
 * tard et lève `PendingActionError`. Un refus du serveur est renvoyé tel quel.
 */
export async function sendOrQueue(kind: PendingKind, roundId: string, args: PendingAction['args']): Promise<void> {
  const action: PendingAction = { id: '', userId: '', roundId, kind, args, createdAt: Date.now(), status: 'pending' }
  if (navigator.onLine) {
    try {
      await ensureAnonymousSession()
      await send(action)
      // Une action plus ancienne sur la même manche n'a plus lieu de partir.
      const stale = actions.filter((item) => item.roundId === roundId && item.kind === kind)
      if (stale.length) {
        await Promise.all(stale.map((item) => deleteLocal('actions', keyOf(item))))
        publish(actions.filter((item) => !stale.includes(item)))
      }
      return
    } catch (error: unknown) {
      if (!isNetworkFailure(error)) throw error
    }
  }
  await enqueue(kind, roundId, args)
  throw new PendingActionError()
}

let flushing = false
let attempt = 0
let timer: ReturnType<typeof setTimeout> | undefined

function scheduleFlush(delay: number) {
  clearTimeout(timer)
  timer = setTimeout(() => void flushPendingActions(), delay)
}

/** Envoie les actions en attente, dans l'ordre. S'arrête à la première coupure et réessaie plus tard. */
export async function flushPendingActions(): Promise<void> {
  if (flushing) return
  flushing = true
  try {
    const userId = await ensureAnonymousSession()
    if (!loaded) await load(userId)
    for (const action of actions.filter((item) => item.userId === userId && item.status === 'pending')) {
      if (!navigator.onLine) return
      try {
        await send(action)
        attempt = 0
        await deleteLocal('actions', keyOf(action))
        publish(actions.filter((item) => item.id !== action.id))
        syncedListeners.forEach((listener) => listener(action))
      } catch (error: unknown) {
        if (isNetworkFailure(error)) {
          scheduleFlush(backoff(attempt++))
          return
        }
        const failed: PendingAction = { ...action, status: 'failed', error: getErrorMessage(error) }
        await writeLocal('actions', keyOf(failed), failed)
        publish(actions.map((item) => item.id === action.id ? failed : item))
      }
    }
  } catch {
    // Session indisponible (réseau) : nouvel essai plus tard.
    scheduleFlush(backoff(attempt++))
  } finally {
    flushing = false
  }
}

export async function retryPendingAction(id: string) {
  const action = actions.find((item) => item.id === id)
  if (!action) return
  const again: PendingAction = { ...action, status: 'pending', error: undefined }
  await writeLocal('actions', keyOf(again), again)
  publish(actions.map((item) => item.id === id ? again : item))
  attempt = 0
  void flushPendingActions()
}

export async function dropPendingAction(id: string) {
  const action = actions.find((item) => item.id === id)
  if (!action) return
  await deleteLocal('actions', keyOf(action))
  publish(actions.filter((item) => item.id !== id))
}

/** En quittant la salle : plus rien ne doit partir pour elle. */
export async function clearPendingActions() {
  await Promise.all(actions.map((action) => deleteLocal('actions', keyOf(action))))
  publish([])
}

export function onActionSynced(listener: (action: PendingAction) => void): () => void {
  syncedListeners.add(listener)
  return () => {
    syncedListeners.delete(listener)
  }
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => {
    listeners.delete(listener)
  }
}

export function usePendingActions(): PendingAction[] {
  return useSyncExternalStore(subscribe, () => actions)
}

if (typeof window !== 'undefined') {
  window.addEventListener('online', () => {
    attempt = 0
    scheduleFlush(500 + Math.random() * 1500)
  })
}
