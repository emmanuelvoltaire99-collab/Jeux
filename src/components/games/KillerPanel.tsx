import { useEffect, useState, type ReactNode } from 'react'
import { Check, Crosshair, Eye, EyeOff, Gavel, Globe, LogOut, MapPin, Shuffle, Trophy, X } from 'lucide-react'
import type { GameSessionGameRow, RoomMemberRow } from '../../services/supabase/database.types'
import {
  answerKillerClaim,
  cancelKillerClaim,
  changeKillerMission,
  claimKillerKill,
  getKillerCard,
  getKillerResults,
  getKillerReviews,
  quitKiller,
  resolveKillerClaim,
  stopKiller,
  type KillerCard,
  type KillerChannel,
  type KillerResults as Results,
  type KillerReview,
  type KillerStory,
} from '../../services/supabase/killer'
import { readField, readNumber, readText, type RunAction } from './gameProps'
import { t, type Message } from '../../i18n'

type KillerPanelProps = {
  game: GameSessionGameRow
  members: RoomMemberRow[]
  currentMember: RoomMemberRow | null
  isHost: boolean
  isOnline: boolean
  isAction: boolean
  onAction: RunAction
}

type Eliminated = { memberId: string, reason: string }

const reasonLabels: Record<string, Message> = {
  killed: '{name} est éliminé.',
  quit: '{name} a quitté la partie.',
  left: '{name} a quitté la salle.',
}

function readEliminated(game: GameSessionGameRow): Eliminated[] {
  const list = readField(game.state, 'eliminated')
  return Array.isArray(list)
    ? list.map((item) => ({ memberId: readText(item, 'member_id') ?? '', reason: readText(item, 'reason') ?? 'killed' }))
    : []
}

function useNames(members: RoomMemberRow[]) {
  return (id: string | null | undefined) => members.find((member) => member.id === id)?.nickname ?? t('Un ancien joueur')
}

const channelLabels: Record<KillerChannel, Message> = {
  in_person: 'Sur place',
  online: 'En ligne',
}

/** Comment la mission a été réussie, et où, tel que le tueur l'a raconté. */
function StoryLine({ story }: { story: KillerStory }) {
  if (!story.how) return null
  return (
    <span className="killer-story">
      {story.channel === 'online' ? <Globe size={14} aria-hidden="true" /> : <MapPin size={14} aria-hidden="true" />}
      {story.channel && <b>{t(channelLabels[story.channel])}</b>}
      {t('« {text} »', { text: story.how })}
    </span>
  )
}

/** Réclamer une élimination : où et comment la mission a été réussie. */
function ClaimForm({ isOnline, isDisabled, onSubmit, onCancel }: {
  isOnline: boolean
  isDisabled: boolean
  onSubmit: (how: string, channel: KillerChannel) => void
  onCancel: () => void
}) {
  const [channel, setChannel] = useState<KillerChannel>(isOnline ? 'online' : 'in_person')
  const [how, setHow] = useState('')
  const text = how.trim()
  return (
    <form className="killer-claim" onSubmit={(event) => {
      event.preventDefault()
      if (text.length >= 3) onSubmit(text, channel)
    }}>
      <fieldset>
        <legend>{t('Où as-tu réussi ta mission ?')}</legend>
        {(['in_person', 'online'] as const).map((id) => (
          <button key={id} type="button" className={channel === id ? 'start-button' : 'leave-button'} aria-pressed={channel === id} onClick={() => setChannel(id)}>
            {id === 'online' ? <Globe size={15} aria-hidden="true" /> : <MapPin size={15} aria-hidden="true" />} {t(channelLabels[id])}
          </button>
        ))}
      </fieldset>
      <label>{t('Comment as-tu réussi ? Ta cible le lira avant de confirmer.')}
        <textarea value={how} maxLength={200} rows={3} required placeholder={t('Ex. : je lui ai parlé de la plage, elle a dit « parasol ».')} onChange={(event) => setHow(event.target.value)} />
      </label>
      <span className="killer-actions">
        <button className="start-button" type="submit" disabled={isDisabled || text.length < 3}><Check size={16} aria-hidden="true" /> {t('Envoyer à ma cible')}</button>
        <button className="leave-button" type="button" onClick={onCancel}>{t('Annuler')}</button>
      </span>
    </form>
  )
}

/** Bouton en deux temps, pour les gestes qu'on ne rattrape pas. */
function ConfirmButton({ label, confirm, isDisabled, onConfirm, icon }: {
  label: string
  confirm: string
  isDisabled: boolean
  onConfirm: () => void
  icon?: ReactNode
}) {
  const [isAsking, setIsAsking] = useState(false)
  return isAsking
    ? (
      <span className="confirm-abandon" role="group" aria-label={label}>
        <button className="leave-button is-danger" type="button" disabled={isDisabled} onClick={() => {
          setIsAsking(false)
          onConfirm()
        }}>{confirm}</button>
        <button className="leave-button" type="button" onClick={() => setIsAsking(false)}>{t('Continuer')}</button>
      </span>
    )
    : <button className="leave-button" type="button" disabled={isDisabled} onClick={() => setIsAsking(true)}>{icon}{label}</button>
}

