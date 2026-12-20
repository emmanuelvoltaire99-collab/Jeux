import { t } from './i18n'

// Même alphabet que create_room côté serveur : ni 0, ni 1, ni I, ni O.
const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'
const codeLength = 6

function isValidCode(code: string): boolean {
  return code.length === codeLength && [...code].every((character) => alphabet.includes(character))
}

/** Nettoie une saisie ou un collage : « ab2-c3d », « Code : AB2C3D » ou un lien d'invitation. */
export function normalizeJoinCode(value: string): string {
  const upper = value.toUpperCase()
  const compact = upper.replace(/[^A-Z0-9]/g, '')
  if (compact.length <= codeLength) return compact

  const linkCode = /[?&]CODE=([A-Z0-9]+)/.exec(upper)?.[1]
  if (linkCode && isValidCode(linkCode)) return linkCode
  return upper.split(/[^A-Z0-9]+/).findLast(isValidCode) ?? compact.slice(0, codeLength)
}

/** Explique pourquoi un code est impossible, ou renvoie une chaîne vide. */
export function getJoinCodeProblem(code: string): string {
  const missing = codeLength - code.length
  if (missing > 0) return t('Le code comporte {length} caractères : il en manque {missing}.', { length: codeLength, missing })
  const wrong = [...new Set(code)].filter((character) => !alphabet.includes(character))
  return wrong.length > 0 ? t('Un code ne contient jamais 0, 1, I ni O. Vérifie : {characters}.', { characters: wrong.join(', ') }) : ''
}

export function getInviteLink(code: string): string {
  return `${window.location.origin}${window.location.pathname}?code=${code}`
}

/** Lit le code du lien d'invitation, puis le retire de l'adresse. */
export function takeInviteCode(): string {
  const url = new URL(window.location.href)
  const code = normalizeJoinCode(url.searchParams.get('code') ?? '')
  if (url.searchParams.has('code')) {
    url.searchParams.delete('code')
    window.history.replaceState(null, '', url)
  }
  return isValidCode(code) ? code : ''
}
