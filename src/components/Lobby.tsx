import { Check, Link2, Play } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import { gameCatalog } from '../data/gameCatalog'
import { Avatar } from './Avatar'
import { RoomBadges } from './RoomBadges'
import { CustomContent } from './CustomContent'

type LobbyProps = {
  snapshot: RoomSnapshot
  joinCode: string | null
  roundCount: number
  isStarting: boolean
  error: string
  onRoundCountChange: (count: number) => void
  onStart: () => void
  onLeave: () => void
  onCopyCode: () => void
  onCopyLink: () => void
  onShowRules: (gameId: string) => void
}

export function Lobby(props: LobbyProps) {
  const isHost = props.snapshot.room.host_id === props.snapshot.currentUserId

  return (
    <section className="lobby-panel" aria-labelledby="lobby-title">
      <div className="lobby-heading">
        <div>
          <span className="section-kicker">Salle d’attente {props.snapshot.room.visibility === 'private' ? 'privée' : 'publique'}</span>
          <h2 id="lobby-title">{props.snapshot.room.name}</h2>
          <p>{props.snapshot.members.length} / {props.snapshot.room.max_players} joueurs · En attente des joueurs</p>
          <RoomBadges playMode={props.snapshot.room.play_mode} isAdult={props.snapshot.room.is_adult} />
        </div>
        <div className="lobby-actions">
          {isHost && (
            <button className="start-button" type="button" disabled={props.isStarting || props.snapshot.members.length < 2} onClick={props.onStart}>
              <Play size={16} aria-hidden="true" /> {props.isStarting ? 'Lancement…' : 'Lancer la partie'}
            </button>
          )}
          <button className="leave-button" type="button" onClick={props.onLeave}>Quitter</button>
        </div>
      </div>

      {props.joinCode && (
        <div className="room-code">
          <div><span>Code d’invitation</span><strong>{props.joinCode}</strong></div>
          <div className="room-code-actions">
            <button className="copy-button" type="button" onClick={props.onCopyCode}><Check size={16} /> Copier le code</button>
            <button className="copy-button" type="button" onClick={props.onCopyLink}><Link2 size={16} /> Copier le lien</button>
          </div>
        </div>
      )}

      {isHost && (
        <label className="round-count-control">Manches par défaut
          <select value={props.roundCount} onChange={(event) => props.onRoundCountChange(Number(event.target.value))}>
            {[1, 2, 3, 4, 5].map((count) => <option key={count} value={count}>{count} manche{count > 1 ? 's' : ''}</option>)}
          </select>
        </label>
      )}

      {props.error && <p className="room-message" role="status">{props.error}</p>}

      <div className="lobby-info-grid">
        <div>
          <span className="section-kicker">Joueurs</span>
          <div className="members-list" aria-label="Joueurs dans la salle">
            {props.snapshot.members.map((member, index) => (
              <div className="member-chip" key={member.id}>
                <Avatar nickname={member.nickname} index={index} />
                <span>{member.nickname}</span>
                {member.user_id === props.snapshot.room.host_id && <span className="host-label">Hôte</span>}
              </div>
            ))}
          </div>
        </div>
        <div>
          <span className="section-kicker">Jeux sélectionnés</span>
          <div className="lobby-game-list">
            {props.snapshot.room.game_ids.map((gameId) => {
              const game = gameCatalog.find((item) => item.id === gameId)
              return <button key={gameId} type="button" aria-label={`Règles de ${game?.title ?? gameId}`} onClick={() => props.onShowRules(gameId)}>{game && <img src={game.image} alt="" width="768" height="768" />}{game?.title ?? gameId}</button>
            })}
          </div>
        </div>
      </div>
      <CustomContent room={props.snapshot} gameIds={props.snapshot.room.game_ids} />
    </section>
  )
}
