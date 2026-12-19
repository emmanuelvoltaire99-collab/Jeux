import { ArrowRight, UsersRound } from 'lucide-react'
import togetherImage from '../assets/games/connais-mieux.webp'
import remoteImage from '../assets/games/devine-chanson.webp'
import { gameCatalog } from '../data/gameCatalog'
import type { PublicRoom } from '../services/supabase/rooms'
import type { RoomRow } from '../services/supabase/database.types'
import { Hero } from './Hero'
import { RoomBadges } from './RoomBadges'

type HomePageProps = {
  /** Salle déjà rejointe : l'accueil propose alors d'y revenir. */
  activeRoomName: string | null
  error: string
  publicRooms: PublicRoom[]
  publicRoomsError: string
  onCreate: (playMode?: RoomRow['play_mode']) => void
  onJoin: (code: string) => void
  onJoinPublicRoom: (room: PublicRoom) => void
  onReturnToRoom: () => void
  onShowRules: (gameId: string) => void
}

export function HomePage({ activeRoomName, error, publicRooms, publicRoomsError, onCreate, onJoin, onJoinPublicRoom, onReturnToRoom, onShowRules }: HomePageProps) {
  return (
    <>
      <Hero activeRoomName={activeRoomName} onCreate={() => onCreate()} onJoin={onJoin} onReturnToRoom={onReturnToRoom} />

      {error && <p className="room-message" role="alert">{error}</p>}

      <section className="games-section" id="games" aria-labelledby="games-title">
        <h2 id="games-title">Des jeux pour ta soirée</h2>
        <div className="games-grid">
          {gameCatalog.map((game) => (
            <button className="game-card" key={game.id} type="button" onClick={() => onShowRules(game.id)} aria-label={`Découvrir ${game.title}`}>
              <div className="game-illustration">
                <img
                  src={game.image}
                  alt=""
                  width="768"
                  height="768"
                  loading="lazy"
                  decoding="async"
                />
              </div>
              <div className="game-meta">
                <span>{game.category}</span>
                <h3>{game.title}</h3>
                <p>{game.tagline}</p>
              </div>
            </button>
          ))}
        </div>
      </section>

      {activeRoomName === null && (
        <section className="modes-section" aria-labelledby="modes-title">
          <h2 id="modes-title">Ensemble, où que vous soyez</h2>
          <div className="modes-grid">
            <article className="mode-panel is-together">
              <div>
                <h3>Dans la même pièce</h3>
                <p>Défis à voix haute, mimes et duels entre voisins. Chacun garde son téléphone en main.</p>
                <button type="button" onClick={() => onCreate('in_person')}>Jouer sur place <ArrowRight size={17} /></button>
              </div>
              <img src={togetherImage} alt="" width="768" height="768" loading="lazy" decoding="async" />
            </article>
            <article className="mode-panel is-remote">
              <div>
                <h3>Chacun chez soi</h3>
                <p>Questions et défis à relever par écrit : il suffit d’un téléphone et d’une connexion.</p>
                <button type="button" onClick={() => onCreate('online')}>Jouer à distance <ArrowRight size={17} /></button>
              </div>
              <img src={remoteImage} alt="" width="768" height="768" loading="lazy" decoding="async" />
            </article>
          </div>
          <p className="modes-note">Entre adultes ? Une version 18+ plus osée se choisit à la création de la salle.</p>
        </section>
      )}

      <section className="public-section" aria-labelledby="public-title">
        <h2 id="public-title">Parties publiques ouvertes</h2>
        {publicRoomsError ? (
          <div className="public-empty public-error" role="status">
            <div className="empty-icon"><UsersRound size={23} /></div>
            <div><h3>Les parties publiques ne sont pas disponibles</h3><p>{publicRoomsError}</p></div>
          </div>
        ) : publicRooms.length === 0 ? (
          <div className="public-empty">
            <div className="empty-icon"><UsersRound size={23} /></div>
            <div><h3>Aucune partie publique pour le moment</h3><p>Les parties apparaîtront ici dès qu’elles seront ouvertes.</p></div>
          </div>
        ) : (
          <div className="public-room-list">
            {publicRooms.map((room) => (
              <article className="public-room-card" key={room.id}>
                <div className="empty-icon"><UsersRound size={22} /></div>
                <div className="public-room-info">
                  <h3>{room.name}</h3>
                  <p>Avec {room.host_nickname} · {room.member_count}/{room.max_players} joueurs</p>
                  <RoomBadges playMode={room.play_mode} isAdult={room.is_adult} />
                </div>
                <button
                  className="join-public-button"
                  type="button"
                  disabled={activeRoomName !== null || room.member_count >= room.max_players}
                  onClick={() => onJoinPublicRoom(room)}
                >
                  {room.member_count >= room.max_players ? 'Complète' : 'Rejoindre'}
                </button>
              </article>
            ))}
          </div>
        )}
      </section>
    </>
  )
}
