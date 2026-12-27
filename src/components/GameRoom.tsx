import { lazy, Suspense, useEffect, useState, type ComponentType } from 'react'
import { BookOpen, ListOrdered } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import {
  cancelGame,
  finishGame,
  finishSession,
  lockRound,
  revealRound,
  runRoundAction,
  skipRound,
  startNextRound,
  type GameSnapshot,
} from '../services/supabase/games'
import { deletePhotos } from '../services/supabase/photos'
import { gameCatalog } from '../data/gameCatalog'
import { adultLevels, contentLevels, foundAloudGames, getForegroundGame, getLabel, isBackgroundGame } from '../data/gameOptions'
import { getGameGuide } from '../guide'
import { GuideBanner } from './GuideBanner'
import { Avatar } from './Avatar'
import { RoomBadges } from './RoomBadges'
import { InviteCode } from './InviteCode'
import { CustomContent } from './CustomContent'
import { ProgramPanel } from './ProgramPanel'
import { readField, readList, readText, type GameProps, type RunAction } from './games/gameProps'
import { Countdown } from './games/Countdown'
import { PassAnswer } from './games/PassAnswer'
import { RoundProgress } from './games/RoundProgress'
import { RoundResults } from './games/RoundResults'
import { PhotoMysteryGame } from './games/PhotoMysteryGame'
import { LuckyWheelGame } from './games/LuckyWheelGame'
import { NeverHaveIEverGame } from './games/NeverHaveIEverGame'
import { WordGuessGame } from './games/WordGuessGame'
import { BestFriendsQuizGame } from './games/BestFriendsQuizGame'
import { MusicQuizGame } from './games/MusicQuizGame'
import { MostLikelyGame } from './games/MostLikelyGame'
import { TruthOrDareGame } from './games/TruthOrDareGame'
import { ImpostorGame } from './games/ImpostorGame'
import { TwoTruthsGame } from './games/TwoTruthsGame'
import { WerewolfGame } from './games/WerewolfGame'
// DANS LE MILLE et ses 92 pictogrammes : téléchargé seulement quand ce jeu est lancé.
const DansLeMilleGame = lazy(() => import('./games/DansLeMilleGame').then((module) => ({ default: module.DansLeMilleGame })))
import { FoundAloud } from './games/InPersonTools'
import { KillerPanel, KillerResults } from './games/KillerPanel'
import { t, type Message } from '../i18n'

export type GameRoomProps = {
  room: RoomSnapshot
  snapshot: GameSnapshot
  error: string
  isAction: boolean
  onAction: RunAction
  onRefresh: () => void
  onLeave: () => void
  onShowRules: (gameId: string) => void
  joinCode: string | null
  onCopyCode: () => void
  onCopyLink: () => void
}

const gameViews: Record<string, ComponentType<GameProps>> = {
  'photo-mystery': PhotoMysteryGame,
  'lucky-wheel': LuckyWheelGame,
  'never-have-i-ever': NeverHaveIEverGame,
  'word-guess': WordGuessGame,
  'best-friends-quiz': BestFriendsQuizGame,
  'music-quiz': MusicQuizGame,
  'most-likely': MostLikelyGame,
  'truth-or-dare': TruthOrDareGame,
  impostor: ImpostorGame,
  'two-truths-one-lie': TwoTruthsGame,
  werewolf: WerewolfGame,
  'dans-le-mille': DansLeMilleGame,
}

/** Jeux où seul le joueur désigné agit : ni réponses, ni verrouillage séparé. */
const challengeGames = ['lucky-wheel', 'truth-or-dare']
/** Jeux où l'on répond sur soi ou sur les autres : chacun peut s'abstenir. */
const personalGames = ['never-have-i-ever', 'most-likely', 'best-friends-quiz']
/** Jeux où le joueur désigné ne répond pas. */
const presenterGames = ['photo-mystery', 'word-guess']
/** Jeux à phases : la vue du jeu porte ses propres commandes, sans verrouillage ni progression génériques. */
const phaseGames = ['impostor', 'two-truths-one-lie', 'werewolf', 'dans-le-mille']

/** Dernier récit du Killer fermé par ce joueur, pour ne pas le rouvrir au rechargement. */
const recapKey = 'pyjama-killer-recap'

