import { useEffect, useState } from 'react'
import { Eye, EyeOff, Drama, MessageCircle, Vote } from 'lucide-react'
import {
  advanceImpostor,
  getImpostorCard,
  guessImpostorWord,
  submitImpostorClue,
  voteImpostor,
  type ImpostorCard,
} from '../../services/supabase/games'
import { readField, readList, readNumber, readText, type GameProps } from './gameProps'
import { TextForm } from './TextForm'
import { t, type Message } from '../../i18n'

type Clue = { memberId: string, text: string | null }

const phaseLabels: Record<string, Message> = {
  clues: 'Indices',
  discussion: 'Discussion',
  vote: 'Vote',
  last_chance: 'Dernière chance',
}

function readClues(data: GameProps['round']['round_data']): Clue[] {
  const clues = readField(data, 'clues')
  return Array.isArray(clues)
    ? clues.map((clue) => ({ memberId: readText(clue, 'member_id') ?? '', text: readText(clue, 'text') }))
    : []
}

/** Carte personnelle : le mot, ou le rôle d'imposteur. Cachée par défaut, pour jouer dans la même pièce. */
function SecretCard({ card, category, impostorCount }: { card: ImpostorCard | null, category: string | null, impostorCount: number }) {
  const [isShown, setIsShown] = useState(false)
  if (!card) return <p className="role-note">{t('Distribution des cartes…')}</p>
  if (card.role === 'spectator') return <p className="role-note">{t('Tu es arrivé après la distribution : tu regardes cette manche.')}</p>

  return (
    <div className={isShown ? 'impostor-card is-shown' : 'impostor-card'}>
      {isShown
        ? card.role === 'impostor'
          ? (
            <>
              <Drama size={30} aria-hidden="true" />
              <strong>{t('Tu es l’imposteur')}</strong>
              <span>{impostorCount > 1 ? t('Vous êtes {count} imposteurs. Fais comme si tu connaissais le mot.', { count: impostorCount }) : t('Fais comme si tu connaissais le mot.')}</span>
            </>
          )
          : (
            <>
              <span>{t('Le mot secret')}</span>
              <strong>{card.word}</strong>
            </>
          )
        : <span>{t('Cache ton écran, puis regarde ta carte.')}</span>}
      {category && <small>{t('Catégorie : {name}', { name: category })}</small>}
      <button type="button" className="leave-button" aria-pressed={isShown} onClick={() => setIsShown(!isShown)}>
        {isShown ? <EyeOff size={15} aria-hidden="true" /> : <Eye size={15} aria-hidden="true" />}
        {isShown ? t('Cacher ma carte') : t('Voir ma carte')}
      </button>
    </div>
  )
}

export function ImpostorGame({ round, members, currentMember, isHost, isOnline, myVote, isAction, onAction }: GameProps) {
  const [card, setCard] = useState<ImpostorCard | null>(null)
  useEffect(() => {
    let active = true
    void getImpostorCard(round.id).then((value) => { if (active) setCard(value) }).catch(() => undefined)
    return () => {
      active = false
    }
  }, [round.id])

  const data = round.round_data
  const phase = readText(data, 'phase') ?? 'clues'
  const order = readList(data, 'order')
  const turn = readNumber(data, 'turn')
  const clueRounds = readNumber(data, 'clue_rounds') || 1
  const clues = readClues(data)
  const voted = readList(data, 'voted')
  const accused = readText(data, 'accused')
  const nameOf = (id: string | null) => members.find((member) => member.id === id)?.nickname ?? t('Un ancien joueur')
  const speaker = order.length > 0 ? order[turn % order.length] : null
  const isInGame = currentMember !== null && order.includes(currentMember.id)
  const presentPlayers = order.filter((id) => members.some((member) => member.id === id))
  const isActive = round.status === 'active'

  return (
    <div className="impostor">
      <SecretCard card={card} category={readText(data, 'category')} impostorCount={readNumber(data, 'impostor_count')} />

      <ol className="impostor-phases" aria-label={t('Étapes de la manche')}>
        {Object.entries(phaseLabels).map(([id, label]) => (
          <li key={id} aria-current={id === phase ? 'step' : undefined}>{t(label)}</li>
        ))}
      </ol>

      {clues.length > 0 && (
        <ol className="impostor-clues" aria-label={t('Indices donnés')}>
          {clues.map((clue, index) => (
            <li key={index}>
              <span>{nameOf(clue.memberId)}</span>
              {clue.text ? <strong>{clue.text}</strong> : <em>{t('a passé son tour')}</em>}
            </li>
          ))}
        </ol>
      )}

      {phase === 'clues' && speaker && (
        <>
          <p className="role-note">
            {t('Tour d’indices {count} / {total}', { count: Math.floor(turn / Math.max(order.length, 1)) + 1, total: clueRounds })}
            {' · '}
            {speaker === currentMember?.id ? t('À toi de donner un indice.') : t('C’est au tour de {name}.', { name: nameOf(speaker) })}
          </p>
          {speaker === currentMember?.id && (
            <TextForm
              label={t('Ton indice (un mot ou une courte expression)')}
              placeholder={t('Sans dire le mot')}
              button={t('Envoyer')}
              maxLength={40}
              isDisabled={isAction || !isActive}
              onSubmit={(text) => onAction(() => submitImpostorClue(round.id, text))}
            />
          )}
          {isHost && speaker !== currentMember?.id && (
            <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceImpostor(round.id))}>
              {t('Passer le tour de {name}', { name: nameOf(speaker) })}
            </button>
          )}
        </>
      )}

      {phase === 'discussion' && (
        <>
          <p className="role-note"><MessageCircle size={16} aria-hidden="true" /> {isOnline ? t('Débattez dans la discussion : qui semble ne pas connaître le mot ?') : t('Débattez : qui semble ne pas connaître le mot ?')}</p>
          {isHost && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceImpostor(round.id))}><Vote size={16} aria-hidden="true" /> {t('Ouvrir le vote')}</button>}
        </>
      )}

      {phase === 'vote' && (
        <>
          {isInGame && (
            <div className="vote-control">
              <span>{t('Vote en secret pour le suspect')}</span>
              <div>
                {presentPlayers.filter((id) => id !== currentMember?.id).map((id) => {
                  const isSelected = myVote?.target_member_id === id
                  return (
                    <button key={id} type="button" className={isSelected ? 'start-button' : 'leave-button'} aria-pressed={isSelected} disabled={isAction} onClick={() => onAction(() => voteImpostor(round.id, id))}>
                      {nameOf(id)}
                    </button>
                  )
                })}
              </div>
            </div>
          )}
          <p className="role-note">{t('{count} / {total} ont voté', { count: voted.filter((id) => presentPlayers.includes(id)).length, total: presentPlayers.length })}</p>
          {isHost && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceImpostor(round.id))}>{t('Clore le vote')}</button>}
        </>
      )}

      {phase === 'last_chance' && (
        <>
          <p className="impostor-accused">{t('{name} est démasqué !', { name: nameOf(accused) })} {t('Dernière chance : deviner le mot pour gagner.')}</p>
          {accused === currentMember?.id && (
            <TextForm
              label={t('Quel était le mot ?')}
              placeholder={t('Ta réponse')}
              button={t('Tenter ma chance')}
              maxLength={80}
              isDisabled={isAction}
              onSubmit={(text) => onAction(() => guessImpostorWord(round.id, text))}
            />
          )}
          {isHost && accused !== currentMember?.id && (
            <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceImpostor(round.id))}>{t('Terminer sans réponse')}</button>
          )}
        </>
      )}
    </div>
  )
}
