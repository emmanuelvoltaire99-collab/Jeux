import { useState } from 'react'
import { adultLevels, contentLevels, getRoundChoices, musicSources, wheelCategories, type Option } from '../data/gameOptions'
import type { GameSessionGameRow } from '../services/supabase/database.types'
import { startGame } from '../services/supabase/games'
import { readField, readList, readNumber, type RunAction } from './games/gameProps'
import { t } from '../i18n'

type GameSetupProps = {
  game: GameSessionGameRow
  memberCount: number
  isAdult: boolean
  /** Salle « uniquement en ligne » : les indices d'Imposteur s'écrivent par défaut. */
  isOnline?: boolean
  /** Un jeu est déjà au premier plan : le Killer ne peut alors démarrer qu'en mode soirée. */
  hasActiveGame?: boolean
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
  options: (number | { value: number, label: string })[]
  unit?: string
  onChange: (value: number) => void
}) {
  return (
    <label className="round-count-control">{label}
      <select value={value} onChange={(event) => onChange(Number(event.target.value))}>
        {options.map((option) => typeof option === 'number'
          ? <option key={option} value={option}>{option}{unit}</option>
          : <option key={option.value} value={option.value}>{option.label}</option>)}
      </select>
    </label>
  )
}

/** Réglages d'un jeu du programme, puis lancement. Monté avec `key={game.id}`. */
export function GameSetup({ game: selected, memberCount, isAdult, isOnline = false, hasActiveGame = false, isAction, onAction }: GameSetupProps) {
  const [roundCount, setRoundCount] = useState(selected.round_count)
  // Un jeu rejoué reprend les réglages de la partie précédente.
  const previous = selected.settings
  const listOr = (key: string, fallback: string[]) => {
    const values = readList(previous, key)
    return values.length > 0 ? values : fallback
  }
  const numberOr = (key: string, fallback: number) => typeof readField(previous, key) === 'number' ? readNumber(previous, key) : fallback
  const [categories, setCategories] = useState(() => listOr('categories', wheelCategories.map((category) => category.id)))
  const [levels, setLevels] = useState(() => listOr('levels', isAdult ? ['easy', 'medium', 'hard'] : ['easy', 'medium']))
  const [sources, setSources] = useState(() => listOr('sources', ['cameroon', 'africa', 'world']))
  const [duration, setDuration] = useState(() => numberOr('duration', 60))
  const [maxPasses, setMaxPasses] = useState(() => numberOr('max_passes', 1))
  const [maxRespins, setMaxRespins] = useState(() => numberOr('max_respins', 1))
  const [maxReplacements, setMaxReplacements] = useState(() => numberOr('max_replacements', 1))
  const [impostors, setImpostors] = useState(() => numberOr('impostors', 1))
  const [clueRounds, setClueRounds] = useState(() => numberOr('clue_rounds', 1))
  const [clueMode, setClueMode] = useState(() => {
    const value = readField(previous, 'clue_mode')
    return value === 'spoken' || value === 'written' ? value : isOnline ? 'written' : 'spoken'
  })
  const [showCategory, setShowCategory] = useState(() => readField(previous, 'show_category') !== false)
  const [killerMode, setKillerMode] = useState(() => readField(previous, 'mode') === 'evening' ? 'evening' : 'game')
  const [missionChanges, setMissionChanges] = useState(() => numberOr('mission_changes', 1))
  const isKiller = selected.game_id === 'killer'
  const [wolves, setWolves] = useState(() => numberOr('wolves', 0))
  const [hasSeer, setHasSeer] = useState(() => readField(previous, 'seer') !== false)
  const [hasWitch, setHasWitch] = useState(() => readField(previous, 'witch') !== false)
  // Même règle que le serveur : au plus un loup pour trois joueurs.
  const maxWolves = Math.min(5, Math.max(1, Math.floor((memberCount - 1) / 3)))
  const mode = hasActiveGame ? 'evening' : killerMode
  // Même règle que le serveur : 1 imposteur jusqu'à 5 joueurs, 2 jusqu'à 9, puis 3.
  const maxImpostors = memberCount < 6 ? 1 : memberCount < 10 ? 2 : 3
  const roundChoices = getRoundChoices(selected.game_id, memberCount)
  if (!roundChoices.some((choice) => choice.value === roundCount)) {
    roundChoices.push({ value: roundCount, label: String(roundCount) })
    roundChoices.sort((a, b) => a.value - b.value)
  }

  const hasLevels = !isKiller && (isAdult || selected.game_id === 'never-have-i-ever')
  const isIncomplete = (selected.game_id === 'lucky-wheel' && categories.length === 0)
    || (selected.game_id === 'music-quiz' && sources.length === 0)
    || (hasLevels && levels.length === 0)

  // Le serveur ne retient que les réglages utiles au jeu choisi.
  const settings = { categories, levels, sources, duration, max_passes: maxPasses, max_respins: maxRespins, max_replacements: maxReplacements, impostors: Math.min(impostors, maxImpostors), clue_rounds: clueRounds, clue_mode: clueMode, show_category: showCategory, mode, mission_changes: missionChanges, wolves: Math.min(wolves, maxWolves), seer: hasSeer, witch: hasWitch }

  return (
    <>
        <div className="game-settings">
          {!isKiller && <NumberSelect label={t('Nombre de manches')} value={roundCount} options={roundChoices} onChange={setRoundCount} />}
          {isKiller && (
            <>
              <fieldset className="toggle-list">
                <legend>{t('Durée du Killer')}</legend>
                <label><input type="radio" name="killer-mode" checked={mode === 'game'} disabled={hasActiveGame} onChange={() => setKillerMode('game')} /> {t('Le temps d’un jeu')}</label>
                <label><input type="radio" name="killer-mode" checked={mode === 'evening'} onChange={() => setKillerMode('evening')} /> {t('Toute la soirée, pendant les autres jeux')}</label>
              </fieldset>
              <NumberSelect label={t('Changements de mission')} value={missionChanges} options={[0, 1, 2, 3]} onChange={setMissionChanges} />
              <p className="role-note">{t('Chacun reçoit en secret une cible et une mission. Missions sans contact physique ; on peut passer ou quitter sans pénalité.')}</p>
              {memberCount < 3 && <p className="role-note">{t('Il faut au moins 3 joueurs pour le Killer.')}</p>}
            </>
          )}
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
          {selected.game_id === 'impostor' && (
            <>
              <NumberSelect label={t('Imposteurs')} value={Math.min(impostors, maxImpostors)} options={[1, 2, 3].filter((count) => count <= maxImpostors)} onChange={setImpostors} />
              <NumberSelect label={t('Tours d’indices')} value={clueRounds} options={[1, 2, 3]} onChange={setClueRounds} />
              <label className="round-count-control">{t('Façon de donner les indices')}
                <select value={clueMode} onChange={(event) => setClueMode(event.target.value === 'written' ? 'written' : 'spoken')}>
                  <option value="spoken">{t('À voix haute (sur place)')}</option>
                  <option value="written">{t('Par écrit')}</option>
                </select>
              </label>
              <label className="setting-check"><input type="checkbox" checked={showCategory} onChange={(event) => setShowCategory(event.target.checked)} /> {t('Montrer la catégorie du mot à tous, imposteurs compris')}</label>
              {memberCount < 3 && <p className="role-note">{t('Il faut au moins 3 joueurs pour Imposteur.')}</p>}
            </>
          )}
          {selected.game_id === 'dans-le-mille' && (
            <p className="role-note">{memberCount < 4
              ? t('Il faut au moins 4 joueurs pour Dans le mille.')
              : t('Équipes et maîtres du jeu sont tirés au sort à chaque manche ; une manche dure jusqu’à la victoire d’une équipe.')}</p>
          )}
          {selected.game_id === 'werewolf' && (
            <>
              <p className="role-note">{t('Une manche est une partie complète, de la première nuit à la victoire d’un camp.')}</p>
              <NumberSelect label={t('Loups-garous')} value={Math.min(wolves, maxWolves)} options={[{ value: 0, label: t('Automatique') }, ...[1, 2, 3, 4, 5].filter((count) => count <= maxWolves).map((count) => ({ value: count, label: String(count) }))]} onChange={setWolves} />
              <label className="setting-check"><input type="checkbox" checked={hasSeer} onChange={(event) => setHasSeer(event.target.checked)} /> {t('Voyante')}</label>
              <label className="setting-check"><input type="checkbox" checked={hasWitch} onChange={(event) => setHasWitch(event.target.checked)} /> {t('Sorcière')}</label>
              {memberCount < 6 && <p className="role-note">{t('Il faut au moins 6 joueurs pour Le Loup.')}</p>}
            </>
          )}
          {selected.game_id === 'truth-or-dare' && <NumberSelect label={t('Remplacements par tour')} value={maxReplacements} options={[0, 1, 2, 3]} onChange={setMaxReplacements} />}
          <button className="start-button" type="button" disabled={isAction || isIncomplete} onClick={() => onAction(() => startGame(selected.id, isKiller ? 1 : roundCount, settings))}>{t('Lancer ce jeu')}</button>
        </div>
    </>
  )
}