const roundStatusLabels: Record<string, Message> = {
  ready: 'En préparation',
  active: 'En cours',
  locked: 'Verrouillée',
  revealed: 'Révélée',
  skipped: 'Passée',
}

export function GameRoom({ room, snapshot, error, isAction, onAction, onRefresh, onLeave, onShowRules, joinCode, onCopyCode, onCopyLink }: GameRoomProps) {
  const roomId = room.room.id
  const isHost = room.room.host_id === room.currentUserId
  const isFinished = snapshot.session.status === 'finished'
  const activeGame = getForegroundGame(snapshot.games)
  const pendingGames = snapshot.games.filter((game) => game.status === 'pending')
  const [isConfirmingAbandon, setIsConfirmingAbandon] = useState(false)
  // Killer : au premier plan (mode partie) ou en arrière-plan (mode soirée).
  const backgroundKiller = snapshot.games.find((game) => game.status === 'active' && isBackgroundGame(game)) ?? null
  const isKiller = activeGame?.game_id === 'killer'
  // Récit du dernier Killer terminé, jusqu'à ce que le joueur le ferme.
  const lastKiller = snapshot.games
    .filter((game) => game.game_id === 'killer' && game.started_at && ['completed', 'skipped', 'cancelled'].includes(game.status))
    .sort((a, b) => (b.finished_at ?? '').localeCompare(a.finished_at ?? ''))[0] ?? null
  const [closedResults, setClosedResults] = useState(() => sessionStorage.getItem(recapKey))
  const closeResults = (id: string) => {
    sessionStorage.setItem(recapKey, id)
    setClosedResults(id)
  }
  const gameId = activeGame?.game_id ?? ''

  // Les manches sont triées par numéro : la dernière est la manche courante.
  const rounds = snapshot.rounds.filter((round) => round.session_game_id === activeGame?.id)
  const round = rounds.at(-1) ?? null
  const isRoundOver = !round || round.status === 'revealed' || round.status === 'skipped'
  const hasRoundsLeft = activeGame !== null && rounds.length < activeGame.round_count

  const currentMember = room.members.find((member) => member.user_id === room.currentUserId) ?? null
  // Arrivés pendant la manche en cours : ils regardent et jouent dès la suivante (voir joined_after_round_internal).
  const roundStart = round && !isRoundOver ? Date.parse(round.started_at ?? round.created_at) : null
  const isNewcomer = (member: { joined_at: string }) => roundStart !== null && Date.parse(member.joined_at) > roundStart
  const roundMembers = room.members.filter((member) => !isNewcomer(member))
  const isLate = currentMember !== null && isNewcomer(currentMember)
  const currentPlayer = room.members.find((member) => member.id === round?.current_player_id) ?? null
  const isCurrentPlayer = currentPlayer !== null && currentPlayer.id === currentMember?.id
  const prompt = readText(round?.round_data, 'prompt')
  const level = readText(round?.round_data, 'level')
  const levels = readList(activeGame?.settings, 'levels')
  const levelNames = room.room.is_adult ? adultLevels : contentLevels
  const detail = [gameId === 'word-guess' ? readText(round?.round_data, 'category') : null, getLabel(levelNames, level)]
    .filter(Boolean).join(' · ')
  const endsAt = round?.status === 'active' ? readText(round.round_data, 'ends_at') : null
  const isChallenge = challengeGames.includes(gameId)
  const isPhaseGame = phaseGames.includes(gameId)
  const isChallengePlayed = readText(round?.round_data, 'text') !== null || Boolean(readField(round?.round_data, 'passed'))
  const GameView = gameViews[gameId]
  const guide = getGameGuide(room, snapshot)

  // Une fois Photo Mystère terminé, chaque présentateur efface ses propres photos.
  const finishedPhotoGames = new Set(snapshot.games
    .filter((game) => game.game_id === 'photo-mystery' && ['completed', 'skipped', 'cancelled'].includes(game.status))
    .map((game) => game.id))
  const myFinishedPhotos = snapshot.rounds
    .filter((item) => finishedPhotoGames.has(item.session_game_id) && item.current_player_id === currentMember?.id)
    .map((item) => item.id).join()
  useEffect(() => {
    if (myFinishedPhotos) void deletePhotos(roomId, myFinishedPhotos.split(',')).catch(() => undefined)
  }, [roomId, myFinishedPhotos])

  const definition = gameCatalog.find((game) => game.id === gameId)
  let title = definition ? t(definition.title) : t('Sélection des jeux')
  if (isFinished) title = t('La soirée est terminée')

  return (
    <section className="game-room" aria-label={t('Salle de jeu')}>
      <header className="game-room-header">
        <div>
          <span className="section-kicker">{room.room.name}</span>
          <h2>{title}</h2>
          <RoomBadges room={room.room} />
        </div>
        <div className="game-room-actions">
          {activeGame && !isFinished && <button className="leave-button" type="button" onClick={() => onShowRules(gameId)}><BookOpen size={15} aria-hidden="true" /> {t('Règles')}</button>}
          {isHost && !isFinished && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => finishSession(snapshot.session.id))}>{t('Terminer la session')}</button>}
          <button className="leave-button" type="button" onClick={onLeave}>{t('Quitter')}</button>
        </div>
      </header>

      {guide && <GuideBanner guide={guide} />}

      {!isFinished && <InviteCode joinCode={joinCode} onCopyCode={onCopyCode} onCopyLink={onCopyLink} isRunning />}

      {error && <p className="room-message" role="alert">{error}</p>}

      {isFinished && <p className="role-note">{t('Merci d’avoir joué ! Quitte la salle pour en créer ou en rejoindre une autre.')}</p>}

      {lastKiller && lastKiller.id !== closedResults && (
        <section className="killer-recap" aria-label={t('Récit du Killer')}>
          <h3>{t('Récit du Killer')}</h3>
          <KillerResults game={lastKiller} members={room.members} />
          {!isFinished && <button className="leave-button" type="button" onClick={() => closeResults(lastKiller.id)}>{t('Fermer')}</button>}
        </section>
      )}

      {!isFinished && backgroundKiller && (
        <details className="killer-drawer" open={!activeGame}>
          <summary>{t('Killer de la soirée')}</summary>
          <KillerPanel game={backgroundKiller} members={room.members} currentMember={currentMember} isHost={isHost} isOnline={room.room.play_mode === 'online'} isAction={isAction} onAction={onAction} />
        </details>
      )}

      {!isFinished && !activeGame && (
        <div className="game-selection">
          <ProgramPanel room={room} snapshot={snapshot} isAction={isAction} onAction={onAction} />
          <CustomContent room={room} gameIds={gameCatalog.map((game) => game.id)} />
        </div>
      )}

      {!isFinished && activeGame && isKiller && (
        <div className="game-view">
          <KillerPanel game={activeGame} members={room.members} currentMember={currentMember} isHost={isHost} isOnline={room.room.play_mode === 'online'} isAction={isAction} onAction={onAction} />
        </div>
      )}

      {!isFinished && activeGame && !isKiller && (
        <div className="game-view">
          {round ? (
            <div className="round-status">
              <span>{t('Manche {count} / {total}', { count: round.round_number, total: activeGame.round_count })}{detail ? ` · ${detail}` : ''}</span>
              {endsAt && <Countdown key={endsAt} endsAt={endsAt} onExpire={isHost ? () => onAction(() => lockRound(round.id)) : undefined} />}
              <strong>{t(roundStatusLabels[round.status])}</strong>
            </div>
          ) : room.room.is_adult && levels.length > 0 && (
            <p className="role-note">{t('Niveaux : {levels}.', { levels: levels.map((id) => getLabel(levelNames, id)).join(', ') })}</p>
          )}

          {round && prompt && <h3 className="round-prompt">{prompt}</h3>}

          {round && !isRoundOver && isLate && (
            <p className="role-note late-note" role="status">{t('Tu regardes cette manche.')}</p>
          )}

          {round && !isRoundOver && !isLate && GameView && (
            <Suspense fallback={<p className="room-message" role="status">{t('Chargement du jeu…')}</p>}>
            <GameView
              key={round.id}
              roomId={roomId}
              round={round}
              members={roundMembers}
              currentMember={currentMember}
              currentPlayer={currentPlayer}
              isCurrentPlayer={isCurrentPlayer}
              isHost={isHost}
              isOnline={room.room.play_mode === 'online'}
              isAdult={room.room.is_adult}
              levels={levels}
              myAnswer={snapshot.answers.find((answer) => answer.round_id === round.id && answer.member_id === currentMember?.id) ?? null}
              myVote={snapshot.votes.find((vote) => vote.round_id === round.id && vote.voter_member_id === currentMember?.id) ?? null}
              isAction={isAction}
              onAction={onAction}
              onRefresh={onRefresh}
            />
            </Suspense>
          )}

          {round && room.room.play_mode === 'in_person' && foundAloudGames.includes(gameId) && !isLate && (round.status === 'active' || round.status === 'locked') && (
            <FoundAloud round={round} members={roundMembers} presenterId={gameId === 'photo-mystery' ? round.current_player_id : null}
              canJudge={isHost || (isCurrentPlayer && gameId !== 'music-quiz')} isAction={isAction} onAction={onAction} />
          )}

          {round && personalGames.includes(gameId) && !isRoundOver && !isLate && (
            <PassAnswer round={round} currentMember={currentMember} isAction={isAction} onAction={onAction} />
          )}

          {round && !isChallenge && !isPhaseGame && (round.status === 'active' || round.status === 'locked') && (
            <RoundProgress
              passedIds={readList(round.round_data, 'passed_by')}
              members={presenterGames.includes(gameId) ? roundMembers.filter((member) => member.id !== round.current_player_id) : roundMembers}
              answeredIds={readList(round.round_data, 'answered')}
            />
          )}
          {round?.status === 'skipped' && currentPlayer && ((gameId === 'best-friends-quiz' && readList(round.round_data, 'passed_by').includes(currentPlayer.id)) || Boolean(readField(round.round_data, 'passed'))) && (
            <p className="role-note" role="status">{t('{name} a passé. Aucun souci, on enchaîne !', { name: currentPlayer.nickname })}</p>
          )}
          {round?.status === 'revealed' && <RoundResults key={round.id} roomId={roomId} round={round} gameId={gameId} currentPlayer={currentPlayer} members={room.members} />}

          <div className="round-actions">
            {round?.status === 'active' && !isChallenge && !isPhaseGame && (isHost || (isCurrentPlayer && gameId === 'photo-mystery')) && (
              <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => lockRound(round.id))}>{t('Verrouiller')}</button>
            )}
            {isHost && (
              <>
                {round?.status === 'active' && isChallenge && <button className="start-button" type="button" disabled={isAction || !isChallengePlayed} onClick={() => onAction(() => runRoundAction('close_round', round.id))}>{t('Terminer la manche')}</button>}
                {round?.status === 'locked' && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => revealRound(round.id))}>{t('Révéler')}</button>}
                {round && !isRoundOver && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => skipRound(round.id))}>{t('Passer la manche')}</button>}
                {isRoundOver && hasRoundsLeft && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => startNextRound(activeGame.id))}>{t('Démarrer la manche {count}', { count: rounds.length + 1 })}</button>}
                {isRoundOver && !hasRoundsLeft && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => finishGame(activeGame.id))}>{t('Terminer le jeu')}</button>}
                {hasRoundsLeft && (isConfirmingAbandon
                  ? (
                    <span className="confirm-abandon" role="group" aria-label={t('Abandonner ce jeu ?')}>
                      <button className="leave-button is-danger" type="button" disabled={isAction} onClick={() => {
                        setIsConfirmingAbandon(false)
                        onAction(() => cancelGame(activeGame.id))
                      }}>{t('Oui, abandonner ce jeu')}</button>
                      <button className="leave-button" type="button" onClick={() => setIsConfirmingAbandon(false)}>{t('Continuer')}</button>
                    </span>
                  )
                  : <button className="leave-button" type="button" disabled={isAction} onClick={() => setIsConfirmingAbandon(true)}>{t('Abandonner le jeu')}</button>)}
              </>
            )}
          </div>
        </div>
      )}

      {!isFinished && activeGame && (
        <details className="program-drawer">
          <summary><ListOrdered size={17} aria-hidden="true" /> {t('Programme de la soirée')} <span>{pendingGames.length}</span></summary>
          <ProgramPanel room={room} snapshot={snapshot} isAction={isAction} onAction={onAction} />
        </details>
      )}

      <div className="game-room-participants" aria-label={t('Participants présents')}>
        {room.members.map((member, index) => <span key={member.id}><Avatar nickname={member.nickname} index={index} />{member.nickname}{member.user_id === room.room.host_id ? ` · ${t('Hôte')}` : ''}{isNewcomer(member) ? ` · ${t('prochaine manche')}` : ''}</span>)}
      </div>
    </section>
  )
}
