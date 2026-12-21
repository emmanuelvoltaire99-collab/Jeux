import type { Json, RoomMemberRow } from '../../services/supabase/database.types'
import { readField, readNumber, readText } from './gameProps'
import { t, type Message } from '../../i18n'

/** Le Loup : noms des rôles et récit des morts, partagés par la partie et ses résultats. */
export const werewolfRoles: Record<string, Message> = {
  werewolf: 'Loup-garou',
  seer: 'Voyante',
  witch: 'Sorcière',
  villager: 'Villageois',
}

const causeLabels: Record<string, Message> = {
  wolves: '{name} a été dévoré par les loups. C’était : {role}.',
  witch: '{name} a été empoisonné. C’était : {role}.',
  vote: '{name} a été éliminé par le village. C’était : {role}.',
  left: '{name} a quitté la partie. C’était : {role}.',
}

export type Death = { memberId: string, role: string, cause: string, day: number }

export function readDeaths(data: Json | undefined): Death[] {
  const list = readField(data, 'deaths')
  return Array.isArray(list)
    ? list.map((item) => ({
      memberId: readText(item, 'member_id') ?? '',
      role: readText(item, 'role') ?? 'villager',
      cause: readText(item, 'cause') ?? 'vote',
      day: readNumber(item, 'day'),
    }))
    : []
}

export function useMemberNames(members: RoomMemberRow[]) {
  return (id: string | null | undefined) => members.find((member) => member.id === id)?.nickname ?? t('Un ancien joueur')
}

export function deathText(death: Death, nameOf: (id: string) => string): string {
  return t(causeLabels[death.cause] ?? causeLabels.vote, { name: nameOf(death.memberId), role: t(werewolfRoles[death.role] ?? 'Villageois') })
}

