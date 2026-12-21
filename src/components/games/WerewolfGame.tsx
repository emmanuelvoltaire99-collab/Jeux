import { useEffect, useState } from 'react'
import { Eye, EyeOff, Moon, Sun, Vote } from 'lucide-react'
import {
  advanceWerewolf,
  getWerewolfCard,
  werewolfDayVote,
  werewolfSeerLook,
  werewolfWitchAct,
  werewolfWolfVote,
  type WerewolfCard,
} from '../../services/supabase/games'
import { readField, readList, readNumber, readText, type GameProps } from './gameProps'
import { t, type Message } from '../../i18n'
import { deathText, readDeaths, useMemberNames, werewolfRoles } from './werewolf'

const roleHints: Record<string, Message> = {
  werewolf: 'Chaque nuit, choisis une victime avec la meute. Le jour, fais-toi passer pour un villageois.',
  seer: 'Chaque nuit, découvre le rôle d’un joueur.',
  witch: 'Une potion de vie pour sauver la victime des loups, une potion de mort : chacune une seule fois.',
  villager: 'Trouve les loups et élimine-les par le vote.',
}

/** Carte du rôle, cachée par défaut pour jouer dans la même pièce. */
function RoleCard({ card, nameOf }: { card: WerewolfCard | null, nameOf: (id: string) => string }) {
  const [isShown, setIsShown] = useState(false)
  if (!card) return <p className="role-note">{t('Distribution des rôles…')}</p>
  if (card.role === 'spectator') return <p className="role-note">{t('Tu es arrivé après la distribution : tu regardes cette partie.')}</p>
  const others = card.role === 'werewolf' ? (card.wolves ?? []).map(nameOf) : []
  return (
    <div className={isShown ? 'impostor-card is-shown' : 'impostor-card'}>
      {isShown
        ? (
          <>
            <span>{t('Ton rôle')}</span>
            <strong>{t(werewolfRoles[card.role])}</strong>
            <span>{t(roleHints[card.role])}</span>
            {card.role === 'werewolf' && others.length > 1 && <small>{t('La meute : {names}', { names: others.join(', ') })}</small>}
          </>
        )
        : <span>{t('Cache ton écran, puis regarde ton rôle.')}</span>}
      <button type="button" className="leave-button" aria-pressed={isShown} onClick={() => setIsShown(!isShown)}>
        {isShown ? <EyeOff size={15} aria-hidden="true" /> : <Eye size={15} aria-hidden="true" />}
        {isShown ? t('Cacher mon rôle') : t('Voir mon rôle')}
      </button>
    </div>
  )
}

function PlayerButtons({ ids, selected, nameOf, isDisabled, onPick }: {
  ids: string[]
  selected?: string | null
  nameOf: (id: string) => string
  isDisabled: boolean
  onPick: (id: string) => void
}) {
  return (
    <div className="werewolf-targets">
      {ids.map((id) => (
        <button key={id} type="button" className={selected === id ? 'start-button' : 'leave-button'} aria-pressed={selected === id} disabled={isDisabled} onClick={() => onPick(id)}>
          {nameOf(id)}
        </button>
      ))}
    </div>
  )
}

