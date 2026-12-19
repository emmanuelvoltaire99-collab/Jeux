import { Check, Link2, UserRound } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import { gameCatalog } from '../data/gameCatalog'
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
          <span className="section-kicker">SALLE D’ATTENTE · {props.snapshot.room.visibility === 'private' ? 'PRIVÉE' : 'PUBLIQUE'}</span>
          <h2 id="lobby-title">{props.snapshot.room.name}</h2>
          <p>{props.snapshot.members.length} / {props.snapshot.room.max_players} joueurs · En attente des joueurs</p>
          <RoomBadges playMode={props.snapshot.room.play_mode} isAdult={props.snapshot.room.is_adult} />
        </div>
        <div className="lobby-actions">
          {isHost && (
            <button className="start-button" type="button" disabled={props.isStarting || props.snapshot.members.length < 2} onClick={props.onStart}>
              {props.isStarting ? 'Lancement…' : 'Lancer la partie'}
            </button>
          )}
          <button className="leave-button" type="button" onClick={props.onLeave}>Quitter</button>
        </div>
      </div>

      {props.joinCode && (
        <div className="room-code">
          <div><span>CODE D’INVITATION</span><strong>{props.joinCode}</strong></div>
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
          <span className="section-kicker">JOUEURS</span>
          <div className="members-list" aria-label="Joueurs dans la salle">
            {props.snapshot.members.map((member) => (
              <div className="member-chip" key={member.id}>
                <span className="member-avatar"><UserRound size={17} /></span>
                <span>{member.nickname}</span>
                {member.user_id === props.snapshot.room.host_id && <span className="host-label">Hôte</span>}
              </div>
            ))}
          </div>
        </div>
        <div>
          <span className="section-kicker">JEUX SÉLECTIONNÉS</span>
          <div className="lobby-game-list">
            {props.snapshot.room.game_ids.map((gameId) => {
              const game = gameCatalog.find((item) => item.id === gameId)
              return <button key={gameId} type="button" aria-label={`Règles de ${game?.title ?? gameId}`} onClick={() => props.onShowRules(gameId)}>{game?.title ?? gameId}</button>
            })}
          </div>
        </div>
      </div>
      <CustomContent room={props.snapshot} gameIds={props.snapshot.room.game_ids} />
    </section>
  )
}
