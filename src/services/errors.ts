import { t } from '../i18n'

/** Message lisible d'une erreur Supabase, réseau ou JavaScript. */
export function getErrorMessage(error: unknown): string {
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
