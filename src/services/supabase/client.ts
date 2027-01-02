import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from './database.types'
import { backoff, networkConfig, recordRequestDuration } from '../connection'

let client: Promise<SupabaseClient<Database>> | undefined

/**
 * Le client Supabase (environ 210 Ko, 50 Ko compressés) est téléchargé à la première demande, et non
 * avec l'accueil : la page s'affiche sans l'attendre. Il est demandé dès l'affichage de l'accueil
 * (parties publiques), donc prêt quand le joueur crée ou rejoint une partie. Si le téléchargement
 * échoue (réseau coupé), la demande suivante le relance.
 */
export function getSupabaseClient(): Promise<SupabaseClient<Database>> {
  client ??= createSupabaseClient().catch((error: unknown) => {
    client = undefined
    throw error
  })
  return client
}

async function createSupabaseClient(): Promise<SupabaseClient<Database>> {
  const url = import.meta.env.VITE_SUPABASE_URL
  const key = import.meta.env.VITE_SUPABASE_ANON_KEY

  if (!url || !key) {
    throw new Error(
      'Supabase n’est pas configuré. Copie .env.example vers .env.local et renseigne l’URL et la clé publique du projet.',
    )
  }

  const { createClient } = await import('@supabase/supabase-js')
  return createClient<Database>(url, key, {
    auth: {
      autoRefreshToken: true,
      persistSession: true,
      detectSessionInUrl: true,
    },
    global: { fetch: patientFetch },
    realtime: {
      // En 2G, rejoindre un canal peut prendre plus de 10 s (valeur par défaut) : on attend 30 s.
      timeout: 30_000,
      heartbeatIntervalMs: 30_000,
      // Reconnexion progressive avec une part de hasard : 30 téléphones ne reviennent pas tous ensemble.
      reconnectAfterMs: (tries: number) => backoff(tries),
    },
  })
}

/**
 * Requête HTTP avec un délai maximal : sans lui, une requête perdue sur un réseau instable reste
 * en attente pour toujours et bloque le bouton qui l'a lancée. Mesure aussi la durée des réponses.
 */
async function patientFetch(input: RequestInfo | URL, init: RequestInit = {}): Promise<Response> {
  const controller = new AbortController()
  const timer = setTimeout(() => controller.abort(new DOMException('Délai dépassé', 'TimeoutError')), networkConfig.requestTimeoutMs)
  const outer = init.signal
  if (outer) {
    if (outer.aborted) controller.abort(outer.reason)
    else outer.addEventListener('abort', () => controller.abort(outer.reason), { once: true })
  }
  const started = performance.now()
  try {
    const response = await fetch(input, { ...init, signal: controller.signal })
    recordRequestDuration(performance.now() - started)
    return response
  } finally {
    clearTimeout(timer)
  }
}

let pendingSession: Promise<string> | undefined

/** Les appels simultanés partagent la même connexion pour ne pas créer plusieurs invités. */
export function ensureAnonymousSession(): Promise<string> {
  pendingSession ??= openAnonymousSession().finally(() => {
    pendingSession = undefined
  })
  return pendingSession
}

async function openAnonymousSession(): Promise<string> {
  const supabase = await getSupabaseClient()
  const { data: sessionData, error: sessionError } = await supabase.auth.getSession()

  if (sessionError) throw sessionError
  if (sessionData.session) return sessionData.session.user.id

  const { data, error } = await supabase.auth.signInAnonymously()
  if (error) {
    throw new Error(
      `Impossible de créer une session invitée. Vérifie que les connexions anonymes sont activées dans Supabase Auth. ${error.message}`,
    )
  }
  if (!data.user) throw new Error('Supabase n’a renvoyé aucun utilisateur pour la session invitée.')

  return data.user.id
}