/** Carte personnelle : cible et mission, cachées par défaut. */
function MissionCard({ target, mission }: { target: string, mission: string }) {
  const [isShown, setIsShown] = useState(false)
  return (
    <div className={isShown ? 'killer-card is-shown' : 'killer-card'}>
      {isShown
        ? (
          <>
            <span>{t('Ta cible')}</span>
            <strong>{target}</strong>
            <span>{t('Ta mission')}</span>
            <p>{mission}</p>
          </>
        )
        : <span>{t('Cache ton écran, puis regarde ta mission.')}</span>}
      <button type="button" className="leave-button" aria-pressed={isShown} onClick={() => setIsShown(!isShown)}>
        {isShown ? <EyeOff size={15} aria-hidden="true" /> : <Eye size={15} aria-hidden="true" />}
        {isShown ? t('Cacher ma mission') : t('Voir ma mission')}
      </button>
    </div>
  )
}

/** Demandes à trancher par l'hôte : seulement celles-ci, jamais les cibles des autres. */
function HostReviews({ game, nameOf, isAction, onAction }: {
  game: GameSessionGameRow
  nameOf: (id: string | null | undefined) => string
  isAction: boolean
  onAction: RunAction
}) {
  const [reviews, setReviews] = useState<KillerReview[]>([])
  const version = readNumber(game.state, 'version')
  useEffect(() => {
    let active = true
    const load = () => void getKillerReviews(game.id).then((value) => { if (active) setReviews(value) }).catch(() => undefined)
    load()
    // Une demande sans réponse devient arbitrable après 5 minutes, sans autre signal.
    const timer = window.setInterval(load, 30_000)
    return () => {
      active = false
      window.clearInterval(timer)
    }
  }, [game.id, version])

  if (reviews.length === 0) return null
  return (
    <section className="killer-reviews" aria-label={t('Demandes à trancher')}>
      <h4><Gavel size={16} aria-hidden="true" /> {t('Demandes à trancher')}</h4>
      <ul>
        {reviews.map((review) => (
          <li key={review.id}>
            <span>
              {review.status === 'disputed'
                ? t('{victim} conteste l’élimination par {killer}.', { victim: nameOf(review.victim_member_id), killer: nameOf(review.killer_member_id) })
                : t('{victim} n’a pas répondu à {killer} depuis 5 minutes.', { victim: nameOf(review.victim_member_id), killer: nameOf(review.killer_member_id) })}
            </span>
            <em>« {review.mission} »</em>
            <StoryLine story={review} />
            <span className="killer-actions">
              <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => resolveKillerClaim(review.id, true))}><Check size={15} aria-hidden="true" /> {t('Valider l’élimination')}</button>
              <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => resolveKillerClaim(review.id, false))}><X size={15} aria-hidden="true" /> {t('Rejeter')}</button>
            </span>
          </li>
        ))}
      </ul>
    </section>
  )
}

