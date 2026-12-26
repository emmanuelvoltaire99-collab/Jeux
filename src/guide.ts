import { t, type Message } from './i18n'
import { readField, readList, readText } from './components/games/gameProps'
import type { GameSnapshot } from './services/supabase/games'
import type { RoomSnapshot } from './services/supabase/rooms'
import { getForegroundGame } from './data/gameOptions'

/** Étapes de la partie, dans l'ordre : réunir, choisir, jouer, révéler. */
export type GuideStep = 0 | 1 | 2 | 3

export type Guide = {
  step: GuideStep
  /** Vrai si la partie attend ce joueur. */
  isMyTurn: boolean
  text: string
}

const maxNames = 3

function waitingFor(names: string[]): string {
  return names.length > maxNames ? t('{count} joueurs', { count: names.length }) : names.join(', ')
}

const answerTasks: Record<string, Message> = {
  'never-have-i-ever': 'Réponds en secret : oui, non, ou passe.',
  'most-likely': 'Vote en secret pour un joueur, ou passe.',
  'photo-mystery': 'Devine ce que montre la photo.',
  'word-guess': 'Devine le mot grâce aux indices.',
  'music-quiz': 'Trouve le titre de la chanson.',
}

function getHostName({ room, members }: RoomSnapshot): string {
  return members.find((member) => member.user_id === room.host_id)?.nickname ?? t('L’hôte')
}

export function getLobbyGuide(snapshot: RoomSnapshot): Guide {
  if (snapshot.room.host_id !== snapshot.currentUserId) {
    return { step: 0, isMyTurn: false, text: t('{host} lancera la partie quand tout le monde sera là.', { host: getHostName(snapshot) }) }
  }
  return snapshot.members.length < 2
    ? { step: 0, isMyTurn: true, text: t('Partage le code ou le lien : il faut au moins un autre joueur.') }
    : { step: 0, isMyTurn: true, text: t('Tout le monde est là ? Lance la partie.') }
}

