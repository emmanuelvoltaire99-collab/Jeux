import { t } from '../i18n'

/** Message lisible d'une erreur Supabase, réseau ou JavaScript. */
const networkFailure = /failed to fetch|networkerror|load failed|fetch failed|network request failed/i

export function getErrorMessage(error: unknown): string {
  const raw = error instanceof Error ? error.message
    : typeof error === 'object' && error !== null && 'message' in error && typeof error.message === 'string' ? error.message : ''
  if (networkFailure.test(raw)) return t('Connexion perdue : ton action n’a pas été envoyée. Vérifie ta connexion, puis réessaie.')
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
