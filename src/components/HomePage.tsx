import { ArrowRight, ChevronRight, MoonStar, Plus, UsersRound } from 'lucide-react'
import { gameCatalog } from '../data/gameCatalog'
import type { PublicRoom } from '../services/supabase/rooms'
import { RoomBadges } from './RoomBadges'

type HomePageProps = {
  /** Salle déjà rejointe : l'accueil propose alors d'y revenir. */
  activeRoomName: string | null
  error: string
  publicRooms: PublicRoom[]
  publicRoomsError: string
  onCreate: () => void
  onJoin: () => void
  onJoinPublicRoom: (room: PublicRoom) => void
  onReturnToRoom: () => void
  onShowRules: (gameId: string) => void
}

export function HomePage({ activeRoomName, error, publicRooms, publicRoomsError, onCreate, onJoin, onJoinPublicRoom, onReturnToRoom, onShowRules }: HomePageProps) {
  return (
    <>
      {error && <p className="room-message" role="alert">{error}</p>}

      <section className="hero-section">
        <div className="hero-copy">
          <span className="eyebrow"><span /> Ta soirée commence ici</span>
          <h1>Play together.<br /><em>Laugh together.</em></h1>
          <p>Réunis tes amis dans la même pièce ou chacun chez soi, lance une partie sur mobile et crée des souvenirs ensemble.</p>
          <div className="hero-actions">
            {activeRoomName ? (
              <button className="primary-button" type="button" onClick={onReturnToRoom}><ArrowRight size={20} /> Revenir dans « {activeRoomName} »</button>
            ) : (
              <>
                <button className="primary-button" type="button" onClick={onCreate}><Plus size={20} /> Créer une partie</button>
                <button className="secondary-button" type="button" onClick={onJoin}><ArrowRight size={19} /> Rejoindre une partie</button>
              </>
            )}
          </div>
        </div>
        <div className="hero-art" aria-hidden="true">
          <div className="orbit orbit-one" />
          <div className="orbit orbit-two" />
          <div className="art-card card-main"><div className="art-moon"><MoonStar size={26} /></div><span>SOIRÉE</span><strong>{gameCatalog.length} jeux</strong></div>
          <div className="art-card card-float"><span>♪</span></div>
          <div className="art-card card-small"><UsersRound size={23} /></div>
        </div>
      </section>

      <section className="games-section" id="games" aria-labelledby="games-title">
        <div className="section-heading">
          <div><span className="section-kicker">EXPLORE</span><h2 id="games-title">Des jeux pour ta soirée</h2></div>
        </div>
        <div className="games-grid">
          {gameCatalog.map((game) => (
            <button className="game-card" key={game.id} type="button" onClick={() => onShowRules(game.id)} aria-label={`Découvrir ${game.title}`}>
              <div className="game-illustration">
                <img
                  src={game.image}
                  alt={`Illustration du jeu ${game.title}`}
                  width="768"
                  height="768"
                  loading="lazy"
                  decoding="async"
                />
              </div>
              <div className="game-meta">
                <span>{game.category}</span>
                <h3>{game.title}</h3>
                <p>{game.description}</p>
                <small>{game.players}</small>
              </div>
              <ChevronRight className="game-arrow" size={18} />
              <span className="discover-label">Découvrir</span>
            </button>
          ))}
        </div>
      </section>

      <section className="public-section" aria-labelledby="public-title">
        <div className="section-heading"><div><span className="section-kicker">PARTIES PUBLIQUES</span><h2 id="public-title">Retrouve du monde</h2></div></div>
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
