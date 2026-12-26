import { t, type Language, type Message } from '../i18n'
import type { GameSessionGameRow } from '../services/supabase/database.types'
import { readText } from '../components/games/gameProps'

export type Option = { id: string, label: Message }

export const playModes: Option[] = [
  { id: 'online', label: 'À distance' },
  { id: 'in_person', label: 'En présentiel' },
]

export const wheelCategories: Option[] = [
  { id: 'action', label: 'Action' },
  { id: 'truth', label: 'Vérité' },
  { id: 'imitation', label: 'Imitation' },
  { id: 'question', label: 'Question' },
  { id: 'group', label: 'Défi collectif' },
  { id: 'duel', label: 'Duel' },
]

export const contentLevels: Option[] = [
  { id: 'easy', label: 'Léger' },
  { id: 'medium', label: 'Amusant' },
  { id: 'hard', label: 'Plus osé' },
]

/** Mêmes niveaux, nommés autrement dans une salle 18+. */
export const adultLevels: Option[] = [
  { id: 'easy', label: 'Piquant' },
  { id: 'medium', label: 'Osé' },
  { id: 'hard', label: 'Sans filtre' },
]

export const roomLanguages: { id: Language, label: string }[] = [
  { id: 'fr', label: 'Français' },
  { id: 'en', label: 'English' },
]

export const musicSources: Option[] = [
  { id: 'cameroon', label: 'Cameroun' },
  { id: 'africa', label: 'Afrique' },
  { id: 'world', label: 'Monde' },
  { id: 'melody', label: 'Mélodies à écouter' },
]

export const truthOrDareChoices: Option[] = [
  { id: 'truth', label: 'Vérité' },
  { id: 'dare', label: 'Action' },
]

/** Types de contenu que les joueurs peuvent ajouter. Les jeux à secret en sont exclus. */
export const customContentTypes: Record<string, Option[]> = {
  'never-have-i-ever': [{ id: 'prompt', label: 'Affirmation' }],
  'most-likely': [{ id: 'prompt', label: 'Question' }],
  'best-friends-quiz': [{ id: 'prompt', label: 'Question' }],
  'truth-or-dare': truthOrDareChoices,
  'lucky-wheel': wheelCategories,
}

export type PhotoIdea = { emoji: string, answer: Message }

export const photoLibrary: PhotoIdea[] = [
  { emoji: '🦒', answer: 'Une girafe' },
  { emoji: '🍕', answer: 'Une pizza' },
  { emoji: '🚲', answer: 'Un vélo' },
  { emoji: '🎸', answer: 'Une guitare' },
  { emoji: '🐙', answer: 'Une pieuvre' },
  { emoji: '🍍', answer: 'Un ananas' },
  { emoji: '⛵', answer: 'Un voilier' },
  { emoji: '🎈', answer: 'Un ballon' },
  { emoji: '🦋', answer: 'Un papillon' },
  { emoji: '🚀', answer: 'Une fusée' },
  { emoji: '🍄', answer: 'Un champignon' },
  { emoji: '🕰️', answer: 'Une horloge' },
]

