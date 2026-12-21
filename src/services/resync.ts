const interval = 8000

/**
 * Filet de sécurité du temps réel : relit l'état à intervalle régulier et au retour
 * sur l'onglet, pour rattraper un événement perdu ou retardé. Renvoie l'arrêt.
 */
export function keepInSync(refresh: () => void, every = interval): () => void {
  const refreshIfVisible = () => {
    if (!document.hidden) refresh()
  }
  const timer = window.setInterval(refreshIfVisible, every)
  document.addEventListener('visibilitychange', refreshIfVisible)
  window.addEventListener('online', refreshIfVisible)
  return () => {
    window.clearInterval(timer)
    document.removeEventListener('visibilitychange', refreshIfVisible)
    window.removeEventListener('online', refreshIfVisible)
  }
}
