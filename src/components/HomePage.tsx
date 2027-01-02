import { ArrowRight, Clock, UsersRound } from 'lucide-react'
import togetherImage from '../assets/games/connais-mieux.webp'
import remoteImage from '../assets/games/devine-chanson.webp'
import { gameCatalog } from '../data/gameCatalog'
import type { PublicRoom } from '../services/supabase/rooms'
import type { RoomRow } from '../services/supabase/database.types'
import { Hero } from './Hero'
import { HomeShortcuts } from './HomeShortcuts'
import { RoomBadges } from './RoomBadges'
import { t, type Message } from '../i18n'

type HomePageProps = {
  /** Salle déjà rejointe : l'accueil propose alors d'y revenir. */
  activeRoomName: string | null
  error: string
  publicRooms: PublicRoom[]
  onCreate: (playMode?: RoomRow['play_mode']) => void
  onJoin: (code: string) => void
  onJoinPublicRoom: (room: PublicRoom) => void
  onReturnToRoom: () => void
  onShowRules: (gameId: string) => void
}

const howItWorks: { title: Message, text: Message }[] = [
  { title: 'Crée une salle', text: 'Choisis tes jeux, la langue et l’ambiance.' },
  { title: 'Partage le code', text: 'Tes amis entrent avec le code ou le lien, sans compte.' },
  { title: 'Laissez-vous guider', text: 'Un bandeau indique à chacun quoi faire, à chaque étape.' },
]

export function HomePage({ activeRoomName, error, publicRooms, onCreate, onJoin, onJoinPublicRoom, onReturnToRoom, onShowRules }: HomePageProps) {
  return (
    <>
      <Hero activeRoomName={activeRoomName} onCreate={() => onCreate()} onJoin={onJoin} onReturnToRoom={onReturnToRoom} />

      {error && <p className="room-message" role="alert">{error}</p>}

      <HomeShortcuts items={[
        ...(activeRoomName === null ? [{ id: 'comment', label: t('Comment ça marche') }] : []),
        ...(publicRooms.length > 0 ? [{ id: 'parties', label: t('Parties ouvertes'), count: publicRooms.length }] : []),
        { id: 'games', label: t('Les jeux') },
        ...(activeRoomName === null ? [{ id: 'modes', label: t('Sur place ou à distance') }] : []),
      ]} />

      {activeRoomName === null && (
        <section className="how-section home-anchor" id="comment" aria-labelledby="how-title">
          <h2 id="how-title">{t('Comment ça marche')}</h2>
          <ol>
            {howItWorks.map((step) => (
              <li key={step.title}>
                <h3>{t(step.title)}</h3>
                <p>{t(step.text)}</p>
              </li>
            ))}
          </ol>
        </section>
      )}

      {/* Affichée seulement s'il y a au moins une partie ouverte : une section vide n'aide personne. */}
      {publicRooms.length > 0 && (
        <section className="public-section home-anchor" id="parties" aria-labelledby="public-title">
          <h2 id="public-title">{t('Parties publiques ouvertes')}</h2>
          <div className="public-room-list">
            {publicRooms.map((room) => (
              <article className="public-room-card" key={room.id}>
                <div className="empty-icon"><UsersRound size={22} /></div>
                <div className="public-room-info">
                  <h3>{room.name}</h3>
                  <p>{t('Avec {host} · {count}/{max} joueurs', { host: room.host_nickname, count: room.member_count, max: room.max_players })}</p>
                  {room.status !== 'waiting' && <p className="public-room-running">{t('Partie en cours : tu joueras dès la manche suivante.')}</p>}
                  <RoomBadges room={room} />
                </div>
                <button
                  className="join-public-button"
                  type="button"
                  disabled={activeRoomName !== null || room.member_count >= room.max_players}
                  onClick={() => onJoinPublicRoom(room)}
                >
                  {room.member_count >= room.max_players ? t('Complète') : t('Rejoindre')}
                </button>
              </article>
            ))}
          </div>
        </section>
      )}

      <section className="games-section home-anchor" id="games" aria-labelledby="games-title">
        <h2 id="games-title">{t('Des jeux pour ta soirée')}</h2>
        <div className="games-grid">
          {gameCatalog.map((game) => (
            <button className="game-card" key={game.id} type="button" onClick={() => onShowRules(game.id)} aria-label={t('Découvrir {name}', { name: t(game.title) })}>
              <div className="game-illustration">
                <img
                  src={game.image}
                  alt=""
                  width="512"
                  height="512"
                  loading="lazy"
                  decoding="async"
                />
              </div>
              <div className="game-meta">
                <span>{t(game.category)}</span>
                <h3>{t(game.title)}</h3>
                <p className="game-facts">
                  <span><UsersRound size={14} aria-hidden="true" /> {t(game.players)}</span>
                  {game.duration && <span><Clock size={14} aria-hidden="true" /> {t(game.duration)}</span>}
                </p>
                <p>{t(game.tagline)}</p>
              </div>
            </button>
          ))}
        </div>
      </section>

      {activeRoomName === null && (
        <section className="modes-section home-anchor" id="modes" aria-labelledby="modes-title">
          <h2 id="modes-title">{t('Ensemble, où que vous soyez')}</h2>
          <div className="modes-grid">
            <article className="mode-panel is-together">
              <div>
                <h3>{t('Dans la même pièce')}</h3>
                <p>{t('Défis à voix haute, mimes et duels entre voisins. Chacun garde son téléphone en main.')}</p>
                <button type="button" onClick={() => onCreate('in_person')}>{t('Jouer sur place')} <ArrowRight size={17} /></button>
              </div>
              <img src={togetherImage} alt="" width="768" height="768" loading="lazy" decoding="async" />
            </article>
            <article className="mode-panel is-remote">
              <div>
                <h3>{t('Chacun chez soi')}</h3>
                <p>{t('Questions et défis à relever par écrit : il suffit d’un téléphone et d’une connexion.')}</p>
                <button type="button" onClick={() => onCreate('online')}>{t('Jouer à distance')} <ArrowRight size={17} /></button>
              </div>
              <img src={remoteImage} alt="" width="768" height="768" loading="lazy" decoding="async" />
            </article>
          </div>
          <p className="modes-note">{t('Entre adultes ? Une version 18+ plus osée se choisit à la création de la salle.')}</p>
        </section>
      )}

    </>
  )
}
