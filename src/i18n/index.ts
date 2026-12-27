import { useSyncExternalStore } from 'react'
// Le dictionnaire anglais n'est téléchargé que pour un joueur qui choisit l'anglais (76 Ko de moins
// pour les autres, précieux en 2G). Le type reste vérifié à la compilation.
import type { en } from './en'

export type Language = 'fr' | 'en'
/** Texte français de référence, dont la traduction existe. */
export type Message = keyof typeof en

type Params = Record<string, string | number>

const storageKey = 'pyjama-party-language'
const listeners = new Set<() => void>()

/** Le choix du joueur, sinon la langue de l'appareil. */
function getInitialLanguage(): Language {
  try {
    const saved = window.localStorage.getItem(storageKey)
    if (saved === 'fr' || saved === 'en') return saved
  } catch {
    // Stockage indisponible : on suit la langue de l'appareil.
  }
  return navigator.language.toLowerCase().startsWith('fr') ? 'fr' : 'en'
}

let language: Language = getInitialLanguage()
let english: Record<Message, string> | null = null

/** Charge le dictionnaire anglais (une seule fois). */
export async function loadEnglish(): Promise<void> {
  english ??= (await import('./en')).en
}

function applyToDocument() {
  document.documentElement.lang = language
  document.title = language === 'fr'
    ? 'PYJAMA PARTY — Jeux multijoueurs pour vos soirées'
    : 'PYJAMA PARTY — Multiplayer party games for your nights in'
}
applyToDocument()

export async function setLanguage(next: Language) {
  if (next === 'en') {
    try {
      await loadEnglish()
    } catch {
      // Dictionnaire injoignable (hors ligne, jamais chargé) : on reste en français.
      return
    }
  }
  language = next
  try {
    window.localStorage.setItem(storageKey, next)
  } catch {
    // Le choix vaut alors pour cette visite seulement.
  }
  applyToDocument()
  listeners.forEach((listener) => listener())
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => {
    listeners.delete(listener)
  }
}

/** À lire dans App : un changement de langue redessine toute la page. */
export function useLanguage(): Language {
  return useSyncExternalStore(subscribe, () => language)
}

/** Texte dans la langue du joueur. `{nom}` est remplacé par `params.nom`. */
export function t(message: Message, params: Params = {}): string {
  const text: string = language === 'en' && english ? english[message] : message
  return text.replace(/\{(\w+)\}/g, (placeholder, name: string) => String(params[name] ?? placeholder))
}

/** Messages du serveur écrits avant un renommage : on affiche le nouveau nom. */
const renamed: Record<string, Message> = {
  'Il faut au moins 3 joueurs pour Imposter.': 'Il faut au moins 3 joueurs pour Imposteur.',
  'Cette action est réservée à Imposter.': 'Cette action est réservée à Imposteur.',
}

/** Pour un texte venu du serveur : traduit s'il est connu, sinon rendu tel quel. */
export function translate(text: string): string {
  const message = renamed[text] ?? text
  return english && message in english ? t(message as Message) : message
}

/** Langue à préparer avant le premier affichage. */
export function getLanguage(): Language {
  return language
}
