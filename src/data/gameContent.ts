export type GamePrompt = {
  text: string
  category?: string
  difficulty?: 'easy' | 'medium' | 'hard' | 'soft' | 'fun' | 'challenge'
}

export const builtInGameContent: Record<string, GamePrompt[]> = {
  'never-have-i-ever': [
    { text: 'Je suis déjà parti en voyage sans prévenir mes parents.', difficulty: 'soft' },
    { text: 'J’ai déjà chanté devant un public.', difficulty: 'soft' },
    { text: 'J’ai déjà envoyé un message à la mauvaise personne.', difficulty: 'fun' },
  ] as GamePrompt[],
  'most-likely': [
    { text: 'Qui oublierait son téléphone pendant les vacances ?', category: 'Voyage' },
    { text: 'Qui serait capable de parler à tous les inconnus de la soirée ?', category: 'Social' },
    { text: 'Qui arriverait en retard à sa propre fête ?', category: 'Fun' },
  ] as GamePrompt[],
  'word-guess': [
    { text: 'Téléphone', category: 'Objet' },
    { text: 'Poubelle', category: 'Objet' },
    { text: 'Chocolat', category: 'Nourriture' },
  ] as GamePrompt[],
  'truth-or-dare': [
    { text: 'Quelle est ta plus grande peur amusante ?', category: 'Vérité', difficulty: 'soft' },
    { text: 'Imite ton personnage préféré pendant trente secondes.', category: 'Action', difficulty: 'fun' },
    { text: 'Fais découvrir un son étrange avec ta bouche.', category: 'Action', difficulty: 'fun' },
  ] as GamePrompt[],
  'photo-mystery': [
    { text: 'Identifie l’objet ou le lieu photographié.', category: 'Photo' },
  ] as GamePrompt[],
  'best-friends-quiz': [
    { text: 'Quel est ton dessert préféré ?', category: 'Goûts' },
    { text: 'Quelle série regarderais-tu en boucle ?', category: 'Loisirs' },
    { text: 'Quelle petite habitude les autres remarquent chez toi ?', category: 'Habitudes' },
  ] as GamePrompt[],
  'lucky-wheel': [
    { text: 'Action : fais une imitation amusante.', category: 'Action' },
    { text: 'Vérité : partage un souvenir drôle.', category: 'Vérité' },
    { text: 'Question : quel super-pouvoir choisirais-tu ?', category: 'Question' },
  ] as GamePrompt[],
  'music-quiz': [
    { text: 'Extrait libre ou licencié à ajouter.', category: 'Audio' },
  ] as GamePrompt[],
}

export function getPrompt(gameId: string, roundNumber: number): GamePrompt {
  const prompts = builtInGameContent[gameId] ?? [{ text: 'Prépare-toi pour cette manche.' }]
  return prompts[(roundNumber - 1) % prompts.length]
}
