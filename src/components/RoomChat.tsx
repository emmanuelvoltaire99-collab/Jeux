import { useCallback, useEffect, useRef, useState, type FormEvent } from 'react'
import { MessageCircle, Send, Trash2, X } from 'lucide-react'
import type { RoomSnapshot } from '../services/supabase/rooms'
import type { RoomMessageRow } from '../services/supabase/database.types'
import { deleteMessage, loadMessages, sendMessage } from '../services/supabase/chat'
import { adaptivePoll, onChatSignal } from '../services/sync'
import { getErrorMessage } from '../services/errors'
import { t, translate } from '../i18n'

const maxLength = 300
const seenKey = (roomId: string) => `pyjama-party-chat-seen:${roomId}`

/** Discussion de la salle : un bouton flottant et un panneau. Les messages arrivent en temps réel. */
export function RoomChat({ room }: { room: RoomSnapshot }) {
  const roomId = room.room.id
  const isHost = room.room.host_id === room.currentUserId
  const me = room.members.find((member) => member.user_id === room.currentUserId)
  const [isOpen, setIsOpen] = useState(room.room.play_mode === 'online' && window.innerWidth >= 1100)
  const [messages, setMessages] = useState<RoomMessageRow[]>([])
  const [text, setText] = useState('')
  const [error, setError] = useState('')
  const [isSending, setIsSending] = useState(false)
  const [seenAt, setSeenAt] = useState(() => localStorage.getItem(seenKey(roomId)) ?? '')
  const listRef = useRef<HTMLOListElement>(null)

  const isOpenRef = useRef(isOpen)
  const markSeen = useCallback((list: RoomMessageRow[]) => {
    const lastAt = list.at(-1)?.created_at
    if (!lastAt) return
    localStorage.setItem(seenKey(roomId), lastAt)
    setSeenAt((previous) => lastAt > previous ? lastAt : previous)
  }, [roomId])

  // Renvoie `true` si la liste a changé (la relecture de secours ralentit sinon).
  const lastSeenList = useRef('')
  const refresh = useCallback(() => loadMessages(roomId)
    .then((list) => {
      const signature = `${list.length}:${list.at(-1)?.id ?? ''}:${list[0]?.id ?? ''}`
      const changed = signature !== lastSeenList.current
      lastSeenList.current = signature
      if (changed) setMessages(list)
      if (isOpenRef.current) markSeen(list)
      return changed
    }), [roomId, markSeen])

  useEffect(() => {
    let timer: number | undefined
    const schedule = () => {
      timer ??= window.setTimeout(() => {
        timer = undefined
        void refresh().catch(() => undefined)
      }, 200)
    }
    lastSeenList.current = ''
    void refresh().catch(() => undefined)
    // Pas de canal propre : les signaux de discussion arrivent par le canal unique de la salle.
    const stopSignals = onChatSignal(schedule)
    const stopPoll = adaptivePoll(refresh, 120_000)
    return () => {
      window.clearTimeout(timer)
      stopPoll()
      stopSignals()
    }
  }, [roomId, refresh])

  const lastAt = messages.at(-1)?.created_at ?? ''
  useEffect(() => {
    isOpenRef.current = isOpen
    if (isOpen) listRef.current?.scrollTo({ top: listRef.current.scrollHeight })
  }, [isOpen, lastAt])

  function toggle(open: boolean) {
    setIsOpen(open)
    if (open) markSeen(messages)
  }

  const unread = isOpen ? 0 : messages.filter((message) => message.created_at > seenAt && message.member_id !== me?.id).length

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!text.trim() || isSending) return
    setIsSending(true)
    try {
      await sendMessage(roomId, text)
      setText('')
      setError('')
      refresh()
    } catch (caught: unknown) {
      setError(translate(getErrorMessage(caught)))
    } finally {
      setIsSending(false)
    }
  }

  const nameOf = (memberId: string) => room.members.find((member) => member.id === memberId)?.nickname ?? t('Ancien joueur')
  const timeOf = (date: string) => new Date(date).toLocaleTimeString(document.documentElement.lang, { hour: '2-digit', minute: '2-digit' })

  return (
    <>
      <button
        type="button"
        className={isOpen ? 'chat-toggle is-open' : 'chat-toggle'}
        aria-expanded={isOpen}
        aria-controls="room-chat"
        aria-label={unread > 0 ? t('Discussion, {count} nouveau(x) message(s)', { count: unread }) : t('Discussion')}
        onClick={() => toggle(!isOpen)}
      >
        <MessageCircle size={22} aria-hidden="true" />
        {unread > 0 && <span className="chat-unread" aria-hidden="true">{unread > 9 ? '9+' : unread}</span>}
      </button>

      {isOpen && (
        <section id="room-chat" className="chat-panel" aria-labelledby="chat-title">
          <header>
            <h2 id="chat-title">{t('Discussion')}</h2>
            <button type="button" className="icon-button" aria-label={t('Fermer la discussion')} onClick={() => toggle(false)}><X size={17} /></button>
          </header>
          <ol ref={listRef} className="chat-list" aria-live="polite">
            {messages.length === 0 && <li className="chat-empty">{t('Aucun message. Lance la conversation !')}</li>}
            {messages.map((message) => {
              const isMine = message.member_id === me?.id
              return (
                <li key={message.id} className={isMine ? 'is-mine' : undefined}>
                  <span className="chat-meta"><strong>{isMine ? t('Toi') : nameOf(message.member_id)}</strong> {timeOf(message.created_at)}</span>
                  <p>{message.body}</p>
                  {(isMine || isHost) && (
                    <button type="button" className="chat-delete" aria-label={t('Supprimer le message')} onClick={() => void deleteMessage(message.id).then(refresh).catch((caught: unknown) => setError(translate(getErrorMessage(caught))))}>
                      <Trash2 size={13} aria-hidden="true" />
                    </button>
                  )}
                </li>
              )
            })}
          </ol>
          {error && <p className="chat-error" role="alert">{error}</p>}
          <form className="chat-form" onSubmit={(event) => void handleSubmit(event)}>
            <input
              value={text}
              onChange={(event) => setText(event.target.value)}
              maxLength={maxLength}
              placeholder={t('Écris à la salle…')}
              aria-label={t('Message')}
              autoComplete="off"
              enterKeyHint="send"
            />
            <button type="submit" className="icon-button" aria-label={t('Envoyer')} disabled={isSending || !text.trim()}><Send size={17} /></button>
          </form>
        </section>
      )}
    </>
  )
}
