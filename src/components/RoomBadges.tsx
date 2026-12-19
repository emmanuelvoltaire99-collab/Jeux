import { getLabel, playModes } from '../data/gameOptions'

export function RoomBadges({ playMode, isAdult }: { playMode: string, isAdult: boolean }) {
  return (
    <span className="room-badges">
      <span>{getLabel(playModes, playMode)}</span>
      {isAdult && <span className="adult-badge">18+</span>}
    </span>
  )
}
