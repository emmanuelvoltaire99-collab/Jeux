import { t } from '../i18n'

/** Message lisible d'une erreur Supabase, réseau ou JavaScript. */
const networkFailure = /failed to fetch|networkerror|load failed|fetch failed|network request failed/i
const timeoutFailure = /timeouterror|aborterror|délai dépassé|signal is aborted/i

/** Échec dû au réseau (coupure ou délai dépassé), et non refus du serveur. */
export function isNetworkFailure(error: unknown): boolean {
  if (typeof navigator !== 'undefined' && !navigator.onLine) return true
  const raw = error instanceof Error ? `${error.name} ${error.message}`
    : typeof error === 'object' && error !== null && 'message' in error && typeof error.message === 'string' ? error.message : ''
  return networkFailure.test(raw) || timeoutFailure.test(raw)
}

export function getErrorMessage(error: unknown): string {
  const raw = error instanceof Error ? error.message
    : typeof error === 'object' && error !== null && 'message' in error && typeof error.message === 'string' ? error.message : ''
  if (networkFailure.test(raw)) return t('Connexion perdue : ton action n’a pas été envoyée. Vérifie ta connexion, puis réessaie.')
  if (timeoutFailure.test(raw)) return t('Le serveur met trop de temps à répondre. Vérifie l’écran avant de réessayer : ton action est peut-être déjà enregistrée.')
  if (error instanceof Error) return error.message
  if (
    typeof error === 'object'
    && error !== null
    && 'message' in error
    && typeof error.message === 'string'
  ) {
    return error.message
  }
  return t('Une erreur inattendue est survenue. Réessaie.')
}
