const moonPath = 'M348.8 130A231 231 0 1 0 410.2 463.2A172 172 0 1 1 348.8 130Z'
const starPath = 'M53 0L66 40L106 53L66 66L53 106L40 66L0 53L40 40Z'

/** Croissant du logo, redessiné en vecteur : le fichier PNG est rogné sur ses bords. */
export function Moon({ className }: { className?: string }) {
  return <svg className={className} viewBox="-10 88 430 474" aria-hidden="true"><path d={moonPath} fill="currentColor" /></svg>
}

export function Star({ className }: { className?: string }) {
  return <svg className={className} viewBox="0 0 106 106" aria-hidden="true"><path d={starPath} fill="currentColor" /></svg>
}

export function Brand() {
  return (
    <span className="brand-mark">
      <span className="brand-symbol"><Moon /><Star /></span>
      <span className="brand-name">PYJAMA PARTY</span>
    </span>
  )
}
