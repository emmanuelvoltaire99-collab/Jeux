import type { RealtimeChannel } from '@supabase/supabase-js'
import { getSupabaseClient } from './client'
import type { RoomMessageRow } from './database.types'

const historySize = 100

/** Derniers messages de la salle, du plus ancien au plus récent. */
export async function loadMessages(roomId: string): Promise<RoomMessageRow[]> {
  const { data, error } = await getSupabaseClient()
    .from('room_messages')
    .select('*')
    .eq('room_id', roomId)
    .order('created_at', { ascending: false })
    .limit(historySize)
  if (error) throw error
  return data.reverse()
}

export async function sendMessage(roomId: string, body: string): Promise<void> {
  const { error } = await getSupabaseClient().rpc('send_room_message', { p_room_id: roomId, p_body: body })
  if (error) throw error
}

export async function deleteMessage(messageId: string): Promise<void> {
  const { error } = await getSupabaseClient().rpc('delete_room_message', { p_message_id: messageId })
  if (error) throw error
}

/** Prévient à chaque message ajouté ou retiré, et une fois l’écoute prête pour rattraper les messages manqués. */
export function subscribeToMessages(roomId: string, onChange: () => void): () => void {
  const supabase = getSupabaseClient()
  const channel: RealtimeChannel = supabase
    .channel(`chat:${roomId}`)
    .on('postgres_changes', { event: '*', schema: 'public', table: 'room_messages', filter: `room_id=eq.${roomId}` }, onChange)
    .on('system', {}, (message: { extension?: string, status?: string }) => {
      if (message.extension === 'postgres_changes' && message.status === 'ok') onChange()
    })
    .subscribe()
  return () => {
    void supabase.removeChannel(channel)
  }
}

/** Signe de vie ; renvoie depuis combien de secondes l'hôte est silencieux. */
export async function touchPresence(roomId: string): Promise<number | null> {
  const { data, error } = await getSupabaseClient().rpc('touch_presence', { p_room_id: roomId })
  if (error) throw error
  return data.host_idle_seconds
}

export async function claimHost(roomId: string): Promise<void> {
  const { error } = await getSupabaseClient().rpc('claim_host', { p_room_id: roomId })
  if (error) throw error
}
