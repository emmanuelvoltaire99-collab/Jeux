import { useEffect, useState, type FormEvent } from 'react'
import {
  ArrowRight,
  Check,
  ChevronRight,
  Gamepad2,
  Moon,
  MoonStar,
  Plus,
  Sparkles,
  Sun,
  UserRound,
  UsersRound,
  X,
} from 'lucide-react'
import {
  createRoom,
  joinPublicRoom,
  joinRoomByCode,
  leaveRoom,
  listPublicRooms,
  refreshRoom,
  startRoom,
  subscribeToRoom,
  type PublicRoom,
  type RoomSnapshot,
} from './services/supabase/rooms'
import { gameCatalog, type GameDefinition } from './data/gameCatalog'
import {
  configureSessionGames,
  finishGame,
  finishSession,
  loadGameSnapshot,
  lockRound,
  revealRound,
  selectNextGame,
  skipRound,
  startRound,
  submitAnswer,
  submitVote,
  getRoundResults,
  type GameSnapshot,
} from './services/supabase/games'
import { getPrompt } from './data/gameContent'
import './App.css'

type ModalType = 'create' | 'join' | 'profile' | 'game' | null
type RoomVisibility = 'private' | 'public'

function getErrorMessage(error: unknown): string {
  if (error instanceof Error) return error.message
  if (
    typeof error === 'object'
    && error !== null
    && 'message' in error
    && typeof error.message === 'string'
  ) {
    return error.message
  }
  return 'Une erreur inattendue est survenue. Réessaie.'
}

