import { useState, type FormEvent } from 'react'
import { Trash2 } from 'lucide-react'
import { gameCatalog } from '../data/gameCatalog'
import { contentLevels, customContentTypes, getLabel } from '../data/gameOptions'
import type { GameContentRow } from '../services/supabase/database.types'
import { addCustomContent, deleteCustomContent, listCustomContent } from '../services/supabase/games'
import type { RoomSnapshot } from '../services/supabase/rooms'
import { readText } from './games/gameProps'
import { t, translate } from '../i18n'

function getGameTitle(gameId: string): string {
  const game = gameCatalog.find((item) => item.id === gameId)
  return game ? t(game.title) : gameId
}

/** Questions et défis ajoutés par les joueurs, propres à la salle. */
export function CustomContent({ room, gameIds }: { room: RoomSnapshot, gameIds: string[] }) {
  const games = gameIds.filter((id) => id in customContentTypes)
  const roomId = room.room.id
  const isHost = room.room.host_id === room.currentUserId
  const currentMember = room.members.find((member) => member.user_id === room.currentUserId)

  const [items, setItems] = useState<GameContentRow[]>([])
  const [chosenGameId, setChosenGameId] = useState('')
  const [chosenType, setChosenType] = useState('')
  const [level, setLevel] = useState('easy')
  const [text, setText] = useState('')
  const [error, setError] = useState('')
  const [isBusy, setIsBusy] = useState(false)

  const gameId = games.includes(chosenGameId) ? chosenGameId : games[0]
  const types = customContentTypes[gameId] ?? []
  const type = types.some((item) => item.id === chosenType) ? chosenType : types[0]?.id

  async function reload() {
    setItems(await listCustomContent(roomId))
  }

  async function run(action?: () => Promise<void>) {
    setError('')
    setIsBusy(true)
    try {
      await action?.()
      await reload()
    } catch (caught: unknown) {
      setError((caught as { message?: string }).message ?? t('Une erreur est survenue.'))
    } finally {
      setIsBusy(false)
    }
  }

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    void run(async () => {
      await addCustomContent(roomId, { gameId, type, text, level: gameId === 'never-have-i-ever' ? level : null })
      setText('')
    })
  }

  if (games.length === 0) return null

  return (
    <details className="custom-content" onToggle={(event) => { if (event.currentTarget.open) void run() }}>
      <summary>{t('Ajouter vos propres questions et défis')}</summary>
      <form onSubmit={handleSubmit}>
        <label>{t('Jeu')}
          <select value={gameId} onChange={(event) => setChosenGameId(event.target.value)}>
            {games.map((id) => <option key={id} value={id}>{getGameTitle(id)}</option>)}
          </select>
        </label>
        {types.length > 1 && (
          <label>{t('Type')}
            <select value={type} onChange={(event) => setChosenType(event.target.value)}>
              {types.map((item) => <option key={item.id} value={item.id}>{t(item.label)}</option>)}
            </select>
          </label>
        )}
        {gameId === 'never-have-i-ever' && (
          <label>{t('Niveau')}
            <select value={level} onChange={(event) => setLevel(event.target.value)}>
              {contentLevels.map((item) => <option key={item.id} value={item.id}>{t(item.label)}</option>)}
            </select>
          </label>
        )}
        <label>{t('Texte')}
          <input value={text} onChange={(event) => setText(event.target.value)} minLength={5} maxLength={160} required placeholder={t('Ton idée')} autoComplete="off" />
        </label>
        <p className="role-note">{t('Rien de dangereux, d’humiliant, d’illégal ou d’intrusif. L’hôte peut retirer un contenu.')}</p>
        <button className="start-button" type="submit" disabled={isBusy}>{t('Ajouter')}</button>
      </form>
      {error && <p className="form-error" role="alert">{translate(error)}</p>}
      {items.length > 0 && (
        <ul>
          {items.map((item) => {
            const detail = getLabel(customContentTypes[item.game_id] ?? [], item.content_type)
            return (
              <li key={item.id}>
                <span><small>{getGameTitle(item.game_id)}{detail ? ` · ${detail}` : ''}</small>{readText(item.payload, 'text')}</span>
                {(isHost || item.created_by_member_id === currentMember?.id) && (
                  <button type="button" aria-label={t('Supprimer ce contenu')} disabled={isBusy} onClick={() => void run(() => deleteCustomContent(item.id))}><Trash2 size={16} /></button>
                )}
              </li>
            )
          })}
        </ul>
      )}
    </details>
  )
}
