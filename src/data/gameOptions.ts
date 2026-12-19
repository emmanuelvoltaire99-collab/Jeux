export type Option = { id: string, label: string }

export const playModes: Option[] = [
  { id: 'in_person', label: 'Physique et en ligne' },
  { id: 'online', label: 'Uniquement en ligne' },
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

export const photoLibrary = [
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

export function getLabel(options: Option[], id: string | null): string | null {
  return options.find((option) => option.id === id)?.label ?? null
}
