import type { DlmColor } from '../../services/supabase/games'
import type { Json } from '../../services/supabase/database.types'
import { readField, readText } from './gameProps'
import type { Message } from '../../i18n'

export type DlmTeam = 'lavender' | 'rose'
export type DlmCard = { icon: string, label: string }

export const dlmTeamNames: Record<DlmTeam, Message> = { lavender: 'Lavande', rose: 'Rose' }
export const colorNames: Record<DlmColor, Message> = { lavender: 'Lavande', rose: 'Rose', neutral: 'Neutre', danger: 'Danger' }

export const other = (team: DlmTeam): DlmTeam => team === 'lavender' ? 'rose' : 'lavender'
export const isTeam = (value: unknown): value is DlmTeam => value === 'lavender' || value === 'rose'
export const isColor = (value: unknown): value is DlmColor => isTeam(value) || value === 'neutral' || value === 'danger'

export function readDlmCards(data: Json | undefined): DlmCard[] {
  const cards = readField(data, 'cards')
  if (!Array.isArray(cards)) return []
  return cards.map((card) => ({ icon: readText(card, 'icon') ?? '', label: readText(card, 'label') ?? '' }))
}

export function readDlmColors(data: Json | undefined, key: string): (DlmColor | null)[] {
  const list = readField(data, key)
  return Array.isArray(list) ? list.map((value) => isColor(value) ? value : null) : []
}

export function readTeam(data: Json | undefined, team: DlmTeam): string[] {
  const list = readField(readField(data, 'teams'), team)
  return Array.isArray(list) ? list.filter((id): id is string => typeof id === 'string') : []
}