/** Dit à ce joueur quoi faire maintenant, ou qui la partie attend. */
export function getGameGuide(room: RoomSnapshot, snapshot: GameSnapshot): Guide | null {
  if (snapshot.session.status === 'finished') return null

  const isHost = room.room.host_id === room.currentUserId
  const host = getHostName(room)
  const me = room.members.find((member) => member.user_id === room.currentUserId)
  const game = getForegroundGame(snapshot.games)

  const mine = (step: GuideStep, text: string): Guide => ({ step, isMyTurn: true, text })
  const waiting = (step: GuideStep, text: string): Guide => ({ step, isMyTurn: false, text })

  if (!game) {
    const hasGames = snapshot.games.some((item) => item.status === 'pending')
    if (hasGames) {
      return isHost
        ? mine(1, t('Choisis le prochain jeu, règle-le, puis lance-le.'))
        : waiting(1, t('{host} choisit le prochain jeu.', { host }))
    }
    return isHost
      ? mine(1, t('Ajoute ou rejoue un jeu, ou termine la session.'))
      : waiting(1, t('{host} prépare la suite de la soirée.', { host }))
  }

  if (game.game_id === 'killer') {
    return isHost
      ? mine(2, t('Joue ta mission, tranche les contestations et arrête le Killer quand tu veux.'))
      : mine(2, t('Accomplis ta mission sans te faire repérer.'))
  }

  const rounds = snapshot.rounds.filter((item) => item.session_game_id === game.id)
  const round = rounds.at(-1)
  if (!round || round.status === 'revealed' || round.status === 'skipped') {
    const step = round ? 3 : 2
    const count = rounds.length + 1
    if (rounds.length < game.round_count) {
      return isHost
        ? mine(step, t('Démarre la manche {count} quand tout le monde est prêt.', { count }))
        : waiting(step, t('{host} va démarrer la manche {count}.', { host, count }))
    }
    return isHost
      ? mine(3, t('C’était la dernière manche : termine le jeu pour en choisir un autre.'))
      : waiting(3, t('C’était la dernière manche. {host} va terminer le jeu.', { host }))
  }

  if (round.status === 'locked') {
    return isHost
      ? mine(3, t('Les réponses sont verrouillées : révèle-les !'))
      : waiting(3, t('Les réponses sont verrouillées. {host} va les révéler.', { host }))
  }

  // Arrivés pendant cette manche : ils regardent, et la partie ne les attend pas.
  const roundStart = Date.parse(round.started_at ?? round.created_at)
  const players = room.members.filter((member) => Date.parse(member.joined_at) <= roundStart)
  if (me && !isHost && !players.includes(me)) return waiting(2, t('Tu as rejoint la salle pendant cette manche : regarde, tu joueras dès la prochaine.'))

  if (game.game_id === 'impostor') return getImpostorGuide(room, round.round_data, isHost, me?.id, mine, waiting)

  if (game.game_id === 'dans-le-mille') {
    const data = round.round_data
    const turn = readText(data, 'turn') === 'rose' ? 'rose' : 'lavender'
    const teamName = turn === 'rose' ? t('Rose') : t('Lavande')
    const inTeam = me !== undefined && readList(readField(data, 'teams'), turn).includes(me.id)
    const isTurnMaster = me !== undefined && readText(readField(data, 'masters'), turn) === me.id
    if (readText(data, 'phase') === 'clue') {
      return isTurnMaster
        ? mine(2, t('Donne un indice à ton équipe : un mot et un nombre d’images.'))
        : waiting(2, t('Le maître de l’équipe {team} prépare un indice.', { team: teamName }))
    }
    return inTeam && !isTurnMaster
      ? mine(2, t('Retrouvez les images de votre équipe grâce à l’indice.'))
      : waiting(2, t('L’équipe {team} cherche ses images.', { team: teamName }))
  }

  if (game.game_id === 'werewolf') {
    const phase = readText(round.round_data, 'phase')
    const isAlive = me !== undefined && readList(round.round_data, 'alive').includes(me.id)
    if (!isAlive) return waiting(2, t('Tu regardes la partie.'))
    if (phase === 'night') return mine(2, t('C’est la nuit : regarde ton écran, agis si ton rôle le permet.'))
    if (phase === 'day') {
      return isHost
        ? mine(2, t('Le village débat. Ouvre le vote quand vous êtes prêts.'))
        : waiting(2, t('Débattez : qui sont les loups ?'))
    }
    const voted = readList(round.round_data, 'voted')
    if (!voted.includes(me.id)) return mine(2, t('Vote en secret pour éliminer un suspect.'))
    const missing = room.members.filter((member) => readList(round.round_data, 'alive').includes(member.id) && !voted.includes(member.id))
    return waiting(2, t('C’est noté ! On attend encore {names}.', { names: waitingFor(missing.map((member) => member.nickname)) }))
  }

  if (game.game_id === 'two-truths-one-lie') {
    const presenter = room.members.find((member) => member.id === round.current_player_id)
    const name = presenter?.nickname ?? t('Le joueur désigné')
    const isPresenter = presenter !== undefined && presenter.id === me?.id
    if (readText(round.round_data, 'phase') !== 'vote') {
      return isPresenter
        ? mine(2, t('Écris deux vérités et un mensonge, ou passe ton tour.'))
        : waiting(2, t('{name} écrit ses affirmations.', { name }))
    }
    if (isPresenter) return waiting(2, t('Les autres cherchent ton mensonge.'))
    const voted = readList(round.round_data, 'voted')
    if (me && !voted.includes(me.id)) return mine(2, t('Trouve le mensonge de {name}.', { name }))
    const missing = players.filter((member) => member.id !== presenter?.id && !voted.includes(member.id))
    return waiting(2, t('C’est noté ! On attend encore {names}.', { names: waitingFor(missing.map((member) => member.nickname)) }))
  }

  const player = room.members.find((member) => member.id === round.current_player_id)
  const name = player?.nickname ?? t('Le joueur désigné')
  const isPlayer = player !== undefined && player.id === me?.id

  if (game.game_id === 'lucky-wheel' || game.game_id === 'truth-or-dare') {
    const hasPassed = Boolean(readField(round.round_data, 'passed'))
    const hasChallenge = readText(round.round_data, 'text') !== null
    if (isPlayer && !hasPassed && !hasChallenge) {
      return mine(2, game.game_id === 'lucky-wheel'
        ? t('Lance la roue pour découvrir ton défi.')
        : t('Choisis Action ou Vérité, ou passe ton tour.'))
    }
    if (isPlayer && !hasPassed) return mine(2, t('Relève ton défi, ou passe ton tour.'))
    if (isHost && (hasPassed || hasChallenge)) return mine(2, t('Quand {name} a fini, termine la manche.', { name }))
    return waiting(2, t('C’est le tour de {name}.', { name }))
  }

  if (round.status === 'ready') {
    return isPlayer
      ? mine(2, t('Choisis une photo à faire deviner.'))
      : waiting(2, t('{name} choisit une photo.', { name }))
  }

  const hasPresenter = game.game_id === 'photo-mystery' || game.game_id === 'word-guess'
  const answered = readList(round.round_data, 'answered')
  const missing = players.filter((member) => !answered.includes(member.id) && !(hasPresenter && member.id === player?.id))

  if (missing.length === 0) {
    if (isHost || (isPlayer && hasPresenter)) return mine(3, t('Tout le monde a répondu : verrouille les réponses.'))
    return waiting(3, t('Tout le monde a répondu. {host} va verrouiller.', { host }))
  }
  if (isPlayer && game.game_id === 'photo-mystery') return mine(2, t('Dévoile ta photo peu à peu, puis verrouille.'))
  if (isPlayer && game.game_id === 'word-guess') return mine(2, t('Fais deviner ton mot aux autres.'))
  if (missing.some((member) => member.id === me?.id)) {
    if (game.game_id === 'best-friends-quiz') {
      return mine(2, isPlayer
        ? t('Réponds en secret : les autres vont deviner.')
        : t('Devine ce que {name} a répondu.', { name }))
    }
    const task = answerTasks[game.game_id]
    if (task) return mine(2, t(task))
  }
  return waiting(2, t('C’est noté ! On attend encore {names}.', { names: waitingFor(missing.map((member) => member.nickname)) }))
}

