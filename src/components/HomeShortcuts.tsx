import { useEffect, useRef, useState, type MouseEvent } from 'react'
import { t } from '../i18n'

export type Shortcut = { id: string, label: string, count?: number }

/**
 * Rangée de raccourcis collée en haut de l'écran : atteindre une section de l'accueil sans dérouler
 * toute la page. La section visible est mise en évidence. Le défilement ne touche pas l'adresse
 * (le fragment `#` sert à passer de l'accueil à la salle).
 */
export function HomeShortcuts({ items }: { items: Shortcut[] }) {
  const [current, setCurrent] = useState<string | null>(null)
  const ids = items.map((item) => item.id).join()
  const listRef = useRef<HTMLUListElement>(null)

  // La rangée défile à l'horizontale pour garder le raccourci en cours visible, aligné à gauche.
  useEffect(() => {
    const list = listRef.current
    const link = current ? list?.querySelector<HTMLElement>(`a[href="#${current}"]`) : null
    if (!list || !link) return
    const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    list.scrollTo({ left: Math.max(0, link.parentElement!.offsetLeft - list.offsetLeft), behavior: reduce ? 'auto' : 'smooth' })
  }, [current])

  useEffect(() => {
    const sections = ids.split(',').map((id) => document.getElementById(id)).filter((section) => section !== null)
    if (!sections.length) return
    // Section en cours : la dernière dont le haut est passé sous la rangée (calcul une fois par image).
    let frame = 0
    const update = () => {
      frame = 0
      const passed = sections.filter((section) => section.getBoundingClientRect().top <= 96)
      setCurrent(passed.at(-1)?.id ?? null)
    }
    const schedule = () => {
      frame ||= window.requestAnimationFrame(update)
    }
    update()
    window.addEventListener('scroll', schedule, { passive: true })
    window.addEventListener('resize', schedule)
    return () => {
      window.cancelAnimationFrame(frame)
      window.removeEventListener('scroll', schedule)
      window.removeEventListener('resize', schedule)
    }
  }, [ids])

  function go(event: MouseEvent<HTMLAnchorElement>, id: string) {
    event.preventDefault()
    const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches
    document.getElementById(id)?.scrollIntoView({ behavior: reduce ? 'auto' : 'smooth', block: 'start' })
  }

  return (
    <nav className="home-shortcuts" aria-label={t('Sections de la page')}>
      <ul ref={listRef}>
        {items.map((item) => (
          <li key={item.id}>
            <a href={`#${item.id}`} aria-current={current === item.id ? 'location' : undefined} onClick={(event) => go(event, item.id)}>
              {item.label}
              {item.count !== undefined && <span className="shortcut-count">{item.count}</span>}
            </a>
          </li>
        ))}
      </ul>
    </nav>
  )
}
