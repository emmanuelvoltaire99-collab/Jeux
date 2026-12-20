import type { RoomMemberRow } from '../../services/supabase/database.types'
import { submitChallengeResponse, type PublicGameRoundRow } from '../../services/supabase/games'
import { TextForm } from './TextForm'
import { readField, readText, type GameProps } from './gameProps'
import { t } from '../../i18n'

/** Catégories de La Roue où tout le monde peut répondre. */
const sharedCategories = ['group', 'duel']

export function ResponseList({ round, members }: { round: PublicGameRoundRow, members: RoomMemberRow[] }) {
  const responses = Object.entries(readField(round.round_data, 'responses') ?? {})
  if (responses.length === 0) return null
  return (
    <ul className="challenge-responses" role="log" aria-label={t('Réponses')}>
      {responses.map(([memberId, text]) => (
        <li key={memberId}>
          <span>{members.find((member) => member.id === memberId)?.nickname ?? t('Un joueur')}</span>
          <strong>{String(text)}</strong>
        </li>
      ))}
    </ul>
  )
}

/** À distance, la vérité ou le défi se relève par écrit, devant tout le monde. */
export function ChallengeResponses({ round, members, currentMember, isCurrentPlayer, isOnline, isAction, onAction }: GameProps) {
  const canRespond = isCurrentPlayer || sharedCategories.includes(readText(round.round_data, 'category') ?? '')
  const hasResponded = readText(readField(round.round_data, 'responses'), currentMember?.id ?? '') !== null
  if (!isOnline) return null

  return (
    <>
      <ResponseList round={round} members={members} />
      {canRespond && round.status === 'active' && (
        <TextForm
          label={hasResponded ? t('Modifie ta réponse') : t('Ta réponse, visible de tous')}
          placeholder={t('Écris ici')}
          button={hasResponded ? t('Modifier') : t('Publier')}
          maxLength={280}
          isDisabled={isAction}
          onSubmit={(text) => onAction(() => submitChallengeResponse(round.id, text))}
        />
      )}
    </>
  )
}
