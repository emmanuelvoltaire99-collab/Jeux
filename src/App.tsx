import { lazy, Suspense, useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import {
  ArrowRight,
  Check,
  CloudOff,
  Gamepad2,
  House,
  Moon,
  Plus,
  Sparkles,
  Sun,
  UserRound,
  Users,
  UsersRound,
  Wifi,
  X,
} from 'lucide-react'
import {
  createRoom,
  isAdultConfirmationError,
  joinPublicRoom,
  joinRoomByCode,
  getRoomJoinCode,
  leaveRoom,
  listPublicRooms,
  loadRoomState,
  restoreRoom,
  type PublicRoom,
  type RoomSnapshot,
} from './services/supabase/rooms'
import { gameCatalog, type GameDefinition } from './data/gameCatalog'
import { loadGameState, startSession, type GameSnapshot } from './services/supabase/games'
import { ensureAnonymousSession } from './services/supabase/client'
import { tracked } from './services/connection'
import { adaptivePoll, emitChatSignal, openRoomSignals, singleFlight } from './services/sync'
import { clearPendingActions, flushPendingActions, onActionSynced, PendingActionError } from './services/pendingActions'
import { forgetRoomOffline, keepGameOffline, keepRoomOffline, readRoomOffline } from './services/offlineState'
import { ConnectionStatus, PendingActions } from './components/ConnectionStatus'
import { getInviteLink, getJoinCodeProblem, normalizeJoinCode, takeInviteCode } from './joinCode'
import { goTo, useRoute } from './route'
import { playModes, roomLanguages } from './data/gameOptions'
import type { RoomRow } from './services/supabase/database.types'
import { Brand } from './components/Brand'
import { HomePage } from './components/HomePage'
import { Lobby } from './components/Lobby'
import './App.css'
import { setLanguage, t, translate, useLanguage, type Language, type Message } from './i18n'
import { getGameGuide } from './guide'
import { getErrorMessage, isNetworkFailure } from './services/errors'
import { RoomChat } from './components/RoomChat'
import { HostWatch } from './components/HostWatch'

// Les écrans de jeu (13 jeux) ne sont téléchargés qu'à l'entrée dans une salle : l'accueil s'affiche
// plus vite sur un réseau lent. Le chargement est lancé dès qu'une salle est connue.
const loadGameRoom = () => import('./components/GameRoom')
const GameRoom = lazy(() => loadGameRoom().then((module) => ({ default: module.GameRoom })))

type ModalType = 'create' | 'join' | 'profile' | 'game' | null
type RoomVisibility = 'private' | 'public'


const playModeHints: Record<string, Message> = {
  in_person: 'Tous dans la même pièce : réponses à voix haute, votes sur téléphone ou à main levée.',
  online: 'Chacun chez soi : réponses écrites, votes secrets et discussion de la salle.',
}

/** De 2 à 30 joueurs, comme la contrainte de la base. */
const roomCapacities = Array.from({ length: 29 }, (_, index) => index + 2)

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

type Theme = 'light' | 'dark'
const themeKey = 'pyjama-party-theme'

/** Le choix du joueur, sinon le réglage de l'appareil. */
function getInitialTheme(): Theme {
  const saved = window.localStorage.getItem(themeKey)
  if (saved === 'light' || saved === 'dark') return saved
  return window.matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'
}

const inviteCode = takeInviteCode()

function App() {
  const route = useRoute()
  const language = useLanguage()
  const [isRestoring, setIsRestoring] = useState(() => readSavedRoom() !== null)
  const [theme, setTheme] = useState<Theme>(getInitialTheme)
  const [modal, setModal] = useState<ModalType>(inviteCode ? 'join' : null)
  const [roomName, setRoomName] = useState('')
  const [nickname, setNickname] = useState(() => window.localStorage.getItem('pyjama-party-nickname') ?? '')
  const [joinCodeInput, setJoinCodeInput] = useState(inviteCode)
  const [visibility, setVisibility] = useState<RoomVisibility>('private')
  // Choix obligatoire de l'hôte : aucun mode n'est présélectionné.
  const [playMode, setPlayMode] = useState<RoomRow['play_mode'] | null>(null)
  // Sans choix explicite, la salle suit la langue de l'interface.
  const [chosenRoomLanguage, setChosenRoomLanguage] = useState<Language | null>(null)
  const roomLanguage = chosenRoomLanguage ?? language
  const [isAdult, setIsAdult] = useState(false)
  const [needsAdultConfirmation, setNeedsAdultConfirmation] = useState(false)
  const [isAdultConfirmed, setIsAdultConfirmed] = useState(false)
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
  // Retour visible après chaque action de jeu, et état de la connexion.
  const [notice, setNotice] = useState<{ kind: 'success' | 'error' | 'pending', text: string } | null>(null)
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

  // Les parties publiques sont relues à chaque retour sur l'accueil.
  useEffect(() => {
    if (route !== 'home') return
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
  }, [route])

  const activeRoomId = roomSnapshot?.room.id
  const gameGuide = roomSnapshot && gameSnapshot ? getGameGuide(roomSnapshot, gameSnapshot) : null

  // Évite qu'une restauration lente remplace une salle rejointe entre-temps.
  const hasEnteredRoom = useRef(false)
  // Empreintes des états affichés : le serveur ne renvoie rien tant qu'ils n'ont pas changé.
  const roomVersion = useRef<string | null>(null)
  const gameVersion = useRef<string | null>(null)
  // Lectures et signaux de la partie, partagés avec les actions et le canal de la salle.
  const loadGameRef = useRef<(() => Promise<boolean>) | undefined>(undefined)
  const gameSignalRef = useRef<(() => void) | undefined>(undefined)
  const loadRoomRef = useRef<(() => Promise<boolean>) | undefined>(undefined)

  // Restaure la salle après un rechargement de la page. Sans réseau, réaffiche le dernier état gardé.
  useEffect(() => {
    const saved = readSavedRoom()
    if (!saved) return

    let active = true
    void restoreRoom(saved.roomId)
      .then((restored) => {
        if (!active || hasEnteredRoom.current) return
        if (!restored?.data || restored.data.snapshot.room.status === 'finished') {
          saveRoom(null)
          return
        }
        roomVersion.current = restored.version
        setRoomSnapshot(restored.data.snapshot)
        setJoinCode(saved.joinCode)
        setSessionId(restored.data.sessionId)
      })
      .catch(async (error: unknown) => {
        if (!active) return
        const kept = isNetworkFailure(error) ? await readRoomOffline(saved.roomId) : null
        if (!active || hasEnteredRoom.current) return
        if (kept) {
          setRoomSnapshot(kept.room)
          setJoinCode(saved.joinCode)
          setSessionId(kept.sessionId)
          if (kept.game) setGameSnapshot(kept.game)
          return
        }
        setHomeError(getErrorMessage(error))
      })
      .finally(() => {
        if (active) setIsRestoring(false)
      })

    return () => {
      active = false
    }
  }, [])

  // La page de la salle n'a de sens que pour un joueur présent dans une salle.
  useEffect(() => {
    if (route === 'room' && !isRestoring && !activeRoomId) goTo('home', { replace: true })
  }, [route, isRestoring, activeRoomId])

  useEffect(() => {
    window.scrollTo({ top: 0 })
  }, [route])

  const refreshGameNow = useCallback(() => loadGameRef.current?.() ?? Promise.resolve(false), [])
  const refreshCurrentGame = useCallback(() => {
    void refreshGameNow().catch(() => undefined)
  }, [refreshGameNow])

  // Partie : une lecture groupée, relancée par les signaux du canal de la salle et, en secours,
  // par une relecture dont le rythme dépend de l'état du temps réel.
  useEffect(() => {
    if (!sessionId) return

    let active = true
    let isFirst = true
    gameVersion.current = null
    const load = singleFlight(async () => {
      const state = await tracked(loadGameState(sessionId, gameVersion.current))
      if (!active || !state.snapshot) return false
      gameVersion.current = state.version
      setGameSnapshot(state.snapshot)
      void ensureAnonymousSession().then((userId) => keepGameOffline(userId, state.snapshot!))
      return true
    })
    const loadQuietly = () => load().catch((error: unknown) => {
      // Coupure : l'indicateur de connexion le montre déjà, l'écran garde le dernier état.
      if (active && !isNetworkFailure(error)) setRoomError(getErrorMessage(error))
      return false
    })
    // Regroupe les rafales : à 30 joueurs, les réponses arrivent presque ensemble.
    let timer: number | undefined
    const schedule = () => {
      timer ??= window.setTimeout(() => {
        timer = undefined
        void loadQuietly()
      }, 250)
    }
    loadGameRef.current = load
    gameSignalRef.current = schedule
    void load().catch((error: unknown) => {
      if (active && isFirst) setRoomError(getErrorMessage(error))
    }).finally(() => {
      isFirst = false
    })
    const stopPoll = adaptivePoll(loadQuietly)

    return () => {
      active = false
      window.clearTimeout(timer)
      stopPoll()
      if (loadGameRef.current === load) loadGameRef.current = undefined
      if (gameSignalRef.current === schedule) gameSignalRef.current = undefined
    }
  }, [sessionId])

  // Salle : un seul canal temps réel par joueur, qui répartit les signaux (salle, partie, discussion).
  useEffect(() => {
    if (!activeRoomId) return
    let active = true
    const load = singleFlight(async () => {
      const state = await tracked(loadRoomState(activeRoomId, roomVersion.current))
      if (!active || !state.data) return false
      roomVersion.current = state.version
      const { snapshot, sessionId: activeSessionId } = state.data
      setRoomSnapshot(snapshot)
      if (activeSessionId) setSessionId(activeSessionId)
      void keepRoomOffline(snapshot, activeSessionId)
      return true
    })
    const loadQuietly = () => load().catch((error: unknown) => {
      if (active && !isNetworkFailure(error)) setRoomError(getErrorMessage(error))
      return false
    })
    let timer: number | undefined
    const schedule = () => {
      timer ??= window.setTimeout(() => {
        timer = undefined
        void loadQuietly()
      }, 250)
    }
    loadRoomRef.current = load
    const stopSignals = openRoomSignals(activeRoomId, (scope) => {
      if (scope === 'room' || scope === 'all') schedule()
      if (scope === 'game' || scope === 'all') gameSignalRef.current?.()
      if (scope === 'chat' || scope === 'all') emitChatSignal()
      // Canal (re)connecté : c'est le moment d'envoyer ce qui attendait.
      if (scope === 'all') void flushPendingActions()
    })
    const stopPoll = adaptivePoll(loadQuietly)

    return () => {
      active = false
      window.clearTimeout(timer)
      stopPoll()
      stopSignals()
      if (loadRoomRef.current === load) loadRoomRef.current = undefined
    }
  }, [activeRoomId])

  // Code d'invitation pour tous les membres, y compris ceux entrés par la liste publique.
  useEffect(() => {
    if (!activeRoomId || joinCode) return
    let active = true
    void getRoomJoinCode(activeRoomId).then((code) => {
      if (!active || !code) return
      setJoinCode(code)
      saveRoom({ roomId: activeRoomId, joinCode: code })
    }).catch(() => undefined)
    return () => {
      active = false
    }
  }, [activeRoomId, joinCode])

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
    roomVersion.current = null
    setGameSnapshot(null)
    setSessionId(null)
    setRoomSnapshot(snapshot)
    setJoinCode(code)
    setRoomError('')
    setHomeError('')
    saveRoom({ roomId: snapshot.room.id, joinCode: code })
    setModal(null)
    goTo('room')
  }

  function openModal(nextModal: ModalType) {
    setFormError('')
    setSelectedPublicRoom(null)
    setNeedsAdultConfirmation(false)
    setIsAdultConfirmed(false)
    if (nextModal !== 'game') setSelectedGame(null)
    setModal(nextModal)
  }

  function openRules(gameId: string) {
    const game = gameCatalog.find((item) => item.id === gameId)
    if (!game) return
    openModal('game')
    setSelectedGame(game)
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
      setFormError(t('Sélectionne au moins un jeu pour continuer.'))
      return
    }
    if (!playMode) {
      setFormError(t('Choisis comment vous jouez : à distance ou en présentiel.'))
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
        playMode,
        isAdult,
        language: roomLanguage,
      })
      enterRoom(created.snapshot, created.joinCode)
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
        ? await joinPublicRoom(selectedPublicRoom.id, nickname, isAdultConfirmed)
        : await joinRoomByCode(joinCodeInput, nickname, isAdultConfirmed)
      enterRoom(joined, selectedPublicRoom ? null : joinCodeInput)
    } catch (error: unknown) {
      if (isAdultConfirmationError(error)) setNeedsAdultConfirmation(true)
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
      setFormError(t('Le pseudo doit contenir au moins 2 caractères.'))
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
      void forgetRoomOffline(roomSnapshot.room.id, sessionId)
      void clearPendingActions()
      setSessionId(null)
      setGameSnapshot(null)
      setRoomSnapshot(null)
      setJoinCode(null)
      saveRoom(null)
      goTo('home', { replace: true })
    } catch (error: unknown) {
      setRoomError(getErrorMessage(error))
    }
  }

  async function handleStartRoom() {
    if (!roomSnapshot) return
    setRoomError('')
    setIsStartingRoom(true)
    try {
      const startedSessionId = await startSession(roomSnapshot.room.id, roundCount)
      // La lecture de la partie démarre avec l'identifiant ; la salle suit par son signal.
      setSessionId(startedSessionId)
      await loadRoomRef.current?.().catch(() => undefined)
    } catch (error: unknown) {
      setRoomError(getErrorMessage(error))
    } finally {
      setIsStartingRoom(false)
    }
  }

  async function runGameAction(action: () => Promise<unknown>) {
    setRoomError('')
    setNotice(null)
    setIsGameAction(true)
    try {
      await action()
      setNotice({ kind: 'success', text: t('C’est noté !') })
      // Seule la partie est relue (et rien n'est renvoyé si le signal l'a déjà fait).
      await refreshGameNow().catch(() => undefined)
    } catch (error: unknown) {
      if (error instanceof PendingActionError) {
        setNotice({ kind: 'pending', text: t('Pas de réseau : ton action est gardée et partira dès le retour de la connexion.') })
        return
      }
      const message = getErrorMessage(error)
      setRoomError(message)
      setNotice({ kind: 'error', text: translate(message) })
    } finally {
      setIsGameAction(false)
    }
  }

  function toggleTheme() {
    const next = theme === 'light' ? 'dark' : 'light'
    setTheme(next)
    window.localStorage.setItem(themeKey, next)
  }

  function showHome() {
    goTo('home')
    window.scrollTo({ top: 0, behavior: 'smooth' })
  }

  async function copyToClipboard(text: string, confirmation: string) {
    try {
      await navigator.clipboard.writeText(text)
      setRoomError(confirmation)
    } catch {
      setRoomError(t('Copie impossible. Sélectionne le code pour le copier manuellement.'))
    }
  }

  useEffect(() => {
    if (!notice) return
    const timer = window.setTimeout(() => setNotice(null), notice.kind === 'success' ? 2200 : 7000)
    return () => window.clearTimeout(timer)
  }, [notice])

  // Retour du réseau : un message discret (les lectures reprennent d'elles-mêmes).
  useEffect(() => {
    const goOnline = () => setNotice({ kind: 'success', text: t('Connexion rétablie.') })
    window.addEventListener('online', goOnline)
    return () => window.removeEventListener('online', goOnline)
  }, [])

  // Action gardée hors ligne puis acceptée par le serveur.
  useEffect(() => onActionSynced(() => {
    setNotice({ kind: 'success', text: t('Synchronisé : ton action est bien arrivée.') })
    void refreshGameNow().catch(() => undefined)
  }), [refreshGameNow])

  useEffect(() => {
    if (!activeRoomId) return
    void flushPendingActions()
    // Dans une salle, les écrans de jeu serviront bientôt : on les télécharge en avance.
    void loadGameRoom().catch(() => undefined)
  }, [activeRoomId])

  return (
    <div className={route === 'home' ? 'app-shell is-home' : 'app-shell'}>
      <header className="topbar">
        <button className="brand" type="button" aria-label={t('Accueil PYJAMA PARTY')} onClick={showHome}>
          <Brand />
        </button>
        <nav className="top-actions" aria-label={t('Navigation principale')}>
          <ConnectionStatus inRoom={route === 'room' && Boolean(activeRoomId)} />
          <button className="icon-button language-button" type="button" lang={language === 'fr' ? 'en' : 'fr'} aria-label={language === 'fr' ? 'Switch to English' : 'Passer en français'} onClick={() => void setLanguage(language === 'fr' ? 'en' : 'fr')}>
            {language === 'fr' ? 'EN' : 'FR'}
          </button>
          <button className="icon-button" type="button" aria-label={theme === 'light' ? t('Activer le thème sombre') : t('Activer le thème clair')} onClick={toggleTheme}>
            {theme === 'light' ? <Moon size={19} /> : <Sun size={19} />}
          </button>
          <button className="profile-button" type="button" aria-label={t('Ouvrir le profil')} onClick={() => openModal('profile')}><UserRound size={18} /></button>
        </nav>
      </header>

      <main>
        {route === 'room' && !roomSnapshot && <p className="room-message" role="status">{t('Retour dans ta salle…')}</p>}

        {route === 'room' && roomSnapshot && <HostWatch room={roomSnapshot} />}
        {route === 'room' && <PendingActions />}

        {route === 'room' && roomSnapshot?.room.status === 'waiting' && (
          <Lobby
            snapshot={roomSnapshot}
            joinCode={joinCode}
            roundCount={roundCount}
            isStarting={isStartingRoom}
            error={translate(roomError)}
            onRoundCountChange={setRoundCount}
            onStart={() => void handleStartRoom()}
            onLeave={() => void handleLeaveRoom()}
            onShowRules={openRules}
            onCopyCode={() => joinCode && void copyToClipboard(joinCode, t('Code copié dans le presse-papiers.'))}
            onCopyLink={() => joinCode && void copyToClipboard(getInviteLink(joinCode), t('Lien d’invitation copié dans le presse-papiers.'))}
          />
        )}

        {route === 'room' && roomSnapshot && roomSnapshot.room.status !== 'waiting' && gameSnapshot && (
          <Suspense fallback={<section className="lobby-panel"><h2>{t('Connexion à la salle de jeu…')}</h2><p className="room-message" role="status">{t('Chargement de la session active.')}</p></section>}>
          <GameRoom
            room={roomSnapshot}
            snapshot={gameSnapshot}
            error={translate(roomError)}
            isAction={isGameAction}
            onAction={(action) => void runGameAction(action)}
            onRefresh={refreshCurrentGame}
            onShowRules={openRules}
            onLeave={() => void handleLeaveRoom()}
            joinCode={joinCode}
            onCopyCode={() => joinCode && void copyToClipboard(joinCode, t('Code copié dans le presse-papiers.'))}
            onCopyLink={() => joinCode && void copyToClipboard(getInviteLink(joinCode), t('Lien d’invitation copié dans le presse-papiers.'))}
          />
          </Suspense>
        )}

        {route === 'room' && roomSnapshot && roomSnapshot.room.status !== 'waiting' && !gameSnapshot && (
          <section className="lobby-panel"><h2>{t('Connexion à la salle de jeu…')}</h2><p className="room-message" role="status">{translate(roomError) || t('Chargement de la session active.')}</p><button className="leave-button" type="button" onClick={() => void handleLeaveRoom()}>{t('Quitter')}</button></section>
        )}

        {route === 'home' && (
          <HomePage
            activeRoomName={roomSnapshot?.room.name ?? null}
            error={translate(homeError)}
            publicRooms={publicRooms}
            publicRoomsError={translate(publicRoomsError)}
            onCreate={(mode) => {
              setPlayMode(mode ?? null)
              openModal('create')
            }}
            onJoin={(code) => {
              setJoinCodeInput(code)
              openModal('join')
            }}
            onJoinPublicRoom={(room) => {
              openModal('join')
              setSelectedPublicRoom(room)
            }}
            onReturnToRoom={() => goTo('room')}
            onShowRules={openRules}
          />
        )}
      </main>
      {notice && (
        <p className={`action-toast is-${notice.kind}`} role={notice.kind === 'error' ? 'alert' : 'status'}>
          {notice.kind === 'success' && <Check size={16} aria-hidden="true" />}
          {notice.kind === 'pending' && <CloudOff size={16} aria-hidden="true" />}
          {notice.kind === 'error' && <X size={16} aria-hidden="true" />} {notice.text}
          {notice.kind === 'error' && <button type="button" aria-label={t('Fermer')} onClick={() => setNotice(null)}><X size={14} /></button>}
        </p>
      )}

      {route === 'room' && roomSnapshot && roomSnapshot.room.status !== 'finished' && <RoomChat key={roomSnapshot.room.id} room={roomSnapshot} />}

      <footer className="footer"><Brand /><p>Play together. Laugh together.</p></footer>

      <nav className="mobile-nav" aria-label={t('Navigation mobile')}>
        <button className={route === 'home' ? 'active' : undefined} type="button" onClick={showHome}><House size={20} /><span>{t('Accueil')}</span></button>
        {roomSnapshot
          ? <button className={route === 'room' ? 'active' : undefined} type="button" onClick={() => goTo('room')}><span className={gameGuide?.isMyTurn && route !== 'room' ? 'nav-icon has-dot' : 'nav-icon'}><Gamepad2 size={20} /></span><span>{t('Salle')}</span></button>
          : <button type="button" onClick={() => openModal('create')}><Plus size={20} /><span>{t('Créer')}</span></button>}
        <button type="button" onClick={() => openModal('profile')}><UserRound size={20} /><span>{t('Profil')}</span></button>
      </nav>

      {modal && (
        <div className="modal-backdrop" role="presentation" onMouseDown={() => !isSubmitting && setModal(null)}>
          <section className="modal" role="dialog" aria-modal="true" aria-labelledby="modal-title" onMouseDown={(event) => event.stopPropagation()}>
            <button className="modal-close" type="button" aria-label={t('Fermer')} disabled={isSubmitting} onClick={() => setModal(null)}><X size={18} /></button>
            {modal === 'create' ? (
              <form onSubmit={(event) => void handleCreateRoom(event)}>
                <span className="modal-icon"><Sparkles size={22} /></span>
                <h2 id="modal-title">{t('Créer une partie')}</h2>
                <p>{t('Configure ta salle et invite tes amis avec un code sécurisé.')}</p>
                <label>{t('Nom de la salle')}<input value={roomName} onChange={(event) => setRoomName(event.target.value)} minLength={2} maxLength={48} required placeholder={t('Ex. Soirée des champions')} /></label>
                <label>{t('Ton pseudo')}<input value={nickname} onChange={(event) => setNickname(event.target.value)} minLength={2} maxLength={24} required placeholder={t('Comment t’appelles-tu ?')} /></label>
                <fieldset className="choice-fieldset">
                  <legend>{t('Accès à la salle')}</legend>
                  <label className="choice-card"><input type="radio" name="visibility" value="private" checked={visibility === 'private'} onChange={() => setVisibility('private')} /><span>{t('Privée')}<small>{t('Sur invitation ou avec le code')}</small></span></label>
                  <label className="choice-card"><input type="radio" name="visibility" value="public" checked={visibility === 'public'} onChange={() => setVisibility('public')} /><span>{t('Publique')}<small>{t('Visible dans la liste des parties')}</small></span></label>
                </fieldset>
                <fieldset className="choice-fieldset mode-fieldset">
                  <legend>{t('Mode de participation')} <small>{t('obligatoire, fixé pour toute la soirée')}</small></legend>
                  {playModes.map((mode) => {
                    const Icon = mode.id === 'online' ? Wifi : Users
                    return (
                      <label className={playMode === mode.id ? 'choice-card mode-card is-selected' : 'choice-card mode-card'} key={mode.id}>
                        <input type="radio" name="play-mode" value={mode.id} required checked={playMode === mode.id} onChange={() => setPlayMode(mode.id as RoomRow['play_mode'])} />
                        <Icon size={26} aria-hidden="true" />
                        <span>{t(mode.label)}<small>{t(playModeHints[mode.id])}</small></span>
                      </label>
                    )
                  })}
                </fieldset>
                <fieldset className="choice-fieldset language-fieldset">
                  <legend>{t('Langue des questions')}</legend>
                  {roomLanguages.map((item) => (
                    <label className="choice-card" key={item.id}><input type="radio" name="room-language" value={item.id} checked={roomLanguage === item.id} onChange={() => setChosenRoomLanguage(item.id)} /><span lang={item.id}>{item.label}</span></label>
                  ))}
                </fieldset>
                <label className="choice-card adult-choice"><input type="checkbox" checked={isAdult} onChange={(event) => setIsAdult(event.target.checked)} /><span>{t('Version adulte (18+)')}<small>{t('Séduction, fantasmes et sexualité, sans tabou. L’hôte règle le niveau à chaque jeu. Je confirme que tous les joueurs ont 18 ans ou plus.')}</small></span></label>
                <label>{t('Nombre maximum de joueurs')}
                  <select value={maxPlayers} onChange={(event) => setMaxPlayers(Number(event.target.value))}>
                    {roomCapacities.map((count) => <option key={count} value={count}>{t('{count} joueurs', { count })}</option>)}
                  </select>
                </label>
                <fieldset className="games-fieldset">
                  <legend>{t('Mini-jeux ({count} sélectionnés)', { count: selectedGameIds.length })}</legend>
                  <div className="game-options">
                    {gameCatalog.map((game) => (
                      <label className="game-option" key={game.id}>
                        <input type="checkbox" checked={selectedGameIds.includes(game.id)} onChange={() => toggleGame(game.id)} />
                        <span>{t(game.title)}</span>
                      </label>
                    ))}
                  </div>
                </fieldset>
                {formError && <p className="form-error" role="alert">{translate(formError)}</p>}
                <button className="primary-button modal-submit" type="submit" disabled={isSubmitting}>
                  {isSubmitting ? t('Création…') : t('Créer la salle')} <ArrowRight size={18} />
                </button>
              </form>
            ) : modal === 'game' && selectedGame ? (
              <article className="game-detail">
                <div className="game-detail-hero">
                  <img src={selectedGame.image} alt="" width="512" height="512" decoding="async" />
                  <div className="game-detail-heading">
                    <span className="section-kicker">{t(selectedGame.category)}</span>
                    <h2 id="modal-title">{t(selectedGame.title)}</h2>
                    <p>{t(selectedGame.players)}</p>
                  </div>
                </div>
                <p className="game-detail-description">{t(selectedGame.description)}</p>
                <section>
                  <h3>{t('Objectif')}</h3>
                  <p>{t(selectedGame.objective)}</p>
                </section>
                <section>
                  <h3>{t('Règles')}</h3>
                  <ul>{selectedGame.rules.map((rule) => <li key={rule}>{t(rule)}</li>)}</ul>
                </section>
                <section>
                  <h3>{t('Comment jouer')}</h3>
                  <ol>{selectedGame.howToPlay.map((step) => <li key={step}>{t(step)}</li>)}</ol>
                </section>
              </article>
            ) : modal === 'join' ? (
              <form onSubmit={(event) => void handleJoinRoom(event)}>
                <span className="modal-icon"><UsersRound size={22} /></span>
                <h2 id="modal-title">{selectedPublicRoom ? t('Rejoindre {name}', { name: selectedPublicRoom.name }) : t('Rejoindre une partie')}</h2>
                <p>{selectedPublicRoom ? t('Choisis ton pseudo pour entrer dans la salle.') : t('Saisis le code partagé par l’organisateur.')}</p>
                {!selectedPublicRoom && (
                  <label>{t('Code de salle')}<input className="code-input" value={joinCodeInput} onChange={(event) => setJoinCodeInput(normalizeJoinCode(event.target.value))} required placeholder="AB2C3D" autoComplete="off" autoCapitalize="characters" autoCorrect="off" spellCheck={false} /></label>
                )}
                <label>{t('Ton pseudo')}<input value={nickname} onChange={(event) => setNickname(event.target.value)} minLength={2} maxLength={24} required placeholder={t('Comment t’appelles-tu ?')} /></label>
                {(needsAdultConfirmation || selectedPublicRoom?.is_adult) && (
                  <label className="choice-card adult-choice"><input type="checkbox" checked={isAdultConfirmed} onChange={(event) => setIsAdultConfirmed(event.target.checked)} required /><span>{t('J’ai 18 ans ou plus')}<small>{t('Les questions peuvent être crues et parler de sexualité. Tu peux toujours passer.')}</small></span></label>
                )}
                {formError && <p className="form-error" role="alert">{translate(formError)}</p>}
                <button className="primary-button modal-submit" type="submit" disabled={isSubmitting}>
                  {isSubmitting ? t('Connexion…') : t('Rejoindre la salle')} <ArrowRight size={18} />
                </button>
              </form>
            ) : (
              <form onSubmit={handleSaveProfile}>
                <span className="modal-icon"><UserRound size={22} /></span>
                <h2 id="modal-title">{t('Ton profil')}</h2>
                <p>{t('Choisis le pseudo affiché quand tu rejoins une partie. Il est enregistré sur cet appareil.')}</p>
                <label>{t('Ton pseudo')}<input value={nickname} onChange={(event) => setNickname(event.target.value)} minLength={2} maxLength={24} required placeholder={t('Comment t’appelles-tu ?')} /></label>
                {formError && <p className="form-error" role="alert">{translate(formError)}</p>}
                <button className="primary-button modal-submit" type="submit">{t('Enregistrer')} <Check size={18} /></button>
              </form>
            )}
          </section>
        </div>
      )}
    </div>
  )
}

export default App
