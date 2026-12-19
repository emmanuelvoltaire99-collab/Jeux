import { useSyncExternalStore } from 'react'

/** Deux pages, dans le fragment de l'adresse : aucun réglage d'hébergement n'est requis. */
export type Route = 'home' | 'room'

const hashes: Record<Route, string> = { home: '#/', room: '#/salle' }

function getRoute(): Route {
  return window.location.hash === hashes.room ? 'room' : 'home'
}

function subscribe(onChange: () => void): () => void {
  window.addEventListener('hashchange', onChange)
  return () => window.removeEventListener('hashchange', onChange)
}

export function useRoute(): Route {
  return useSyncExternalStore(subscribe, getRoute)
}

/** `replace` évite que le bouton Retour ramène à une page devenue vide. */
export function goTo(route: Route, { replace = false } = {}) {
  if (getRoute() === route) return
  if (replace) window.location.replace(hashes[route])
  else window.location.hash = hashes[route]
}
