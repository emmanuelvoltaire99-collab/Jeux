import { Check, Link2, Play } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import { gameCatalog } from '../data/gameCatalog'
import { getLobbyGuide } from '../guide'
import { GuideBanner } from './GuideBanner'
import { Avatar } from './Avatar'
import { RoomBadges } from './RoomBadges'
import { CustomContent } from './CustomContent'
import { t } from '../i18n'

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
          <span className="section-kicker">{props.snapshot.room.visibility === 'private' ? t('Salle d’attente privée') : t('Salle d’attente publique')}</span>
          <h2 id="lobby-title">{props.snapshot.room.name}</h2>
          <p>{t('{count} / {max} joueurs', { count: props.snapshot.members.length, max: props.snapshot.room.max_players })}</p>
          <RoomBadges room={props.snapshot.room} />
        </div>
        <div className="lobby-actions">
          {isHost && (
            <button className="start-button" type="button" disabled={props.isStarting || props.snapshot.members.length < 2} onClick={props.onStart}>
              <Play size={16} aria-hidden="true" /> {props.isStarting ? t('Lancement…') : t('Lancer la partie')}
            </button>
          )}
          <button className="leave-button" type="button" onClick={props.onLeave}>{t('Quitter')}</button>
        </div>
      </div>

      <GuideBanner guide={getLobbyGuide(props.snapshot)} />

      {props.joinCode && (
        <div className="room-code">
          <div><span>{t('Code d’invitation')}</span><strong>{props.joinCode}</strong></div>
          <div className="room-code-actions">
            <button className="copy-button" type="button" onClick={props.onCopyCode}><Check size={16} /> {t('Copier le code')}</button>
            <button className="copy-button" type="button" onClick={props.onCopyLink}><Link2 size={16} /> {t('Copier le lien')}</button>
          </div>
        </div>
      )}

      {isHost && (
        <label className="round-count-control">{t('Manches par défaut')}
          <select value={props.roundCount} onChange={(event) => props.onRoundCountChange(Number(event.target.value))}>
            {[1, 2, 3, 4, 5].map((count) => <option key={count} value={count}>{count > 1 ? t('{count} manches', { count }) : t('{count} manche', { count })}</option>)}
          </select>
        </label>
      )}

      {props.error && <p className="room-message" role="status">{props.error}</p>}

      <div className="lobby-info-grid">
        <div>
          <span className="section-kicker">{t('Joueurs')}</span>
          <div className="members-list" aria-label={t('Joueurs dans la salle')}>
            {props.snapshot.members.map((member, index) => (
              <div className="member-chip" key={member.id}>
                <Avatar nickname={member.nickname} index={index} />
                <span>{member.nickname}</span>
                {member.user_id === props.snapshot.room.host_id && <span className="host-label">{t('Hôte')}</span>}
              </div>
            ))}
          </div>
        </div>
        <div>
          <span className="section-kicker">{t('Jeux sélectionnés')}</span>
          <div className="lobby-game-list">
            {props.snapshot.room.game_ids.map((gameId) => {
              const game = gameCatalog.find((item) => item.id === gameId)
              const title = game ? t(game.title) : gameId
              return <button key={gameId} type="button" aria-label={t('Règles de {name}', { name: title })} onClick={() => props.onShowRules(gameId)}>{game && <img src={game.image} alt="" width="768" height="768" />}{title}</button>
            })}
          </div>
        </div>
      </div>
      <CustomContent room={props.snapshot} gameIds={props.snapshot.room.game_ids} />
    </section>
  )
}
