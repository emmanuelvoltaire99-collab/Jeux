import type { ComponentType } from 'react'
import type { Json } from '../services/supabase/database.types'
import type { RoomSnapshot } from '../services/supabase/rooms'
import type { GameSnapshot } from '../services/supabase/games'
import { gameCatalog } from '../data/gameCatalog'
import { readText, type GameProps } from './games/gameProps'
import { RoundResults } from './games/RoundResults'
import { LuckyWheelGame } from './games/LuckyWheelGame'
import { NeverHaveIEverGame } from './games/NeverHaveIEverGame'
import { WordGuessGame } from './games/WordGuessGame'
import { BestFriendsQuizGame } from './games/BestFriendsQuizGame'
import { MostLikelyGame } from './games/MostLikelyGame'
import { TruthOrDareGame } from './games/TruthOrDareGame'

export type GameRoomProps = {
  room: RoomSnapshot
  snapshot: GameSnapshot
  error: string
  isAction: boolean
  onStartRound: (sessionGameId: string, gameId: string) => void
  onSelectGame: (sessionGameId: string) => void
  onFinishGame: (sessionGameId: string) => void
  onFinishSession: () => void
  onLock: (roundId: string) => void
  onReveal: (roundId: string) => void
  onSkip: (roundId: string) => void
  onAnswer: (roundId: string, text: string | null, data: Json) => void
  onVote: (roundId: string, memberId: string) => void
  onSpin: (roundId: string) => void
  onLeave: () => void
}

const gameViews: Record<string, ComponentType<GameProps>> = {
  'lucky-wheel': LuckyWheelGame,
  'never-have-i-ever': NeverHaveIEverGame,
  'word-guess': WordGuessGame,
  'best-friends-quiz': BestFriendsQuizGame,
  'most-likely': MostLikelyGame,
  'truth-or-dare': TruthOrDareGame,
}

const roundStatusLabels = {
  ready: 'Prête',
  active: 'En cours',
  locked: 'Verrouillée',
  revealed: 'Révélée',
  skipped: 'Passée',
}

