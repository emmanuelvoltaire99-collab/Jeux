
import photoMysteryImage from '../assets/games/photo-mystere.webp'
import photoMysteryThumb from '../assets/games/thumbs/photo-mystere.webp'
import luckyWheelImage from '../assets/games/roue-surprises.webp'
import luckyWheelThumb from '../assets/games/thumbs/roue-surprises.webp'
import neverHaveIEverImage from '../assets/games/je-nai-jamais.webp'
import neverHaveIEverThumb from '../assets/games/thumbs/je-nai-jamais.webp'
import wordGuessImage from '../assets/games/devine-le-mot.webp'
import wordGuessThumb from '../assets/games/thumbs/devine-le-mot.webp'
import bestFriendsQuizImage from '../assets/games/connais-mieux.webp'
import bestFriendsQuizThumb from '../assets/games/thumbs/connais-mieux.webp'
import musicQuizImage from '../assets/games/devine-chanson.webp'
import musicQuizThumb from '../assets/games/thumbs/devine-chanson.webp'
import mostLikelyImage from '../assets/games/plus-susceptible.webp'
import mostLikelyThumb from '../assets/games/thumbs/plus-susceptible.webp'
import truthOrDareImage from '../assets/games/action-verite.webp'
import truthOrDareThumb from '../assets/games/thumbs/action-verite.webp'
import impostorImage from '../assets/games/imposteur.webp'
import impostorThumb from '../assets/games/thumbs/imposteur.webp'
import killerImage from '../assets/games/killer.webp'
import killerThumb from '../assets/games/thumbs/killer.webp'
import twoTruthsImage from '../assets/games/deux-verites.webp'
import twoTruthsThumb from '../assets/games/thumbs/deux-verites.webp'
import werewolfImage from '../assets/games/loup.webp'
import werewolfThumb from '../assets/games/thumbs/loup.webp'
import dansLeMilleImage from '../assets/games/dans-le-mille.webp'
import dansLeMilleThumb from '../assets/games/thumbs/dans-le-mille.webp'
import type { Message } from '../i18n'

export type GameDefinition = {
  id: string
  title: Message
  category: Message
  image: string
  /** Vignette 128 px pour les petites icônes (listes, programme, salle d'attente). */
  thumb: string
  /** Une phrase courte pour l'accueil. */
  tagline: Message
  description: Message
  objective: Message
  rules: Message[]
  howToPlay: Message[]
  mechanics: string[]
  players: Message
  /** Durée indicative d'une partie (ex. « 10 à 20 min »). `null` tant qu'elle n'est pas renseignée : rien ne s'affiche. */
  duration: Message | null
}