/** Le Killer en cours : carte personnelle, demandes, état public et commandes de l'hôte. */
export function KillerPanel({ game, members, currentMember, isHost, isOnline, isAction, onAction }: KillerPanelProps) {
  const [card, setCard] = useState<KillerCard | null>(null)
  const [isClaiming, setIsClaiming] = useState(false)
  const version = readNumber(game.state, 'version')
  const nameOf = useNames(members)
  useEffect(() => {
    let active = true
    void getKillerCard(game.id).then((value) => { if (active) setCard(value) }).catch(() => undefined)
    return () => {
      active = false
    }
  }, [game.id, version, currentMember?.id])

  const alive = readNumber(game.state, 'alive')
  const eliminated = readEliminated(game)

  return (
    <div className="killer">
      <p className="killer-count"><Crosshair size={18} aria-hidden="true" /> {t('{count} joueurs encore en jeu', { count: alive })}</p>

      {!card && <p className="role-note">{t('Distribution des missions…')}</p>}
      {card?.role === 'spectator' && <p className="role-note">{t('Tu es arrivé après la distribution : tu regardes cette partie.')}</p>}
      {card?.role === 'eliminated' && (
        <p className="role-note">{card.reason === 'killed' ? t('Tu es éliminé. Garde le secret et profite du spectacle !') : t('Tu as quitté la partie. Merci d’avoir joué !')}</p>
      )}

      {card?.role === 'alive' && (
        <>
          {card.claim_against_me && (
            <div className="killer-alert" role="alert">
              {card.claim_against_me.status === 'pending'
                ? (
                  <>
                    <strong>{t('{name} affirme avoir réussi sa mission sur toi.', { name: nameOf(card.claim_against_me.killer_member_id) })}</strong>
                    <em>« {card.claim_against_me.mission} »</em>
                    <StoryLine story={card.claim_against_me} />
                    <span>{t('C’est vrai ?')}</span>
                    <span className="killer-actions">
                      <ConfirmButton label={t('Oui, je suis éliminé')} confirm={t('Confirmer mon élimination')} isDisabled={isAction} onConfirm={() => onAction(() => answerKillerClaim(card.claim_against_me!.id, true))} />
                      <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => answerKillerClaim(card.claim_against_me!.id, false))}>{t('Non, je conteste')}</button>
                    </span>
                  </>
                )
                : <span>{t('Tu as contesté : l’hôte va trancher.')}</span>}
            </div>
          )}

          {card.target_member_id && <MissionCard target={nameOf(card.target_member_id)} mission={card.mission} />}
          <p className="role-note">{isOnline
            ? t('En ligne : accomplis ta mission en appel ou dans la discussion de la salle.')
            : t('Sur place à voix haute, ou en ligne dans la discussion : les deux comptent.')}</p>

          {card.my_claim
            ? (
              <div className="killer-pending" role="status">
                <span>{card.my_claim.status === 'pending'
                  ? t('Demande envoyée : on attend la réponse de ta cible.')
                  : t('Ta cible conteste : l’hôte va trancher.')}</span>
                <StoryLine story={card.my_claim} />
                <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => cancelKillerClaim(game.id))}>{t('Annuler ma demande')}</button>
              </div>
            )
            : isClaiming
              ? (
                <ClaimForm isOnline={isOnline} isDisabled={isAction} onCancel={() => setIsClaiming(false)} onSubmit={(how, channel) => {
                  setIsClaiming(false)
                  onAction(() => claimKillerKill(game.id, how, channel))
                }} />
              )
              : (
              <div className="killer-actions">
                <button className="start-button" type="button" disabled={isAction || !card.target_member_id} onClick={() => setIsClaiming(true)}>
                  <Check size={16} aria-hidden="true" /> {t('Mission accomplie !')}
                </button>
                {card.changes_left > 0 && (
                  <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => changeKillerMission(game.id))}>
                    <Shuffle size={15} aria-hidden="true" /> {t('Changer de mission ({count})', { count: card.changes_left })}
                  </button>
                )}
              </div>
            )}
          <ConfirmButton icon={<LogOut size={15} aria-hidden="true" />} label={t('Quitter le Killer')} confirm={t('Oui, je quitte le Killer')} isDisabled={isAction} onConfirm={() => onAction(() => quitKiller(game.id))} />
        </>
      )}

      {eliminated.length > 0 && (
        <ul className="killer-log" aria-label={t('Joueurs sortis')}>
          {eliminated.map((item) => <li key={item.memberId}>{t(reasonLabels[item.reason] ?? reasonLabels.killed, { name: nameOf(item.memberId) })}</li>)}
        </ul>
      )}

      {isHost && (
        <>
          <HostReviews game={game} nameOf={nameOf} isAction={isAction} onAction={onAction} />
          <ConfirmButton label={t('Arrêter le Killer')} confirm={t('Oui, arrêter le Killer')} isDisabled={isAction} onConfirm={() => onAction(() => stopKiller(game.id))} />
        </>
      )}
    </div>
  )
}

/** Récit d'une partie terminée : gagnant, éliminations et missions. */
export function KillerResults({ game, members }: { game: GameSessionGameRow, members: RoomMemberRow[] }) {
  const [results, setResults] = useState<Results | null>(null)
  const [error, setError] = useState(false)
  const nameOf = useNames(members)
  useEffect(() => {
    let active = true
    void getKillerResults(game.id)
      .then((value) => { if (active) setResults(value) })
      .catch(() => { if (active) setError(true) })
    return () => {
      active = false
    }
  }, [game.id])

  if (error) return <p className="role-note">{t('Le récit n’est pas disponible.')}</p>
  if (!results) return <p className="role-note">{t('Chargement du récit…')}</p>
  return (
    <div className="killer-results">
      {results.winner
        ? <p className="killer-winner"><Trophy size={20} aria-hidden="true" /> {t('{name} remporte le Killer !', { name: nameOf(results.winner) })}</p>
        : <p className="killer-winner">{t('Partie arrêtée : {count} joueur(s) encore en jeu.', { count: results.survivors.length })}</p>}
      {results.kills.length > 0 && (
        <ol className="killer-log">
          {results.kills.map((kill) => (
            <li key={kill.victim_member_id}>
              <span>{t('{killer} a éliminé {victim}', { killer: nameOf(kill.killer_member_id), victim: nameOf(kill.victim_member_id) })}</span>
              <em>« {kill.mission} »</em>
              <StoryLine story={kill} />
            </li>
          ))}
        </ol>
      )}
      {!results.winner && results.survivors.length > 0 && (
        <ul className="killer-log">
          {results.survivors.map((survivor) => (
            <li key={survivor.member_id}>
              <span>{t('{name} visait {target}', { name: nameOf(survivor.member_id), target: nameOf(survivor.target_member_id) })}</span>
              <em>« {survivor.mission} »</em>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}