/** Rébus non explicites de la version adulte, avec leur niveau. */
export const adultPhotoLibrary: (PhotoIdea & { level: string })[] = [
  { emoji: '📱🌙💔', answer: 'Le texto à l’ex', level: 'easy' },
  { emoji: '👀🔑📱', answer: 'La fouille du téléphone', level: 'easy' },
  { emoji: '🧊🚿', answer: 'La douche froide', level: 'easy' },
  { emoji: '🍷🕯️🍝', answer: 'Le dîner aux chandelles', level: 'easy' },
  { emoji: '👻💬', answer: 'Le ghosting', level: 'easy' },
  { emoji: '⚡❤️', answer: 'Le coup de foudre', level: 'easy' },
  { emoji: '🥀⏰', answer: 'Le lapin posé', level: 'easy' },
  { emoji: '💍🏃', answer: 'La fuite avant le mariage', level: 'easy' },
  { emoji: '💌🤫', answer: 'L’admirateur secret', level: 'easy' },
  { emoji: '🚪🧳💔', answer: 'La rupture', level: 'easy' },
  { emoji: '😈👼', answer: 'La tentation', level: 'easy' },
  { emoji: '🕵️❤️', answer: 'L’enquête du jaloux', level: 'easy' },
  { emoji: '🌹🍫📅', answer: 'La Saint-Valentin', level: 'easy' },
  { emoji: '👵👴💋', answer: 'Les amoureux de toujours', level: 'easy' },
  { emoji: '📸🔥', answer: 'La photo de profil parfaite', level: 'easy' },
  { emoji: '🎣💬', answer: 'La drague en ligne', level: 'easy' },
  { emoji: '💔🎻', answer: 'La chanson triste après la rupture', level: 'easy' },
  { emoji: '👠🚪🌅', answer: 'Le départ discret du matin', level: 'medium' },
  { emoji: '🍓🍫🥂', answer: 'Le dessert aphrodisiaque', level: 'medium' },
  { emoji: '🌊🌙👙', answer: 'Le bain de minuit', level: 'medium' },
  { emoji: '🔒🗄️🤫', answer: 'Le tiroir secret', level: 'medium' },
  { emoji: '🧴🤲', answer: 'L’huile de massage', level: 'medium' },
  { emoji: '💋🧣', answer: 'Le suçon caché', level: 'medium' },
  { emoji: '🎲🧥', answer: 'Le poker déshabillé', level: 'medium' },
  { emoji: '🏨🕐', answer: 'L’hôtel de l’après-midi', level: 'medium' },
  { emoji: '💃🪩', answer: 'La danse collé-serré', level: 'medium' },
  { emoji: '👮❤️', answer: 'Le fantasme de l’uniforme', level: 'medium' },
  { emoji: '🧑‍🏫🍎', answer: 'Le béguin pour le professeur du cours du soir', level: 'medium' },
  { emoji: '🛁🫧🕯️', answer: 'Le bain à deux', level: 'medium' },
  { emoji: '📱🔥🌙', answer: 'Le sexto', level: 'medium' },
  { emoji: '🧑‍💼☕👀', answer: 'Le flirt au bureau', level: 'medium' },
  { emoji: '🍸👋🏠', answer: 'Le dernier verre', level: 'medium' },
  { emoji: '👗⬇️', answer: 'La robe qui tombe', level: 'medium' },
  { emoji: '🎭🛏️', answer: 'Le jeu de rôle', level: 'hard' },
  { emoji: '🛏️👤👤👤', answer: 'Le plan à trois', level: 'hard' },
  { emoji: '🔗🖤', answer: 'Les menottes', level: 'hard' },
  { emoji: '🛏️📢🏘️', answer: 'Les voisins réveillés', level: 'hard' },
  { emoji: '🚗🌫️', answer: 'Les vitres embuées', level: 'hard' },
  { emoji: '🔑🥣🏠', answer: 'La soirée échangiste', level: 'hard' },
  { emoji: '🔋🤫🛏️', answer: 'Le sextoy', level: 'hard' },
  { emoji: '🙈🧣🛏️', answer: 'Les yeux bandés', level: 'hard' },
  { emoji: '🎬🔞', answer: 'Le film X', level: 'hard' },
  { emoji: '🛏️💥🪛', answer: 'Le lit cassé', level: 'hard' },
  { emoji: '🏆🎭🛏️', answer: 'L’orgasme simulé', level: 'hard' },
  { emoji: '🪢🛏️', answer: 'Le bondage', level: 'hard' },
  { emoji: '⏱️😳', answer: 'L’éjaculation précoce', level: 'hard' },
  { emoji: '🚿👥', answer: 'La douche à deux', level: 'hard' },
  { emoji: '🌭📖', answer: 'Le Kamasutra', level: 'hard' },
  { emoji: '✈️🚽👥', answer: 'Le septième ciel en avion', level: 'hard' },
  { emoji: '🪞🛏️', answer: 'Le miroir au plafond', level: 'hard' },
]

export function getLabel(options: Option[], id: string | null): string | null {
  const option = options.find((item) => item.id === id)
  return option ? t(option.label) : null
}

/**
 * Limites de chaque jeu, comme dans `game_catalog` côté serveur, qui les vérifie.
 * `rotates` : un joueur est désigné à chaque manche, chacun son tour.
 */
export const gameLimits: Record<string, { maxRounds: number, rotates: boolean }> = {
  'photo-mystery': { maxRounds: 30, rotates: true },
  'lucky-wheel': { maxRounds: 60, rotates: true },
  'never-have-i-ever': { maxRounds: 30, rotates: false },
  'word-guess': { maxRounds: 30, rotates: true },
  'best-friends-quiz': { maxRounds: 30, rotates: true },
  'music-quiz': { maxRounds: 30, rotates: false },
  'most-likely': { maxRounds: 30, rotates: false },
  'truth-or-dare': { maxRounds: 60, rotates: true },
  impostor: { maxRounds: 30, rotates: false },
  killer: { maxRounds: 1, rotates: false },
  'two-truths-one-lie': { maxRounds: 60, rotates: true },
  werewolf: { maxRounds: 10, rotates: false },
  'dans-le-mille': { maxRounds: 30, rotates: false },
}

const roundSteps = [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30]

/** Choix du nombre de manches : les paliers, plus un ou deux tours de table pour les jeux à tour de rôle. */
export function getRoundChoices(gameId: string, memberCount: number): { value: number, label: string }[] {
  const limits = gameLimits[gameId] ?? { maxRounds: 5, rotates: false }
  const choices = new Map<number, string>()
  for (const step of roundSteps) if (step <= limits.maxRounds) choices.set(step, String(step))
  if (limits.rotates) {
    if (memberCount <= limits.maxRounds) choices.set(memberCount, t('{count} · un tour de table', { count: memberCount }))
    if (memberCount * 2 <= limits.maxRounds) choices.set(memberCount * 2, t('{count} · deux tours de table', { count: memberCount * 2 }))
  }
  return [...choices].sort(([a], [b]) => a - b).map(([value, label]) => ({ value, label }))
}

/** Killer de soirée : il tourne en arrière-plan pendant les autres jeux. */
export function isBackgroundGame(game: GameSessionGameRow): boolean {
  return game.game_id === 'killer' && readText(game.settings, 'mode') === 'evening'
}

/** Le jeu au premier plan : un seul à la fois, hors Killer de soirée. */
export function getForegroundGame(games: GameSessionGameRow[]): GameSessionGameRow | null {
  return games.find((game) => game.status === 'active' && !isBackgroundGame(game)) ?? null
}

/** Jeux où, sur place, on peut répondre à voix haute (l'hôte note qui a trouvé). */
export const foundAloudGames = ['photo-mystery', 'music-quiz', 'best-friends-quiz']
