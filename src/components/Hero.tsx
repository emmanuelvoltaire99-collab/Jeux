import { useState, type FormEvent } from 'react'
import { ArrowRight, Plus } from 'lucide-react'
import { gameCatalog } from '../data/gameCatalog'
import { normalizeJoinCode } from '../joinCode'
import { Moon, Star } from './Brand'
import { t } from '../i18n'

type HeroProps = {
  activeRoomName: string | null
  onCreate: () => void
  onJoin: (code: string) => void
  onReturnToRoom: () => void
}

const handIds = ['truth-or-dare', 'music-quiz', 'photo-mystery', 'lucky-wheel', 'most-likely']
const hand = handIds.flatMap((id) => gameCatalog.filter((game) => game.id === id))

export function Hero({ activeRoomName, onCreate, onJoin, onReturnToRoom }: HeroProps) {
  const [code, setCode] = useState('')

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    onJoin(code)
  }

  return (
    <section className="hero">
      <div className="hero-scene" aria-hidden="true">
        <div className="hero-stars"><Star /><Star /><Star /><Star /><Star /></div>
        <div className="hero-hand">
          <Moon className="hero-moon" />
          {hand.map((game) => (
            <img className="hero-card" key={game.id} src={game.image} alt="" width="512" height="512" decoding="async" fetchPriority="low" />
          ))}
        </div>
        <svg className="hero-hills" viewBox="0 0 1440 220" preserveAspectRatio="none">
          <path className="hill-far" d="M0 112C190 30 330 34 520 96S880 168 1080 84S1350 30 1440 62V220H0Z" />
          <path className="hill-near" d="M0 168C220 96 420 108 640 156S1060 196 1240 138S1400 112 1440 118V220H0Z" />
          <path className="hill-page" d="M0 196C260 158 520 176 760 200S1220 206 1440 172V221H0Z" />
        </svg>
      </div>

      <div className="hero-copy">
        <h1>{t('Jouez ensemble.')}<br /><em>{t('Riez ensemble.')}</em></h1>
        <p>{t('{count} jeux pour animer la soirée, dans la même pièce ou chacun chez soi. De 2 à 30 joueurs, directement sur vos téléphones.', { count: gameCatalog.length })}</p>
        {activeRoomName ? (
          <button className="primary-button" type="button" onClick={onReturnToRoom}><ArrowRight size={20} /> {t('Revenir dans « {room} »', { room: activeRoomName })}</button>
        ) : (
          <div className="hero-actions">
            <button className="primary-button" type="button" onClick={onCreate}><Plus size={20} /> {t('Créer une partie')}</button>
            <form className="hero-code" onSubmit={handleSubmit}>
              <input value={code} onChange={(event) => setCode(normalizeJoinCode(event.target.value))} aria-label={t('Code reçu')} placeholder={t('Code reçu')} autoComplete="off" autoCapitalize="characters" autoCorrect="off" spellCheck={false} />
              <button type="submit">{t('Rejoindre')} <ArrowRight size={17} /></button>
            </form>
          </div>
        )}
      </div>
    </section>
  )
}