function App() {
  const [theme, setTheme] = useState<'light' | 'dark'>('light')
  const [modal, setModal] = useState<ModalType>(null)
  const [roomName, setRoomName] = useState('')
  const [nickname, setNickname] = useState(() => window.localStorage.getItem('pyjama-party-nickname') ?? '')
  const [joinCodeInput, setJoinCodeInput] = useState('')
  const [visibility, setVisibility] = useState<RoomVisibility>('private')
  const [maxPlayers, setMaxPlayers] = useState(8)
  const [selectedGameIds, setSelectedGameIds] = useState<string[]>([
    'photo-mystery',
    'lucky-wheel',
    'truth-or-dare',
  ])
  const [selectedPublicRoom, setSelectedPublicRoom] = useState<PublicRoom | null>(null)
  const [isSubmitting, setIsSubmitting] = useState(false)
  const [formError, setFormError] = useState('')
  const [roomError, setRoomError] = useState('')
  const [roomSnapshot, setRoomSnapshot] = useState<RoomSnapshot | null>(null)
  const [joinCode, setJoinCode] = useState<string | null>(null)
  const [publicRooms, setPublicRooms] = useState<PublicRoom[]>([])
  const [publicRoomsError, setPublicRoomsError] = useState('')
  const [isStartingRoom, setIsStartingRoom] = useState(false)
  const [selectedGame, setSelectedGame] = useState<GameDefinition | null>(null)
  const [sessionId, setSessionId] = useState<string | null>(null)
  const [gameSnapshot, setGameSnapshot] = useState<GameSnapshot | null>(null)
  const [roundCount, setRoundCount] = useState(3)
  const [answerText, setAnswerText] = useState('')
  const [isGameAction, setIsGameAction] = useState(false)
  const [revealedResults, setRevealedResults] = useState<Record<string, unknown> | null>(null)

  useEffect(() => {
    document.documentElement.dataset.theme = theme
  }, [theme])

  useEffect(() => {
    let active = true
    void listPublicRooms()
      .then((rooms) => {
        if (active) {
          setPublicRooms(rooms)
          setPublicRoomsError('')
        }
      })
      .catch((error: unknown) => {
        if (active) setPublicRoomsError(getErrorMessage(error))
      })

    return () => {
      active = false
    }
  }, [])

  const activeRoomId = roomSnapshot?.room.id
  const activeGame = gameSnapshot?.games.find((game) => game.status === 'active') ?? null
  const activeRound = activeGame
    ? gameSnapshot?.rounds.find((round) => round.session_game_id === activeGame.id && ['ready', 'active', 'locked', 'revealed'].includes(round.status)) ?? null
    : null
  const currentMember = roomSnapshot?.members.find((member) => member.user_id === roomSnapshot.currentUserId) ?? null

  useEffect(() => {
    if (!sessionId) {
      setGameSnapshot(null)
      return
    }

    let active = true
    void loadGameSnapshot(sessionId)
      .then((snapshot) => {
        if (active) setGameSnapshot(snapshot)
      })
      .catch((error: unknown) => {
        if (active) setRoomError(getErrorMessage(error))
      })

    return () => {
      active = false
    }
  }, [sessionId])

  useEffect(() => {
    if (!activeRound || activeRound.status !== 'revealed') {
      setRevealedResults(null)
      return
    }

    let active = true
    void getRoundResults(activeRound.id)
      .then((results) => {
        if (active) setRevealedResults(results as Record<string, unknown>)
      })
      .catch((error: unknown) => {
        if (active) setRoomError(getErrorMessage(error))
      })

    return () => {
      active = false
    }
  }, [activeRound?.id, activeRound?.status])

  useEffect(() => {
    if (!activeRoomId) return
    let active = true
    const unsubscribe = subscribeToRoom(
      activeRoomId,
      () => {
        void refreshRoom(activeRoomId)
          .then((updatedRoom) => {
            if (active) {
              setRoomSnapshot(updatedRoom)
              setRoomError('')
            }
          })
          .catch((error: unknown) => {
            if (active) setRoomError(getErrorMessage(error))
          })
      },
      setRoomError,
    )

    return () => {
      active = false
      unsubscribe()
    }
  }, [activeRoomId])

  function openModal(nextModal: ModalType) {
    setFormError('')
    setSelectedPublicRoom(null)
    if (nextModal !== 'game') setSelectedGame(null)
    setModal(nextModal)
  }

  function openGameDetails(game: GameDefinition) {
    setSelectedGame(game)
    setFormError('')
    setSelectedPublicRoom(null)
    setModal('game')
  }

  function toggleGame(gameId: string) {
    setSelectedGameIds((current) => (
      current.includes(gameId)
        ? current.filter((id) => id !== gameId)
        : [...current, gameId]
    ))
  }

  async function handleCreateRoom(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setFormError('')
    if (selectedGameIds.length === 0) {
      setFormError('Sélectionne au moins un jeu pour continuer.')
      return
    }

    setIsSubmitting(true)
    try {
      const created = await createRoom({
        name: roomName,
        visibility,
        maxPlayers,
        gameIds: selectedGameIds,
        nickname,
      })
      setRoomSnapshot(created.snapshot)
      setJoinCode(created.joinCode)
      setRoomError('')
      setModal(null)
      void listPublicRooms().then(setPublicRooms).catch((error: unknown) => setPublicRoomsError(getErrorMessage(error)))
    } catch (error: unknown) {
      setFormError(getErrorMessage(error))
    } finally {
      setIsSubmitting(false)
    }
  }

  async function handleJoinRoom(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setFormError('')
    setIsSubmitting(true)
    try {
      const joined = selectedPublicRoom
        ? await joinPublicRoom(selectedPublicRoom.id, nickname)
        : await joinRoomByCode(joinCodeInput, nickname)
      setRoomSnapshot(joined)
      setJoinCode(null)
      setRoomError('')
      setModal(null)
      void listPublicRooms().then(setPublicRooms).catch((error: unknown) => setPublicRoomsError(getErrorMessage(error)))
    } catch (error: unknown) {
      setFormError(getErrorMessage(error))
    } finally {
      setIsSubmitting(false)
    }
  }

  function handleSaveProfile(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    setFormError('')
    const savedNickname = nickname.trim()
    if (savedNickname.length < 2) {
      setFormError('Le pseudo doit contenir au moins 2 caractères.')
      return
    }

    try {
      window.localStorage.setItem('pyjama-party-nickname', savedNickname)
      setNickname(savedNickname)
      setModal(null)
    } catch (error: unknown) {
      setFormError(getErrorMessage(error))
    }
  }

  async function handleLeaveRoom() {
    if (!roomSnapshot) return
    setRoomError('')
    try {
      await leaveRoom(roomSnapshot.room.id)
      setSessionId(null)
      setGameSnapshot(null)
      setRoomSnapshot(null)
      setJoinCode(null)
      setPublicRooms(await listPublicRooms())
    } catch (error: unknown) {
      setRoomError(getErrorMessage(error))
    }
  }

  async function handleStartRoom() {
    if (!roomSnapshot) return
    setRoomError('')
    setIsStartingRoom(true)
    try {
      const startedSessionId = await startRoom(roomSnapshot.room.id)
      await configureSessionGames(startedSessionId, roomSnapshot.room.game_ids, roundCount)
      setSessionId(startedSessionId)
      setGameSnapshot(await loadGameSnapshot(startedSessionId))
      setRoomSnapshot(await refreshRoom(roomSnapshot.room.id))
    } catch (error: unknown) {
      setRoomError(getErrorMessage(error))
    } finally {
      setIsStartingRoom(false)
    }
  }

  async function handleStartGameRound(sessionGameId: string, gameId: string) {
    if (!roomSnapshot) return
    const existingRounds = gameSnapshot?.rounds.filter((round) => round.session_game_id === sessionGameId).length ?? 0
    const roundNumber = existingRounds + 1
    const prompt = getPrompt(gameId, roundNumber)
    const usesRotation = ['photo-mystery', 'word-guess', 'best-friends-quiz', 'truth-or-dare'].includes(gameId)
    const currentPlayerId = usesRotation
      ? roomSnapshot.members[existingRounds % roomSnapshot.members.length]?.id ?? null
      : null

    await runGameAction(() => startRound(sessionGameId, {
      currentPlayerId,
      roundData: { prompt: prompt.text, category: prompt.category ?? null, difficulty: prompt.difficulty ?? null },
      secretData: gameId === 'word-guess' ? { word: prompt.text } : {},
    }))
  }

  async function runGameAction(action: () => Promise<unknown>) {
    setRoomError('')
    setIsGameAction(true)
    try {
      await action()
      if (sessionId) setGameSnapshot(await loadGameSnapshot(sessionId))
    } catch (error: unknown) {
      setRoomError(getErrorMessage(error))
    } finally {
      setIsGameAction(false)
    }
  }

  async function copyJoinCode() {
    if (!joinCode) return
    try {
      await navigator.clipboard.writeText(joinCode)
      setRoomError('Code copié dans le presse-papiers.')
    } catch {
      setRoomError('Impossible de copier le code. Sélectionne-le pour le copier manuellement.')
    }
  }

  return (
    <div className="app-shell">
      <header className="topbar">
        <button className="brand" type="button" aria-label="Accueil PYJAMA PARTY">
          <img
            className="brand-logo"
            src={theme === 'dark' ? '/logo/logo-white.png' : '/logo/logo-primary.png'}
            alt=""
            width="1600"
            height="560"
          />
        </button>
        <nav className="top-actions" aria-label="Navigation principale">
          <button className="icon-button" type="button" aria-label={theme === 'light' ? 'Activer le thème sombre' : 'Activer le thème clair'} onClick={() => setTheme(theme === 'light' ? 'dark' : 'light')}>
            {theme === 'light' ? <Moon size={19} /> : <Sun size={19} />}
          </button>
          <button className="profile-button" type="button" aria-label="Ouvrir le profil" onClick={() => openModal('profile')}><UserRound size={18} /></button>
        </nav>
      </header>

      <main>
        {roomSnapshot && (
          <section className="lobby-panel" aria-labelledby="lobby-title">
            <div className="lobby-heading">
              <div>
                <span className="section-kicker">SALLE D’ATTENTE · {roomSnapshot.room.visibility === 'private' ? 'PRIVÉE' : 'PUBLIQUE'}</span>
                <h2 id="lobby-title">{roomSnapshot.room.name}</h2>
                <p>{roomSnapshot.members.length} / {roomSnapshot.room.max_players} joueurs · {roomSnapshot.room.status === 'waiting' ? 'En attente des joueurs' : 'La partie est lancée'}</p>
              </div>
              <div className="lobby-actions">
                {roomSnapshot.room.host_id === roomSnapshot.currentUserId && roomSnapshot.room.status === 'waiting' && (
                  <button className="start-button" type="button" disabled={isStartingRoom || roomSnapshot.members.length < 2} onClick={() => void handleStartRoom()}>
                    {isStartingRoom ? 'Lancement…' : 'Lancer la partie'}
                  </button>
                )}
                <button className="leave-button" type="button" onClick={() => void handleLeaveRoom()}>Quitter</button>
              </div>
            </div>
            {joinCode && (
              <div className="room-code">
                <div><span>CODE D’INVITATION</span><strong>{joinCode}</strong></div>
                <button className="copy-button" type="button" onClick={() => void copyJoinCode()}><Check size={16} /> Copier</button>
              </div>
            )}
            {roomSnapshot.room.host_id === roomSnapshot.currentUserId && roomSnapshot.room.status === 'waiting' && (
              <label className="round-count-control">Manches par jeu
                <select value={roundCount} onChange={(event) => setRoundCount(Number(event.target.value))}>
                  {[1, 2, 3, 4, 5].map((count) => <option key={count} value={count}>{count} manche{count > 1 ? 's' : ''}</option>)}
                </select>
              </label>
            )}
            {roomError && <p className="room-message" role="status">{roomError}</p>}
            {gameSnapshot && gameSnapshot.session.status === 'active' && (
              <div className="game-play-panel">
                <div className="game-play-heading">
                  <div>
                    <span className="section-kicker">PARTIE EN COURS</span>
                    <h3>{activeGame ? gameCatalog.find((game) => game.id === activeGame.game_id)?.title ?? activeGame.game_id : 'Choisis le prochain jeu'}</h3>
                  </div>
                  {roomSnapshot.room.host_id === roomSnapshot.currentUserId && activeGame && (
                    <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => finishSession(gameSnapshot.session.id))}>Terminer la session</button>
                  )}
                </div>

                {!activeGame && roomSnapshot.room.host_id === roomSnapshot.currentUserId && (
                  <div className="game-choice-list">
                    {gameSnapshot.games.filter((game) => game.status === 'pending').map((game) => (
                      <button
                        className="join-public-button"
                        type="button"
                        key={game.id}
                        disabled={isGameAction}
                        onClick={() => void runGameAction(() => selectNextGame(gameSnapshot.session.id, game.id))}
                      >
                        {gameCatalog.find((catalogGame) => catalogGame.id === game.game_id)?.title ?? game.game_id}
                      </button>
                    ))}
                  </div>
                )}

                {activeGame && (!activeRound || activeRound.status === 'revealed') && roomSnapshot.room.host_id === roomSnapshot.currentUserId && ['lucky-wheel', 'music-quiz'].includes(activeGame.game_id) && (
                  <div className="service-warning">
                    Mécanique serveur à compléter : tirage aléatoire sécurisé pour la roue ou extrait audio licencié pour cette manche.
                  </div>
                )}
                {activeGame && (!activeRound || activeRound.status === 'revealed') && roomSnapshot.room.host_id === roomSnapshot.currentUserId && !['lucky-wheel', 'music-quiz'].includes(activeGame.game_id) && (
                  <button className="start-button" type="button" disabled={isGameAction} onClick={() => void handleStartGameRound(activeGame.id, activeGame.game_id)}>
                    Démarrer la manche {activeGame.round_count > 0 ? Math.min(gameSnapshot.rounds.filter((round) => round.session_game_id === activeGame.id).length + 1, activeGame.round_count) : 1}
                  </button>
                )}

                {activeRound && (
                  <div className="round-panel">
                    <div className="round-status"><span>Manche {activeRound.round_number}</span><strong>{activeRound.status}</strong></div>
                    {typeof activeRound.round_data === 'object' && activeRound.round_data !== null && 'prompt' in activeRound.round_data && (
                      <div className="round-prompt">
                        <span>{String(activeRound.round_data.prompt)}</span>
                      </div>
                    )}
                    {activeRound.status === 'active' && activeGame?.game_id === 'never-have-i-ever' && (
                      <div className="choice-action-list">
                        <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => submitAnswer(activeRound.id, null, { choice: 'done' }))}>Je l’ai déjà fait</button>
                        <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => submitAnswer(activeRound.id, null, { choice: 'never' }))}>Je ne l’ai jamais fait</button>
                      </div>
                    )}
                    {activeRound.status === 'active' && activeGame?.game_id === 'truth-or-dare' && (
                      <div className="choice-action-list">
                        <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => submitAnswer(activeRound.id, null, { choice: 'truth', completed: true }))}>Vérité</button>
                        <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => submitAnswer(activeRound.id, null, { choice: 'dare', completed: true }))}>Action</button>
                        <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => submitAnswer(activeRound.id, null, { choice: 'pass', passed: true }))}>Passer</button>
                      </div>
                    )}
                    {activeRound.status === 'active' && activeGame?.game_id !== 'most-likely' && activeGame?.game_id !== 'never-have-i-ever' && activeGame?.game_id !== 'truth-or-dare' && (
                      <label className="answer-control">Ta réponse
                        <div>
                          <input value={answerText} onChange={(event) => setAnswerText(event.target.value)} maxLength={120} placeholder="Écris ta réponse" />
                          <button className="start-button" type="button" disabled={isGameAction || !answerText.trim()} onClick={() => void runGameAction(async () => { await submitAnswer(activeRound.id, answerText.trim()); setAnswerText('') })}>Envoyer</button>
                        </div>
                      </label>
                    )}
                    {activeRound.status === 'active' && activeGame?.game_id === 'most-likely' && currentMember && (
                      <div className="vote-control">
                        <span>Vote pour un autre joueur</span>
                        <div>
                          {roomSnapshot.members.filter((member) => member.id !== currentMember.id).map((member) => (
                            <button className="leave-button" type="button" key={member.id} disabled={isGameAction} onClick={() => void runGameAction(() => submitVote(activeRound.id, member.id))}>{member.nickname}</button>
                          ))}
                        </div>
                      </div>
                    )}
                    {activeGame?.game_id === 'word-guess' && activeRound.status === 'active' && currentMember?.id === activeRound.current_player_id && typeof activeRound.secret_data === 'object' && activeRound.secret_data !== null && 'word' in activeRound.secret_data && (
                      <div className="presenter-secret"><span>Mot secret</span><strong>{String(activeRound.secret_data.word)}</strong></div>
                    )}
                    {activeGame?.game_id === 'best-friends-quiz' && activeRound.status === 'active' && currentMember?.id === activeRound.current_player_id && (
                      <div className="role-note">Tu es la personne ciblée. Réponds secrètement : les autres devineront ta réponse.</div>
                    )}
                    {activeGame?.game_id === 'photo-mystery' && activeRound.status === 'active' && currentMember?.id === activeRound.current_player_id && (
                      <div className="service-warning">Import Storage non configuré : choisis d’abord une photo par l’interface hôte avant d’activer la révélation progressive.</div>
                    )}
                    {activeRound.status === 'revealed' && revealedResults && (
                      <div className="revealed-results" role="status">
                        <span className="section-kicker">RÉSULTATS RÉVÉLÉS</span>
                        <pre>{JSON.stringify(revealedResults, null, 2)}</pre>
                      </div>
                    )}
                    {activeGame && activeRound.status === 'revealed' && roomSnapshot.room.host_id === roomSnapshot.currentUserId && gameSnapshot.rounds.filter((round) => round.session_game_id === activeGame.id).length === activeGame.round_count && (
                      <button className="start-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => finishGame(activeGame.id))}>Terminer le jeu</button>
                    )}
                    {activeGame && activeRound.status === 'revealed' && roomSnapshot.room.host_id === roomSnapshot.currentUserId && gameSnapshot.rounds.filter((round) => round.session_game_id === activeGame.id).length < activeGame.round_count && (
                      <button className="start-button" type="button" disabled={isGameAction} onClick={() => void handleStartGameRound(activeGame.id, activeGame.game_id)}>Démarrer la manche suivante</button>
                    )}
                    {roomSnapshot.room.host_id === roomSnapshot.currentUserId && (
                      <div className="round-actions">
                        {activeRound.status === 'active' && <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => lockRound(activeRound.id))}>Verrouiller</button>}
                        {activeRound.status === 'locked' && <button className="start-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => revealRound(activeRound.id))}>Révéler</button>}
                        {['ready', 'active', 'locked'].includes(activeRound.status) && <button className="leave-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => skipRound(activeRound.id))}>Passer</button>}
                      </div>
                    )}
                  </div>
                )}

                {activeGame && activeGame.status === 'active' && !activeRound && gameSnapshot.rounds.filter((round) => round.session_game_id === activeGame.id).length === activeGame.round_count && roomSnapshot.room.host_id === roomSnapshot.currentUserId && (
                  <button className="start-button" type="button" disabled={isGameAction} onClick={() => void runGameAction(() => finishGame(activeGame.id))}>Terminer le jeu</button>
                )}
              </div>
            )}
            <div className="members-list" aria-label="Joueurs dans la salle">
              {roomSnapshot.members.map((member) => (
                <div className="member-chip" key={member.id}>
                  <span className="member-avatar"><UserRound size={17} /></span>
                  <span>{member.nickname}</span>
                  {member.user_id === roomSnapshot.room.host_id && <span className="host-label">Hôte</span>}
                </div>
              ))}
            </div>
          </section>
        )}

        <section className="hero-section">
          <div className="hero-copy">
            <span className="eyebrow"><span /> Ta soirée commence ici</span>
            <h1>Play together.<br /><em>Laugh together.</em></h1>
            <p>Réunis tes amis autour de jeux multijoueurs en ligne, lance une partie sur mobile et crée des souvenirs ensemble.</p>
            <div className="hero-actions">
              <button className="primary-button" type="button" onClick={() => openModal('create')}><Plus size={20} /> Créer une partie</button>
              <button className="secondary-button" type="button" onClick={() => openModal('join')}><ArrowRight size={19} /> Rejoindre une partie</button>
            </div>
          </div>
          <div className="hero-art" aria-hidden="true">
            <div className="orbit orbit-one" />
            <div className="orbit orbit-two" />
            <div className="art-card card-main"><div className="art-moon"><MoonStar size={26} /></div><span>SOIRÉE</span><strong>8 jeux</strong></div>
            <div className="art-card card-float"><span>♪</span></div>
            <div className="art-card card-small"><UsersRound size={23} /></div>
          </div>
        </section>

        <section className="games-section" id="games" aria-labelledby="games-title">
          <div className="section-heading">
            <div><span className="section-kicker">EXPLORE</span><h2 id="games-title">Des jeux pour ta soirée</h2></div>
            <button className="text-button" type="button">Tous les jeux <ChevronRight size={17} /></button>
          </div>
          <div className="games-grid">
            {gameCatalog.map((game) => (
              <button className="game-card" key={game.id} type="button" onClick={() => openGameDetails(game)} aria-label={`Découvrir ${game.title}`}>
                <div className="game-illustration">
                  <img
                    src={game.image}
                    alt={`Illustration du jeu ${game.title}`}
                    width="768"
                    height="768"
                    loading="lazy"
                    decoding="async"
                  />
                </div>
                <div className="game-meta">
                  <span>{game.category}</span>
                  <h3>{game.title}</h3>
                  <p>{game.description}</p>
                  <small>{game.players}</small>
                </div>
                <ChevronRight className="game-arrow" size={18} />
                <span className="discover-label">Découvrir</span>
              </button>
            ))}
          </div>
        </section>

        <section className="public-section" aria-labelledby="public-title">
          <div className="section-heading"><div><span className="section-kicker">PARTIES PUBLIQUES</span><h2 id="public-title">Retrouve du monde</h2></div></div>
          {publicRoomsError ? (
            <div className="public-empty public-error" role="status">
              <div className="empty-icon"><UsersRound size={23} /></div>
              <div><h3>Les parties publiques ne sont pas disponibles</h3><p>{publicRoomsError}</p></div>
            </div>
          ) : publicRooms.length === 0 ? (
            <div className="public-empty">
              <div className="empty-icon"><UsersRound size={23} /></div>
              <div><h3>Aucune partie publique pour le moment</h3><p>Les parties apparaîtront ici dès qu’elles seront ouvertes.</p></div>
            </div>
          ) : (
            <div className="public-room-list">
              {publicRooms.map((room) => (
                <article className="public-room-card" key={room.id}>
                  <div className="empty-icon"><UsersRound size={22} /></div>
                  <div className="public-room-info">
                    <h3>{room.name}</h3>
                    <p>Avec {room.host_nickname} · {room.member_count}/{room.max_players} joueurs</p>
                  </div>
                  <button
                    className="join-public-button"
                    type="button"
                    disabled={room.member_count >= room.max_players}
                    onClick={() => {
                      setSelectedPublicRoom(room)
                      setFormError('')
                      setModal('join')
                    }}
                  >
                    {room.member_count >= room.max_players ? 'Complète' : 'Rejoindre'}
                  </button>
                </article>
              ))}
            </div>
          )}
        </section>
      </main>

      <nav className="mobile-nav" aria-label="Navigation mobile">
        <button className="active" type="button"><Gamepad2 size={20} /><span>Accueil</span></button>
        <button type="button" onClick={() => openModal('create')}><Plus size={20} /><span>Créer</span></button>
        <button type="button" onClick={() => openModal('profile')}><UserRound size={20} /><span>Profil</span></button>
      </nav>

      {modal && (
        <div className="modal-backdrop" role="presentation" onMouseDown={() => !isSubmitting && setModal(null)}>
          <section className="modal" role="dialog" aria-modal="true" aria-labelledby="modal-title" onMouseDown={(event) => event.stopPropagation()}>
            <button className="modal-close" type="button" aria-label="Fermer" disabled={isSubmitting} onClick={() => setModal(null)}><X size={18} /></button>
            {modal === 'create' ? (
              <form onSubmit={(event) => void handleCreateRoom(event)}>
                <span className="modal-icon"><Sparkles size={22} /></span>
                <h2 id="modal-title">Créer une partie</h2>
                <p>Configure ta salle et invite tes amis avec un code sécurisé.</p>
                <label>Nom de la salle<input value={roomName} onChange={(event) => setRoomName(event.target.value)} minLength={2} maxLength={48} required placeholder="Ex. Soirée des champions" /></label>
                <label>Ton pseudo<input value={nickname} onChange={(event) => setNickname(event.target.value)} minLength={2} maxLength={24} required placeholder="Comment t’appelles-tu ?" /></label>
                <fieldset className="choice-fieldset">
                  <legend>Accès à la salle</legend>
                  <label className="choice-card"><input type="radio" name="visibility" value="private" checked={visibility === 'private'} onChange={() => setVisibility('private')} /><span>Privée<small>Sur invitation ou avec le code</small></span></label>
                  <label className="choice-card"><input type="radio" name="visibility" value="public" checked={visibility === 'public'} onChange={() => setVisibility('public')} /><span>Publique<small>Visible dans la liste des parties</small></span></label>
                </fieldset>
                <label>Nombre maximum de joueurs
                  <select value={maxPlayers} onChange={(event) => setMaxPlayers(Number(event.target.value))}>
                    {[2, 4, 6, 8, 10, 12, 16].map((count) => <option key={count} value={count}>{count} joueurs</option>)}
                  </select>
                </label>
                <fieldset className="games-fieldset">
                  <legend>Mini-jeux ({selectedGameIds.length} sélectionnés)</legend>
                  <div className="game-options">
                    {gameCatalog.map((game) => (
                      <label className="game-option" key={game.id}>
                        <input type="checkbox" checked={selectedGameIds.includes(game.id)} onChange={() => toggleGame(game.id)} />
                        <span>{game.title}</span>
                      </label>
                    ))}
                  </div>
                </fieldset>
                {formError && <p className="form-error" role="alert">{formError}</p>}
                <button className="primary-button modal-submit" type="submit" disabled={isSubmitting}>
                  {isSubmitting ? 'Création…' : 'Créer la salle'} <ArrowRight size={18} />
                </button>
              </form>
            ) : modal === 'game' && selectedGame ? (
              <article className="game-detail">
                <div className="game-detail-hero">
                  <img src={selectedGame.image} alt="" width="768" height="768" />
                  <div className="game-detail-heading">
                    <span className="section-kicker">{selectedGame.category}</span>
                    <h2 id="modal-title">{selectedGame.title}</h2>
                    <p>{selectedGame.players}</p>
                  </div>
                </div>
                <p className="game-detail-description">{selectedGame.description}</p>
                <section>
                  <h3>Objectif</h3>
                  <p>{selectedGame.objective}</p>
                </section>
                <section>
                  <h3>Règles</h3>
                  <ul>{selectedGame.rules.map((rule) => <li key={rule}>{rule}</li>)}</ul>
                </section>
                <section>
                  <h3>Comment jouer</h3>
                  <ol>{selectedGame.howToPlay.map((step) => <li key={step}>{step}</li>)}</ol>
                </section>
              </article>
            ) : modal === 'join' ? (
              <form onSubmit={(event) => void handleJoinRoom(event)}>
                <span className="modal-icon"><UsersRound size={22} /></span>
                <h2 id="modal-title">{selectedPublicRoom ? `Rejoindre ${selectedPublicRoom.name}` : 'Rejoindre une partie'}</h2>
                <p>{selectedPublicRoom ? 'Choisis ton pseudo pour entrer dans la salle.' : 'Saisis le code partagé par l’organisateur.'}</p>
                {!selectedPublicRoom && (
                  <label>Code de salle<input className="code-input" value={joinCodeInput} onChange={(event) => setJoinCodeInput(event.target.value.toUpperCase())} minLength={10} maxLength={10} required placeholder="ABCD2345EF" autoComplete="off" /></label>
                )}
                <label>Ton pseudo<input value={nickname} onChange={(event) => setNickname(event.target.value)} minLength={2} maxLength={24} required placeholder="Comment t’appelles-tu ?" /></label>
                {formError && <p className="form-error" role="alert">{formError}</p>}
                <button className="primary-button modal-submit" type="submit" disabled={isSubmitting}>
                  {isSubmitting ? 'Connexion…' : 'Rejoindre la salle'} <ArrowRight size={18} />
                </button>
              </form>
            ) : (
              <form onSubmit={handleSaveProfile}>
                <span className="modal-icon"><UserRound size={22} /></span>
                <h2 id="modal-title">Ton profil</h2>
                <p>Choisis le pseudo affiché quand tu rejoins une partie. Il est enregistré sur cet appareil.</p>
                <label>Ton pseudo<input value={nickname} onChange={(event) => setNickname(event.target.value)} minLength={2} maxLength={24} required placeholder="Comment t’appelles-tu ?" /></label>
                {formError && <p className="form-error" role="alert">{formError}</p>}
                <button className="primary-button modal-submit" type="submit">Enregistrer <Check size={18} /></button>
              </form>
            )}
          </section>
        </div>
      )}
    </div>
  )
}

export default App
