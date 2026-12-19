import { useEffect, type ComponentType } from 'react'
import { BookOpen } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import {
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
import { adultLevels, contentLevels, getLabel } from '../data/gameOptions'
import { Avatar } from './Avatar'
import { RoomBadges } from './RoomBadges'
import { CustomContent } from './CustomContent'
import { GameSetup } from './GameSetup'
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

export type GameRoomProps = {
  room: RoomSnapshot
  snapshot: GameSnapshot
  error: string
  isAction: boolean
  onAction: RunAction
  onRefresh: () => void
  onLeave: () => void
  onShowRules: (gameId: string) => void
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
}

/** Jeux où seul le joueur désigné agit : ni réponses, ni verrouillage séparé. */
const challengeGames = ['lucky-wheel', 'truth-or-dare']
/** Jeux où l'on répond sur soi ou sur les autres : chacun peut s'abstenir. */
const personalGames = ['never-have-i-ever', 'most-likely', 'best-friends-quiz']
/** Jeux où le joueur désigné ne répond pas. */
const presenterGames = ['photo-mystery', 'word-guess']

const roundStatusLabels = {
  ready: 'En préparation',
  active: 'En cours',
  locked: 'Verrouillée',
  revealed: 'Révélée',
  skipped: 'Passée',
}

export function GameRoom({ room, snapshot, error, isAction, onAction, onRefresh, onLeave, onShowRules }: GameRoomProps) {
  const roomId = room.room.id
  const isHost = room.room.host_id === room.currentUserId
  const isFinished = snapshot.session.status === 'finished'
  const activeGame = snapshot.games.find((game) => game.status === 'active') ?? null
  const pendingGames = snapshot.games.filter((game) => game.status === 'pending')
  const gameId = activeGame?.game_id ?? ''

  // Les manches sont triées par numéro : la dernière est la manche courante.
  const rounds = snapshot.rounds.filter((round) => round.session_game_id === activeGame?.id)
  const round = rounds.at(-1) ?? null
  const isRoundOver = !round || round.status === 'revealed' || round.status === 'skipped'
  const hasRoundsLeft = activeGame !== null && rounds.length < activeGame.round_count

  const currentMember = room.members.find((member) => member.user_id === room.currentUserId) ?? null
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
  const isChallengePlayed = readText(round?.round_data, 'text') !== null || Boolean(readField(round?.round_data, 'passed'))
  const GameView = gameViews[gameId]

  // Une fois Photo Mystère terminé, chaque présentateur efface ses propres photos.
  const photoGame = snapshot.games.find((game) => game.game_id === 'photo-mystery')
  const myFinishedPhotos = photoGame && ['completed', 'skipped'].includes(photoGame.status)
    ? snapshot.rounds
      .filter((item) => item.session_game_id === photoGame.id && item.current_player_id === currentMember?.id)
      .map((item) => item.id).join()
    : ''
  useEffect(() => {
    if (myFinishedPhotos) void deletePhotos(roomId, myFinishedPhotos.split(',')).catch(() => undefined)
  }, [roomId, myFinishedPhotos])

  let title = gameCatalog.find((game) => game.id === gameId)?.title ?? 'Sélection des jeux'
  if (isFinished) title = 'La soirée est terminée'

  return (
    <section className="game-room" aria-label="Salle de jeu">
      <header className="game-room-header">
        <div>
          <span className="section-kicker">{room.room.name}</span>
          <h2>{title}</h2>
          <RoomBadges playMode={room.room.play_mode} isAdult={room.room.is_adult} />
        </div>
        <div className="game-room-actions">
          {activeGame && !isFinished && <button className="leave-button" type="button" onClick={() => onShowRules(gameId)}><BookOpen size={15} aria-hidden="true" /> Règles</button>}
          {isHost && !isFinished && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => finishSession(snapshot.session.id))}>Terminer la session</button>}
          <button className="leave-button" type="button" onClick={onLeave}>Quitter</button>
        </div>
      </header>

      {error && <p className="room-message" role="alert">{error}</p>}

      {isFinished && <p className="role-note">Merci d’avoir joué ! Quitte la salle pour en créer ou en rejoindre une autre.</p>}

      {!isFinished && !activeGame && (
        <div className="game-selection">
          <h3>{pendingGames.length > 0 ? 'Choisis le prochain jeu' : 'Tous les jeux sont terminés'}</h3>
          {pendingGames.length > 0 && (isHost
            ? <GameSetup games={pendingGames} isAdult={room.room.is_adult} isAction={isAction} onAction={onAction} />
            : <p className="role-note">L’hôte choisit le prochain jeu.</p>)}
          <CustomContent room={room} gameIds={pendingGames.map((game) => game.game_id)} />
        </div>
      )}

      {!isFinished && activeGame && (
        <div className="game-view">
          {round ? (
            <div className="round-status">
              <span>Manche {round.round_number} / {activeGame.round_count}{detail ? ` · ${detail}` : ''}</span>
              {endsAt && <Countdown key={endsAt} endsAt={endsAt} onExpire={isHost ? () => onAction(() => lockRound(round.id)) : undefined} />}
              <strong>{roundStatusLabels[round.status]}</strong>
            </div>
          ) : <p className="role-note">{room.room.is_adult && levels.length > 0 && `Niveaux : ${levels.map((id) => getLabel(levelNames, id)).join(', ')}. `}{isHost ? 'Démarre la première manche quand tout le monde est prêt.' : 'L’hôte va démarrer la première manche.'}</p>}

          {round && prompt && <h3 className="round-prompt">{prompt}</h3>}

          {round && !isRoundOver && GameView && (
            <GameView
              key={round.id}
              roomId={roomId}
              round={round}
              members={room.members}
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
          )}

          {round && personalGames.includes(gameId) && !isRoundOver && (
            <PassAnswer round={round} currentMember={currentMember} isAction={isAction} onAction={onAction} />
          )}

          {round && !isChallenge && (round.status === 'active' || round.status === 'locked') && (
            <RoundProgress
              passedIds={readList(round.round_data, 'passed_by')}
              members={presenterGames.includes(gameId) ? room.members.filter((member) => member.id !== round.current_player_id) : room.members}
              answeredIds={readList(round.round_data, 'answered')}
            />
          )}
          {round?.status === 'locked' && !isHost && <p className="role-note">Les réponses sont verrouillées. L’hôte va les révéler.</p>}
          {round?.status === 'skipped' && gameId === 'best-friends-quiz' && currentPlayer && readList(round.round_data, 'passed_by').includes(currentPlayer.id) && (
            <p className="role-note" role="status">{currentPlayer.nickname} a passé. Aucun souci, on enchaîne !</p>
          )}
          {round?.status === 'revealed' && <RoundResults key={round.id} roomId={roomId} round={round} gameId={gameId} currentPlayer={currentPlayer} members={room.members} />}

          <div className="round-actions">
            {round?.status === 'active' && !isChallenge && (isHost || (isCurrentPlayer && gameId === 'photo-mystery')) && (
              <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => lockRound(round.id))}>Verrouiller</button>
            )}
            {isHost && (
              <>
                {round?.status === 'active' && isChallenge && <button className="start-button" type="button" disabled={isAction || !isChallengePlayed} onClick={() => onAction(() => runRoundAction('close_round', round.id))}>Terminer la manche</button>}
                {round?.status === 'locked' && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => revealRound(round.id))}>Révéler</button>}
                {round && !isRoundOver && <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => skipRound(round.id))}>Passer la manche</button>}
                {isRoundOver && hasRoundsLeft && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => startNextRound(activeGame.id))}>Démarrer la manche {rounds.length + 1}</button>}
                {isRoundOver && !hasRoundsLeft && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => finishGame(activeGame.id))}>Terminer le jeu</button>}
              </>
            )}
          </div>
          {!isHost && round && isRoundOver && <p className="role-note">Manche terminée. En attente de l’hôte pour la suite.</p>}
        </div>
      )}

      <div className="game-room-participants" aria-label="Participants présents">
        {room.members.map((member, index) => <span key={member.id}><Avatar nickname={member.nickname} index={index} />{member.nickname}{member.user_id === room.room.host_id ? ' · Hôte' : ''}</span>)}
      </div>
    </section>
  )
}
