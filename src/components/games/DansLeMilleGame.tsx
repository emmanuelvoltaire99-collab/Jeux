import { useEffect, useState } from 'react'
import { Crown, Eye, Flag, HelpCircle, Mic, Skull, SkipForward, Target } from 'lucide-react'
import { endDlmTurn, getDlmKey, giveDlmClue, pickDlmCard, type DlmColor } from '../../services/supabase/games'
import type { Json, RoomMemberRow } from '../../services/supabase/database.types'
import { colorNames, dlmTeamNames, isColor, isTeam, other, readDlmCards, readDlmColors, readTeam, type DlmCard, type DlmTeam } from './dlm'
import { readField, readNumber, readText, type GameProps } from './gameProps'
import { dlmIcons } from './dlmIcons'
import { t } from '../../i18n'

/** La grille : retournée pour tous, colorée en filigrane pour les maîtres. */
export function DlmGrid({ cards, revealed, secret, selected, canPick, onSelect }: {
  cards: DlmCard[]
  revealed: (DlmColor | null)[]
  secret?: (DlmColor | null)[]
  selected?: number | null
  canPick?: boolean
  onSelect?: (index: number) => void
}) {
  return (
    <ol className="dlm-grid">
      {cards.map((card, index) => {
        const Icon = dlmIcons[card.icon] ?? HelpCircle
        const shown = revealed[index] ?? null
        const hint = shown ? null : secret?.[index] ?? null
        const className = ['dlm-card', shown ? `is-${shown} is-revealed` : '', hint ? `hint-${hint}` : '', selected === index ? 'is-selected' : ''].filter(Boolean).join(' ')
        const name = shown ? `${card.label} · ${t(colorNames[shown])}` : hint ? `${card.label} · ${t(colorNames[hint])}` : card.label
        return (
          <li key={index}>
            <button type="button" className={className} aria-label={name} aria-pressed={selected === index}
              disabled={!canPick || shown !== null} onClick={() => onSelect?.(index)}>
              {shown === 'danger' ? <Skull size={30} aria-hidden="true" /> : <Icon size={30} strokeWidth={1.6} aria-hidden="true" />}
              <small>{card.label}</small>
            </button>
          </li>
        )
      })}
    </ol>
  )
}

function ClueForm({ isOnline, isDisabled, onSubmit }: { isOnline: boolean, isDisabled: boolean, onSubmit: (word: string | null, count: number) => void }) {
  const [word, setWord] = useState('')
  const [count, setCount] = useState(2)
  const text = word.trim()
  const isInvalid = (isOnline && !text) || /\s/.test(text)
  return (
    <form className="dlm-clue-form" onSubmit={(event) => {
      event.preventDefault()
      if (!isInvalid) onSubmit(text || null, count)
    }}>
      <label>{isOnline ? t('Ton indice : un seul mot') : t('Ton indice (dis-le à voix haute, ou écris-le)')}
        <input value={word} maxLength={30} autoComplete="off" placeholder={isOnline ? t('Ex. : Voyage') : t('Facultatif sur place')} onChange={(event) => setWord(event.target.value)} />
      </label>
      <label>{t('Nombre d’images')}
        <select value={count} onChange={(event) => setCount(Number(event.target.value))}>
          {[1, 2, 3, 4, 5, 6, 7, 8].map((value) => <option key={value} value={value}>{value}</option>)}
        </select>
      </label>
      {/\s/.test(text) && <p className="form-error" role="alert">{t('Un seul mot, sans espace.')}</p>}
      <button className="start-button" type="submit" disabled={isDisabled || isInvalid}><Target size={16} aria-hidden="true" /> {t('Donner l’indice')}</button>
    </form>
  )
}

