/** Initiale du joueur ; la couleur suit son ordre d'arrivée. */
export function Avatar({ nickname, index }: { nickname: string, index: number }) {
  return <span className={`avatar avatar-${index % 4}`} aria-hidden="true">{[...nickname][0]?.toUpperCase()}</span>
}
