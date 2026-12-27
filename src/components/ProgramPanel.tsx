import { useState } from 'react'
import { ArrowDown, ArrowUp, History, Plus, RotateCcw, Settings2, X } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import { addProgramGame, cancelGame, reorderProgram, replayGame, type GameSnapshot } from '../services/supabase/games'
import type { GameSessionGameRow } from '../services/supabase/database.types'
import { gameCatalog } from '../data/gameCatalog'
import { getForegroundGame } from '../data/gameOptions'
import { readText } from './games/gameProps'
import { KillerResults } from './games/KillerPanel'
import type { RunAction } from './games/gameProps'
import { GameSetup } from './GameSetup'
import { t, type Message } from '../i18n'

type ProgramPanelProps = {
  room: RoomSnapshot
  snapshot: GameSnapshot
  isAction: boolean
  onAction: RunAction
}

const historyLabels: Record<string, Message> = {
  completed: 'Terminé',
  skipped: 'Interrompu',
  cancelled: 'Abandonné',
}

function GameName({ gameId }: { gameId: string }) {
  const definition = gameCatalog.find((game) => game.id === gameId)
  return (
    <>
      {definition && <img src={definition.image} alt="" width="512" height="512" decoding="async" />}
      <strong>{definition ? t(definition.title) : gameId}</strong>
    </>
  )
}

/** Programme de la soirée : à suivre, ajout, rejeu et historique. L'hôte seul le modifie. */
export function ProgramPanel({ room, snapshot, isAction, onAction }: ProgramPanelProps) {
  const isHost = room.room.host_id === room.currentUserId
  const sessionId = snapshot.session.id
  const hasActiveGame = getForegroundGame(snapshot.games) !== null
  const hasActiveKiller = snapshot.games.some((game) => game.status === 'active' && game.game_id === 'killer')
  // Un Killer de soirée peut démarrer pendant un autre jeu.
  const canStart = (game: GameSessionGameRow) => game.game_id === 'killer' ? !hasActiveKiller : !hasActiveGame
  const [openRecap, setOpenRecap] = useState<string | null>(null)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [isAdding, setIsAdding] = useState(false)

  const pending = snapshot.games.filter((game) => game.status === 'pending')
  // Un jeu retiré avant d'avoir commencé ne fait pas partie de l'historique.
  const history = snapshot.games
    .filter((game) => game.status !== 'pending' && game.status !== 'active' && game.started_at)
    .sort((a, b) => (b.finished_at ?? '').localeCompare(a.finished_at ?? ''))
  const playCounts = new Map<string, number>()
  for (const game of history) playCounts.set(game.game_id, (playCounts.get(game.game_id) ?? 0) + 1)
  const roundsPlayed = (game: GameSessionGameRow) => snapshot.rounds
    .filter((round) => round.session_game_id === game.id && round.status === 'revealed').length
  const selected = pending.find((game) => game.id === selectedId) ?? null

  function move(index: number, offset: number) {
    const order = pending.map((game) => game.id)
    const [item] = order.splice(index, 1)
    order.splice(index + offset, 0, item)
    onAction(() => reorderProgram(sessionId, order))
  }

  return (
    <div className="program">
      <section className="program-section" aria-labelledby="program-next">
        <h3 id="program-next">{isHost && pending.some(canStart) ? t('Choisis le prochain jeu') : t('À suivre')}</h3>
        {pending.length === 0 && <p className="program-empty">{isHost ? t('Le programme est vide. Ajoute un jeu ou rejoues-en un.') : t('Aucun jeu prévu pour l’instant.')}</p>}
        <ol className="program-list">
          {pending.map((game, index) => (
            <li key={game.id} className={game.id === selectedId ? 'is-selected' : undefined}>
              <div className="program-item">
                {isHost && canStart(game)
                  ? (
                    <button type="button" className="program-pick" aria-expanded={game.id === selectedId} onClick={() => setSelectedId(game.id === selectedId ? null : game.id)}>
                      <GameName gameId={game.game_id} />
                      <Settings2 size={16} aria-hidden="true" />
                    </button>
                  )
                  : <span className="program-pick"><GameName gameId={game.game_id} /></span>}
                {isHost && (
                  <span className="program-tools">
                    <button type="button" className="icon-button" aria-label={t('Monter')} disabled={isAction || index === 0} onClick={() => move(index, -1)}><ArrowUp size={16} /></button>
                    <button type="button" className="icon-button" aria-label={t('Descendre')} disabled={isAction || index === pending.length - 1} onClick={() => move(index, 1)}><ArrowDown size={16} /></button>
                    <button type="button" className="icon-button" aria-label={t('Retirer du programme')} disabled={isAction} onClick={() => onAction(() => cancelGame(game.id))}><X size={16} /></button>
                  </span>
                )}
              </div>
              {selected?.id === game.id && (
                <GameSetup key={game.id} game={game} memberCount={room.members.length} isAdult={room.room.is_adult} isOnline={room.room.play_mode === 'online'} hasActiveGame={hasActiveGame} isAction={isAction} onAction={onAction} />
              )}
            </li>
          ))}
        </ol>

        {isHost && (
          <>
            <button type="button" className="leave-button program-add" aria-expanded={isAdding} onClick={() => setIsAdding(!isAdding)}>
              <Plus size={16} aria-hidden="true" /> {t('Ajouter un jeu')}
            </button>
            {isAdding && (
              <div className="game-choice-list program-catalog">
                {gameCatalog.map((game) => (
                  <button type="button" key={game.id} disabled={isAction} onClick={() => onAction(() => addProgramGame(sessionId, game.id))}>
                    <img src={game.thumb} alt="" width="128" height="128" loading="lazy" decoding="async" />
                    <span>
                      {t(game.title)}
                      {playCounts.has(game.id) && <small>{t('Joué {count} fois', { count: playCounts.get(game.id) ?? 0 })}</small>}
                    </span>
                  </button>
                ))}
              </div>
            )}
          </>
        )}
      </section>

      {history.length > 0 && (
        <section className="program-section" aria-labelledby="program-history">
          <h3 id="program-history"><History size={18} aria-hidden="true" /> {t('Déjà joués')}</h3>
          <ul className="program-list is-history">
            {history.map((game) => (
              <li key={game.id}>
                <div className="program-item">
                  <span className="program-pick">
                    <GameName gameId={game.game_id} />
                    <small>{t(historyLabels[game.status] ?? 'Terminé')} · {game.game_id === 'killer'
                      ? readText(game.state, 'winner')
                        ? t('Gagné par {name}', { name: room.members.find((member) => member.id === readText(game.state, 'winner'))?.nickname ?? t('Un ancien joueur') })
                        : t('Sans gagnant')
                      : t('{count} manche(s) révélée(s)', { count: roundsPlayed(game) })}</small>
                  </span>
                  {game.game_id === 'killer' && (
                    <button type="button" className="leave-button" aria-expanded={openRecap === game.id} onClick={() => setOpenRecap(openRecap === game.id ? null : game.id)}>{t('Récit')}</button>
                  )}
                  {isHost && (
                    <button type="button" className="leave-button" disabled={isAction} onClick={() => onAction(() => replayGame(game.id))}>
                      <RotateCcw size={15} aria-hidden="true" /> {t('Rejouer')}
                    </button>
                  )}
                </div>
                {openRecap === game.id && <KillerResults game={game} members={room.members} />}
              </li>
            ))}
          </ul>
        </section>
      )}
    </div>
  )
}