/** Imposteur : la phase dit qui doit agir. */
function getImpostorGuide(
  room: RoomSnapshot,
  data: GameSnapshot['rounds'][number]['round_data'],
  isHost: boolean,
  myId: string | undefined,
  mine: (step: GuideStep, text: string) => Guide,
  waiting: (step: GuideStep, text: string) => Guide,
): Guide {
  const nameOf = (id: string | null) => room.members.find((member) => member.id === id)?.nickname ?? t('Le joueur désigné')
  const order = readList(data, 'order')
  const present = order.filter((id) => room.members.some((member) => member.id === id))
  const isSpoken = readText(data, 'clue_mode') === 'spoken'
  switch (readText(data, 'phase')) {
    case 'clues': {
      const turn = Number(readField(data, 'turn') ?? 0)
      const speaker = order[turn % Math.max(order.length, 1)] ?? null
      return speaker === myId
        ? mine(2, isSpoken ? t('Dis ton indice à voix haute, puis touche « J’ai donné mon indice ».') : t('Donne ton indice, sans dire le mot.'))
        : waiting(2, t('C’est au tour de {name} de donner un indice.', { name: nameOf(speaker) }))
    }
    case 'discussion':
      return isHost
        ? mine(2, isSpoken ? t('Quand le débat est fini, votez à main levée ou sur les écrans.') : t('Quand le débat est fini, ouvre le vote.'))
        : waiting(2, t('Débattez : qui semble ne pas connaître le mot ?'))
    case 'vote': {
      const voted = readList(data, 'voted')
      if (myId && present.includes(myId) && !voted.includes(myId)) return mine(2, t('Vote en secret pour le suspect.'))
      const missing = present.filter((id) => !voted.includes(id)).map(nameOf)
      return waiting(2, t('C’est noté ! On attend encore {names}.', { names: waitingFor(missing) }))
    }
    case 'last_chance': {
      const accused = readText(data, 'accused')
      return accused === myId
        ? mine(3, t('Démasqué ! Devine le mot pour voler la victoire.'))
        : isSpoken
          ? mine(3, t('{name} dit le mot à voix haute : dites si c’est le bon.', { name: nameOf(accused) }))
          : waiting(3, t('{name} tente de deviner le mot.', { name: nameOf(accused) }))
    }
    default:
      return waiting(2, t('La manche continue.'))
  }
}