export function DansLeMilleGame({ round, members, currentMember, isHost, isOnline, isAction, onAction }: GameProps) {
  const data = round.round_data
  const phase = readText(data, 'phase')
  const turn: DlmTeam = isTeam(readText(data, 'turn')) ? readText(data, 'turn') as DlmTeam : 'lavender'
  const teams: Record<DlmTeam, string[]> = { lavender: readTeam(data, 'lavender'), rose: readTeam(data, 'rose') }
  const masters = readField(data, 'masters')
  const masterOf = (team: DlmTeam) => readText(masters, team)
  const myTeam: DlmTeam | null = currentMember ? (teams.lavender.includes(currentMember.id) ? 'lavender' : teams.rose.includes(currentMember.id) ? 'rose' : null) : null
  const isMaster = myTeam !== null && masterOf(myTeam) === currentMember?.id
  const cards = readDlmCards(data)
  const revealed = readDlmColors(data, 'revealed')
  const remaining = readField(data, 'remaining')
  const clue = readField(data, 'clue')
  const guessesLeft = readNumber(data, 'guesses_left')
  const nameOf = (id: string | null) => members.find((member: RoomMemberRow) => member.id === id)?.nickname ?? t('Un ancien joueur')
  const isActive = round.status === 'active'
  const canPick = isActive && phase === 'guess' && !isMaster && (myTeam === turn || (isHost && myTeam !== null))
  const [key, setKey] = useState<(DlmColor | null)[]>([])
  const [choice, setChoice] = useState<{ index: number, version: number } | null>(null)

  // Les maîtres lisent la grille secrète une fois ; un nouveau maître (relais) la lit à son tour.
  useEffect(() => {
    if (!isMaster) return
    let active = true
    getDlmKey(round.id).then((colors) => { if (active) setKey(colors) }).catch(() => undefined)
    return () => { active = false }
  }, [isMaster, round.id])
  // Le choix en cours s'efface dès que la grille change.
  const version = readNumber(data, 'version')
  const selected = choice?.version === version ? choice.index : null
  const setSelected = (index: number) => setChoice({ index, version })

  const clueWord = readText(clue, 'word')
  const clueCount = readNumber(clue, 'number')

  return (
    <div className="dlm">
      <div className="dlm-teams">
        {(['lavender', 'rose'] as const).map((team) => (
          <section key={team} className={`dlm-team is-${team}${turn === team && isActive ? ' is-turn' : ''}`} aria-label={t('Équipe {name}', { name: t(dlmTeamNames[team]) })}>
            <h4>{t('Équipe {name}', { name: t(dlmTeamNames[team]) })}{myTeam === team && <small> · {t('ton équipe')}</small>}</h4>
            <strong>{t('{count} à trouver', { count: readNumber(remaining, team) })}</strong>
            <p>{teams[team].map((id) => (
              <span key={id}>{id === masterOf(team) && <Crown size={12} aria-label={t('Maître du jeu')} />}{nameOf(id)}</span>
            ))}</p>
          </section>
        ))}
      </div>

      {isMaster && (
        <p className="role-note dlm-role"><Eye size={16} aria-hidden="true" /> {t('Tu es maître du jeu : toi seul vois la couleur des images. Ne la montre pas !')}</p>
      )}
      {myTeam === null && <p className="role-note">{t('Tu regardes la partie.')}</p>}

      {isActive && phase === 'clue' && (
        isMaster && myTeam === turn
          ? <ClueForm isOnline={isOnline} isDisabled={isAction} onSubmit={(word, count) => onAction(() => giveDlmClue(round.id, word, count))} />
          : <p className="role-note dlm-status" role="status">{t('{name}, maître de l’équipe {team}, prépare un indice.', { name: nameOf(masterOf(turn)), team: t(dlmTeamNames[turn]) })}</p>
      )}

      {isActive && phase === 'guess' && (
        <div className={`dlm-clue is-${turn}`} role="status">
          <span>{t('Indice de l’équipe {team}', { team: t(dlmTeamNames[turn]) })}</span>
          <strong>{clueWord ? t('« {text} »', { text: clueWord }) : <><Mic size={18} aria-hidden="true" /> {t('à voix haute')}</>} · {clueCount}</strong>
          <small>{t('Encore {count} essai(s)', { count: guessesLeft })}</small>
        </div>
      )}
      {canPick && <p className="role-note">{selected === null ? t('Touche une image, puis confirme pour la retourner.') : t('Confirme ton choix, ou touche une autre image.')}</p>}
      {isActive && phase === 'guess' && myTeam === other(turn) && <p className="role-note">{t('L’équipe {team} cherche ses images.', { team: t(dlmTeamNames[turn]) })}</p>}

      <DlmGrid cards={cards} revealed={revealed} secret={isMaster ? key : undefined} selected={selected} canPick={canPick} onSelect={setSelected} />

      <div className="round-actions">
        {canPick && selected !== null && (
          <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => pickDlmCard(round.id, selected))}>
            <Flag size={16} aria-hidden="true" /> {t('Retourner « {name} »', { name: cards[selected]?.label ?? '' })}
          </button>
        )}
        {isActive && phase === 'guess' && myTeam === turn && !isMaster && (
          <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => endDlmTurn(round.id))}>{t('On s’arrête là')}</button>
        )}
        {isActive && isHost && myTeam !== turn && (
          <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => endDlmTurn(round.id))}>
            <SkipForward size={15} aria-hidden="true" /> {t('Passer le tour de l’équipe {team}', { team: t(dlmTeamNames[turn]) })}
          </button>
        )}
      </div>
      <DlmLog data={data} />
    </div>
  )
}

/** Les indices donnés et les images retournées, dans l'ordre. */
export function DlmLog({ data }: { data: Json | undefined }) {
  const log = readField(data, 'log')
  const cards = readDlmCards(data)
  if (!Array.isArray(log) || log.length === 0) return null
  return (
    <ol className="dlm-log" aria-label={t('Indices donnés')}>
      {log.map((entry, index) => {
        const team = readText(entry, 'team')
        const picks = readField(entry, 'picks')
        return (
          <li key={index} className={isTeam(team) ? `is-${team}` : ''}>
            <strong>{readText(entry, 'word') ? t('« {text} »', { text: readText(entry, 'word') ?? '' }) : t('à voix haute')} · {readNumber(entry, 'number')}</strong>
            <span>{Array.isArray(picks) && picks.map((pick, i) => {
              const color = readText(pick, 'color')
              return <em key={i} className={isColor(color) ? `is-${color}` : ''}>{cards[readNumber(pick, 'index')]?.label}</em>
            })}</span>
          </li>
        )
      })}
    </ol>
  )
}
