import { lazy, Suspense, useEffect, useState } from 'react'
import { getLabel, truthOrDareChoices, wheelCategories } from '../../data/gameOptions'
import type { RoomMemberRow } from '../../services/supabase/database.types'
import { getRoundResults, type PublicGameRoundRow, type RoundResultsData } from '../../services/supabase/games'
import { finalStage } from '../../services/supabase/photos'
import { ResponseList } from './ChallengeResponses'
import { RoundPhoto } from './RoundPhoto'
import { readField, readList, readText } from './gameProps'
import { t, type Message } from '../../i18n'
import { deathText, readDeaths, useMemberNames, werewolfRoles } from './werewolf'
import { dlmTeamNames, readDlmCards, readDlmColors } from './dlm'

// Grille de DANS LE MILLE (pictogrammes) : téléchargée seulement pour ses résultats.
const DlmGrid = lazy(() => import('./DansLeMilleGame').then((module) => ({ default: module.DlmGrid })))
const DlmLog = lazy(() => import('./DansLeMilleGame').then((module) => ({ default: module.DlmLog })))

const choiceLabels: Record<string, Message> = { done: 'L’a déjà fait', never: 'Ne l’a jamais fait' }

type RoundResultsProps = {
  roomId: string
  round: PublicGameRoundRow
  gameId: string
  currentPlayer: RoomMemberRow | null
  members: RoomMemberRow[]
}

function Solution({ gameId, secret }: { gameId: string, secret: RoundResultsData['round']['secret_data'] }) {
  if (gameId === 'word-guess' || gameId === 'impostor') {
    const definition = readText(secret, 'definition')
    const example = readText(secret, 'example')
    return (
      <>
        <p>{t('Le mot était :')} <strong>{readText(secret, 'word')}</strong></p>
        {definition && (
          <div className="word-definition">
            <p><b>{t('Définition')}</b> {definition}</p>
            {example && <p><b>{t('Exemple')}</b> <i>{example}</i></p>}
          </div>
        )}
      </>
    )
  }
  if (gameId === 'photo-mystery') return <p>{t('La réponse était :')} <strong>{readText(secret, 'answer')}</strong></p>
  if (gameId === 'music-quiz') {
    const title = readText(secret, 'title')
    const artist = readText(secret, 'artist')
    return (
      <p>
        {t('C’était :')} <strong>{title}</strong>, {artist}
        {readField(secret, 'hints') && <> · <a href={`https://www.youtube.com/results?search_query=${encodeURIComponent(`${artist} ${title}`)}`} target="_blank" rel="noreferrer">{t('Écouter sur YouTube')}</a></>}
      </p>
    )
  }
  return null
}

/** Action ou Vérité et La Roue : tout est déjà public, il n'y a rien à charger. */
function ChallengeSummary({ round, currentPlayer, members }: RoundResultsProps) {
  const name = currentPlayer?.nickname ?? t('Le joueur désigné')
  const label = getLabel(wheelCategories, readText(round.round_data, 'category'))
    ?? getLabel(truthOrDareChoices, readText(round.round_data, 'choice'))
  return (
    <div className="revealed-results" role="status">
      <span className="section-kicker">{t('Manche terminée')}</span>
      {readField(round.round_data, 'passed')
        ? <p>{t('{name} a passé son tour.', { name })}</p>
        : <p>{name}{label ? ` · ${label}` : ''} : <strong>{readText(round.round_data, 'text')}</strong></p>}
      <ResponseList round={round} members={members} />
    </div>
  )
}

export function RoundResults(props: RoundResultsProps) {
  if (props.gameId === 'lucky-wheel' || props.gameId === 'truth-or-dare') return <ChallengeSummary {...props} />
  if (props.gameId === 'dans-le-mille') return <DlmOutcome round={props.round} />
  return <SecretResults {...props} />
}

