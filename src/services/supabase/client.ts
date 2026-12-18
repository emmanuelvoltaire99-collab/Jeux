import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import type { Database } from './database.types'

let client: SupabaseClient<Database> | undefined

export function getSupabaseClient(): SupabaseClient<Database> {
  if (client) return client

  const url = import.meta.env.VITE_SUPABASE_URL
  const key = import.meta.env.VITE_SUPABASE_ANON_KEY

  if (!url || !key) {
    throw new Error(
      'Supabase n’est pas configuré. Copie .env.example vers .env.local et renseigne l’URL et la clé publique du projet.',
    )
  }

  client = createClient<Database>(url, key, {
    auth: {
      autoRefreshToken: true,
      persistSession: true,
      detectSessionInUrl: true,
    },
  })

  return client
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
  const supabase = getSupabaseClient()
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
