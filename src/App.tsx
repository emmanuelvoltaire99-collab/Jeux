import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import {
  ArrowRight,
  Check,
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
  refreshRoom,
  restoreRoom,
  subscribeToRoom,
  type PublicRoom,
  type RoomSnapshot,
} from './services/supabase/rooms'
import { gameCatalog, type GameDefinition } from './data/gameCatalog'
import {
  getActiveSessionId,
  loadGameSnapshot,
  startSession,
  subscribeToGameRoom,
  type GameSnapshot,
} from './services/supabase/games'
import { keepInSync } from './services/resync'
import { getInviteLink, getJoinCodeProblem, normalizeJoinCode, takeInviteCode } from './joinCode'
import { goTo, useRoute } from './route'
import { playModes, roomLanguages } from './data/gameOptions'
import type { RoomRow } from './services/supabase/database.types'
import { Brand } from './components/Brand'
import { HomePage } from './components/HomePage'
import { Lobby } from './components/Lobby'
import { GameRoom } from './components/GameRoom'
import './App.css'
import { setLanguage, t, translate, useLanguage, type Language, type Message } from './i18n'
import { getGameGuide } from './guide'
import { getErrorMessage } from './services/errors'
import { RoomChat } from './components/RoomChat'
import { HostWatch } from './components/HostWatch'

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
  const [notice, setNotice] = useState<{ kind: 'success' | 'error', text: string } | null>(null)
  const [isOffline, setIsOffline] = useState(() => typeof navigator !== 'undefined' && !navigator.onLine)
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

  // Ignore les réponses obsolètes quand plusieurs chargements se chevauchent.
  const loadSequence = useRef(0)
  const refreshGame = useCallback(async (targetSessionId: string) => {
    loadSequence.current += 1
    const sequence = loadSequence.current
    const snapshot = await loadGameSnapshot(targetSessionId)
    if (sequence === loadSequence.current) setGameSnapshot(snapshot)
  }, [])

  const refreshCurrentGame = useCallback(() => {
    if (sessionId) void refreshGame(sessionId).catch(() => undefined)
  }, [sessionId, refreshGame])

  useEffect(() => {
    if (!sessionId || !activeRoomId) return

    let active = true
    // Une seule relecture à la fois : un signal reçu pendant la lecture en déclenche une seule après.
    let loading = false
    let pending = false
    const refresh = () => {
      if (loading) {
        pending = true
        return
      }
      loading = true
      void refreshGame(sessionId)
        .catch((error: unknown) => {
          if (active) setRoomError(getErrorMessage(error))
        })
        .finally(() => {
          loading = false
          if (active && pending) {
            pending = false
            scheduleRefresh()
          }
        })
    }
    // Regroupe les rafales : à 30 joueurs, les réponses arrivent presque ensemble.
    let timer: number | undefined
    function scheduleRefresh() {
      timer ??= window.setTimeout(() => {
        timer = undefined
        refresh()
      }, 250)
    }
    refresh()
    const unsubscribe = subscribeToGameRoom(activeRoomId, scheduleRefresh, setRoomError)
    const stopSync = keepInSync(refreshCurrentGame)

    return () => {
      active = false
      window.clearTimeout(timer)
      stopSync()
      unsubscribe()
    }
  }, [sessionId, activeRoomId, refreshGame, refreshCurrentGame])

  useEffect(() => {
    if (!activeRoomId) return
    let active = true
    const refresh = async (isQuiet = false) => {
      try {
        const updatedRoom = await refreshRoom(activeRoomId)
        if (!active) return
        setRoomSnapshot(updatedRoom)
        if (updatedRoom.room.status === 'waiting') return
        const activeSessionId = await getActiveSessionId(activeRoomId)
        if (active && activeSessionId) setSessionId(activeSessionId)
      } catch (error: unknown) {
        if (active && !isQuiet) setRoomError(getErrorMessage(error))
      }
    }
    const unsubscribe = subscribeToRoom(activeRoomId, () => void refresh(), setRoomError)
    const stopSync = keepInSync(() => void refresh(true))

    return () => {
      active = false
      stopSync()
      unsubscribe()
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
    loadSequence.current += 1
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
      loadSequence.current += 1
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
      setSessionId(startedSessionId)
      await refreshGame(startedSessionId)
      setRoomSnapshot(await refreshRoom(roomSnapshot.room.id))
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
      if (sessionId) await refreshGame(sessionId)
    } catch (error: unknown) {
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

  useEffect(() => {
    const goOffline = () => setIsOffline(true)
    const goOnline = () => {
      setIsOffline(false)
      setNotice({ kind: 'success', text: t('Connexion rétablie.') })
      if (sessionId) void refreshGame(sessionId)
    }
    window.addEventListener('offline', goOffline)
    window.addEventListener('online', goOnline)
    return () => {
      window.removeEventListener('offline', goOffline)
      window.removeEventListener('online', goOnline)
    }
  }, [sessionId, refreshGame])

  return (
    <div className={route === 'home' ? 'app-shell is-home' : 'app-shell'}>
      <header className="topbar">
        <button className="brand" type="button" aria-label={t('Accueil PYJAMA PARTY')} onClick={showHome}>
          <Brand />
        </button>
        <nav className="top-actions" aria-label={t('Navigation principale')}>
          <button className="icon-button language-button" type="button" lang={language === 'fr' ? 'en' : 'fr'} aria-label={language === 'fr' ? 'Switch to English' : 'Passer en français'} onClick={() => setLanguage(language === 'fr' ? 'en' : 'fr')}>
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
      {isOffline && <p className="connection-banner" role="alert">{t('Connexion perdue. Tes actions seront possibles dès le retour du réseau…')}</p>}
      {notice && (
        <p className={`action-toast is-${notice.kind}`} role={notice.kind === 'error' ? 'alert' : 'status'}>
          {notice.kind === 'success' ? <Check size={16} aria-hidden="true" /> : <X size={16} aria-hidden="true" />} {notice.text}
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
                  <img src={selectedGame.image} alt="" width="768" height="768" />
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
