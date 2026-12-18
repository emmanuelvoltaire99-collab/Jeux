import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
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
  restoreRoom,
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
  getActiveSessionId,
  subscribeToGameRoom,
  lockRound,
  revealRound,
  selectNextGame,
  skipRound,
  spinWheel,
  startRound,
  submitAnswer,
  submitVote,
  type GameSnapshot,
} from './services/supabase/games'
import { getRoundContent } from './data/gameContent'
import { getInviteLink, getJoinCodeProblem, normalizeJoinCode, takeInviteCode } from './joinCode'
import { Lobby } from './components/Lobby'
import { GameRoom } from './components/GameRoom'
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

const savedRoomKey = 'pyjama-party-room'

type SavedRoom = { roomId: string, joinCode: string | null }

function readSavedRoom(): SavedRoom | null {
  try {
    const value = JSON.parse(window.localStorage.getItem(savedRoomKey) ?? 'null') as Partial<SavedRoom> | null
    return typeof value?.roomId === 'string' ? { roomId: value.roomId, joinCode: value.joinCode ?? null } : null
  } catch {
    return null
  }
}

function saveRoom(room: SavedRoom | null) {
  try {
    if (room) window.localStorage.setItem(savedRoomKey, JSON.stringify(room))
    else window.localStorage.removeItem(savedRoomKey)
  } catch {
    // Stockage indisponible : la salle reste utilisable, sans reprise après rechargement.
  }
}

const inviteCode = takeInviteCode()

