import { useState } from 'react'
import { gameCatalog } from '../data/gameCatalog'
import { adultLevels, contentLevels, musicSources, wheelCategories, type Option } from '../data/gameOptions'
import type { GameSessionGameRow } from '../services/supabase/database.types'
import { startGame } from '../services/supabase/games'
import type { RunAction } from './games/gameProps'
import { t } from '../i18n'

type GameSetupProps = {
  games: GameSessionGameRow[]
  isAdult: boolean
  isAction: boolean
  onAction: RunAction
}

function ToggleList({ legend, options, selected, onChange }: {
  legend: string
  options: Option[]
  selected: string[]
  onChange: (selected: string[]) => void
}) {
  return (
    <fieldset className="toggle-list">
      <legend>{legend}</legend>
      {options.map((option) => (
        <label key={option.id}>
          <input
            type="checkbox"
            checked={selected.includes(option.id)}
            onChange={(event) => onChange(event.target.checked ? [...selected, option.id] : selected.filter((id) => id !== option.id))}
          />
          {t(option.label)}
        </label>
      ))}
    </fieldset>
  )
}

function NumberSelect({ label, value, options, unit = '', onChange }: {
  label: string
  value: number
  options: number[]
  unit?: string
  onChange: (value: number) => void
}) {
  return (
    <label className="round-count-control">{label}
      <select value={value} onChange={(event) => onChange(Number(event.target.value))}>
        {options.map((option) => <option key={option} value={option}>{option}{unit}</option>)}
      </select>
    </label>
  )
}

export function GameSetup({ games, isAdult, isAction, onAction }: GameSetupProps) {
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [roundCount, setRoundCount] = useState(3)
  const [categories, setCategories] = useState(wheelCategories.map((category) => category.id))
  const [levels, setLevels] = useState(isAdult ? ['easy', 'medium', 'hard'] : ['easy', 'medium'])
  const [sources, setSources] = useState(['cameroon', 'africa', 'world'])
  const [duration, setDuration] = useState(60)
  const [maxPasses, setMaxPasses] = useState(1)
  const [maxRespins, setMaxRespins] = useState(1)
  const [maxReplacements, setMaxReplacements] = useState(1)

  const selected = games.find((game) => game.id === selectedId) ?? null
  const hasLevels = isAdult || selected?.game_id === 'never-have-i-ever'
  const isIncomplete = (selected?.game_id === 'lucky-wheel' && categories.length === 0)
    || (selected?.game_id === 'music-quiz' && sources.length === 0)
    || (hasLevels && levels.length === 0)

  // Le serveur ne retient que les réglages utiles au jeu choisi.
  const settings = { categories, levels, sources, duration, max_passes: maxPasses, max_respins: maxRespins, max_replacements: maxReplacements }

  return (
    <>
      <div className="game-choice-list">
        {games.map((game) => {
          const definition = gameCatalog.find((item) => item.id === game.game_id)
          return <button
            type="button"
            key={game.id}
            aria-pressed={game.id === selectedId}
            onClick={() => {
              setSelectedId(game.id)
              setRoundCount(game.round_count)
            }}
          >
            {definition && <img src={definition.image} alt="" width="768" height="768" />}
            {definition ? t(definition.title) : game.game_id}
          </button>
        })}
      </div>

      {selected && (
        <div className="game-settings">
          <NumberSelect label={t('Nombre de manches')} value={roundCount} options={[1, 2, 3, 4, 5]} onChange={setRoundCount} />
          {selected.game_id === 'lucky-wheel' && (
            <>
              <NumberSelect label={t('Relances par joueur')} value={maxRespins} options={[0, 1, 2, 3]} onChange={setMaxRespins} />
              <ToggleList legend={t('Catégories de la roue')} options={wheelCategories} selected={categories} onChange={setCategories} />
            </>
          )}
          {hasLevels && <ToggleList legend={isAdult ? t('Niveaux 18+') : t('Niveaux de contenu')} options={isAdult ? adultLevels : contentLevels} selected={levels} onChange={setLevels} />}
          {selected.game_id === 'music-quiz' && (
            <>
              <ToggleList legend={t('Sélection musicale')} options={musicSources} selected={sources} onChange={setSources} />
              <NumberSelect label={t('Temps par chanson')} value={duration} options={[30, 60, 90, 120, 180]} unit={` ${t('secondes')}`} onChange={setDuration} />
              <p className="role-note">{t('Les chansons se devinent avec des indices, sans extrait. Seules les mélodies s’écoutent.')}</p>
            </>
          )}
          {selected.game_id === 'word-guess' && (
            <>
              <NumberSelect label={t('Temps par mot')} value={duration} options={[30, 60, 90, 120, 180]} unit={` ${t('secondes')}`} onChange={setDuration} />
              <NumberSelect label={t('Changements de mot')} value={maxPasses} options={[0, 1, 2, 3]} onChange={setMaxPasses} />
              <p className="role-note">{t('Cinq indices apparaissent au fil du temps, jusqu’à la moitié des lettres du mot.')}</p>
            </>
          )}
          {selected.game_id === 'truth-or-dare' && <NumberSelect label={t('Remplacements par tour')} value={maxReplacements} options={[0, 1, 2, 3]} onChange={setMaxReplacements} />}
          <button className="start-button" type="button" disabled={isAction || isIncomplete} onClick={() => onAction(() => startGame(selected.id, roundCount, settings))}>{t('Lancer ce jeu')}</button>
        </div>
      )}
    </>
  )
}