export function GameRoom(props: GameRoomProps) {
  const { room, snapshot, isAction } = props
  const isHost = room.room.host_id === room.currentUserId
  const isFinished = snapshot.session.status === 'finished'
  const activeGame = snapshot.games.find((game) => game.status === 'active') ?? null
  const pendingGames = snapshot.games.filter((game) => game.status === 'pending')
  const gameDefinition = gameCatalog.find((game) => game.id === activeGame?.game_id)

  // Les manches sont triées par numéro : la dernière est la manche courante.
  const rounds = snapshot.rounds.filter((round) => round.session_game_id === activeGame?.id)
  const round = rounds.at(-1) ?? null
  const isRoundOver = !round || round.status === 'revealed' || round.status === 'skipped'
  const hasRoundsLeft = activeGame !== null && rounds.length < activeGame.round_count

  const currentMember = room.members.find((member) => member.user_id === room.currentUserId) ?? null
  const currentPlayer = room.members.find((member) => member.id === round?.current_player_id) ?? null
  const prompt = readText(round?.round_data, 'prompt')
  const category = readText(round?.round_data, 'category')
  const GameView = activeGame ? gameViews[activeGame.game_id] : undefined

  let title = gameDefinition?.title ?? 'Sélection des jeux'
  if (isFinished) title = 'La soirée est terminée'

  return (
    <section className="game-room" aria-label="Salle de jeu">
      <header className="game-room-header">
        <div>
          <span className="section-kicker">{room.room.name}</span>
          <h2>{title}</h2>
        </div>
        <div className="game-room-actions">
          {isHost && !isFinished && <button className="leave-button" type="button" disabled={isAction} onClick={props.onFinishSession}>Terminer la session</button>}
          <button className="leave-button" type="button" onClick={props.onLeave}>Quitter</button>
        </div>
      </header>

      {props.error && <p className="room-message" role="status">{props.error}</p>}

      {isFinished && <p className="role-note">Merci d’avoir joué ! Quitte la salle pour en créer ou en rejoindre une autre.</p>}

      {!isFinished && !activeGame && (
        <div className="game-selection">
          <h3>{pendingGames.length > 0 ? 'Choisis le prochain jeu' : 'Tous les jeux sont terminés'}</h3>
          {pendingGames.length > 0 && (isHost ? (
            <div className="game-choice-list">
              {pendingGames.map((game) => (
                <button className="join-public-button" type="button" key={game.id} disabled={isAction} onClick={() => props.onSelectGame(game.id)}>
                  {gameCatalog.find((item) => item.id === game.game_id)?.title ?? game.game_id}
                </button>
              ))}
            </div>
          ) : <p className="role-note">L’hôte choisit le prochain jeu.</p>)}
        </div>
      )}

      {!isFinished && activeGame && (
        <div className="game-view">
          {round ? (
            <div className="round-status">
              <span>Manche {round.round_number} / {activeGame.round_count}{category ? ` · ${category}` : ''}</span>
              <strong>{roundStatusLabels[round.status]}</strong>
            </div>
          ) : <p className="role-note">{isHost ? 'Démarre la première manche quand tout le monde est prêt.' : 'L’hôte va démarrer la première manche.'}</p>}

          {round && prompt && <h3 className="round-prompt">{prompt}</h3>}

          {round && !isRoundOver && (GameView ? (
            <GameView
              key={round.id}
              round={round}
              members={room.members}
              currentMember={currentMember}
              currentPlayer={currentPlayer}
              isCurrentPlayer={currentMember !== null && currentMember.id === round.current_player_id}
              isHost={isHost}
              myAnswer={snapshot.answers.find((answer) => answer.round_id === round.id && answer.member_id === currentMember?.id) ?? null}
              myVote={snapshot.votes.find((vote) => vote.round_id === round.id && vote.voter_member_id === currentMember?.id) ?? null}
              isAction={isAction}
              onAnswer={(text, data) => props.onAnswer(round.id, text, data)}
              onVote={(memberId) => props.onVote(round.id, memberId)}
              onSpin={() => props.onSpin(round.id)}
            />
          ) : <p className="service-warning">Ce jeu n’est pas encore disponible. L’hôte peut passer la manche.</p>)}

          {round?.status === 'revealed' && <RoundResults key={round.id} round={round} gameId={activeGame.game_id} currentPlayer={currentPlayer} />}

          {isHost && (
            <div className="round-actions">
              {round?.status === 'active' && <button className="start-button" type="button" disabled={isAction} onClick={() => props.onLock(round.id)}>Verrouiller</button>}
              {round?.status === 'locked' && <button className="start-button" type="button" disabled={isAction} onClick={() => props.onReveal(round.id)}>Révéler</button>}
              {round && !isRoundOver && <button className="leave-button" type="button" disabled={isAction} onClick={() => props.onSkip(round.id)}>Passer la manche</button>}
              {isRoundOver && hasRoundsLeft && (
                <button className="start-button" type="button" disabled={isAction} onClick={() => props.onStartRound(activeGame.id, activeGame.game_id)}>
                  Démarrer la manche {rounds.length + 1}
                </button>
              )}
              {isRoundOver && !hasRoundsLeft && <button className="start-button" type="button" disabled={isAction} onClick={() => props.onFinishGame(activeGame.id)}>Terminer le jeu</button>}
            </div>
          )}
          {!isHost && round && isRoundOver && <p className="role-note">En attente de l’hôte pour la suite.</p>}
        </div>
      )}

      <div className="game-room-participants" aria-label="Participants présents">
        {room.members.map((member) => <span key={member.id}>{member.nickname}{member.user_id === room.room.host_id ? ' · Hôte' : ''}</span>)}
      </div>
    </section>
  )
}