export const gameCatalog: GameDefinition[] = [
  {
    id: 'photo-mystery',
    title: 'Photo Mystère',
    category: 'Devine',
    image: photoMysteryImage,
    thumb: photoMysteryThumb,
    tagline: 'Une image se dévoile peu à peu. Qui la reconnaîtra ?',
    description: 'Une image, plusieurs hypothèses et un mystère à résoudre. Saurez-vous découvrir ce qui se cache derrière la photo ?',
    objective: 'Identifier correctement le sujet de la photo présentée.',
    rules: [
      'Un joueur présente une photo aux autres participants.',
      'La photo est progressivement dévoilée.',
      'Le présentateur ne participe pas aux suppositions.',
      'Chaque participant peut modifier sa proposition avant la clôture.',
      'La réponse est révélée à la fin de la manche.',
    ],
    howToPlay: [
      'Le présentateur choisit ou importe une photo.',
      'Les autres joueurs observent la partie visible.',
      'Ils soumettent leurs propositions.',
      'L’hôte ou le présentateur dévoile peu à peu la photo.',
      'L’hôte clôture la manche et révèle la photo.',
    ],
    mechanics: ['image', 'progressive-reveal', 'private-answers', 'hints'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'lucky-wheel',
    title: 'La Roue',
    category: 'Surprise',
    image: luckyWheelImage,
    thumb: luckyWheelThumb,
    tagline: 'Action, vérité, duel… la roue décide pour vous.',
    description: 'Laissez le hasard décider ! Action, vérité, imitation, duel… découvrez ce que la roue réserve au joueur désigné.',
    objective: 'Participer au défi déterminé par la roue.',
    rules: [
      'Un joueur est désigné pour faire tourner la roue.',
      'Le résultat est déterminé aléatoirement.',
      'Le joueur réalise le défi ou répond à la question.',
      'L’hôte choisit les catégories et le nombre de relances.',
      'Un duel désigne au hasard un adversaire.',
      'Un défi peut être passé lorsque les règles l’autorisent.',
    ],
    howToPlay: [
      'L’hôte configure les catégories disponibles.',
      'Le joueur désigné lance la roue.',
      'Le résultat apparaît à tous les participants.',
      'Le défi est affiché.',
      'Le joueur participe, relance la roue ou passe son tour.',
    ],
    mechanics: ['random-wheel', 'challenge-selection', 'pass-option'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'never-have-i-ever',
    title: 'Je n’ai jamais',
    category: 'Révèle',
    image: neverHaveIEverImage,
    thumb: neverHaveIEverThumb,
    tagline: 'Répondez en secret, découvrez tout en même temps.',
    description: 'Des affirmations inattendues révèlent les expériences et les anecdotes de votre groupe.',
    objective: 'Partager ses expériences à travers des affirmations.',
    rules: [
      'Une affirmation est présentée à tous.',
      'Chaque joueur répond secrètement.',
      'Les réponses sont révélées simultanément.',
      'Chaque joueur ne répond qu’une fois par manche.',
      'Les affirmations doivent respecter les limites de chacun.',
    ],
    howToPlay: [
      'Une affirmation apparaît sur les téléphones.',
      'Chaque participant choisit sa réponse.',
      'Les réponses sont verrouillées.',
      'L’hôte lance la révélation collective.',
      'Le groupe découvre les réponses.',
    ],
    mechanics: ['prompt', 'private-choice', 'simultaneous-reveal'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'word-guess',
    title: 'Devine le mot',
    category: 'Équipe',
    image: wordGuessImage,
    thumb: wordGuessThumb,
    tagline: 'Un mot secret, un présentateur et des indices.',
    description: 'Faites deviner un mot secret sans le prononcer. Votre imagination et votre sens de la description feront la différence.',
    objective: 'Faire découvrir le mot secret aux autres participants.',
    rules: [
      'Un joueur reçoit un mot secret.',
      'Il doit le décrire sans le prononcer.',
      'Il ne peut pas utiliser directement ses dérivés ou sa traduction.',
      'Les autres joueurs proposent leurs réponses.',
      'Des indices apparaissent avec le temps, jusqu’à la moitié des lettres.',
      'Le rôle de présentateur change au fil des manches.',
    ],
    howToPlay: [
      'Un joueur est désigné présentateur.',
      'Son téléphone affiche le mot secret.',
      'Il donne des indices à voix haute ou par écrit.',
      'Les autres soumettent leurs propositions.',
      'La réponse est révélée et le rôle tourne.',
    ],
    mechanics: ['secret-word', 'presenter-rotation', 'private-guesses'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'best-friends-quiz',
    title: 'Qui connaît mieux qui\u00a0?',
    category: 'Connaissance',
    image: bestFriendsQuizImage,
    thumb: bestFriendsQuizThumb,
    tagline: 'Devinez ce que répond vraiment un ami.',
    description: 'Vos amis connaissent-ils vraiment vos goûts, vos habitudes et vos petites manies ? C’est le moment de le découvrir.',
    objective: 'Deviner les réponses d’un autre participant.',
    rules: [
      'Un participant est choisi comme personne ciblée.',
      'Il répond secrètement à une question.',
      'Les autres joueurs proposent leur réponse.',
      'La personne ciblée confirme sa réponse.',
      'Elle ne participe pas aux suppositions de sa propre manche.',
    ],
    howToPlay: [
      'Le joueur ciblé est désigné.',
      'Une question apparaît sur les téléphones.',
      'Le joueur ciblé répond secrètement.',
      'Les autres joueurs soumettent leurs suppositions.',
      'Les réponses sont révélées.',
    ],
    mechanics: ['target-player', 'private-answer', 'private-guesses', 'reveal'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'music-quiz',
    title: 'Devine la chanson',
    category: 'Musique',
    image: musicQuizImage,
    thumb: musicQuizThumb,
    tagline: 'Des tubes du Cameroun, d’Afrique et du monde à deviner.',
    description: 'Des indices de plus en plus précis, et un tube camerounais, africain ou mondial à retrouver. Qui trouvera en premier ?',
    objective: 'Retrouver le titre d’une chanson avec le moins d’indices possible.',
    rules: [
      'L’hôte choisit la sélection : Cameroun, Afrique, Monde ou mélodies.',
      'Les indices se suivent : pays, année, artiste, puis lettres du titre.',
      'Les propositions restent privées et modifiables.',
      'Le nom de ceux qui ont trouvé s’affiche, jamais le titre.',
      'Les mélodies à écouter sont du domaine public.',
    ],
    howToPlay: [
      'Un premier indice apparaît sur tous les téléphones.',
      'Chacun propose un titre.',
      'De nouveaux indices arrivent avec le temps.',
      'À la fin du temps, les réponses sont verrouillées.',
      'L’hôte révèle la chanson, à écouter ensuite en ligne.',
    ],
    mechanics: ['progressive-hints', 'synchronized-audio', 'private-answers', 'reveal'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'most-likely',
    title: 'Le plus susceptible',
    category: 'Vote',
    image: mostLikelyImage,
    thumb: mostLikelyThumb,
    tagline: 'Votez en secret pour la personne idéale.',
    description: 'Qui serait capable de faire ceci dans votre groupe ? Votez et découvrez ce que vos amis pensent vraiment !',
    objective: 'Désigner le participant correspondant le mieux à une affirmation.',
    rules: [
      'Une affirmation est présentée.',
      'Chaque joueur vote secrètement pour un autre participant.',
      'Il est interdit de voter pour soi-même.',
      'Les votes sont révélés simultanément.',
      'Les égalités sont conservées.',
    ],
    howToPlay: [
      'Une affirmation apparaît.',
      'Chaque participant sélectionne un joueur.',
      'Les votes sont enregistrés secrètement.',
      'L’hôte clôture le vote.',
      'Le groupe découvre les résultats.',
    ],
    mechanics: ['prompt', 'secret-voting', 'no-self-vote', 'simultaneous-reveal'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'truth-or-dare',
    title: 'Action ou Vérité',
    category: 'Défi',
    image: truthOrDareImage,
    thumb: truthOrDareThumb,
    tagline: 'Une question ou un défi : à toi de choisir.',
    description: 'Une question à laquelle répondre ou un défi à relever : choisissez votre camp et préparez-vous à surprendre vos amis.',
    objective: 'Répondre honnêtement ou réaliser un défi.',
    rules: [
      'Un joueur est désigné à chaque manche.',
      'Il choisit entre Action et Vérité.',
      'Un contenu correspondant à son choix est proposé.',
      'Il peut passer selon les règles définies.',
      'Les défis dangereux, humiliants ou intrusifs sont exclus.',
    ],
    howToPlay: [
      'Un joueur est désigné.',
      'Il choisit Action ou Vérité.',
      'Une proposition lui est présentée.',
      'Il réalise le défi ou répond à la question.',
      'Le tour passe au joueur suivant.',
    ],
    mechanics: ['player-selection', 'choice', 'challenge', 'pass-option'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'impostor',
    title: 'Imposteur',
    category: 'Bluff',
    image: impostorImage,
    thumb: impostorThumb,
    tagline: 'Tout le monde a le mot… sauf l’imposteur.',
    description: 'Un mot secret pour tous, sauf pour un imposteur qui doit faire semblant. Trouvez qui bluffe avant qu’il ne devine le mot.',
    objective: 'Démasquer l’imposteur, ou, si c’est toi, passer inaperçu.',
    rules: [
      'Le serveur choisit un mot et un ou plusieurs imposteurs.',
      'Les joueurs voient le mot, les imposteurs ne voient que leur rôle.',
      'Chacun donne un indice à son tour, sans prononcer le mot.',
      'Le groupe discute puis vote en secret.',
      'Un imposteur démasqué peut encore gagner en devinant le mot.',
    ],
    howToPlay: [
      'Regarde ta carte en cachant ton écran.',
      'Donne un indice court quand c’est ton tour.',
      'Discutez : qui semble ne pas connaître le mot ?',
      'Votez en secret pour le suspect.',
      'La révélation montre le mot, les imposteurs et les votes.',
    ],
    mechanics: ['secret-roles', 'turn-order', 'secret-vote', 'last-chance'],
    players: '3 à 30 joueurs',
    duration: null,
  },
  {
    id: 'killer',
    title: 'Le Killer',
    category: 'Mission secrète',
    image: killerImage,
    thumb: killerThumb,
    tagline: 'Une cible, une mission, et personne ne doit se douter de rien.',
    description: 'Chacun reçoit en secret une cible et une mission amusante. Remplis la tienne sans te faire repérer, et méfie-toi de tout le monde.',
    objective: 'Être le dernier joueur encore en jeu.',
    rules: [
      'Chaque joueur reçoit en secret une cible et une mission.',
      'Accomplir sa mission élimine sa cible, si elle le confirme.',
      'Une cible peut contester : l’hôte tranche.',
      'Le gagnant d’une élimination reprend la cible et la mission de sa victime.',
      'Les missions se font sans contact physique ; on peut quitter sans pénalité.',
    ],
    howToPlay: [
      'Regarde ta mission en cachant ton écran.',
      'Accomplis-la discrètement auprès de ta cible.',
      'Appuie sur « Mission accomplie ! » : ta cible confirme ou conteste.',
      'Continue avec ta nouvelle cible.',
      'Le dernier joueur en jeu gagne. Le Killer peut durer toute la soirée.',
    ],
    mechanics: ['secret-roles', 'missions', 'confirmation', 'continuous'],
    players: '3 à 30 joueurs',
    duration: null,
  },
  {
    id: 'two-truths-one-lie',
    title: 'Deux vérités et un mensonge',
    category: 'Bluff',
    image: twoTruthsImage,
    thumb: twoTruthsThumb,
    tagline: 'Deux affirmations vraies, une fausse : saurez-vous laquelle ?',
    description: 'À tour de rôle, chacun raconte trois choses sur lui, dont une inventée. Les autres doivent débusquer le mensonge.',
    objective: 'Trouver le mensonge, ou bluffer assez bien pour tromper tout le monde.',
    rules: [
      'Un joueur est désigné à chaque manche.',
      'Il écrit deux vérités et un mensonge sur lui, puis indique le mensonge.',
      'Le serveur mélange les trois affirmations.',
      'Les autres votent en secret pour celle qu’ils croient fausse.',
      'Personne n’est obligé de dévoiler quelque chose d’intime : on peut passer son tour.',
    ],
    howToPlay: [
      'Le joueur désigné écrit ses trois affirmations (un thème est proposé).',
      'Il les lit à voix haute, sans se trahir.',
      'Chacun vote en secret pour le mensonge.',
      'La révélation montre le mensonge et les choix de chacun.',
      'Le tour passe au joueur suivant.',
    ],
    mechanics: ['player-selection', 'writing', 'secret-vote', 'pass-option'],
    players: '2 à 30 joueurs',
    duration: null,
  },
  {
    id: 'werewolf',
    title: 'Le Loup',
    category: 'Rôles secrets',
    image: werewolfImage,
    thumb: werewolfThumb,
    tagline: 'La nuit, les loups attaquent. Le jour, le village les démasque.',
    description: 'Loups-garous, voyante, sorcière et villageois : chacun reçoit un rôle secret. Débattez, bluffez et votez pour sauver le village.',
    objective: 'Village : éliminer tous les loups. Loups : devenir aussi nombreux que les villageois.',
    rules: [
      'Le serveur distribue les rôles en secret : personne ne les connaît tous.',
      'La nuit, les loups choisissent une victime ; la voyante découvre un rôle ; la sorcière peut sauver ou empoisonner, une fois chacune.',
      'Le jour, les morts de la nuit et leur rôle sont annoncés.',
      'Le village débat puis vote en secret pour éliminer un suspect.',
      'Les joueurs éliminés regardent la suite sans agir.',
    ],
    howToPlay: [
      'Regarde ton rôle en cachant ton écran.',
      'La nuit, agis en silence si ton rôle le permet.',
      'Le jour, écoute les annonces et débattez.',
      'Vote en secret pour éliminer un suspect.',
      'On recommence jusqu’à la victoire d’un camp.',
    ],
    mechanics: ['secret-roles', 'night-actions', 'secret-vote', 'auto-moderator'],
    players: '6 à 30 joueurs',
    duration: null,
  },
  {
    id: 'dans-le-mille',
    title: 'Dans le mille',
    category: 'Équipes',
    image: dansLeMilleImage,
    thumb: dansLeMilleThumb,
    tagline: 'Un mot, un nombre, et toute l’équipe vise juste.',
    description: 'Deux équipes, une grille de vingt images et deux maîtres du jeu qui savent tout. Un seul mot pour guider son équipe… sans tomber sur l’image piégée.',
    objective: 'Retrouver toutes les images de son équipe avant l’équipe adverse.',
    rules: [
      'Les joueurs sont répartis en deux équipes, Lavande et Rose, chacune avec un maître du jeu.',
      'Seuls les maîtres voient à quelle équipe appartient chaque image.',
      'À son tour, le maître donne un indice : un seul mot et un nombre d’images.',
      'Son équipe retourne les images une à une, jusqu’au nombre annoncé plus une.',
      'Une image neutre ou adverse termine le tour ; l’image Danger fait perdre aussitôt.',
      'La première équipe qui retrouve toutes ses images gagne.',
    ],
    howToPlay: [
      'Repère ton équipe et ton maître du jeu.',
      'Maître : choisis un mot qui relie plusieurs de tes images, et leur nombre.',
      'Équipe : discutez, touchez une image, puis confirmez pour la retourner.',
      'Arrêtez-vous quand vous voulez avec « On s’arrête là ».',
      'Sur place, l’indice peut se dire à voix haute.',
    ],
    mechanics: ['teams', 'image-grid', 'secret-key', 'clues'],
    players: '4 à 30 joueurs',
    duration: null,
  },
]