/** Action de la sorcière : sauver, empoisonner, ou rien, en une seule validation. */
function WitchAction({ card, alive, myId, nameOf, isAction, onSubmit }: {
  card: Extract<WerewolfCard, { alive: boolean }>
  alive: string[]
  myId: string
  nameOf: (id: string) => string
  isAction: boolean
  onSubmit: (heal: boolean, poison: string | null) => void
}) {
  const [heal, setHeal] = useState(false)
  const [poison, setPoison] = useState<string | null>(null)
  if (card.done) return <p className="role-note">{t('Tu as joué cette nuit. Attends le lever du jour.')}</p>
  if (!card.victim_locked) return <p className="role-note">{t('Les loups choisissent leur victime… Attends leur décision.')}</p>
  return (
    <div className="werewolf-action">
      <p>{card.victim ? t('Les loups ont choisi {name}.', { name: nameOf(card.victim) }) : t('Les loups n’ont choisi personne.')}</p>
      {card.potions?.heal && card.victim && (
        <label className="setting-check"><input type="checkbox" checked={heal} onChange={(event) => setHeal(event.target.checked)} /> {t('Utiliser ma potion de vie pour sauver {name}', { name: nameOf(card.victim) })}</label>
      )}
      {card.potions?.poison && (
        <>
          <span>{t('Potion de mort (facultatif) :')}</span>
          <PlayerButtons ids={alive.filter((id) => id !== myId)} selected={poison} nameOf={nameOf} isDisabled={isAction} onPick={(id) => setPoison(poison === id ? null : id)} />
        </>
      )}
      <button className="start-button" type="button" disabled={isAction} onClick={() => onSubmit(heal, poison)}>
        {heal || poison ? t('Valider ma nuit') : t('Ne rien faire cette nuit')}
      </button>
    </div>
  )
}

