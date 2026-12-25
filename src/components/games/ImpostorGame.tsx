import { useEffect, useState } from 'react'
import { Check, Eye, EyeOff, Drama, Hand, MessageCircle, Mic, Vote, X } from 'lucide-react'
import {
  advanceImpostor,
  designateImpostorSuspect,
  getImpostorCard,
  guessImpostorWord,
  judgeImpostorGuess,
  markImpostorClueSpoken,
  submitImpostorClue,
  voteImpostor,
  type ImpostorCard,
} from '../../services/supabase/games'
import { readField, readList, readNumber, readText, type GameProps } from './gameProps'
import { TextForm } from './TextForm'
import { t, type Message } from '../../i18n'

type Clue = { memberId: string, text: string | null, spoken: boolean }

const phaseLabels: Record<string, Message> = {
  clues: 'Indices',
  discussion: 'Discussion',
  vote: 'Vote',
  last_chance: 'Dernière chance',
}

function readClues(data: GameProps['round']['round_data']): Clue[] {
  const clues = readField(data, 'clues')
  return Array.isArray(clues)
    ? clues.map((clue) => ({ memberId: readText(clue, 'member_id') ?? '', text: readText(clue, 'text'), spoken: readField(clue, 'spoken') === true }))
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

/** Vote à main levée : l'hôte enregistre le joueur que le groupe désigne. */
function HandVote({ players, nameOf, isDisabled, onDesignate }: {
  players: string[]
  nameOf: (id: string | null) => string
  isDisabled: boolean
  onDesignate: (id: string) => void
}) {
  const [chosen, setChosen] = useState<string | null>(null)
  return (
    <div className="vote-control impostor-hand-vote">
      <span><Hand size={16} aria-hidden="true" /> {t('Vote à main levée : comptez « 3, 2, 1 » et pointez le suspect, puis enregistre le joueur désigné.')}</span>
      <div>
        {players.map((id) => (
          <button key={id} type="button" className={chosen === id ? 'start-button' : 'leave-button'} aria-pressed={chosen === id} disabled={isDisabled} onClick={() => setChosen(id)}>{nameOf(id)}</button>
        ))}
      </div>
      {chosen && (
        <button className="start-button" type="button" disabled={isDisabled} onClick={() => onDesignate(chosen)}>
          {t('Le groupe désigne {name}', { name: nameOf(chosen) })}
        </button>
      )}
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
  // Sur place, les indices se disent à voix haute ; en ligne, ils s'écrivent.
  const isSpoken = readText(data, 'clue_mode') === 'spoken'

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
              {clue.text ? <strong>{clue.text}</strong> : clue.spoken ? <em><Mic size={13} aria-hidden="true" /> {t('indice dit à voix haute')}</em> : <em>{t('a passé son tour')}</em>}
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
          {isSpoken && speaker === currentMember?.id && (
            <div className="impostor-spoken">
              <p><Mic size={18} aria-hidden="true" /> {t('Dis ton indice à voix haute, sans dire le mot.')}</p>
              <button className="start-button" type="button" disabled={isAction || !isActive} onClick={() => onAction(() => markImpostorClueSpoken(round.id))}>
                <Check size={16} aria-hidden="true" /> {t('J’ai donné mon indice')}
              </button>
            </div>
          )}
          {isSpoken && isHost && speaker !== currentMember?.id && (
            <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => markImpostorClueSpoken(round.id))}>
              <Mic size={15} aria-hidden="true" /> {t('{name} a donné son indice', { name: nameOf(speaker) })}
            </button>
          )}
          {!isSpoken && speaker === currentMember?.id && (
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
          <p className="role-note"><MessageCircle size={16} aria-hidden="true" /> {isSpoken
            ? t('Débattez à voix haute : qui semble ne pas connaître le mot ?')
            : isOnline ? t('Débattez dans la discussion : qui semble ne pas connaître le mot ?') : t('Débattez : qui semble ne pas connaître le mot ?')}</p>
          {isHost && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceImpostor(round.id))}><Vote size={16} aria-hidden="true" /> {isSpoken ? t('Voter sur les écrans') : t('Ouvrir le vote')}</button>}
          {isHost && isSpoken && <HandVote players={presentPlayers} nameOf={nameOf} isDisabled={isAction} onDesignate={(id) => onAction(() => designateImpostorSuspect(round.id, id))} />}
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
          {isHost && isSpoken && <HandVote players={presentPlayers} nameOf={nameOf} isDisabled={isAction} onDesignate={(id) => onAction(() => designateImpostorSuspect(round.id, id))} />}
        </>
      )}

      {phase === 'last_chance' && (
        <>
          <p className="impostor-accused">{t('{name} est démasqué !', { name: nameOf(accused) })} {t('Dernière chance : deviner le mot pour gagner.')}</p>
          {isSpoken && accused === currentMember?.id && <p className="role-note"><Mic size={16} aria-hidden="true" /> {t('Dis le mot à voix haute : les autres jugent ta réponse. Tu peux aussi l’écrire.')}</p>}
          {isSpoken && accused !== currentMember?.id && card?.role !== 'impostor' && (isHost || isInGame) && (
            <div className="impostor-spoken">
              <p>{t('{name} dit le mot à voix haute. Est-ce le bon ?', { name: nameOf(accused) })}</p>
              <span className="killer-actions">
                <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => judgeImpostorGuess(round.id, true))}><Check size={15} aria-hidden="true" /> {t('Mot trouvé')}</button>
                <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => judgeImpostorGuess(round.id, false))}><X size={15} aria-hidden="true" /> {t('Raté')}</button>
              </span>
            </div>
          )}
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
          {!isSpoken && isHost && accused !== currentMember?.id && (
            <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceImpostor(round.id))}>{t('Terminer sans réponse')}</button>
          )}
        </>
      )}
    </div>
  )
}