/** Issue d'une manche d'Imposteur : qui gagne, pourquoi, et qui étaient les imposteurs. */
function ImpostorOutcome({ round, secret, members }: { round: PublicGameRoundRow, secret: RoundResultsData['round']['secret_data'], members: RoomMemberRow[] }) {
  const nameOf = (id: string | null) => members.find((member) => member.id === id)?.nickname ?? t('Un ancien joueur')
  const accused = nameOf(readText(round.round_data, 'accused'))
  const impostors = readList(secret, 'impostors').map(nameOf)
  const guess = readText(secret, 'guess')
  const outcomes: Record<string, string> = {
    found: t('Imposteur démasqué : les joueurs gagnent !'),
    word_guessed: t('{name} a deviné le mot : l’imposteur gagne !', { name: accused }),
    wrong_accusation: t('{name} était innocent : les imposteurs gagnent !', { name: accused }),
    no_majority: t('Pas de majorité : les imposteurs s’en sortent.'),
  }
  return (
    <>
      <p className="impostor-outcome"><strong>{outcomes[readText(round.round_data, 'reason') ?? ''] ?? ''}</strong></p>
      <p>{impostors.length > 1 ? t('Les imposteurs :') : t('L’imposteur :')} <strong>{impostors.join(', ')}</strong></p>
      {guess && <p>{t('{name} a tenté : « {text} »', { name: accused, text: guess })}</p>}
      {readField(round.round_data, 'hand_vote') === true && <p className="role-note">{t('Suspect désigné à main levée.')}</p>}
      {readField(round.round_data, 'spoken_guess') === true && <p className="role-note">{t('Dernière chance jugée à l’oral.')}</p>}
    </>
  )
}

/** Deux vérités et un mensonge : chaque affirmation, vraie ou fausse, et qui l'a choisie. */
function TwoTruthsOutcome({ round, answers, presenter }: { round: PublicGameRoundRow, answers: RoundResultsData['answers'], presenter: string }) {
  const statementsField = readField(round.round_data, 'statements')
  const statements = Array.isArray(statementsField) ? statementsField.filter((item) => typeof item === 'string') : []
  const lie = readField(round.round_data, 'lie')
  const pickers = (index: number) => answers.filter((answer) => readField(answer.answer_data, 'choice') === index).map((answer) => answer.nickname)
  const found = pickers(typeof lie === 'number' ? lie : -1).length
  return (
    <>
      <p className="impostor-outcome"><strong>{answers.length === 0
        ? t('Personne n’a voté.')
        : found === 0
          ? t('{name} a trompé tout le monde !', { name: presenter })
          : t('{count} / {total} ont trouvé le mensonge.', { count: found, total: answers.length })}</strong></p>
      <ol className="two-truths-list is-revealed">
        {statements.map((text, index) => (
          <li key={index} className={index === lie ? 'is-lie' : undefined}>
            <span className="two-truths-verdict">{index === lie ? t('Mensonge') : t('Vrai')}</span>
            <strong>{text}</strong>
            {pickers(index).length > 0 && <small>{t('Choisi par : {names}', { names: pickers(index).join(', ') })}</small>}
          </li>
        ))}
      </ol>
    </>
  )
}

/** DANS LE MILLE : l'équipe gagnante, la grille complète et les indices. */
function DlmOutcome({ round }: { round: PublicGameRoundRow }) {
  const winner = readText(round.round_data, 'winner')
  const team = winner === 'rose' ? 'rose' : 'lavender'
  const reason = readText(round.round_data, 'reason')
  const name = t(dlmTeamNames[team])
  return (
    <div className="revealed-results" role="status">
      <span className="section-kicker">{t('Résultats')}</span>
      <p className={`impostor-outcome dlm-winner is-${team}`}><strong>{reason === 'danger'
        ? t('L’autre équipe a retourné l’image Danger : l’équipe {team} gagne !', { team: name })
        : reason === 'forfeit'
          ? t('L’autre équipe n’a plus de joueurs : l’équipe {team} gagne !', { team: name })
          : t('L’équipe {team} a retrouvé toutes ses images et gagne !', { team: name })}</strong></p>
      <Suspense fallback={null}>
        <DlmGrid cards={readDlmCards(round.round_data)} revealed={readDlmColors(round.round_data, 'key')} />
        <DlmLog data={round.round_data} />
      </Suspense>
    </div>
  )
}

/** Le Loup : le camp gagnant, les rôles de chacun et la chronologie des morts. */
function WerewolfOutcome({ round, members }: { round: PublicGameRoundRow, members: RoomMemberRow[] }) {
  const nameOf = useMemberNames(members)
  const roles = readField(round.round_data, 'roles')
  const entries = roles !== null && typeof roles === 'object' && !Array.isArray(roles) ? Object.entries(roles) : []
  const deaths = readDeaths(round.round_data)
  return (
    <>
      <p className="impostor-outcome"><strong>{readText(round.round_data, 'outcome') === 'village'
        ? t('Tous les loups sont éliminés : le village gagne !')
        : t('Les loups sont aussi nombreux que les villageois : les loups gagnent !')}</strong></p>
      <ul>
        {entries.map(([id, role]) => (
          <li key={id}><span>{nameOf(id)}</span><strong>{t(werewolfRoles[String(role)] ?? 'Villageois')}</strong></li>
        ))}
      </ul>
      {deaths.length > 0 && <ol className="werewolf-log">{deaths.map((death) => <li key={death.memberId}>{deathText(death, nameOf)}</li>)}</ol>}
    </>
  )
}