export function WerewolfGame({ round, members, currentMember, isHost, isOnline, isAction, onAction }: GameProps) {
  const data = round.round_data
  const version = readNumber(data, 'version')
  const [card, setCard] = useState<WerewolfCard | null>(null)
  useEffect(() => {
    let active = true
    void getWerewolfCard(round.id).then((value) => { if (active) setCard(value) }).catch(() => undefined)
    return () => {
      active = false
    }
  }, [round.id, version, currentMember?.id])

  const nameOf = useMemberNames(members)
  const phase = readText(data, 'phase') ?? 'night'
  const day = readNumber(data, 'day') || 1
  const alive = readList(data, 'alive')
  const voted = readList(data, 'voted')
  const deaths = readDeaths(data)
  const dawn = readList(data, 'dawn')
  const composition = readField(data, 'composition')
  const lastVote = readField(data, 'last_vote')
  const myId = currentMember?.id ?? ''
  const playing = card !== null && card.role !== 'spectator' ? card : null
  const isAlive = playing?.alive === true
  const lastVoteTarget = readText(lastVote, 'target')
  const lastVoteDay = readNumber(lastVote, 'day')

  const parts = [
    t('{count} loup(s)', { count: readNumber(composition, 'werewolf') }),
    readNumber(composition, 'seer') ? t('Voyante') : null,
    readNumber(composition, 'witch') ? t('Sorcière') : null,
    t('{count} villageois', { count: readNumber(composition, 'villager') }),
  ].filter(Boolean)

  return (
    <div className="werewolf">
      <RoleCard card={card} nameOf={nameOf} />

      <p className={phase === 'night' ? 'werewolf-phase is-night' : 'werewolf-phase'}>
        {phase === 'night' ? <Moon size={18} aria-hidden="true" /> : <Sun size={18} aria-hidden="true" />}
        <strong>{phase === 'night' ? t('Nuit {count}', { count: day }) : t('Jour {count}', { count: day })}</strong>
        <span>{t('{count} joueurs en vie', { count: alive.length })} · {parts.join(' · ')}</span>
      </p>

      {playing && !isAlive && <p className="role-note">{t('Tu es éliminé : regarde la suite sans dévoiler ton rôle.')}</p>}

      {phase === 'night' && (
        <>
          {lastVoteDay === day - 1 && day > 1 && (
            <p className="werewolf-news">{lastVoteTarget
              ? deathText(deaths.find((death) => death.memberId === lastVoteTarget && death.cause === 'vote') ?? { memberId: lastVoteTarget, role: 'villager', cause: 'vote', day }, nameOf)
              : t('Égalité : le village n’a éliminé personne.')}</p>
          )}
          <p className="role-note">{t('La nuit tombe. Tout le monde garde son écran en main, sans rien laisser paraître.')}</p>
          {isAlive && playing.role === 'werewolf' && (
            playing.victim
              ? <p className="werewolf-action">{t('La meute a choisi {name}.', { name: nameOf(playing.victim) })}</p>
              : (
                <div className="werewolf-action">
                  <span>{t('Choisis la victime avec la meute')}</span>
                  <PlayerButtons ids={alive.filter((id) => !(playing.wolves ?? []).includes(id))} selected={playing.wolf_votes?.[myId]} nameOf={nameOf} isDisabled={isAction} onPick={(id) => onAction(() => werewolfWolfVote(round.id, id))} />
                  {Object.entries(playing.wolf_votes ?? {}).filter(([wolf]) => wolf !== myId).map(([wolf, target]) => (
                    <small key={wolf}>{t('{name} vise {target}', { name: nameOf(wolf), target: nameOf(target) })}</small>
                  ))}
                </div>
              )
          )}
          {isAlive && playing.role === 'seer' && (
            playing.done
              ? <p className="werewolf-action">{(() => {
                const vision = playing.seer_log?.at(-1)
                return vision ? t('Vision : {name} est {role}.', { name: nameOf(vision.target), role: t(werewolfRoles[vision.role]) }) : null
              })()}</p>
              : (
                <div className="werewolf-action">
                  <span>{t('Qui veux-tu examiner ?')}</span>
                  <PlayerButtons ids={alive.filter((id) => id !== myId)} nameOf={nameOf} isDisabled={isAction} onPick={(id) => onAction(() => werewolfSeerLook(round.id, id))} />
                </div>
              )
          )}
          {isAlive && playing.role === 'witch' && (
            <WitchAction key={`${day}-${String(playing.victim_locked)}`} card={playing} alive={alive} myId={myId} nameOf={nameOf} isAction={isAction} onSubmit={(heal, poison) => onAction(() => werewolfWitchAct(round.id, heal, poison))} />
          )}
          {isAlive && playing.role === 'villager' && <p className="role-note">{t('Tu dors. Les loups, la voyante et la sorcière agissent en silence.')}</p>}
          {playing?.role === 'seer' && (playing.seer_log ?? []).length > 0 && (
            <ul className="werewolf-log" aria-label={t('Tes visions')}>
              {(playing.seer_log ?? []).map((vision) => <li key={vision.day}>{t('Nuit {count} : {name} est {role}.', { count: vision.day, name: nameOf(vision.target), role: t(werewolfRoles[vision.role]) })}</li>)}
            </ul>
          )}
          {isHost && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceWerewolf(round.id))}>{t('Lever le jour sans attendre')}</button>}
        </>
      )}

      {phase === 'day' && (
        <>
          <div className="werewolf-news">
            {dawn.length === 0
              ? <p>{t('Le village se réveille : personne n’est mort cette nuit.')}</p>
              : deaths.filter((death) => dawn.includes(death.memberId) && death.day === day).map((death) => <p key={death.memberId}>{deathText(death, nameOf)}</p>)}
          </div>
          <p className="role-note">{isOnline ? t('Débattez dans la discussion : qui sont les loups ?') : t('Débattez : qui sont les loups ?')}</p>
          {isHost && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceWerewolf(round.id))}><Vote size={16} aria-hidden="true" /> {t('Ouvrir le vote')}</button>}
        </>
      )}

      {phase === 'vote' && (
        <>
          {isAlive && (
            <div className="vote-control">
              <span>{t('Vote en secret pour éliminer un suspect')}</span>
              <PlayerButtons ids={alive.filter((id) => id !== myId)} selected={playing?.my_vote} nameOf={nameOf} isDisabled={isAction} onPick={(id) => onAction(() => werewolfDayVote(round.id, id))} />
            </div>
          )}
          <p className="role-note">{t('{count} / {total} ont voté', { count: voted.filter((id) => alive.includes(id)).length, total: alive.length })}</p>
          {isHost && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => advanceWerewolf(round.id))}>{t('Clore le vote')}</button>}
        </>
      )}

      {deaths.length > 0 && (
        <details className="werewolf-history">
          <summary>{t('Joueurs éliminés ({count})', { count: deaths.length })}</summary>
          <ul className="werewolf-log">{deaths.map((death) => <li key={death.memberId}>{deathText(death, nameOf)}</li>)}</ul>
        </details>
      )}
    </div>
  )
}
