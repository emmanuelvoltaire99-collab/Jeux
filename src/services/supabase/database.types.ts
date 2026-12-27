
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
  game_ids: string[]
  play_mode: 'in_person' | 'online'
  is_adult: boolean
  language: 'fr' | 'en'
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

export type GameSessionRow = {
  id: string
  room_id: string
  status: 'active' | 'finished'
  created_at: string
  finished_at: string | null
}

export type GameSessionGameRow = {
  id: string
  session_id: string
  game_id: string
  round_count: number
  status: 'pending' | 'active' | 'completed' | 'skipped' | 'cancelled'
  settings: Json
  /** Ordre dans le programme de la soirée. */
  position: number
  /** État public d'un jeu sans manches (Killer) : jamais de secret. */
  state: Json
  selected_by_member_id: string | null
  started_at: string | null
  finished_at: string | null
  created_at: string
}

export type RoomMessageRow = {
  id: string
  room_id: string
  member_id: string
  body: string
  created_at: string
}

export type GameRoundRow = {
  id: string
  session_game_id: string
  round_number: number
  status: 'ready' | 'active' | 'locked' | 'revealed' | 'skipped'
  current_player_id: string | null
  content_id: string | null
  round_data: Json
  secret_data: Json
  started_at: string | null
  locked_at: string | null
  revealed_at: string | null
  finished_at: string | null
  created_at: string
}

export type GameContentRow = {
  id: string
  game_id: string
  content_type: string
  source: 'built_in' | 'custom'
  language: string
  difficulty: 'easy' | 'medium' | 'hard' | null
  room_id: string | null
  created_by_member_id: string | null
  payload: Json
  approval_status: 'pending' | 'approved' | 'rejected'
  is_active: boolean
  modes: string[]
  is_adult: boolean
  created_at: string
  updated_at: string
}

export type GameAnswerRow = {
  id: string
  round_id: string
  member_id: string
  answer_text: string | null
  answer_data: Json
  submitted_at: string
  updated_at: string
}