function App() {
  const [theme, setTheme] = useState<'light' | 'dark'>('light')
  const [modal, setModal] = useState<ModalType>(inviteCode ? 'join' : null)
  const [roomName, setRoomName] = useState('')
  const [nickname, setNickname] = useState(() => window.localStorage.getItem('pyjama-party-nickname') ?? '')
  const [joinCodeInput, setJoinCodeInput] = useState(inviteCode)
  const [visibility, setVisibility] = useState<RoomVisibility>('private')
  const [maxPlayers, setMaxPlayers] = useState(8)
  const [selectedGameIds, setSelectedGameIds] = useState<string[]>([
    'never-have-i-ever',
    'lucky-wheel',
    'truth-or-dare',
  ])
  const [selectedPublicRoom, setSelectedPublicRoom] = useState<PublicRoom | null>(null)
  const [isSubmitting, setIsSubmitting] = useState(false)
  const [formError, setFormError] = useState('')
  const [roomError, setRoomError] = useState('')
  const [homeError, setHomeError] = useState('')
  const [roomSnapshot, setRoomSnapshot] = useState<RoomSnapshot | null>(null)
  const [joinCode, setJoinCode] = useState<string | null>(null)
  const [publicRooms, setPublicRooms] = useState<PublicRoom[]>([])
  const [publicRoomsError, setPublicRoomsError] = useState('')
  const [isStartingRoom, setIsStartingRoom] = useState(false)
  const [selectedGame, setSelectedGame] = useState<GameDefinition | null>(null)
  const [sessionId, setSessionId] = useState<string | null>(null)
  const [gameSnapshot, setGameSnapshot] = useState<GameSnapshot | null>(null)
  const [roundCount, setRoundCount] = useState(3)
  const [isGameAction, setIsGameAction] = useState(false)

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

  // Évite qu'une restauration lente remplace une salle rejointe entre-temps.
  const hasEnteredRoom = useRef(false)

  // Restaure la salle après un rechargement de la page.
  useEffect(() => {
    const saved = readSavedRoom()
    if (!saved) return

    let active = true
    void restoreRoom(saved.roomId)
      .then(async (restored) => {
        const restoredSessionId = restored && restored.room.status !== 'waiting'
          ? await getActiveSessionId(restored.room.id)
          : null
        if (!active || hasEnteredRoom.current) return
        if (!restored || restored.room.status === 'finished') {
          saveRoom(null)
          return
        }
        setRoomSnapshot(restored)
        setJoinCode(saved.joinCode)
        setSessionId(restoredSessionId)
      })
      .catch((error: unknown) => {
        if (active) setHomeError(getErrorMessage(error))
      })

    return () => {
      active = false
    }
  }, [])

  // Ignore les réponses obsolètes quand plusieurs chargements se chevauchent.
  const loadSequence = useRef(0)
  const refreshGame = useCallback(async (targetSessionId: string) => {
    loadSequence.current += 1
    const sequence = loadSequence.current
    const snapshot = await loadGameSnapshot(targetSessionId)
    if (sequence === loadSequence.current) setGameSnapshot(snapshot)
  }, [])

  useEffect(() => {
    if (!sessionId) return

    let active = true
    const refresh = () => {
      void refreshGame(sessionId).catch((error: unknown) => {
        if (active) setRoomError(getErrorMessage(error))
      })
    }
    refresh()
    const unsubscribe = subscribeToGameRoom(sessionId, refresh, setRoomError)

    return () => {
      active = false
      unsubscribe()
    }
  }, [sessionId, refreshGame])

  useEffect(() => {
    if (!activeRoomId) return
    let active = true
    const refresh = async () => {
      try {
        const updatedRoom = await refreshRoom(activeRoomId)
        if (!active) return
        setRoomSnapshot(updatedRoom)
        if (updatedRoom.room.status === 'waiting') return
        const activeSessionId = await getActiveSessionId(activeRoomId)
        if (active && activeSessionId) setSessionId(activeSessionId)
      } catch (error: unknown) {
        if (active) setRoomError(getErrorMessage(error))
      }
    }
    const unsubscribe = subscribeToRoom(activeRoomId, () => void refresh(), setRoomError)

    return () => {
      active = false
      unsubscribe()
    }
  }, [activeRoomId])

  useEffect(() => {
    if (!modal) return
    const closeOnEscape = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && !isSubmitting) setModal(null)
    }
    window.addEventListener('keydown', closeOnEscape)
    return () => window.removeEventListener('keydown', closeOnEscape)
  }, [modal, isSubmitting])

  function enterRoom(snapshot: RoomSnapshot, code: string | null) {
    hasEnteredRoom.current = true
    // Un lien d'invitation peut faire changer de salle : on libère la place dans l'ancienne.
    const previousRoomId = roomSnapshot?.room.id ?? readSavedRoom()?.roomId
    if (previousRoomId && previousRoomId !== snapshot.room.id) void leaveRoom(previousRoomId).catch(() => undefined)
    loadSequence.current += 1
    setGameSnapshot(null)
    setSessionId(null)
    setRoomSnapshot(snapshot)
    setJoinCode(code)
    setRoomError('')
    setHomeError('')
    saveRoom({ roomId: snapshot.room.id, joinCode: code })
    setModal(null)
    window.scrollTo({ top: 0 })
  }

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
      enterRoom(created.snapshot, created.joinCode)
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
    const problem = selectedPublicRoom ? '' : getJoinCodeProblem(joinCodeInput)
    if (problem) {
      setFormError(problem)
      return
    }
    setIsSubmitting(true)
    try {
      const joined = selectedPublicRoom
        ? await joinPublicRoom(selectedPublicRoom.id, nickname)
        : await joinRoomByCode(joinCodeInput, nickname)
      enterRoom(joined, selectedPublicRoom ? null : joinCodeInput)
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
      loadSequence.current += 1
      setSessionId(null)
      setGameSnapshot(null)
      setRoomSnapshot(null)
      setJoinCode(null)
      saveRoom(null)
    } catch (error: unknown) {
      setRoomError(getErrorMessage(error))
      return
    }
    void listPublicRooms().then(setPublicRooms).catch((error: unknown) => setPublicRoomsError(getErrorMessage(error)))
  }

  async function handleStartRoom() {
    if (!roomSnapshot) return
    setRoomError('')
    setIsStartingRoom(true)
    try {
      const startedSessionId = await startRoom(roomSnapshot.room.id)
      const configuredGames = await configureSessionGames(startedSessionId, roomSnapshot.room.game_ids, roundCount)
      if (configuredGames[0]) await selectNextGame(startedSessionId, configuredGames[0].id)
      setSessionId(startedSessionId)
      await refreshGame(startedSessionId)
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
    const usesRotation = ['lucky-wheel', 'word-guess', 'best-friends-quiz', 'truth-or-dare'].includes(gameId)
    const currentPlayerId = usesRotation
      ? roomSnapshot.members[existingRounds % roomSnapshot.members.length]?.id ?? null
      : null

    await runGameAction(() => startRound(sessionGameId, {
      currentPlayerId,
      ...getRoundContent(gameId, sessionGameId, roundNumber),
    }))
  }

  async function runGameAction(action: () => Promise<unknown>) {
    setRoomError('')
    setIsGameAction(true)
    try {
      await action()
      if (sessionId) await refreshGame(sessionId)
    } catch (error: unknown) {
      setRoomError(getErrorMessage(error))
    } finally {
      setIsGameAction(false)
    }
  }

  function scrollToTop() {
    window.scrollTo({ top: 0, behavior: 'smooth' })
  }

  async function copyToClipboard(text: string, confirmation: string) {
    try {
      await navigator.clipboard.writeText(text)
      setRoomError(confirmation)
    } catch {
      setRoomError('Copie impossible. Sélectionne le code pour le copier manuellement.')
    }
  }

  return (
    <div className="app-shell">
      <header className="topbar">
        <button className="brand" type="button" aria-label="Accueil PYJAMA PARTY" onClick={scrollToTop}>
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
        {roomSnapshot && roomSnapshot.room.status === 'waiting' && (
          <Lobby
            snapshot={roomSnapshot}
            joinCode={joinCode}
            roundCount={roundCount}
            isStarting={isStartingRoom}
            error={roomError}
            onRoundCountChange={setRoundCount}
            onStart={() => void handleStartRoom()}
            onLeave={() => void handleLeaveRoom()}
            onCopyCode={() => joinCode && void copyToClipboard(joinCode, 'Code copié dans le presse-papiers.')}
            onCopyLink={() => joinCode && void copyToClipboard(getInviteLink(joinCode), 'Lien d’invitation copié dans le presse-papiers.')}
          />
        )}

        {roomSnapshot && roomSnapshot.room.status !== 'waiting' && gameSnapshot && (
          <GameRoom
            room={roomSnapshot}
            snapshot={gameSnapshot}
            error={roomError}
            isAction={isGameAction}
            onStartRound={(sessionGameId, gameId) => void handleStartGameRound(sessionGameId, gameId)}
            onSelectGame={(sessionGameId) => void runGameAction(() => selectNextGame(gameSnapshot.session.id, sessionGameId))}
            onFinishGame={(sessionGameId) => void runGameAction(() => finishGame(sessionGameId))}
            onFinishSession={() => void runGameAction(() => finishSession(gameSnapshot.session.id))}
            onLock={(roundId) => void runGameAction(() => lockRound(roundId))}
            onReveal={(roundId) => void runGameAction(() => revealRound(roundId))}
            onSkip={(roundId) => void runGameAction(() => skipRound(roundId))}
            onAnswer={(roundId, text, data) => void runGameAction(() => submitAnswer(roundId, text, data))}
            onVote={(roundId, memberId) => void runGameAction(() => submitVote(roundId, memberId))}
            onSpin={(roundId) => void runGameAction(() => spinWheel(roundId))}
            onLeave={() => void handleLeaveRoom()}
          />
        )}

        {roomSnapshot && roomSnapshot.room.status !== 'waiting' && !gameSnapshot && (
          <section className="lobby-panel"><h2>Connexion à la salle de jeu…</h2><p className="room-message" role="status">{roomError || 'Chargement de la session active.'}</p><button className="leave-button" type="button" onClick={() => void handleLeaveRoom()}>Quitter</button></section>
        )}

        {!roomSnapshot && homeError && <p className="room-message" role="alert">{homeError}</p>}

        {!roomSnapshot && <section className="hero-section">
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
            <div className="art-card card-main"><div className="art-moon"><MoonStar size={26} /></div><span>SOIRÉE</span><strong>{gameCatalog.length} jeux</strong></div>
            <div className="art-card card-float"><span>♪</span></div>
            <div className="art-card card-small"><UsersRound size={23} /></div>
          </div>
        </section>}

        <section className="games-section" id="games" aria-labelledby="games-title">
          <div className="section-heading">
            <div><span className="section-kicker">EXPLORE</span><h2 id="games-title">Des jeux pour ta soirée</h2></div>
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
                  <small>{game.available ? game.players : 'Bientôt disponible'}</small>
                </div>
                <ChevronRight className="game-arrow" size={18} />
                <span className="discover-label">Découvrir</span>
              </button>
            ))}
          </div>
        </section>

        {!roomSnapshot && <section className="public-section" aria-labelledby="public-title">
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
        </section>}
      </main>

      <nav className="mobile-nav" aria-label="Navigation mobile">
        <button className="active" type="button" onClick={scrollToTop}><Gamepad2 size={20} /><span>Accueil</span></button>
        <button type="button" disabled={roomSnapshot !== null} onClick={() => openModal('create')}><Plus size={20} /><span>Créer</span></button>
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
                        <input type="checkbox" checked={selectedGameIds.includes(game.id)} disabled={!game.available} onChange={() => toggleGame(game.id)} />
                        <span>{game.title}{game.available ? '' : ' (bientôt)'}</span>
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
                    <p>{selectedGame.players}{selectedGame.available ? '' : ' · Bientôt disponible'}</p>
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
                  <label>Code de salle<input className="code-input" value={joinCodeInput} onChange={(event) => setJoinCodeInput(normalizeJoinCode(event.target.value))} required placeholder="AB2C3D" autoComplete="off" autoCapitalize="characters" autoCorrect="off" spellCheck={false} /></label>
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
