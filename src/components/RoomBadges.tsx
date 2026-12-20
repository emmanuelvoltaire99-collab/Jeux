import { getLabel, playModes } from '../data/gameOptions'
import { t } from '../i18n'
import type { RoomRow } from '../services/supabase/database.types'

export function RoomBadges({ room }: { room: Pick<RoomRow, 'play_mode' | 'is_adult' | 'language'> }) {
  return (
    <span className="room-badges">
      <span>{getLabel(playModes, room.play_mode)}</span>
      <span>{room.language === 'en' ? t('Questions en anglais') : t('Questions en français')}</span>
      {room.is_adult && <span className="adult-badge">18+</span>}
    </span>
  )
}