export type GameVoteRow = {
  id: string
  round_id: string
  voter_member_id: string
  target_member_id: string
  created_at: string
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
      game_sessions: Table<GameSessionRow>
      game_session_games: Table<GameSessionGameRow>
      game_rounds: Table<GameRoundRow>
      game_content: Table<GameContentRow>
      game_answers: Table<GameAnswerRow>
      game_votes: Table<GameVoteRow>
      room_messages: Table<RoomMessageRow>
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
          p_play_mode?: 'in_person' | 'online'
          p_is_adult?: boolean
          p_language?: 'fr' | 'en'
        }
        Returns: { room_id: string; join_code: string }[]
      }
      join_room_by_code: {
        Args: {
          p_code: string
          p_nickname: string
          p_avatar_key?: string
          p_adult_confirmed?: boolean
        }
        Returns: string | null
      }
      join_public_room: {
        Args: {
          p_room_id: string
          p_nickname: string
          p_avatar_key?: string
          p_adult_confirmed?: boolean
        }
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
          play_mode: 'in_person' | 'online'
          is_adult: boolean
          language: 'fr' | 'en'
          status: RoomRow['status']
        }[]
      }
      add_program_game: {
        Args: { p_session_id: string, p_game_id: string }
        Returns: GameSessionGameRow
      }
      replay_game: {
        Args: { p_session_game_id: string }
        Returns: GameSessionGameRow
      }
      cancel_game: {
        Args: { p_session_game_id: string }
        Returns: GameSessionGameRow
      }
      reorder_program: {
        Args: { p_session_id: string, p_session_game_ids: string[] }
        Returns: undefined
      }
      send_room_message: {
        Args: { p_room_id: string, p_body: string }
        Returns: RoomMessageRow
      }
      delete_room_message: {
        Args: { p_message_id: string }
        Returns: undefined
      }
      get_room_join_code: {
        Args: { p_room_id: string }
        Returns: string | null
      }
      touch_presence: {
        Args: { p_room_id: string }
        Returns: { host_idle_seconds: number | null }
      }
      claim_host: {
        Args: { p_room_id: string }
        Returns: undefined
      }
      get_my_killer_card: {
        Args: { p_session_game_id: string }
        Returns: Json
      }
      claim_killer_kill: {
        Args: { p_session_game_id: string, p_how?: string, p_channel?: 'in_person' | 'online' }
        Returns: undefined
      }
      cancel_killer_claim: {
        Args: { p_session_game_id: string }
        Returns: undefined
      }
      change_killer_mission: {
        Args: { p_session_game_id: string }
        Returns: undefined
      }
      quit_killer: {
        Args: { p_session_game_id: string }
        Returns: undefined
      }
      stop_killer: {
        Args: { p_session_game_id: string }
        Returns: undefined
      }
      get_killer_admin: {
        Args: { p_session_game_id: string }
        Returns: Json
      }
      get_killer_results: {
        Args: { p_session_game_id: string }
        Returns: Json
      }
      answer_killer_claim: {
        Args: { p_claim_id: string, p_accept: boolean }
        Returns: undefined
      }
      resolve_killer_claim: {
        Args: { p_claim_id: string, p_accept: boolean }
        Returns: undefined
      }
      submit_two_truths: {
        Args: { p_round_id: string, p_statements: string[], p_lie: number }
        Returns: undefined
      }
      vote_two_truths: {
        Args: { p_round_id: string, p_choice: number }
        Returns: undefined
      }
      pass_two_truths: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      reveal_two_truths: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      get_werewolf_card: {
        Args: { p_round_id: string }
        Returns: Json
      }
      werewolf_wolf_vote: {
        Args: { p_round_id: string, p_target_member_id: string }
        Returns: undefined
      }
      werewolf_seer_look: {
        Args: { p_round_id: string, p_target_member_id: string }
        Returns: string
      }
      werewolf_witch_act: {
        Args: { p_round_id: string, p_heal: boolean, p_poison_member_id: string | null }
        Returns: undefined
      }
      werewolf_day_vote: {
        Args: { p_round_id: string, p_target_member_id: string }
        Returns: undefined
      }
      advance_werewolf: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      get_impostor_card: {
        Args: { p_round_id: string }
        Returns: { role: 'player' | 'impostor' | 'spectator', word?: string }
      }
      submit_impostor_clue: {
        Args: { p_round_id: string, p_text: string }
        Returns: undefined
      }
      mark_found_aloud: {
        Args: { p_round_id: string, p_member_id: string, p_found: boolean }
        Returns: undefined
      }
      record_hand_votes: {
        Args: { p_round_id: string, p_target_member_id: string, p_voter_ids: string[] }
        Returns: undefined
      }
      get_game_state: {
        Args: { p_session_id: string, p_known?: string }
        Returns: Json
      }
      get_room_state: {
        Args: { p_room_id: string, p_known?: string }
        Returns: Json
      }
      get_dlm_key: {
        Args: { p_round_id: string }
        Returns: Json
      }
      give_dlm_clue: {
        Args: { p_round_id: string, p_word: string | null, p_number: number }
        Returns: undefined
      }
      pick_dlm_card: {
        Args: { p_round_id: string, p_index: number }
        Returns: string
      }
      end_dlm_turn: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      vote_impostor: {
        Args: { p_round_id: string, p_target_member_id: string }
        Returns: undefined
      }
      guess_impostor_word: {
        Args: { p_round_id: string, p_text: string }
        Returns: undefined
      }
      advance_impostor: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      mark_impostor_clue_spoken: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      designate_impostor_suspect: {
        Args: { p_round_id: string, p_member_id: string }
        Returns: undefined
      }
      judge_impostor_guess: {
        Args: { p_round_id: string, p_found: boolean }
        Returns: undefined
      }
      leave_room: {
        Args: { p_room_id: string }
        Returns: undefined
      }
      submit_answer: {
        Args: {
          p_round_id: string
          p_answer_text?: string | null
          p_answer_data?: Json
        }
        Returns: GameAnswerRow
      }
      submit_vote: {
        Args: {
          p_round_id: string
          p_target_member_id: string
        }
        Returns: GameVoteRow
      }
      lock_round: {
        Args: { p_round_id: string }
        Returns: GameRoundRow
      }
      reveal_round: {
        Args: { p_round_id: string }
        Returns: GameRoundRow
      }
      skip_round: {
        Args: { p_round_id: string }
        Returns: GameRoundRow
      }
      finish_game: {
        Args: { p_session_game_id: string }
        Returns: GameSessionGameRow
      }
      finish_session: {
        Args: { p_session_id: string }
        Returns: GameSessionRow
      }
      get_round_secret: {
        Args: { p_round_id: string }
        Returns: Json
      }
      close_round: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      spin_wheel: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      pass_challenge: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      pass_word: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      pass_answer: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      confirm_word_found: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      reveal_word_hint: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      send_word_clue: {
        Args: { p_round_id: string, p_text: string }
        Returns: undefined
      }
      submit_challenge_response: {
        Args: { p_round_id: string, p_text: string }
        Returns: undefined
      }
      play_clip: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      sharpen_photo: {
        Args: { p_round_id: string }
        Returns: undefined
      }
      draw_truth_or_dare: {
        Args: { p_round_id: string, p_choice: 'truth' | 'dare' }
        Returns: undefined
      }
      submit_photo: {
        Args: { p_round_id: string, p_answer: string }
        Returns: undefined
      }
      start_session: {
        Args: { p_room_id: string, p_round_count?: number }
        Returns: string
      }
      start_game: {
        Args: { p_session_game_id: string, p_round_count: number, p_settings?: Json }
        Returns: GameSessionGameRow
      }
      start_next_round: {
        Args: { p_session_game_id: string }
        Returns: string
      }
      server_now: {
        Args: Record<string, never>
        Returns: string
      }
      add_custom_content: {
        Args: {
          p_room_id: string
          p_game_id: string
          p_content_type: string
          p_text: string
          p_level?: string | null
        }
        Returns: undefined
      }
      delete_custom_content: {
        Args: { p_content_id: string }
        Returns: undefined
      }
      get_round_results: {
        Args: { p_round_id: string }
        Returns: Json
      }
    }
    Enums: Record<string, never>
    CompositeTypes: Record<string, never>
  }
}
