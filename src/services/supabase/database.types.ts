export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type RoomRow = {
  id: string
  host_id: string
  name: string
  visibility: 'private' | 'public'
  status: 'waiting' | 'starting' | 'playing' | 'voting' | 'revealing' | 'finished'
  max_players: number
  created_at: string
  started_at: string | null
  finished_at: string | null
}

export type RoomMemberRow = {
  id: string
  room_id: string
  user_id: string
  nickname: string
  avatar_key: string
  status: 'active' | 'left' | 'kicked'
  joined_at: string
  last_seen_at: string
}

type Table<Row> = {
  Row: Row
  Insert: Partial<Row>
  Update: Partial<Row>
  Relationships: []
}

export interface Database {
  public: {
    Tables: {
      rooms: Table<RoomRow>
      room_members: Table<RoomMemberRow>
    }
    Views: Record<string, never>
    Functions: {
      create_room: {
        Args: {
          p_name: string
          p_visibility: 'private' | 'public'
          p_max_players: number
          p_game_ids: string[]
          p_nickname: string
          p_avatar_key?: string
        }
        Returns: { room_id: string; join_code: string }[]
      }
      join_room_by_code: {
        Args: { p_code: string; p_nickname: string; p_avatar_key?: string }
        Returns: string | null
      }
      join_public_room: {
        Args: { p_room_id: string; p_nickname: string; p_avatar_key?: string }
        Returns: string
      }
      list_public_rooms: {
        Args: Record<string, never>
        Returns: {
          id: string
          name: string
          max_players: number
          member_count: number
          host_nickname: string
          created_at: string
        }[]
      }
      leave_room: {
        Args: { p_room_id: string }
        Returns: undefined
      }
      start_room: {
        Args: { p_room_id: string }
        Returns: string
      }
    }
    Enums: Record<string, never>
    CompositeTypes: Record<string, never>
  }
}