function SecretResults({ roomId, round, gameId, currentPlayer, members }: RoundResultsProps) {
  const [results, setResults] = useState<RoundResultsData | null>(null)
  const [hasError, setHasError] = useState(false)

  useEffect(() => {
    let active = true
    getRoundResults(round.id)
      .then((data) => {
        if (active) setResults(data)
      })
      .catch(() => {
        if (active) setHasError(true)
      })
    return () => {
      active = false
    }
  }, [round.id])

  if (hasError) return <p className="role-note" role="status">{t('Les résultats n’ont pas pu être chargés.')}</p>
  if (!results) return <p className="role-note">{t('Chargement des résultats…')}</p>

  const voteCounts = new Map<string, { nickname: string, voters: string[] }>()
  for (const vote of results.votes) {
    const entry = voteCounts.get(vote.target_member_id) ?? { nickname: vote.target_nickname, voters: [] }
    voteCounts.set(vote.target_member_id, { ...entry, voters: [...entry.voters, vote.voter_nickname] })
  }
  const mostVotes = Math.max(0, ...[...voteCounts.values()].map((entry) => entry.voters.length))
  const designated = [...voteCounts.values()].filter((entry) => entry.voters.length === mostVotes).map((entry) => entry.nickname)
  const passedBy = readList(round.round_data, 'passed_by')
  const passed = members.filter((member) => passedBy.includes(member.id)).map((member) => member.nickname)
  // La vraie réponse de la personne ciblée passe en premier.
  const answers = results.answers.toSorted((a, b) => (
    Number(b.member_id === round.current_player_id) - Number(a.member_id === round.current_player_id)
  ))

  return (
    <>
      {gameId === 'photo-mystery' && <RoundPhoto roomId={roomId} roundId={round.id} stage={finalStage} alt={readText(results.round.secret_data, 'answer') ?? t('Photo révélée')} />}
      <div className="revealed-results" role="status">
        <span className="section-kicker">{t('Résultats')}</span>
        <Solution gameId={gameId} secret={results.round.secret_data} />
        {gameId === 'impostor' && <ImpostorOutcome round={round} secret={results.round.secret_data} members={members} />}
        {gameId === 'werewolf' && <WerewolfOutcome round={round} members={members} />}
        {gameId === 'two-truths-one-lie' && <TwoTruthsOutcome round={round} answers={results.answers} presenter={currentPlayer?.nickname ?? t('Le joueur désigné')} />}
        {gameId !== 'impostor' && designated.length > 0 && <p>{designated.length > 1 ? t('Égalité entre :') : t('Le groupe a désigné :')} <strong>{designated.join(', ')}</strong></p>}
        {passed.length > 0 && <p>{passed.length > 1 ? t('{names} ont passé.', { names: passed.join(', ') }) : t('{names} a passé.', { names: passed.join(', ') })}</p>}
        {!['two-truths-one-lie', 'werewolf'].includes(gameId) && answers.length === 0 && results.votes.length === 0 && <p>{t('Aucune réponse pour cette manche.')}</p>}
        {!['two-truths-one-lie', 'werewolf'].includes(gameId) && <ul>
          {answers.map((answer) => {
            const choice = readText(answer.answer_data, 'choice')
            const isFoundAloud = readField(answer.answer_data, 'found_aloud') === true
            if (!answer.answer_text && !choice && !isFoundAloud) return null
            return (
              <li key={answer.member_id}>
                <span>{answer.member_id === round.current_player_id ? t('{name} (la vraie réponse)', { name: answer.nickname }) : answer.nickname}</span>
                <strong>{answer.answer_text ?? (choice ? t(choiceLabels[choice]) : t('Trouvé à voix haute'))}{answer.answer_text && isFoundAloud ? ` · ${t('trouvé à voix haute')}` : ''}</strong>
              </li>
            )
          })}
          {results.votes.map((vote) => (
            <li key={vote.voter_member_id}><span>{t('{name} a voté pour', { name: vote.voter_nickname })}</span><strong>{vote.target_nickname}</strong></li>
          ))}
        </ul>}
      </div>
    </>
  )
}
