import type { Json } from '../services/supabase/database.types'

type Prompt = { text: string, category?: string }

const neverHaveIEver: Prompt[] = [
  { text: 'Je suis déjà parti en voyage sans prévenir mes parents.' },
  { text: 'J’ai déjà chanté devant un public.' },
  { text: 'J’ai déjà envoyé un message à la mauvaise personne.' },
  { text: 'J’ai déjà fait semblant de connaître une chanson.' },
  { text: 'Je me suis déjà endormi au cinéma.' },
  { text: 'J’ai déjà mangé un dessert en cachette.' },
  { text: 'J’ai déjà oublié un anniversaire important.' },
  { text: 'J’ai déjà ri au pire moment possible.' },
]

const mostLikely: Prompt[] = [
  { text: 'Qui oublierait son téléphone pendant les vacances ?', category: 'Voyage' },
  { text: 'Qui serait capable de parler à tous les inconnus de la soirée ?', category: 'Social' },
  { text: 'Qui arriverait en retard à sa propre fête ?', category: 'Fun' },
  { text: 'Qui adopterait dix chats d’un coup ?', category: 'Fun' },
  { text: 'Qui survivrait le plus longtemps sur une île déserte ?', category: 'Aventure' },
  { text: 'Qui deviendrait célèbre par accident ?', category: 'Social' },
  { text: 'Qui pleurerait devant un dessin animé ?', category: 'Émotion' },
  { text: 'Qui se perdrait même avec un GPS ?', category: 'Voyage' },
]

const wordGuess: Prompt[] = [
  { text: 'Téléphone', category: 'Objet' },
  { text: 'Poubelle', category: 'Objet' },
  { text: 'Chocolat', category: 'Nourriture' },
  { text: 'Parapluie', category: 'Objet' },
  { text: 'Girafe', category: 'Animal' },
  { text: 'Pyjama', category: 'Vêtement' },
  { text: 'Pastèque', category: 'Nourriture' },
  { text: 'Astronaute', category: 'Métier' },
]

const bestFriendsQuiz: Prompt[] = [
  { text: 'Quel est ton dessert préféré ?', category: 'Goûts' },
  { text: 'Quelle série regarderais-tu en boucle ?', category: 'Loisirs' },
  { text: 'Quelle petite habitude les autres remarquent chez toi ?', category: 'Habitudes' },
  { text: 'Quelle serait ta destination de rêve ?', category: 'Voyage' },
  { text: 'Que fais-tu en premier le matin ?', category: 'Habitudes' },
  { text: 'Quel animal aimerais-tu être ?', category: 'Imagination' },
  { text: 'Quel plat refuses-tu de manger ?', category: 'Goûts' },
  { text: 'Quelle chanson chantes-tu sous la douche ?', category: 'Loisirs' },
]

const truths: Prompt[] = [
  { text: 'Quelle est ta plus grande peur amusante ?' },
  { text: 'Quel est ton souvenir de vacances le plus drôle ?' },
  { text: 'Quelle est la dernière chose qui t’a fait rire aux larmes ?' },
  { text: 'Quel talent inutile possèdes-tu ?' },
  { text: 'Quelle mode as-tu suivie et regrettée ?' },
  { text: 'Quel est le pire cadeau que tu aies reçu ?' },
]

const dares: Prompt[] = [
  { text: 'Imite ton personnage préféré pendant trente secondes.' },
  { text: 'Fais découvrir un son étrange avec ta bouche.' },
  { text: 'Parle comme un présentateur télé jusqu’à la prochaine manche.' },
  { text: 'Danse sans musique pendant vingt secondes.' },
  { text: 'Invente un slogan pour l’objet le plus proche de toi.' },
  { text: 'Raconte ta journée façon bande-annonce de film.' },
]

const wheelOptions = [
  { text: 'Action : fais une imitation amusante.', category: 'Action' },
  { text: 'Vérité : partage un souvenir drôle.', category: 'Vérité' },
  { text: 'Question : quel super-pouvoir choisirais-tu ?', category: 'Question' },
  { text: 'Action : tiens en équilibre sur un pied pendant trente secondes.', category: 'Action' },
  { text: 'Vérité : quel est ton plaisir coupable ?', category: 'Vérité' },
  { text: 'Question : quel objet emporterais-tu sur la Lune ?', category: 'Question' },
  { text: 'Action : fais un compliment à chaque joueur.', category: 'Action' },
  { text: 'Chance : passe ton tour et désigne quelqu’un.', category: 'Chance' },
]

const promptsByGame: Record<string, Prompt[]> = {
  'never-have-i-ever': neverHaveIEver,
  'most-likely': mostLikely,
  'word-guess': wordGuess,
  'best-friends-quiz': bestFriendsQuiz,
}

/** Mélange stable : même ordre pour une même partie, donc aucune répétition entre manches. */
function shuffled(prompts: Prompt[], seed: string): Prompt[] {
  let state = 0
  for (const character of seed) state = (Math.imul(state, 31) + character.charCodeAt(0)) >>> 0

  const result = [...prompts]
  for (let index = result.length - 1; index > 0; index -= 1) {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0
    const target = Math.floor((state / 2 ** 32) * (index + 1))
    ;[result[index], result[target]] = [result[target], result[index]]
  }
  return result
}

function pick(prompts: Prompt[], seed: string, roundNumber: number): Prompt {
  return shuffled(prompts, seed)[(roundNumber - 1) % prompts.length]
}

/** `roundData` est visible par toute la salle ; `secretData` par le seul joueur désigné. */
export function getRoundContent(
  gameId: string,
  seed: string,
  roundNumber: number,
): { roundData: Json, secretData: Json } {
  if (gameId === 'lucky-wheel') return { roundData: { options: wheelOptions }, secretData: {} }
  if (gameId === 'truth-or-dare') {
    return {
      roundData: {
        truth: pick(truths, seed, roundNumber).text,
        dare: pick(dares, seed, roundNumber).text,
      },
      secretData: {},
    }
  }

  const prompts = promptsByGame[gameId]
  if (!prompts) return { roundData: {}, secretData: {} }
  const { text, category = null } = pick(prompts, seed, roundNumber)
  return gameId === 'word-guess'
    ? { roundData: { category }, secretData: { word: text } }
    : { roundData: { prompt: text, category }, secretData: {} }
}
