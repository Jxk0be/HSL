export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "17.1"
  }
  public: {
    Tables: {
      achievements: {
        Row: {
          active: boolean
          backfilled_at: string | null
          created_at: string
          created_by: string | null
          description: string
          icon: string
          id: string
          image_url: string | null
          metric: string
          mode_id: string | null
          name: string
          rarity: string
          season_id: string | null
          sort_order: number
          target: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          backfilled_at?: string | null
          created_at?: string
          created_by?: string | null
          description: string
          icon?: string
          id?: string
          image_url?: string | null
          metric: string
          mode_id?: string | null
          name: string
          rarity?: string
          season_id?: string | null
          sort_order?: number
          target?: number
          updated_at?: string
        }
        Update: {
          active?: boolean
          backfilled_at?: string | null
          created_at?: string
          created_by?: string | null
          description?: string
          icon?: string
          id?: string
          image_url?: string | null
          metric?: string
          mode_id?: string | null
          name?: string
          rarity?: string
          season_id?: string | null
          sort_order?: number
          target?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "achievements_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "achievements_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "achievements_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "achievements_mode_id_fkey"
            columns: ["mode_id"]
            isOneToOne: false
            referencedRelation: "game_modes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "achievements_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      announcement_posts: {
        Row: {
          discord_channel_id: string | null
          discord_message_id: string | null
          id: string
          key: string
          occurrence: string
          posted_at: string
          posted_by: string | null
          season_id: string
        }
        ComputedFields: never
        Insert: {
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          key: string
          occurrence: string
          posted_at?: string
          posted_by?: string | null
          season_id: string
        }
        Update: {
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          key?: string
          occurrence?: string
          posted_at?: string
          posted_by?: string | null
          season_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "announcement_posts_posted_by_fkey"
            columns: ["posted_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "announcement_posts_posted_by_fkey"
            columns: ["posted_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "announcement_posts_posted_by_fkey"
            columns: ["posted_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "announcement_posts_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      announcement_settings: {
        Row: {
          auto: boolean
          key: string
          updated_at: string
          updated_by: string | null
        }
        ComputedFields: never
        Insert: {
          auto?: boolean
          key: string
          updated_at?: string
          updated_by?: string | null
        }
        Update: {
          auto?: boolean
          key?: string
          updated_at?: string
          updated_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "announcement_settings_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "announcement_settings_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "announcement_settings_updated_by_fkey"
            columns: ["updated_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      app_settings: {
        Row: {
          key: string
          updated_at: string
          value: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          key: string
          updated_at?: string
          value: NonNullable<Json>
        }
        Update: {
          key?: string
          updated_at?: string
          value?: NonNullable<Json>
        }
        Relationships: []
      }
      audit_log: {
        Row: {
          action: string
          actor_id: string | null
          actor_role: string | null
          created_at: string
          id: number
          new_data: Json | null
          old_data: Json | null
          row_id: string | null
          table_name: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_id?: string | null
          actor_role?: string | null
          created_at?: string
          id?: never
          new_data?: Json | null
          old_data?: Json | null
          row_id?: string | null
          table_name?: string | null
        }
        Update: {
          action?: string
          actor_id?: string | null
          actor_role?: string | null
          created_at?: string
          id?: never
          new_data?: Json | null
          old_data?: Json | null
          row_id?: string | null
          table_name?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "audit_log_actor_id_fkey"
            columns: ["actor_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "audit_log_actor_id_fkey"
            columns: ["actor_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "audit_log_actor_id_fkey"
            columns: ["actor_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      bot_events: {
        Row: {
          discord_channel_id: string | null
          discord_message_id: string | null
          id: number
          kind: string
          match_id: string | null
          sent_at: string
          team_id: string | null
        }
        ComputedFields: never
        Insert: {
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: never
          kind: string
          match_id?: string | null
          sent_at?: string
          team_id?: string | null
        }
        Update: {
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: never
          kind?: string
          match_id?: string | null
          sent_at?: string
          team_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "bot_events_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "bot_events_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "bot_events_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      builtin_calling_cards: {
        Row: {
          description: string | null
          id: string
          min_level: number
          name: string
          rarity: string
        }
        ComputedFields: never
        Insert: {
          description?: string | null
          id: string
          min_level?: number
          name: string
          rarity?: string
        }
        Update: {
          description?: string | null
          id?: string
          min_level?: number
          name?: string
          rarity?: string
        }
        Relationships: []
      }
      calling_card_holders: {
        Row: {
          card_id: string
          created_at: string
          granted_by: string | null
          id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          card_id: string
          created_at?: string
          granted_by?: string | null
          id?: string
          user_id: string
        }
        Update: {
          card_id?: string
          created_at?: string
          granted_by?: string | null
          id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "calling_card_holders_card_id_fkey"
            columns: ["card_id"]
            isOneToOne: false
            referencedRelation: "calling_cards"
            referencedColumns: ["id"]
          },
        ]
      }
      calling_card_resets: {
        Row: {
          card_name: string
          created_at: string
          min_level: number
          user_id: string
        }
        ComputedFields: never
        Insert: {
          card_name: string
          created_at?: string
          min_level: number
          user_id: string
        }
        Update: {
          card_name?: string
          created_at?: string
          min_level?: number
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "calling_card_resets_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calling_card_resets_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calling_card_resets_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      calling_cards: {
        Row: {
          active: boolean
          created_at: string
          created_by: string | null
          description: string | null
          exclusive: boolean
          id: string
          image_small_url: string
          image_url: string
          min_level: number
          name: string
          rarity: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          created_at?: string
          created_by?: string | null
          description?: string | null
          exclusive?: boolean
          id?: string
          image_small_url: string
          image_url: string
          min_level?: number
          name: string
          rarity?: string
          updated_at?: string
        }
        Update: {
          active?: boolean
          created_at?: string
          created_by?: string | null
          description?: string | null
          exclusive?: boolean
          id?: string
          image_small_url?: string
          image_url?: string
          min_level?: number
          name?: string
          rarity?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "calling_cards_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calling_cards_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "calling_cards_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      caster_map_stats: {
        Row: {
          deaths: number
          discord_id: string
          entered_by: string | null
          id: string
          kills: number
          map_number: number
          match_id: string
          team_id: string
          updated_at: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          deaths: number
          discord_id: string
          entered_by?: string | null
          id?: string
          kills: number
          map_number: number
          match_id: string
          team_id: string
          updated_at?: string
          user_id?: string | null
        }
        Update: {
          deaths?: number
          discord_id?: string
          entered_by?: string | null
          id?: string
          kills?: number
          map_number?: number
          match_id?: string
          team_id?: string
          updated_at?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "caster_map_stats_entered_by_fkey"
            columns: ["entered_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_map_stats_entered_by_fkey"
            columns: ["entered_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_map_stats_entered_by_fkey"
            columns: ["entered_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_map_stats_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "caster_map_stats_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_map_stats_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_map_stats_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_map_stats_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_map_stats_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      caster_stat_sheets: {
        Row: {
          entered_by: string | null
          match_id: string
          notes: string | null
          saved_at: string
          screenshot_paths: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          entered_by?: string | null
          match_id: string
          notes?: string | null
          saved_at?: string
          screenshot_paths?: NonNullable<Json>
        }
        Update: {
          entered_by?: string | null
          match_id?: string
          notes?: string | null
          saved_at?: string
          screenshot_paths?: NonNullable<Json>
        }
        Relationships: [
          {
            foreignKeyName: "caster_stat_sheets_entered_by_fkey"
            columns: ["entered_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_stat_sheets_entered_by_fkey"
            columns: ["entered_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_stat_sheets_entered_by_fkey"
            columns: ["entered_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "caster_stat_sheets_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "caster_stat_sheets_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
        ]
      }
      champion_roles: {
        Row: {
          created_at: string
          discord_role_id: string
          season_id: string
          team_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          discord_role_id: string
          season_id: string
          team_id: string
        }
        Update: {
          created_at?: string
          discord_role_id?: string
          season_id?: string
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "champion_roles_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      checkins: {
        Row: {
          captain_id: string
          checked_in_at: string
          created_at: string
          id: string
          match_id: string
          player_ids: string[]
          source: Database["public"]["Enums"]["submission_source"]
          team_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          captain_id: string
          checked_in_at?: string
          created_at?: string
          id?: string
          match_id: string
          player_ids: string[]
          source?: Database["public"]["Enums"]["submission_source"]
          team_id: string
          updated_at?: string
        }
        Update: {
          captain_id?: string
          checked_in_at?: string
          created_at?: string
          id?: string
          match_id?: string
          player_ids?: string[]
          source?: Database["public"]["Enums"]["submission_source"]
          team_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "checkins_captain_id_fkey"
            columns: ["captain_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkins_captain_id_fkey"
            columns: ["captain_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkins_captain_id_fkey"
            columns: ["captain_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkins_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "checkins_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "checkins_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      client_errors: {
        Row: {
          created_at: string
          id: number
          message: string
          release: string | null
          session_id: string | null
          stack: string | null
          url: string | null
          user_agent: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: never
          message: string
          release?: string | null
          session_id?: string | null
          stack?: string | null
          url?: string | null
          user_agent?: string | null
          user_id?: string | null
        }
        Update: {
          created_at?: string
          id?: never
          message?: string
          release?: string | null
          session_id?: string | null
          stack?: string | null
          url?: string | null
          user_agent?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "client_errors_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_errors_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "client_errors_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      comment_blocked_terms: {
        Row: {
          created_at: string
          term: string
          whole_word: boolean
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          term: string
          whole_word?: boolean
        }
        Update: {
          created_at?: string
          term?: string
          whole_word?: boolean
        }
        Relationships: []
      }
      discord_audit_feed: {
        Row: {
          id: number
          last_id: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          id?: number
          last_id: number
          updated_at?: string
        }
        Update: {
          id?: number
          last_id?: number
          updated_at?: string
        }
        Relationships: []
      }
      discord_boards: {
        Row: {
          channel_id: string
          content_hash: string
          keep: boolean
          key: string
          message_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          channel_id: string
          content_hash: string
          keep?: boolean
          key: string
          message_id: string
          updated_at?: string
        }
        Update: {
          channel_id?: string
          content_hash?: string
          keep?: boolean
          key?: string
          message_id?: string
          updated_at?: string
        }
        Relationships: []
      }
      discord_presence: {
        Row: {
          checked_at: string
          in_server: boolean
          user_id: string
        }
        ComputedFields: never
        Insert: {
          checked_at?: string
          in_server: boolean
          user_id: string
        }
        Update: {
          checked_at?: string
          in_server?: boolean
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "discord_presence_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "discord_presence_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "discord_presence_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      discord_sync_errors: {
        Row: {
          action: string
          created_at: string
          error: string
          id: number
          payload: Json | null
        }
        ComputedFields: never
        Insert: {
          action: string
          created_at?: string
          error: string
          id?: never
          payload?: Json | null
        }
        Update: {
          action?: string
          created_at?: string
          error?: string
          id?: never
          payload?: Json | null
        }
        Relationships: []
      }
      dispute_comments: {
        Row: {
          author_id: string
          body: string
          created_at: string
          dispute_id: string
          id: string
        }
        ComputedFields: never
        Insert: {
          author_id: string
          body: string
          created_at?: string
          dispute_id: string
          id?: string
        }
        Update: {
          author_id?: string
          body?: string
          created_at?: string
          dispute_id?: string
          id?: string
        }
        Relationships: [
          {
            foreignKeyName: "dispute_comments_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_comments_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_comments_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_comments_dispute_id_fkey"
            columns: ["dispute_id"]
            isOneToOne: false
            referencedRelation: "disputes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_comments_dispute_id_fkey"
            columns: ["dispute_id"]
            isOneToOne: false
            referencedRelation: "disputes_public"
            referencedColumns: ["id"]
          },
        ]
      }
      dispute_evidence: {
        Row: {
          added_by: string
          created_at: string
          dispute_id: string
          id: string
          note: string | null
          storage_path: string | null
          url: string | null
        }
        ComputedFields: never
        Insert: {
          added_by: string
          created_at?: string
          dispute_id: string
          id?: string
          note?: string | null
          storage_path?: string | null
          url?: string | null
        }
        Update: {
          added_by?: string
          created_at?: string
          dispute_id?: string
          id?: string
          note?: string | null
          storage_path?: string | null
          url?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "dispute_evidence_added_by_fkey"
            columns: ["added_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_evidence_added_by_fkey"
            columns: ["added_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_evidence_added_by_fkey"
            columns: ["added_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_evidence_dispute_id_fkey"
            columns: ["dispute_id"]
            isOneToOne: false
            referencedRelation: "disputes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "dispute_evidence_dispute_id_fkey"
            columns: ["dispute_id"]
            isOneToOne: false
            referencedRelation: "disputes_public"
            referencedColumns: ["id"]
          },
        ]
      }
      disputes: {
        Row: {
          category: Database["public"]["Enums"]["dispute_category"]
          created_at: string
          discord_thread_id: string | null
          id: string
          match_id: string
          match_status_before:
            | Database["public"]["Enums"]["match_status"]
            | null
          opened_by: string
          reason: string
          resolution: string | null
          resolved_at: string | null
          resolved_by: string | null
          status: Database["public"]["Enums"]["dispute_status"]
          team_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          category?: Database["public"]["Enums"]["dispute_category"]
          created_at?: string
          discord_thread_id?: string | null
          id?: string
          match_id: string
          match_status_before?:
            | Database["public"]["Enums"]["match_status"]
            | null
          opened_by: string
          reason: string
          resolution?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: Database["public"]["Enums"]["dispute_status"]
          team_id: string
          updated_at?: string
        }
        Update: {
          category?: Database["public"]["Enums"]["dispute_category"]
          created_at?: string
          discord_thread_id?: string | null
          id?: string
          match_id?: string
          match_status_before?:
            | Database["public"]["Enums"]["match_status"]
            | null
          opened_by?: string
          reason?: string
          resolution?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: Database["public"]["Enums"]["dispute_status"]
          team_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "disputes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "disputes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_opened_by_fkey"
            columns: ["opened_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_opened_by_fkey"
            columns: ["opened_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_opened_by_fkey"
            columns: ["opened_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      divisions: {
        Row: {
          champion_team_id: string | null
          created_at: string
          discord_role_id: string | null
          id: string
          max_rank: Database["public"]["Enums"]["cod_rank"] | null
          min_rank: Database["public"]["Enums"]["cod_rank"] | null
          name: string
          season_id: string
          tier: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          champion_team_id?: string | null
          created_at?: string
          discord_role_id?: string | null
          id?: string
          max_rank?: Database["public"]["Enums"]["cod_rank"] | null
          min_rank?: Database["public"]["Enums"]["cod_rank"] | null
          name: string
          season_id: string
          tier?: number
          updated_at?: string
        }
        Update: {
          champion_team_id?: string | null
          created_at?: string
          discord_role_id?: string | null
          id?: string
          max_rank?: Database["public"]["Enums"]["cod_rank"] | null
          min_rank?: Database["public"]["Enums"]["cod_rank"] | null
          name?: string
          season_id?: string
          tier?: number
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "divisions_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      eights_cancel_requests: {
        Row: {
          created_at: string
          match_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          match_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          match_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_cancel_requests_match_id_user_id_fkey"
            columns: ["match_id", "user_id"]
            isOneToOne: true
            referencedRelation: "eights_players"
            referencedColumns: ["match_id", "user_id"]
          },
        ]
      }
      eights_format_votes: {
        Row: {
          best_of: number
          created_at: string
          match_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          best_of: number
          created_at?: string
          match_id: string
          user_id: string
        }
        Update: {
          best_of?: number
          created_at?: string
          match_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_format_votes_match_id_user_id_fkey"
            columns: ["match_id", "user_id"]
            isOneToOne: true
            referencedRelation: "eights_players"
            referencedColumns: ["match_id", "user_id"]
          },
        ]
      }
      eights_matches: {
        Row: {
          best_of: number | null
          captain_a: string | null
          captain_b: string | null
          channel_id: string | null
          created_at: string
          id: string
          map_id: string | null
          map_name: string | null
          maps: NonNullable<Json>
          message_id: string | null
          mode_id: string | null
          mode_name: string | null
          number: number
          pick_ends_at: string | null
          pick_number: number
          rated_at: string | null
          resolved_at: string | null
          resolved_by: string | null
          status: string
          team_method: string | null
          teams_moved_at: string | null
          vote_ends_at: string | null
          vote_stage: string
          winner: string | null
        }
        ComputedFields: never
        Insert: {
          best_of?: number | null
          captain_a?: string | null
          captain_b?: string | null
          channel_id?: string | null
          created_at?: string
          id?: string
          map_id?: string | null
          map_name?: string | null
          maps?: NonNullable<Json>
          message_id?: string | null
          mode_id?: string | null
          mode_name?: string | null
          number?: never
          pick_ends_at?: string | null
          pick_number?: number
          rated_at?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: string
          team_method?: string | null
          teams_moved_at?: string | null
          vote_ends_at?: string | null
          vote_stage?: string
          winner?: string | null
        }
        Update: {
          best_of?: number | null
          captain_a?: string | null
          captain_b?: string | null
          channel_id?: string | null
          created_at?: string
          id?: string
          map_id?: string | null
          map_name?: string | null
          maps?: NonNullable<Json>
          message_id?: string | null
          mode_id?: string | null
          mode_name?: string | null
          number?: never
          pick_ends_at?: string | null
          pick_number?: number
          rated_at?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: string
          team_method?: string | null
          teams_moved_at?: string | null
          vote_ends_at?: string | null
          vote_stage?: string
          winner?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "eights_matches_captain_a_fkey"
            columns: ["captain_a"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_captain_a_fkey"
            columns: ["captain_a"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_captain_a_fkey"
            columns: ["captain_a"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_captain_b_fkey"
            columns: ["captain_b"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_captain_b_fkey"
            columns: ["captain_b"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_captain_b_fkey"
            columns: ["captain_b"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_map_id_fkey"
            columns: ["map_id"]
            isOneToOne: false
            referencedRelation: "maps"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_mode_id_fkey"
            columns: ["mode_id"]
            isOneToOne: false
            referencedRelation: "game_modes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_matches_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      eights_players: {
        Row: {
          match_id: string
          rating_before: number | null
          rating_change: number | null
          team: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          match_id: string
          rating_before?: number | null
          rating_change?: number | null
          team?: string | null
          user_id: string
        }
        Update: {
          match_id?: string
          rating_before?: number | null
          rating_change?: number | null
          team?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_players_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "eights_matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_players_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_players_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_players_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      eights_queue: {
        Row: {
          joined_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          joined_at?: string
          user_id: string
        }
        Update: {
          joined_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_queue_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_queue_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_queue_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      eights_ratings: {
        Row: {
          games: number
          rating: number
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          games?: number
          rating?: number
          updated_at?: string
          user_id: string
        }
        Update: {
          games?: number
          rating?: number
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_ratings_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_ratings_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "eights_ratings_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      eights_reports: {
        Row: {
          created_at: string
          match_id: string
          updated_at: string
          user_id: string
          winner: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          match_id: string
          updated_at?: string
          user_id: string
          winner: string
        }
        Update: {
          created_at?: string
          match_id?: string
          updated_at?: string
          user_id?: string
          winner?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_reports_match_id_user_id_fkey"
            columns: ["match_id", "user_id"]
            isOneToOne: true
            referencedRelation: "eights_players"
            referencedColumns: ["match_id", "user_id"]
          },
        ]
      }
      eights_team_votes: {
        Row: {
          created_at: string
          match_id: string
          method: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          match_id: string
          method: string
          user_id: string
        }
        Update: {
          created_at?: string
          match_id?: string
          method?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_team_votes_match_id_user_id_fkey"
            columns: ["match_id", "user_id"]
            isOneToOne: true
            referencedRelation: "eights_players"
            referencedColumns: ["match_id", "user_id"]
          },
        ]
      }
      eights_votes: {
        Row: {
          created_at: string
          match_id: string
          mode_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          match_id: string
          mode_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          match_id?: string
          mode_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "eights_votes_match_id_user_id_fkey"
            columns: ["match_id", "user_id"]
            isOneToOne: true
            referencedRelation: "eights_players"
            referencedColumns: ["match_id", "user_id"]
          },
          {
            foreignKeyName: "eights_votes_mode_id_fkey"
            columns: ["mode_id"]
            isOneToOne: false
            referencedRelation: "game_modes"
            referencedColumns: ["id"]
          },
        ]
      }
      free_agent_posts: {
        Row: {
          active: boolean
          availability: string | null
          created_at: string
          discord_channel_id: string | null
          discord_message_id: string | null
          id: string
          note: string | null
          platform: Database["public"]["Enums"]["platform"]
          preferred_role: string | null
          season_id: string | null
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          availability?: string | null
          created_at?: string
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          note?: string | null
          platform: Database["public"]["Enums"]["platform"]
          preferred_role?: string | null
          season_id?: string | null
          updated_at?: string
          user_id: string
        }
        Update: {
          active?: boolean
          availability?: string | null
          created_at?: string
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          note?: string | null
          platform?: Database["public"]["Enums"]["platform"]
          preferred_role?: string | null
          season_id?: string | null
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "free_agent_posts_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "free_agent_posts_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "free_agent_posts_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "free_agent_posts_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      game_modes: {
        Row: {
          active: boolean
          created_at: string
          id: string
          name: string
          series_slot: number | null
          sort_order: number
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          created_at?: string
          id?: string
          name: string
          series_slot?: number | null
          sort_order?: number
          updated_at?: string
        }
        Update: {
          active?: boolean
          created_at?: string
          id?: string
          name?: string
          series_slot?: number | null
          sort_order?: number
          updated_at?: string
        }
        Relationships: []
      }
      gentlemens_agreements: {
        Row: {
          active: boolean
          created_at: string
          id: string
          mode_id: string | null
          sort_order: number
          text: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          created_at?: string
          id?: string
          mode_id?: string | null
          sort_order?: number
          text: string
          updated_at?: string
        }
        Update: {
          active?: boolean
          created_at?: string
          id?: string
          mode_id?: string | null
          sort_order?: number
          text?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "gentlemens_agreements_mode_id_fkey"
            columns: ["mode_id"]
            isOneToOne: false
            referencedRelation: "game_modes"
            referencedColumns: ["id"]
          },
        ]
      }
      import_batches: {
        Row: {
          applied_at: string
          checksum: string
          id: string
          source: string
          summary: NonNullable<Json>
        }
        ComputedFields: never
        Insert: {
          applied_at?: string
          checksum: string
          id?: string
          source: string
          summary?: NonNullable<Json>
        }
        Update: {
          applied_at?: string
          checksum?: string
          id?: string
          source?: string
          summary?: NonNullable<Json>
        }
        Relationships: []
      }
      import_keys: {
        Row: {
          batch_id: string
          created_at: string
          key: string
          kind: string
          row_id: string
        }
        ComputedFields: never
        Insert: {
          batch_id: string
          created_at?: string
          key: string
          kind: string
          row_id: string
        }
        Update: {
          batch_id?: string
          created_at?: string
          key?: string
          kind?: string
          row_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "import_keys_batch_id_fkey"
            columns: ["batch_id"]
            isOneToOne: false
            referencedRelation: "import_batches"
            referencedColumns: ["id"]
          },
        ]
      }
      imported_map_stats: {
        Row: {
          created_at: string
          deaths: number
          from_sheet: boolean
          id: string
          imported_player_id: string
          kills: number
          map_number: number
          match_id: string
          team_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          deaths: number
          from_sheet?: boolean
          id?: string
          imported_player_id: string
          kills: number
          map_number: number
          match_id: string
          team_id: string
        }
        Update: {
          created_at?: string
          deaths?: number
          from_sheet?: boolean
          id?: string
          imported_player_id?: string
          kills?: number
          map_number?: number
          match_id?: string
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "imported_map_stats_imported_player_id_fkey"
            columns: ["imported_player_id"]
            isOneToOne: false
            referencedRelation: "imported_players"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_map_stats_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "imported_map_stats_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_map_stats_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      imported_player_claims: {
        Row: {
          created_at: string
          id: string
          imported_player_id: string
          note: string | null
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          imported_player_id: string
          note?: string | null
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          imported_player_id?: string
          note?: string | null
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "imported_player_claims_imported_player_id_fkey"
            columns: ["imported_player_id"]
            isOneToOne: false
            referencedRelation: "imported_players"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_player_claims_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_player_claims_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_player_claims_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_player_claims_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_player_claims_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_player_claims_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      imported_players: {
        Row: {
          activision_id: string | null
          claimed_at: string | null
          discord_id: string | null
          external_key: string
          id: string
          imported_at: string
          is_captain: boolean
          name: string
          note: string | null
          role: Database["public"]["Enums"]["member_role"] | null
          source: string
          team_id: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          activision_id?: string | null
          claimed_at?: string | null
          discord_id?: string | null
          external_key: string
          id?: string
          imported_at?: string
          is_captain?: boolean
          name: string
          note?: string | null
          role?: Database["public"]["Enums"]["member_role"] | null
          source?: string
          team_id?: string | null
          user_id?: string | null
        }
        Update: {
          activision_id?: string | null
          claimed_at?: string | null
          discord_id?: string | null
          external_key?: string
          id?: string
          imported_at?: string
          is_captain?: boolean
          name?: string
          note?: string | null
          role?: Database["public"]["Enums"]["member_role"] | null
          source?: string
          team_id?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "imported_players_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_players_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_players_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "imported_players_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      integrity_restrictions: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          lift_note: string | null
          lifted_at: string | null
          lifted_by: string | null
          placed_division_id: string | null
          reason: string
          review_id: string | null
          season_id: string
          team_id: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          lift_note?: string | null
          lifted_at?: string | null
          lifted_by?: string | null
          placed_division_id?: string | null
          reason: string
          review_id?: string | null
          season_id: string
          team_id?: string | null
          user_id: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          lift_note?: string | null
          lifted_at?: string | null
          lifted_by?: string | null
          placed_division_id?: string | null
          reason?: string
          review_id?: string | null
          season_id?: string
          team_id?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "integrity_restrictions_placed_division_id_fkey"
            columns: ["placed_division_id"]
            isOneToOne: false
            referencedRelation: "divisions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_restrictions_review_id_fkey"
            columns: ["review_id"]
            isOneToOne: false
            referencedRelation: "integrity_reviews"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_restrictions_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_restrictions_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_restrictions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_restrictions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_restrictions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      integrity_reviews: {
        Row: {
          deaths: number
          direction: string
          discord_channel_id: string | null
          discord_claimed_at: string | null
          discord_message_id: string | null
          discord_outcome_at: string | null
          division_id: string | null
          flagged_at: string
          id: string
          kd_pct: number
          kills: number
          map_wins: number
          maps: number
          pool_size: number
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          score: number
          season_id: string
          status: string
          team_id: string | null
          user_id: string
          win_pct_pct: number
        }
        ComputedFields: never
        Insert: {
          deaths: number
          direction: string
          discord_channel_id?: string | null
          discord_claimed_at?: string | null
          discord_message_id?: string | null
          discord_outcome_at?: string | null
          division_id?: string | null
          flagged_at?: string
          id?: string
          kd_pct: number
          kills: number
          map_wins: number
          maps: number
          pool_size: number
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          score: number
          season_id: string
          status?: string
          team_id?: string | null
          user_id: string
          win_pct_pct: number
        }
        Update: {
          deaths?: number
          direction?: string
          discord_channel_id?: string | null
          discord_claimed_at?: string | null
          discord_message_id?: string | null
          discord_outcome_at?: string | null
          division_id?: string | null
          flagged_at?: string
          id?: string
          kd_pct?: number
          kills?: number
          map_wins?: number
          maps?: number
          pool_size?: number
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          score?: number
          season_id?: string
          status?: string
          team_id?: string | null
          user_id?: string
          win_pct_pct?: number
        }
        Relationships: [
          {
            foreignKeyName: "integrity_reviews_division_id_fkey"
            columns: ["division_id"]
            isOneToOne: false
            referencedRelation: "divisions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_reviews_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_reviews_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_reviews_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_reviews_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "integrity_reviews_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      leaderboard_hidden: {
        Row: {
          discord_id: string | null
          hidden_at: string
          hidden_by: string | null
          imported_player_id: string | null
          name: string
          player_key: string
          reason: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          discord_id?: string | null
          hidden_at?: string
          hidden_by?: string | null
          imported_player_id?: string | null
          name: string
          player_key: string
          reason: string
          user_id?: string | null
        }
        Update: {
          discord_id?: string | null
          hidden_at?: string
          hidden_by?: string | null
          imported_player_id?: string | null
          name?: string
          player_key?: string
          reason?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "leaderboard_hidden_hidden_by_fkey"
            columns: ["hidden_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leaderboard_hidden_hidden_by_fkey"
            columns: ["hidden_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leaderboard_hidden_hidden_by_fkey"
            columns: ["hidden_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leaderboard_hidden_imported_player_id_fkey"
            columns: ["imported_player_id"]
            isOneToOne: false
            referencedRelation: "imported_players"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leaderboard_hidden_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leaderboard_hidden_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "leaderboard_hidden_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      map_modes: {
        Row: {
          in_veto_pool: boolean
          map_id: string
          mode_id: string
        }
        ComputedFields: never
        Insert: {
          in_veto_pool?: boolean
          map_id: string
          mode_id: string
        }
        Update: {
          in_veto_pool?: boolean
          map_id?: string
          mode_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "map_modes_map_id_fkey"
            columns: ["map_id"]
            isOneToOne: false
            referencedRelation: "maps"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "map_modes_mode_id_fkey"
            columns: ["mode_id"]
            isOneToOne: false
            referencedRelation: "game_modes"
            referencedColumns: ["id"]
          },
        ]
      }
      map_veto_steps: {
        Row: {
          acted_at: string
          acted_by: string | null
          action: string
          auto: boolean
          by_staff: boolean
          map_id: string | null
          map_number: number | null
          match_id: string
          mode_id: string | null
          position: number
          team_id: string | null
          value: string
        }
        ComputedFields: never
        Insert: {
          acted_at?: string
          acted_by?: string | null
          action: string
          auto?: boolean
          by_staff?: boolean
          map_id?: string | null
          map_number?: number | null
          match_id: string
          mode_id?: string | null
          position: number
          team_id?: string | null
          value: string
        }
        Update: {
          acted_at?: string
          acted_by?: string | null
          action?: string
          auto?: boolean
          by_staff?: boolean
          map_id?: string | null
          map_number?: number | null
          match_id?: string
          mode_id?: string | null
          position?: number
          team_id?: string | null
          value?: string
        }
        Relationships: [
          {
            foreignKeyName: "map_veto_steps_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "map_vetoes"
            referencedColumns: ["match_id"]
          },
        ]
      }
      map_vetoes: {
        Row: {
          away_seconds: number
          away_team_id: string
          chooser_team_id: string
          coin_flip: boolean
          completed_at: string | null
          control_team_id: string | null
          cutoff_at: string | null
          home_seconds: number
          home_team_id: string
          lineup: NonNullable<Json>
          manual_start: boolean
          match_id: string
          paused_at: string | null
          paused_seconds: number | null
          pool: NonNullable<Json>
          position: number
          random_at: string | null
          seconds: number
          started_at: string
          status: string
          step_ends_at: string | null
          steps: NonNullable<Json>
          team_a_id: string | null
          template: string
          turn_started_at: string | null
          updated_at: string
          version: number
          veto_turn_team: string | null
        }
        ComputedFields: "veto_turn_team"
        Insert: {
          away_seconds?: number
          away_team_id: string
          chooser_team_id: string
          coin_flip: boolean
          completed_at?: string | null
          control_team_id?: string | null
          cutoff_at?: string | null
          home_seconds?: number
          home_team_id: string
          lineup?: NonNullable<Json>
          manual_start?: boolean
          match_id: string
          paused_at?: string | null
          paused_seconds?: number | null
          pool: NonNullable<Json>
          position?: number
          random_at?: string | null
          seconds: number
          started_at?: string
          status?: string
          step_ends_at?: string | null
          steps: NonNullable<Json>
          team_a_id?: string | null
          template: string
          turn_started_at?: string | null
          updated_at?: string
          version?: number
        }
        Update: {
          away_seconds?: number
          away_team_id?: string
          chooser_team_id?: string
          coin_flip?: boolean
          completed_at?: string | null
          control_team_id?: string | null
          cutoff_at?: string | null
          home_seconds?: number
          home_team_id?: string
          lineup?: NonNullable<Json>
          manual_start?: boolean
          match_id?: string
          paused_at?: string | null
          paused_seconds?: number | null
          pool?: NonNullable<Json>
          position?: number
          random_at?: string | null
          seconds?: number
          started_at?: string
          status?: string
          step_ends_at?: string | null
          steps?: NonNullable<Json>
          team_a_id?: string | null
          template?: string
          turn_started_at?: string | null
          updated_at?: string
          version?: number
        }
        Relationships: [
          {
            foreignKeyName: "map_vetoes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "map_vetoes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
        ]
      }
      maps: {
        Row: {
          active: boolean
          created_at: string
          id: string
          image_url: string | null
          name: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          created_at?: string
          id?: string
          image_url?: string | null
          name: string
          updated_at?: string
        }
        Update: {
          active?: boolean
          created_at?: string
          id?: string
          image_url?: string | null
          name?: string
          updated_at?: string
        }
        Relationships: []
      }
      match_absences: {
        Row: {
          created_at: string
          created_by: string | null
          id: string
          match_id: string
          reason: string | null
          team_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          id?: string
          match_id: string
          reason?: string | null
          team_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          id?: string
          match_id?: string
          reason?: string | null
          team_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "match_absences_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_absences_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_absences_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_absences_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "match_absences_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_absences_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_absences_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_absences_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_absences_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      match_availability: {
        Row: {
          match_id: string
          slots: string[]
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          match_id: string
          slots?: string[]
          updated_at?: string
          user_id: string
        }
        Update: {
          match_id?: string
          slots?: string[]
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "match_availability_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "match_availability_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_availability_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_availability_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_availability_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      match_comment_activity: {
        Row: {
          changed_at: string
          match_id: string
        }
        ComputedFields: never
        Insert: {
          changed_at?: string
          match_id: string
        }
        Update: {
          changed_at?: string
          match_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "match_comment_activity_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "match_comment_activity_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
        ]
      }
      match_comment_mentions: {
        Row: {
          comment_id: string
          handle: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          comment_id: string
          handle: string
          user_id: string
        }
        Update: {
          comment_id?: string
          handle?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "match_comment_mentions_comment_id_fkey"
            columns: ["comment_id"]
            isOneToOne: false
            referencedRelation: "match_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comment_mentions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comment_mentions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comment_mentions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      match_comment_team_mentions: {
        Row: {
          comment_id: string
          handle: string
          team_id: string
        }
        ComputedFields: never
        Insert: {
          comment_id: string
          handle: string
          team_id: string
        }
        Update: {
          comment_id?: string
          handle?: string
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "match_comment_team_mentions_comment_id_fkey"
            columns: ["comment_id"]
            isOneToOne: false
            referencedRelation: "match_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comment_team_mentions_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      match_comment_votes: {
        Row: {
          comment_id: string
          user_id: string
          value: number
          voted_at: string
        }
        ComputedFields: never
        Insert: {
          comment_id: string
          user_id: string
          value: number
          voted_at?: string
        }
        Update: {
          comment_id?: string
          user_id?: string
          value?: number
          voted_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "match_comment_votes_comment_id_fkey"
            columns: ["comment_id"]
            isOneToOne: false
            referencedRelation: "match_comments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comment_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comment_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comment_votes_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      match_comments: {
        Row: {
          author_id: string | null
          body: string
          created_at: string
          deleted_at: string | null
          deleted_by: string | null
          deleted_kind: string | null
          edited_at: string | null
          id: string
          match_id: string
          parent_id: string | null
          removed_reason: string | null
        }
        ComputedFields: never
        Insert: {
          author_id?: string | null
          body: string
          created_at?: string
          deleted_at?: string | null
          deleted_by?: string | null
          deleted_kind?: string | null
          edited_at?: string | null
          id?: string
          match_id: string
          parent_id?: string | null
          removed_reason?: string | null
        }
        Update: {
          author_id?: string | null
          body?: string
          created_at?: string
          deleted_at?: string | null
          deleted_by?: string | null
          deleted_kind?: string | null
          edited_at?: string | null
          id?: string
          match_id?: string
          parent_id?: string | null
          removed_reason?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "match_comments_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comments_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comments_author_id_fkey"
            columns: ["author_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comments_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "match_comments_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_comments_parent_id_fkey"
            columns: ["parent_id"]
            isOneToOne: false
            referencedRelation: "match_comments"
            referencedColumns: ["id"]
          },
        ]
      }
      match_maps: {
        Row: {
          away_score: number | null
          created_at: string
          home_score: number | null
          id: string
          map_id: string
          map_number: number
          match_id: string
          mode_id: string
          stats_status: Database["public"]["Enums"]["stats_status"]
          updated_at: string
          winner_team_id: string | null
        }
        ComputedFields: never
        Insert: {
          away_score?: number | null
          created_at?: string
          home_score?: number | null
          id?: string
          map_id: string
          map_number: number
          match_id: string
          mode_id: string
          stats_status?: Database["public"]["Enums"]["stats_status"]
          updated_at?: string
          winner_team_id?: string | null
        }
        Update: {
          away_score?: number | null
          created_at?: string
          home_score?: number | null
          id?: string
          map_id?: string
          map_number?: number
          match_id?: string
          mode_id?: string
          stats_status?: Database["public"]["Enums"]["stats_status"]
          updated_at?: string
          winner_team_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "match_maps_map_id_fkey"
            columns: ["map_id"]
            isOneToOne: false
            referencedRelation: "maps"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_maps_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "match_maps_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_maps_mode_id_fkey"
            columns: ["mode_id"]
            isOneToOne: false
            referencedRelation: "game_modes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_maps_winner_team_id_fkey"
            columns: ["winner_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      match_time_proposals: {
        Row: {
          closed_reason: string | null
          conflict_match_id: string | null
          created_at: string
          discord_channel_id: string | null
          discord_message_id: string | null
          id: string
          match_id: string
          proposed_at: string
          proposed_by: string
          responded_at: string | null
          responded_by: string | null
          status: Database["public"]["Enums"]["reschedule_status"]
          team_id: string
        }
        ComputedFields: never
        Insert: {
          closed_reason?: string | null
          conflict_match_id?: string | null
          created_at?: string
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          match_id: string
          proposed_at: string
          proposed_by: string
          responded_at?: string | null
          responded_by?: string | null
          status?: Database["public"]["Enums"]["reschedule_status"]
          team_id: string
        }
        Update: {
          closed_reason?: string | null
          conflict_match_id?: string | null
          created_at?: string
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          match_id?: string
          proposed_at?: string
          proposed_by?: string
          responded_at?: string | null
          responded_by?: string | null
          status?: Database["public"]["Enums"]["reschedule_status"]
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "match_time_proposals_conflict_match_id_fkey"
            columns: ["conflict_match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "match_time_proposals_conflict_match_id_fkey"
            columns: ["conflict_match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "match_time_proposals_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_proposed_by_fkey"
            columns: ["proposed_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_proposed_by_fkey"
            columns: ["proposed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_proposed_by_fkey"
            columns: ["proposed_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "match_time_proposals_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      matches: {
        Row: {
          away_series: number | null
          away_team_id: string
          best_of: number
          bracket_slot: string | null
          broadcast_by: string | null
          broadcast_live: boolean
          broadcast_started_at: string | null
          broadcast_url: string | null
          confirmed_at: string | null
          counted: boolean
          created_at: string
          default_at: string
          discord_match_channel_closed_at: string | null
          discord_match_channel_id: string | null
          division_id: string | null
          double_forfeit: boolean
          forfeit_team_id: string | null
          home_series: number | null
          home_team_id: string
          id: string
          play_by: string | null
          playoff_round: number | null
          result_source: Database["public"]["Enums"]["result_source"] | null
          schedule_by: string | null
          scheduled_at: string
          season_id: string
          stage: Database["public"]["Enums"]["match_stage"]
          status: Database["public"]["Enums"]["match_status"]
          time_set_by_staff: boolean
          time_tbd: boolean
          updated_at: string
          vod_url: string | null
          week: number
          winner_team_id: string | null
          pickem_match_open: boolean | null
          undo_forfeit_counts: undefined | null
          veto_template_for: string | null
        }
        ComputedFields:
          | "pickem_match_open"
          | "undo_forfeit_counts"
          | "veto_template_for"
        Insert: {
          away_series?: number | null
          away_team_id: string
          best_of?: number
          bracket_slot?: string | null
          broadcast_by?: string | null
          broadcast_live?: boolean
          broadcast_started_at?: string | null
          broadcast_url?: string | null
          confirmed_at?: string | null
          counted?: boolean
          created_at?: string
          default_at: string
          discord_match_channel_closed_at?: string | null
          discord_match_channel_id?: string | null
          division_id?: string | null
          double_forfeit?: boolean
          forfeit_team_id?: string | null
          home_series?: number | null
          home_team_id: string
          id?: string
          play_by?: string | null
          playoff_round?: number | null
          result_source?: Database["public"]["Enums"]["result_source"] | null
          schedule_by?: string | null
          scheduled_at: string
          season_id: string
          stage?: Database["public"]["Enums"]["match_stage"]
          status?: Database["public"]["Enums"]["match_status"]
          time_set_by_staff?: boolean
          time_tbd?: boolean
          updated_at?: string
          vod_url?: string | null
          week: number
          winner_team_id?: string | null
        }
        Update: {
          away_series?: number | null
          away_team_id?: string
          best_of?: number
          bracket_slot?: string | null
          broadcast_by?: string | null
          broadcast_live?: boolean
          broadcast_started_at?: string | null
          broadcast_url?: string | null
          confirmed_at?: string | null
          counted?: boolean
          created_at?: string
          default_at?: string
          discord_match_channel_closed_at?: string | null
          discord_match_channel_id?: string | null
          division_id?: string | null
          double_forfeit?: boolean
          forfeit_team_id?: string | null
          home_series?: number | null
          home_team_id?: string
          id?: string
          play_by?: string | null
          playoff_round?: number | null
          result_source?: Database["public"]["Enums"]["result_source"] | null
          schedule_by?: string | null
          scheduled_at?: string
          season_id?: string
          stage?: Database["public"]["Enums"]["match_stage"]
          status?: Database["public"]["Enums"]["match_status"]
          time_set_by_staff?: boolean
          time_tbd?: boolean
          updated_at?: string
          vod_url?: string | null
          week?: number
          winner_team_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "matches_away_team_id_fkey"
            columns: ["away_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_broadcast_by_fkey"
            columns: ["broadcast_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_broadcast_by_fkey"
            columns: ["broadcast_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_broadcast_by_fkey"
            columns: ["broadcast_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_division_id_fkey"
            columns: ["division_id"]
            isOneToOne: false
            referencedRelation: "divisions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_forfeit_team_id_fkey"
            columns: ["forfeit_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_home_team_id_fkey"
            columns: ["home_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_winner_team_id_fkey"
            columns: ["winner_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      no_show_reports: {
        Row: {
          absent_team_id: string
          created_at: string
          id: string
          match_id: string
          match_time: string
          overturn_reason: string | null
          overturned_at: string | null
          overturned_by: string | null
          reported_by: string | null
          source: Database["public"]["Enums"]["submission_source"]
          status_before: Database["public"]["Enums"]["match_status"]
          team_id: string
        }
        ComputedFields: never
        Insert: {
          absent_team_id: string
          created_at?: string
          id?: string
          match_id: string
          match_time: string
          overturn_reason?: string | null
          overturned_at?: string | null
          overturned_by?: string | null
          reported_by?: string | null
          source?: Database["public"]["Enums"]["submission_source"]
          status_before: Database["public"]["Enums"]["match_status"]
          team_id: string
        }
        Update: {
          absent_team_id?: string
          created_at?: string
          id?: string
          match_id?: string
          match_time?: string
          overturn_reason?: string | null
          overturned_at?: string | null
          overturned_by?: string | null
          reported_by?: string | null
          source?: Database["public"]["Enums"]["submission_source"]
          status_before?: Database["public"]["Enums"]["match_status"]
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "no_show_reports_absent_team_id_fkey"
            columns: ["absent_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "no_show_reports_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "no_show_reports_overturned_by_fkey"
            columns: ["overturned_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "no_show_reports_reported_by_fkey"
            columns: ["reported_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "no_show_reports_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      notifications: {
        Row: {
          body: string | null
          created_at: string
          dm_at: string | null
          event_at: string | null
          id: string
          image_url: string | null
          kind: string
          link: string | null
          read_at: string | null
          ref_key: string
          title: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          body?: string | null
          created_at?: string
          dm_at?: string | null
          event_at?: string | null
          id?: string
          image_url?: string | null
          kind: string
          link?: string | null
          read_at?: string | null
          ref_key: string
          title: string
          user_id: string
        }
        Update: {
          body?: string | null
          created_at?: string
          dm_at?: string | null
          event_at?: string | null
          id?: string
          image_url?: string | null
          kind?: string
          link?: string | null
          read_at?: string | null
          ref_key?: string
          title?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notifications_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      notifications_outbox: {
        Row: {
          attempts: number
          created_at: string
          id: number
          last_error: string | null
          payload: NonNullable<Json>
          sent_at: string | null
          type: string
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          created_at?: string
          id?: never
          last_error?: string | null
          payload?: NonNullable<Json>
          sent_at?: string | null
          type: string
        }
        Update: {
          attempts?: number
          created_at?: string
          id?: never
          last_error?: string | null
          payload?: NonNullable<Json>
          sent_at?: string | null
          type?: string
        }
        Relationships: []
      }
      penalties: {
        Row: {
          created_at: string
          id: string
          issued_by: string
          match_id: string | null
          note: string | null
          team_id: string | null
          type: Database["public"]["Enums"]["penalty_type"]
          updated_at: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          issued_by: string
          match_id?: string | null
          note?: string | null
          team_id?: string | null
          type: Database["public"]["Enums"]["penalty_type"]
          updated_at?: string
          user_id?: string | null
        }
        Update: {
          created_at?: string
          id?: string
          issued_by?: string
          match_id?: string | null
          note?: string | null
          team_id?: string | null
          type?: Database["public"]["Enums"]["penalty_type"]
          updated_at?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "penalties_issued_by_fkey"
            columns: ["issued_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "penalties_issued_by_fkey"
            columns: ["issued_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "penalties_issued_by_fkey"
            columns: ["issued_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "penalties_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "penalties_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "penalties_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "penalties_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "penalties_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "penalties_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      pending_discord_disputes: {
        Row: {
          attachment: Json | null
          created_at: string
          discord_user_id: string
          match_id: string
        }
        ComputedFields: never
        Insert: {
          attachment?: Json | null
          created_at?: string
          discord_user_id: string
          match_id: string
        }
        Update: {
          attachment?: Json | null
          created_at?: string
          discord_user_id?: string
          match_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "pending_discord_disputes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "pending_discord_disputes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
        ]
      }
      pending_discord_reports: {
        Row: {
          attachments: NonNullable<Json>
          created_at: string
          discord_user_id: string
          match_id: string
        }
        ComputedFields: never
        Insert: {
          attachments?: NonNullable<Json>
          created_at?: string
          discord_user_id: string
          match_id: string
        }
        Update: {
          attachments?: NonNullable<Json>
          created_at?: string
          discord_user_id?: string
          match_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "pending_discord_reports_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "pending_discord_reports_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
        ]
      }
      pickem_brackets: {
        Row: {
          bracket_id: string
          final_maps: number
          picks: NonNullable<Json>
          saved_at: string
          season_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          bracket_id: string
          final_maps: number
          picks: NonNullable<Json>
          saved_at?: string
          season_id: string
          user_id: string
        }
        Update: {
          bracket_id?: string
          final_maps?: number
          picks?: NonNullable<Json>
          saved_at?: string
          season_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "pickem_brackets_bracket_id_fkey"
            columns: ["bracket_id"]
            isOneToOne: false
            referencedRelation: "playoff_brackets"
            referencedColumns: ["id"]
          },
        ]
      }
      pickem_picks: {
        Row: {
          match_id: string
          saved_at: string
          team_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          match_id: string
          saved_at?: string
          team_id: string
          user_id: string
        }
        Update: {
          match_id?: string
          saved_at?: string
          team_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "pickem_picks_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "pickem_picks_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "pickem_picks_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      player_achievements: {
        Row: {
          achievement_id: string
          announced_at: string | null
          grant_reason: string | null
          granted_by: string | null
          pinned_position: number | null
          progress: number
          seen_at: string | null
          unlocked_at: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          achievement_id: string
          announced_at?: string | null
          grant_reason?: string | null
          granted_by?: string | null
          pinned_position?: number | null
          progress?: number
          seen_at?: string | null
          unlocked_at?: string | null
          user_id: string
        }
        Update: {
          achievement_id?: string
          announced_at?: string | null
          grant_reason?: string | null
          granted_by?: string | null
          pinned_position?: number | null
          progress?: number
          seen_at?: string | null
          unlocked_at?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "player_achievements_achievement_id_fkey"
            columns: ["achievement_id"]
            isOneToOne: false
            referencedRelation: "achievements"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_achievements_granted_by_fkey"
            columns: ["granted_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_achievements_granted_by_fkey"
            columns: ["granted_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_achievements_granted_by_fkey"
            columns: ["granted_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_achievements_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_achievements_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_achievements_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      player_checkins: {
        Row: {
          added_by: string | null
          checked_in_at: string
          match_id: string
          source: Database["public"]["Enums"]["submission_source"]
          team_id: string
          user_id: string
          withdrawn_at: string | null
        }
        ComputedFields: never
        Insert: {
          added_by?: string | null
          checked_in_at?: string
          match_id: string
          source?: Database["public"]["Enums"]["submission_source"]
          team_id: string
          user_id: string
          withdrawn_at?: string | null
        }
        Update: {
          added_by?: string | null
          checked_in_at?: string
          match_id?: string
          source?: Database["public"]["Enums"]["submission_source"]
          team_id?: string
          user_id?: string
          withdrawn_at?: string | null
        }
        Relationships: []
      }
      player_map_stats: {
        Row: {
          created_at: string
          deaths: number
          id: string
          kills: number
          match_map_id: string
          score: number
          team_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          deaths: number
          id?: string
          kills: number
          match_map_id: string
          score: number
          team_id: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          deaths?: number
          id?: string
          kills?: number
          match_map_id?: string
          score?: number
          team_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "player_map_stats_match_map_id_fkey"
            columns: ["match_map_id"]
            isOneToOne: false
            referencedRelation: "match_maps"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_map_stats_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_map_stats_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_map_stats_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_map_stats_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      player_progress: {
        Row: {
          announced_level: number
          level: number
          seen_level: number
          sources: NonNullable<Json>
          updated_at: string
          user_id: string
          xp: number
        }
        ComputedFields: never
        Insert: {
          announced_level?: number
          level?: number
          seen_level?: number
          sources?: NonNullable<Json>
          updated_at?: string
          user_id: string
          xp?: number
        }
        Update: {
          announced_level?: number
          level?: number
          seen_level?: number
          sources?: NonNullable<Json>
          updated_at?: string
          user_id?: string
          xp?: number
        }
        Relationships: [
          {
            foreignKeyName: "player_progress_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_progress_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_progress_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: true
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      player_stat_flags: {
        Row: {
          created_at: string
          flagged_by: string | null
          id: string
          note: string | null
          season_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          flagged_by?: string | null
          id?: string
          note?: string | null
          season_id: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          flagged_by?: string | null
          id?: string
          note?: string | null
          season_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "player_stat_flags_flagged_by_fkey"
            columns: ["flagged_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_stat_flags_flagged_by_fkey"
            columns: ["flagged_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_stat_flags_flagged_by_fkey"
            columns: ["flagged_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_stat_flags_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_stat_flags_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_stat_flags_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "player_stat_flags_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      playoff_brackets: {
        Row: {
          created_at: string
          created_by: string | null
          deadlines: NonNullable<Json>
          division_id: string | null
          format: string
          id: string
          season_id: string
          seeds: string[]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          deadlines: NonNullable<Json>
          division_id?: string | null
          format?: string
          id?: string
          season_id: string
          seeds: string[]
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          deadlines?: NonNullable<Json>
          division_id?: string | null
          format?: string
          id?: string
          season_id?: string
          seeds?: string[]
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "playoff_brackets_division_id_fkey"
            columns: ["division_id"]
            isOneToOne: false
            referencedRelation: "divisions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "playoff_brackets_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      preseason_interest: {
        Row: {
          discord_channel_id: string | null
          discord_message_id: string | null
          interested: boolean | null
          invited_at: string
          responded_at: string | null
          responded_by: string | null
          season_id: string
          team_id: string
        }
        ComputedFields: never
        Insert: {
          discord_channel_id?: string | null
          discord_message_id?: string | null
          interested?: boolean | null
          invited_at?: string
          responded_at?: string | null
          responded_by?: string | null
          season_id: string
          team_id: string
        }
        Update: {
          discord_channel_id?: string | null
          discord_message_id?: string | null
          interested?: boolean | null
          invited_at?: string
          responded_at?: string | null
          responded_by?: string | null
          season_id?: string
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "preseason_interest_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_interest_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_interest_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_interest_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_interest_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: true
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      preseason_pairings: {
        Row: {
          away_team_id: string
          created_at: string
          discord_channel_id: string | null
          home_team_id: string
          id: string
          match_id: string | null
          season_id: string
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          away_team_id: string
          created_at?: string
          discord_channel_id?: string | null
          home_team_id: string
          id?: string
          match_id?: string | null
          season_id: string
          status?: string
          updated_at?: string
        }
        Update: {
          away_team_id?: string
          created_at?: string
          discord_channel_id?: string | null
          home_team_id?: string
          id?: string
          match_id?: string | null
          season_id?: string
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "preseason_pairings_away_team_id_fkey"
            columns: ["away_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_pairings_home_team_id_fkey"
            columns: ["home_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_pairings_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "preseason_pairings_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: true
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_pairings_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      preseason_proposals: {
        Row: {
          created_at: string
          discord_channel_id: string | null
          discord_message_id: string | null
          id: string
          pairing_id: string
          proposed_at: string
          proposed_by: string
          responded_at: string | null
          responded_by: string | null
          status: Database["public"]["Enums"]["reschedule_status"]
          team_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          pairing_id: string
          proposed_at: string
          proposed_by: string
          responded_at?: string | null
          responded_by?: string | null
          status?: Database["public"]["Enums"]["reschedule_status"]
          team_id: string
        }
        Update: {
          created_at?: string
          discord_channel_id?: string | null
          discord_message_id?: string | null
          id?: string
          pairing_id?: string
          proposed_at?: string
          proposed_by?: string
          responded_at?: string | null
          responded_by?: string | null
          status?: Database["public"]["Enums"]["reschedule_status"]
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "preseason_proposals_pairing_id_fkey"
            columns: ["pairing_id"]
            isOneToOne: false
            referencedRelation: "preseason_pairings"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_proposals_proposed_by_fkey"
            columns: ["proposed_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_proposals_proposed_by_fkey"
            columns: ["proposed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_proposals_proposed_by_fkey"
            columns: ["proposed_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_proposals_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_proposals_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_proposals_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "preseason_proposals_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          activision_id: string | null
          age_confirmed_at: string | null
          avatar_url: string | null
          banned_until: string | null
          bio: string | null
          calling_card: string | null
          cod_rank: Database["public"]["Enums"]["cod_rank"] | null
          controller_confirmed_at: string | null
          created_at: string
          discord_dms: boolean
          discord_id: string | null
          discord_profile_checked_at: string | null
          discord_synced_at: string | null
          discord_username: string | null
          favorite_weapon: string | null
          id: string
          is_free_agent: boolean
          is_player: boolean
          main_role: string | null
          platform: Database["public"]["Enums"]["platform"] | null
          profile_color: string | null
          rank_exception_at: string | null
          rank_exception_by: string | null
          stream_url: string | null
          tiktok_handle: string | null
          twitch_handle: string | null
          updated_at: string
          x_handle: string | null
          youtube_handle: string | null
        }
        ComputedFields: never
        Insert: {
          activision_id?: string | null
          age_confirmed_at?: string | null
          avatar_url?: string | null
          banned_until?: string | null
          bio?: string | null
          calling_card?: string | null
          cod_rank?: Database["public"]["Enums"]["cod_rank"] | null
          controller_confirmed_at?: string | null
          created_at?: string
          discord_dms?: boolean
          discord_id?: string | null
          discord_profile_checked_at?: string | null
          discord_synced_at?: string | null
          discord_username?: string | null
          favorite_weapon?: string | null
          id: string
          is_free_agent?: boolean
          is_player?: boolean
          main_role?: string | null
          platform?: Database["public"]["Enums"]["platform"] | null
          profile_color?: string | null
          rank_exception_at?: string | null
          rank_exception_by?: string | null
          stream_url?: string | null
          tiktok_handle?: string | null
          twitch_handle?: string | null
          updated_at?: string
          x_handle?: string | null
          youtube_handle?: string | null
        }
        Update: {
          activision_id?: string | null
          age_confirmed_at?: string | null
          avatar_url?: string | null
          banned_until?: string | null
          bio?: string | null
          calling_card?: string | null
          cod_rank?: Database["public"]["Enums"]["cod_rank"] | null
          controller_confirmed_at?: string | null
          created_at?: string
          discord_dms?: boolean
          discord_id?: string | null
          discord_profile_checked_at?: string | null
          discord_synced_at?: string | null
          discord_username?: string | null
          favorite_weapon?: string | null
          id?: string
          is_free_agent?: boolean
          is_player?: boolean
          main_role?: string | null
          platform?: Database["public"]["Enums"]["platform"] | null
          profile_color?: string | null
          rank_exception_at?: string | null
          rank_exception_by?: string | null
          stream_url?: string | null
          tiktok_handle?: string | null
          twitch_handle?: string | null
          updated_at?: string
          x_handle?: string | null
          youtube_handle?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "profiles_rank_exception_by_fkey"
            columns: ["rank_exception_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_rank_exception_by_fkey"
            columns: ["rank_exception_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "profiles_rank_exception_by_fkey"
            columns: ["rank_exception_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      rank_change_reviews: {
        Row: {
          changed_at: string
          direction: string
          discord_channel_id: string | null
          discord_claimed_at: string | null
          discord_message_id: string | null
          discord_outcome_at: string | null
          from_rank: Database["public"]["Enums"]["cod_rank"]
          id: string
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          steps: number
          team_id: string | null
          to_rank: Database["public"]["Enums"]["cod_rank"]
          user_id: string
          integrity_rank_json: Json | null
        }
        ComputedFields: "integrity_rank_json"
        Insert: {
          changed_at?: string
          direction: string
          discord_channel_id?: string | null
          discord_claimed_at?: string | null
          discord_message_id?: string | null
          discord_outcome_at?: string | null
          from_rank: Database["public"]["Enums"]["cod_rank"]
          id?: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          steps: number
          team_id?: string | null
          to_rank: Database["public"]["Enums"]["cod_rank"]
          user_id: string
        }
        Update: {
          changed_at?: string
          direction?: string
          discord_channel_id?: string | null
          discord_claimed_at?: string | null
          discord_message_id?: string | null
          discord_outcome_at?: string | null
          from_rank?: Database["public"]["Enums"]["cod_rank"]
          id?: string
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: string
          steps?: number
          team_id?: string | null
          to_rank?: Database["public"]["Enums"]["cod_rank"]
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "rank_change_reviews_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rank_change_reviews_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rank_change_reviews_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "rank_change_reviews_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      report_drafts: {
        Row: {
          created_at: string
          created_by: string
          id: string
          maps: NonNullable<Json>
          match_id: string
          screenshot_paths: string[]
          source: Database["public"]["Enums"]["submission_source"]
          team_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by: string
          id?: string
          maps?: NonNullable<Json>
          match_id: string
          screenshot_paths?: string[]
          source?: Database["public"]["Enums"]["submission_source"]
          team_id: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by?: string
          id?: string
          maps?: NonNullable<Json>
          match_id?: string
          screenshot_paths?: string[]
          source?: Database["public"]["Enums"]["submission_source"]
          team_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "report_drafts_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_drafts_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_drafts_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_drafts_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "report_drafts_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_drafts_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      report_submissions: {
        Row: {
          away_series: number
          created_at: string
          home_series: number
          id: string
          maps: NonNullable<Json>
          match_id: string
          player_stats: NonNullable<Json>
          screenshot_paths: string[]
          source: Database["public"]["Enums"]["submission_source"]
          submitted_at: string
          submitted_by: string
          team_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          away_series: number
          created_at?: string
          home_series: number
          id?: string
          maps?: NonNullable<Json>
          match_id: string
          player_stats?: NonNullable<Json>
          screenshot_paths?: string[]
          source?: Database["public"]["Enums"]["submission_source"]
          submitted_at?: string
          submitted_by: string
          team_id: string
          updated_at?: string
        }
        Update: {
          away_series?: number
          created_at?: string
          home_series?: number
          id?: string
          maps?: NonNullable<Json>
          match_id?: string
          player_stats?: NonNullable<Json>
          screenshot_paths?: string[]
          source?: Database["public"]["Enums"]["submission_source"]
          submitted_at?: string
          submitted_by?: string
          team_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "report_submissions_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "report_submissions_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_submissions_submitted_by_fkey"
            columns: ["submitted_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_submissions_submitted_by_fkey"
            columns: ["submitted_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_submissions_submitted_by_fkey"
            columns: ["submitted_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "report_submissions_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      reschedule_requests: {
        Row: {
          created_at: string
          id: string
          match_id: string
          proposed_at: string
          requested_by: string
          requested_by_team_id: string
          responded_at: string | null
          responded_by: string | null
          status: Database["public"]["Enums"]["reschedule_status"]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          match_id: string
          proposed_at: string
          requested_by: string
          requested_by_team_id: string
          responded_at?: string | null
          responded_by?: string | null
          status?: Database["public"]["Enums"]["reschedule_status"]
          updated_at?: string
        }
        Update: {
          created_at?: string
          id?: string
          match_id?: string
          proposed_at?: string
          requested_by?: string
          requested_by_team_id?: string
          responded_at?: string | null
          responded_by?: string | null
          status?: Database["public"]["Enums"]["reschedule_status"]
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "reschedule_requests_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "reschedule_requests_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reschedule_requests_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reschedule_requests_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reschedule_requests_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reschedule_requests_requested_by_team_id_fkey"
            columns: ["requested_by_team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reschedule_requests_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reschedule_requests_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "reschedule_requests_responded_by_fkey"
            columns: ["responded_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      roster_requests: {
        Row: {
          created_at: string
          id: string
          match_id: string | null
          note: string | null
          player_confirmed_at: string | null
          player_declined_at: string | null
          requested_by: string
          reviewed_at: string | null
          reviewed_by: string | null
          status: Database["public"]["Enums"]["request_status"]
          team_id: string
          type: Database["public"]["Enums"]["roster_request_type"]
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          id?: string
          match_id?: string | null
          note?: string | null
          player_confirmed_at?: string | null
          player_declined_at?: string | null
          requested_by: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: Database["public"]["Enums"]["request_status"]
          team_id: string
          type: Database["public"]["Enums"]["roster_request_type"]
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          id?: string
          match_id?: string | null
          note?: string | null
          player_confirmed_at?: string | null
          player_declined_at?: string | null
          requested_by?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          status?: Database["public"]["Enums"]["request_status"]
          team_id?: string
          type?: Database["public"]["Enums"]["roster_request_type"]
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "roster_requests_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "roster_requests_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "roster_requests_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      season_award_ballots: {
        Row: {
          saved_at: string
          season_id: string
          voter_id: string
        }
        ComputedFields: never
        Insert: {
          saved_at?: string
          season_id: string
          voter_id: string
        }
        Update: {
          saved_at?: string
          season_id?: string
          voter_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "season_award_ballots_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "season_awards"
            referencedColumns: ["season_id"]
          },
        ]
      }
      season_award_nominees: {
        Row: {
          added_reason: string | null
          category: string
          discord_id: string | null
          division_id: string | null
          facts: NonNullable<Json>
          id: string
          imported_player_id: string | null
          name: string
          player_key: string
          removed_at: string | null
          removed_reason: string | null
          season_id: string
          sort: number
          team_id: string | null
          tie_won: boolean
          user_id: string | null
          award_person: string | null
        }
        ComputedFields: "award_person"
        Insert: {
          added_reason?: string | null
          category: string
          discord_id?: string | null
          division_id?: string | null
          facts?: NonNullable<Json>
          id?: string
          imported_player_id?: string | null
          name: string
          player_key: string
          removed_at?: string | null
          removed_reason?: string | null
          season_id: string
          sort?: number
          team_id?: string | null
          tie_won?: boolean
          user_id?: string | null
        }
        Update: {
          added_reason?: string | null
          category?: string
          discord_id?: string | null
          division_id?: string | null
          facts?: NonNullable<Json>
          id?: string
          imported_player_id?: string | null
          name?: string
          player_key?: string
          removed_at?: string | null
          removed_reason?: string | null
          season_id?: string
          sort?: number
          team_id?: string | null
          tie_won?: boolean
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "season_award_nominees_imported_player_id_fkey"
            columns: ["imported_player_id"]
            isOneToOne: false
            referencedRelation: "imported_players"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_award_nominees_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "season_awards"
            referencedColumns: ["season_id"]
          },
        ]
      }
      season_award_votes: {
        Row: {
          nominee_id: string
          voter_id: string
        }
        ComputedFields: never
        Insert: {
          nominee_id: string
          voter_id: string
        }
        Update: {
          nominee_id?: string
          voter_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "season_award_votes_nominee_id_fkey"
            columns: ["nominee_id"]
            isOneToOne: false
            referencedRelation: "season_award_nominees"
            referencedColumns: ["id"]
          },
        ]
      }
      season_awards: {
        Row: {
          closes_at: string | null
          opened_at: string | null
          prepared_at: string
          season_id: string
        }
        ComputedFields: never
        Insert: {
          closes_at?: string | null
          opened_at?: string | null
          prepared_at?: string
          season_id: string
        }
        Update: {
          closes_at?: string | null
          opened_at?: string | null
          prepared_at?: string
          season_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "season_awards_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: true
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      season_discord_cleanup: {
        Row: {
          attempts: number
          counts: NonNullable<Json>
          finished_at: string | null
          last_error: string | null
          lease_until: string | null
          requested_at: string
          requested_by: string | null
          season_id: string
          user_cursor: string | null
        }
        ComputedFields: never
        Insert: {
          attempts?: number
          counts?: NonNullable<Json>
          finished_at?: string | null
          last_error?: string | null
          lease_until?: string | null
          requested_at?: string
          requested_by?: string | null
          season_id: string
          user_cursor?: string | null
        }
        Update: {
          attempts?: number
          counts?: NonNullable<Json>
          finished_at?: string | null
          last_error?: string | null
          lease_until?: string | null
          requested_at?: string
          requested_by?: string | null
          season_id?: string
          user_cursor?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "season_discord_cleanup_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_discord_cleanup_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_discord_cleanup_requested_by_fkey"
            columns: ["requested_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_discord_cleanup_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: true
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      season_division_placements: {
        Row: {
          division_id: string
          placed_at: string
          placed_by: string | null
          reason: string
          season_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          division_id: string
          placed_at?: string
          placed_by?: string | null
          reason: string
          season_id: string
          user_id: string
        }
        Update: {
          division_id?: string
          placed_at?: string
          placed_by?: string | null
          reason?: string
          season_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "season_division_placements_division_id_fkey"
            columns: ["division_id"]
            isOneToOne: false
            referencedRelation: "divisions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_division_placements_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_division_placements_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_division_placements_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_division_placements_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      season_player_ranks: {
        Row: {
          rank: Database["public"]["Enums"]["cod_rank"]
          recorded_at: string
          season_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          rank: Database["public"]["Enums"]["cod_rank"]
          recorded_at?: string
          season_id: string
          user_id: string
        }
        Update: {
          rank?: Database["public"]["Enums"]["cod_rank"]
          recorded_at?: string
          season_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "season_player_ranks_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_player_ranks_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_player_ranks_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "season_player_ranks_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      seasons: {
        Row: {
          availability_poll_enabled: boolean
          banner_url: string | null
          champion_team_id: string | null
          created_at: string
          crimson_tiers_required: boolean
          ended_at: string | null
          ended_by: string | null
          id: string
          integrity_enabled: boolean
          iridescent_exception_required: boolean
          map_veto_enabled: boolean
          match_nights: string[]
          match_time: string
          matches_per_week: number
          max_roster: number
          max_roster_changes: number
          max_starters: number
          max_subs: number
          name: string
          play_by_time: string
          playoff_teams: number
          playoffs_start_at: string | null
          playoffs_start_by: string | null
          preseason_generated_at: string | null
          preseason_invites_at: string | null
          prize_text: string | null
          regular_best_of: number
          regular_weeks: number
          roster_lock_at: string | null
          signups_open_at: string | null
          signups_started_at: string | null
          starts_on: string | null
          status: Database["public"]["Enums"]["season_status"]
          team_applications_required: boolean
          team_scheduling: boolean
          timezone: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          availability_poll_enabled?: boolean
          banner_url?: string | null
          champion_team_id?: string | null
          created_at?: string
          crimson_tiers_required?: boolean
          ended_at?: string | null
          ended_by?: string | null
          id?: string
          integrity_enabled?: boolean
          iridescent_exception_required?: boolean
          map_veto_enabled?: boolean
          match_nights?: string[]
          match_time?: string
          matches_per_week?: number
          max_roster?: number
          max_roster_changes?: number
          max_starters?: number
          max_subs?: number
          name: string
          play_by_time?: string
          playoff_teams?: number
          playoffs_start_at?: string | null
          playoffs_start_by?: string | null
          preseason_generated_at?: string | null
          preseason_invites_at?: string | null
          prize_text?: string | null
          regular_best_of?: number
          regular_weeks?: number
          roster_lock_at?: string | null
          signups_open_at?: string | null
          signups_started_at?: string | null
          starts_on?: string | null
          status?: Database["public"]["Enums"]["season_status"]
          team_applications_required?: boolean
          team_scheduling?: boolean
          timezone?: string
          updated_at?: string
        }
        Update: {
          availability_poll_enabled?: boolean
          banner_url?: string | null
          champion_team_id?: string | null
          created_at?: string
          crimson_tiers_required?: boolean
          ended_at?: string | null
          ended_by?: string | null
          id?: string
          integrity_enabled?: boolean
          iridescent_exception_required?: boolean
          map_veto_enabled?: boolean
          match_nights?: string[]
          match_time?: string
          matches_per_week?: number
          max_roster?: number
          max_roster_changes?: number
          max_starters?: number
          max_subs?: number
          name?: string
          play_by_time?: string
          playoff_teams?: number
          playoffs_start_at?: string | null
          playoffs_start_by?: string | null
          preseason_generated_at?: string | null
          preseason_invites_at?: string | null
          prize_text?: string | null
          regular_best_of?: number
          regular_weeks?: number
          roster_lock_at?: string | null
          signups_open_at?: string | null
          signups_started_at?: string | null
          starts_on?: string | null
          status?: Database["public"]["Enums"]["season_status"]
          team_applications_required?: boolean
          team_scheduling?: boolean
          timezone?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "seasons_ended_by_fkey"
            columns: ["ended_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seasons_ended_by_fkey"
            columns: ["ended_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "seasons_ended_by_fkey"
            columns: ["ended_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      server_members: {
        Row: {
          avatar_url: string | null
          discord_id: string
          display_name: string
          in_server: boolean
          public_id: string
          synced_at: string
          user_id: string | null
          username: string
        }
        ComputedFields: never
        Insert: {
          avatar_url?: string | null
          discord_id: string
          display_name: string
          in_server?: boolean
          public_id?: string
          synced_at?: string
          user_id?: string | null
          username: string
        }
        Update: {
          avatar_url?: string | null
          discord_id?: string
          display_name?: string
          in_server?: boolean
          public_id?: string
          synced_at?: string
          user_id?: string | null
          username?: string
        }
        Relationships: [
          {
            foreignKeyName: "server_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "server_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "server_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      staff_roles: {
        Row: {
          created_at: string
          granted_by: string | null
          role: Database["public"]["Enums"]["staff_role"]
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          granted_by?: string | null
          role: Database["public"]["Enums"]["staff_role"]
          user_id: string
        }
        Update: {
          created_at?: string
          granted_by?: string | null
          role?: Database["public"]["Enums"]["staff_role"]
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "staff_roles_granted_by_fkey"
            columns: ["granted_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "staff_roles_granted_by_fkey"
            columns: ["granted_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "staff_roles_granted_by_fkey"
            columns: ["granted_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "staff_roles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "staff_roles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "staff_roles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      stat_mismatches: {
        Row: {
          away_value: string | null
          created_at: string
          field: string
          home_value: string | null
          id: string
          kind: Database["public"]["Enums"]["mismatch_kind"]
          match_map_id: string
          resolved_at: string | null
          resolved_by: string | null
          resolved_value: string | null
          updated_at: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          away_value?: string | null
          created_at?: string
          field: string
          home_value?: string | null
          id?: string
          kind: Database["public"]["Enums"]["mismatch_kind"]
          match_map_id: string
          resolved_at?: string | null
          resolved_by?: string | null
          resolved_value?: string | null
          updated_at?: string
          user_id?: string | null
        }
        Update: {
          away_value?: string | null
          created_at?: string
          field?: string
          home_value?: string | null
          id?: string
          kind?: Database["public"]["Enums"]["mismatch_kind"]
          match_map_id?: string
          resolved_at?: string | null
          resolved_by?: string | null
          resolved_value?: string | null
          updated_at?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "stat_mismatches_match_map_id_fkey"
            columns: ["match_map_id"]
            isOneToOne: false
            referencedRelation: "match_maps"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stat_mismatches_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stat_mismatches_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stat_mismatches_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stat_mismatches_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stat_mismatches_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "stat_mismatches_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      sub_volunteers: {
        Row: {
          created_at: string
          match_id: string
          team_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          match_id: string
          team_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          match_id?: string
          team_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "sub_volunteers_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "sub_volunteers_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sub_volunteers_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sub_volunteers_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sub_volunteers_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "sub_volunteers_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      team_applications: {
        Row: {
          answers: NonNullable<Json>
          confirmed_ranks: NonNullable<Json>
          discord_answers_message_id: string | null
          discord_channel_id: string | null
          discord_message_id: string | null
          nudges: number
          quiz: NonNullable<Json>
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          signals: NonNullable<Json>
          started_at: string
          status: string
          submitted_at: string | null
          team_id: string
          updated_at: string
          writer_id: string | null
          writer_role: string
        }
        ComputedFields: never
        Insert: {
          answers?: NonNullable<Json>
          confirmed_ranks?: NonNullable<Json>
          discord_answers_message_id?: string | null
          discord_channel_id?: string | null
          discord_message_id?: string | null
          nudges?: number
          quiz?: NonNullable<Json>
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          signals?: NonNullable<Json>
          started_at?: string
          status?: string
          submitted_at?: string | null
          team_id: string
          updated_at?: string
          writer_id?: string | null
          writer_role: string
        }
        Update: {
          answers?: NonNullable<Json>
          confirmed_ranks?: NonNullable<Json>
          discord_answers_message_id?: string | null
          discord_channel_id?: string | null
          discord_message_id?: string | null
          nudges?: number
          quiz?: NonNullable<Json>
          review_note?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          signals?: NonNullable<Json>
          started_at?: string
          status?: string
          submitted_at?: string | null
          team_id?: string
          updated_at?: string
          writer_id?: string | null
          writer_role?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_applications_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: true
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_applications_writer_id_fkey"
            columns: ["writer_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_applications_writer_id_fkey"
            columns: ["writer_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_applications_writer_id_fkey"
            columns: ["writer_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      team_invites: {
        Row: {
          created_at: string
          expires_at: string
          id: string
          invited_by: string
          responded_at: string | null
          role: Database["public"]["Enums"]["member_role"] | null
          status: Database["public"]["Enums"]["invite_status"]
          team_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          expires_at?: string
          id?: string
          invited_by: string
          responded_at?: string | null
          role?: Database["public"]["Enums"]["member_role"] | null
          status?: Database["public"]["Enums"]["invite_status"]
          team_id: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          expires_at?: string
          id?: string
          invited_by?: string
          responded_at?: string | null
          role?: Database["public"]["Enums"]["member_role"] | null
          status?: Database["public"]["Enums"]["invite_status"]
          team_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_invites_invited_by_fkey"
            columns: ["invited_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_invites_invited_by_fkey"
            columns: ["invited_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_invites_invited_by_fkey"
            columns: ["invited_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_invites_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_invites_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_invites_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_invites_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      team_members: {
        Row: {
          created_at: string
          emergency_match_id: string | null
          id: string
          is_emergency: boolean
          joined_at: string
          left_at: string | null
          role: Database["public"]["Enums"]["member_role"]
          season_id: string
          team_id: string
          updated_at: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          emergency_match_id?: string | null
          id?: string
          is_emergency?: boolean
          joined_at?: string
          left_at?: string | null
          role?: Database["public"]["Enums"]["member_role"]
          season_id: string
          team_id: string
          updated_at?: string
          user_id: string
        }
        Update: {
          created_at?: string
          emergency_match_id?: string | null
          id?: string
          is_emergency?: boolean
          joined_at?: string
          left_at?: string | null
          role?: Database["public"]["Enums"]["member_role"]
          season_id?: string
          team_id?: string
          updated_at?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_members_emergency_match_fkey"
            columns: ["emergency_match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "team_members_emergency_match_fkey"
            columns: ["emergency_match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_members_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_members_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_members_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      team_payments: {
        Row: {
          marked_by: string | null
          note: string | null
          paid_at: string
          team_id: string
        }
        ComputedFields: never
        Insert: {
          marked_by?: string | null
          note?: string | null
          paid_at?: string
          team_id: string
        }
        Update: {
          marked_by?: string | null
          note?: string | null
          paid_at?: string
          team_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_payments_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: true
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      team_rank_proofs: {
        Row: {
          added_at: string
          kind: string
          path: string
          team_id: string
          url: string | null
          user_id: string
        }
        ComputedFields: never
        Insert: {
          added_at?: string
          kind: string
          path: string
          team_id: string
          url?: string | null
          user_id: string
        }
        Update: {
          added_at?: string
          kind?: string
          path?: string
          team_id?: string
          url?: string | null
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_rank_proofs_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_rank_proofs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_rank_proofs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_rank_proofs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      team_recruit_interest: {
        Row: {
          created_at: string
          notified_at: string | null
          post_id: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          notified_at?: string | null
          post_id: string
          user_id: string
        }
        Update: {
          created_at?: string
          notified_at?: string | null
          post_id?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_recruit_interest_post_id_fkey"
            columns: ["post_id"]
            isOneToOne: false
            referencedRelation: "team_recruit_posts"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_recruit_interest_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_recruit_interest_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_recruit_interest_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      team_recruit_posts: {
        Row: {
          active: boolean
          availability: string | null
          closed_reason: string | null
          created_at: string
          created_by: string | null
          discord_channel_id: string | null
          discord_message_id: string | null
          flyer_path: string | null
          id: string
          looking_for: string
          note: string | null
          roles: string[]
          season_id: string
          team_id: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          active?: boolean
          availability?: string | null
          closed_reason?: string | null
          created_at?: string
          created_by?: string | null
          discord_channel_id?: string | null
          discord_message_id?: string | null
          flyer_path?: string | null
          id?: string
          looking_for: string
          note?: string | null
          roles?: string[]
          season_id: string
          team_id: string
          updated_at?: string
        }
        Update: {
          active?: boolean
          availability?: string | null
          closed_reason?: string | null
          created_at?: string
          created_by?: string | null
          discord_channel_id?: string | null
          discord_message_id?: string | null
          flyer_path?: string | null
          id?: string
          looking_for?: string
          note?: string | null
          roles?: string[]
          season_id?: string
          team_id?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "team_recruit_posts_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_recruit_posts_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_recruit_posts_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_recruit_posts_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_recruit_posts_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      team_transactions: {
        Row: {
          by_staff: boolean
          created_at: string
          discord_posted_at: string | null
          id: number
          kind: string
          prev_user_id: string | null
          role: Database["public"]["Enums"]["member_role"] | null
          season_id: string
          team_id: string
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          by_staff?: boolean
          created_at?: string
          discord_posted_at?: string | null
          id?: never
          kind: string
          prev_user_id?: string | null
          role?: Database["public"]["Enums"]["member_role"] | null
          season_id: string
          team_id: string
          user_id?: string | null
        }
        Update: {
          by_staff?: boolean
          created_at?: string
          discord_posted_at?: string | null
          id?: never
          kind?: string
          prev_user_id?: string | null
          role?: Database["public"]["Enums"]["member_role"] | null
          season_id?: string
          team_id?: string
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "team_transactions_prev_user_id_fkey"
            columns: ["prev_user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_transactions_prev_user_id_fkey"
            columns: ["prev_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_transactions_prev_user_id_fkey"
            columns: ["prev_user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_transactions_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_transactions_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_transactions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_transactions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "team_transactions_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
        ]
      }
      teams: {
        Row: {
          banned_at: string | null
          banned_by: string | null
          banned_reason: string | null
          banner_url: string | null
          captain_id: string | null
          co_captain_2_id: string | null
          co_captain_id: string | null
          created_as_manager: boolean
          created_at: string
          description: string | null
          discord_channel_id: string | null
          discord_role_id: string | null
          discord_voice_channel_id: string | null
          division_id: string | null
          forfeit_count: number
          id: string
          imported_at: string | null
          logo_url: string | null
          name: string
          previous_team_id: string | null
          requested_division_id: string | null
          review_note: string | null
          role_color: string | null
          roster_changes_used: number
          season_id: string
          status: Database["public"]["Enums"]["team_status"]
          tag: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          banned_at?: string | null
          banned_by?: string | null
          banned_reason?: string | null
          banner_url?: string | null
          captain_id?: string | null
          co_captain_2_id?: string | null
          co_captain_id?: string | null
          created_as_manager?: boolean
          created_at?: string
          description?: string | null
          discord_channel_id?: string | null
          discord_role_id?: string | null
          discord_voice_channel_id?: string | null
          division_id?: string | null
          forfeit_count?: number
          id?: string
          imported_at?: string | null
          logo_url?: string | null
          name: string
          previous_team_id?: string | null
          requested_division_id?: string | null
          review_note?: string | null
          role_color?: string | null
          roster_changes_used?: number
          season_id: string
          status?: Database["public"]["Enums"]["team_status"]
          tag: string
          updated_at?: string
        }
        Update: {
          banned_at?: string | null
          banned_by?: string | null
          banned_reason?: string | null
          banner_url?: string | null
          captain_id?: string | null
          co_captain_2_id?: string | null
          co_captain_id?: string | null
          created_as_manager?: boolean
          created_at?: string
          description?: string | null
          discord_channel_id?: string | null
          discord_role_id?: string | null
          discord_voice_channel_id?: string | null
          division_id?: string | null
          forfeit_count?: number
          id?: string
          imported_at?: string | null
          logo_url?: string | null
          name?: string
          previous_team_id?: string | null
          requested_division_id?: string | null
          review_note?: string | null
          role_color?: string | null
          roster_changes_used?: number
          season_id?: string
          status?: Database["public"]["Enums"]["team_status"]
          tag?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "teams_captain_id_fkey"
            columns: ["captain_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_captain_id_fkey"
            columns: ["captain_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_captain_id_fkey"
            columns: ["captain_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_co_captain_2_id_fkey"
            columns: ["co_captain_2_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_co_captain_2_id_fkey"
            columns: ["co_captain_2_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_co_captain_2_id_fkey"
            columns: ["co_captain_2_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_co_captain_id_fkey"
            columns: ["co_captain_id"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_co_captain_id_fkey"
            columns: ["co_captain_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_co_captain_id_fkey"
            columns: ["co_captain_id"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_division_id_fkey"
            columns: ["division_id"]
            isOneToOne: false
            referencedRelation: "divisions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "teams_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      veto_templates: {
        Row: {
          key: string
          seconds: number
          steps: NonNullable<Json>
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          key: string
          seconds?: number
          steps: NonNullable<Json>
          updated_at?: string
        }
        Update: {
          key?: string
          seconds?: number
          steps?: NonNullable<Json>
          updated_at?: string
        }
        Relationships: []
      }
      xp_rules: {
        Row: {
          key: string
          label: string
          points: number
          sort_order: number
        }
        ComputedFields: never
        Insert: {
          key: string
          label: string
          points: number
          sort_order: number
        }
        Update: {
          key?: string
          label?: string
          points?: number
          sort_order?: number
        }
        Relationships: []
      }
    }
    Views: {
      audit_log_public: {
        Row: {
          action: string | null
          actor_id: string | null
          actor_name: string | null
          actor_role: string | null
          created_at: string | null
          id: number | null
          new_data: Json | null
          old_data: Json | null
          row_id: string | null
          summary: string | null
          table_name: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      disputes_public: {
        Row: {
          category: Database["public"]["Enums"]["dispute_category"]
          created_at: string
          id: string
          match_id: string
          opened_by: string
          reason: string
          resolution: string | null
          resolved_at: string | null
          resolved_by: string | null
          status: Database["public"]["Enums"]["dispute_status"]
          team_id: string
        }
        ComputedFields: never
        Insert: {
          category?: Database["public"]["Enums"]["dispute_category"] | null
          created_at?: string | null
          id?: string | null
          match_id?: string | null
          opened_by?: string | null
          reason?: string | null
          resolution?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: Database["public"]["Enums"]["dispute_status"] | null
          team_id?: string | null
        }
        Update: {
          category?: Database["public"]["Enums"]["dispute_category"] | null
          created_at?: string | null
          id?: string | null
          match_id?: string | null
          opened_by?: string | null
          reason?: string | null
          resolution?: string | null
          resolved_at?: string | null
          resolved_by?: string | null
          status?: Database["public"]["Enums"]["dispute_status"] | null
          team_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "disputes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "match_results_v"
            referencedColumns: ["match_id"]
          },
          {
            foreignKeyName: "disputes_match_id_fkey"
            columns: ["match_id"]
            isOneToOne: false
            referencedRelation: "matches"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_opened_by_fkey"
            columns: ["opened_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_opened_by_fkey"
            columns: ["opened_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_opened_by_fkey"
            columns: ["opened_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "free_agents"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles_public"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "disputes_team_id_fkey"
            columns: ["team_id"]
            isOneToOne: false
            referencedRelation: "teams"
            referencedColumns: ["id"]
          },
        ]
      }
      free_agents: {
        Row: {
          activision_id: string | null
          availability: string | null
          avatar_url: string | null
          created_at: string
          id: string
          note: string | null
          platform: Database["public"]["Enums"]["platform"] | null
          preferred_role: string | null
          profile_complete: boolean | null
        }
        ComputedFields: never
        Relationships: []
      }
      match_results_v: {
        Row: {
          deciding_diff: number | null
          division_id: string | null
          is_home: boolean | null
          maps_lost: number | null
          maps_won: number | null
          match_id: string
          opponent_id: string | null
          playoff_round: number | null
          scheduled_at: string
          season_id: string
          stage: Database["public"]["Enums"]["match_stage"]
          status: Database["public"]["Enums"]["match_status"]
          team_id: string | null
          week: number
          won: boolean | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "matches_division_id_fkey"
            columns: ["division_id"]
            isOneToOne: false
            referencedRelation: "divisions"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles_public: {
        Row: {
          activision_id: string | null
          avatar_url: string | null
          banned_until: string | null
          created_at: string
          id: string
          is_free_agent: boolean
          platform: Database["public"]["Enums"]["platform"] | null
        }
        ComputedFields: never
        Insert: {
          activision_id?: string | null
          avatar_url?: string | null
          banned_until?: string | null
          created_at?: string | null
          id?: string | null
          is_free_agent?: boolean | null
          platform?: Database["public"]["Enums"]["platform"] | null
        }
        Update: {
          activision_id?: string | null
          avatar_url?: string | null
          banned_until?: string | null
          created_at?: string | null
          id?: string | null
          is_free_agent?: boolean | null
          platform?: Database["public"]["Enums"]["platform"] | null
        }
        Relationships: []
      }
      season_champions_v: {
        Row: {
          division_id: string | null
          season_id: string | null
          team_id: string | null
        }
        ComputedFields: never
        Relationships: []
      }
      team_maps_played_v: {
        Row: {
          maps_played: number | null
          season_id: string
          team_id: string | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "matches_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
      team_mode_records_v: {
        Row: {
          losses: number | null
          mode_id: string
          mode_name: string
          season_id: string
          team_id: string | null
          wins: number | null
        }
        ComputedFields: never
        Relationships: [
          {
            foreignKeyName: "match_maps_mode_id_fkey"
            columns: ["mode_id"]
            isOneToOne: false
            referencedRelation: "game_modes"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "matches_season_id_fkey"
            columns: ["season_id"]
            isOneToOne: false
            referencedRelation: "seasons"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Functions: {
      account_action_block: { Args: { p_user: string }; Returns: string }
      account_history: { Args: { p_user: string }; Returns: string }
      achievement_by_hand: {
        Args: {
          p_achievement_id: string
          p_give: boolean
          p_reason: string
          p_user_id: string
        }
        Returns: undefined
      }
      achievement_values: {
        Args: { p_user_ids?: string[] }
        Returns: {
          achievement_id: string
          user_id: string
          value: number
        }[]
      }
      achievements_for: {
        Args: { p_user_id: string }
        Returns: {
          active: boolean
          description: string
          holders: number
          icon: string
          id: string
          image_url: string
          metric: string
          mode_id: string
          name: string
          pinned_position: number
          progress: number
          rarity: string
          season_id: string
          seen_at: string
          sort_order: number
          target: number
          unlocked_at: string
          xp: number
        }[]
      }
      achievements_refresh: {
        Args: { p_user_ids?: string[] }
        Returns: undefined
      }
      add_dispute_comment: {
        Args: { p_body: string; p_dispute_id: string }
        Returns: string
      }
      admin_add_player: {
        Args: {
          p_role?: Database["public"]["Enums"]["member_role"]
          p_team_id: string
          p_user_id: string
        }
        Returns: Database["public"]["Enums"]["member_role"]
      }
      admin_approve_without_application: {
        Args: { p_division_id: string; p_reason: string; p_team_id: string }
        Returns: undefined
      }
      admin_approved_application: { Args: { p_team_id: string }; Returns: Json }
      admin_award_add: {
        Args: {
          p_category: string
          p_player_key: string
          p_reason: string
          p_season_id: string
        }
        Returns: undefined
      }
      admin_award_ballots: { Args: { p_season_id: string }; Returns: Json }
      admin_award_break_tie: {
        Args: { p_nominee_ids: string[]; p_reason: string }
        Returns: undefined
      }
      admin_award_options: {
        Args: { p_category: string; p_season_id: string }
        Returns: {
          division_name: string
          name: string
          player_key: string
          team_tag: string
        }[]
      }
      admin_award_remove: {
        Args: { p_nominee_id: string; p_reason: string }
        Returns: undefined
      }
      admin_awards_open: { Args: { p_season_id: string }; Returns: string }
      admin_awards_prepare: { Args: { p_season_id: string }; Returns: number }
      admin_ban_team: {
        Args: { p_confirm: string; p_reason: string; p_team_id: string }
        Returns: Json
      }
      admin_clear_result: { Args: { p_match_id: string }; Returns: undefined }
      admin_delete_team: { Args: { p_team_id: string }; Returns: Json }
      admin_division_placements: {
        Args: Record<PropertyKey, never>
        Returns: {
          activision_id: string
          division_id: string
          division_name: string
          name: string
          placed_at: string
          placed_by_name: string
          rank: Database["public"]["Enums"]["cod_rank"]
          reason: string
          team_tag: string
          user_id: string
        }[]
      }
      admin_eights_clear_queue: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      admin_eights_queue: {
        Args: Record<PropertyKey, never>
        Returns: {
          joined_at: string
          name: string
          user_id: string
        }[]
      }
      admin_eights_remove_from_queue: {
        Args: { p_user_id: string }
        Returns: undefined
      }
      admin_end_season: {
        Args: { p_confirm: string; p_season_id: string }
        Returns: Json
      }
      admin_extend_deadline: {
        Args: { p_match_id: string; p_play_by: string; p_reason: string }
        Returns: undefined
      }
      admin_forfeit: {
        Args: { p_forfeit_team_id: string; p_match_id: string }
        Returns: undefined
      }
      admin_forfeit_match: {
        Args: { p_match_id: string; p_reason: string; p_side: string }
        Returns: Json
      }
      admin_grant_achievement: {
        Args: { p_achievement_id: string; p_reason: string; p_user_id: string }
        Returns: undefined
      }
      admin_health: { Args: Record<PropertyKey, never>; Returns: Json }
      admin_hide_from_leaderboard: {
        Args: { p_player_key: string; p_reason: string }
        Returns: undefined
      }
      admin_imported_claims: {
        Args: Record<PropertyKey, never>
        Returns: {
          created_at: string
          deaths: number
          discord_check: string
          id: string
          imported_activision_id: string
          imported_id: string
          imported_linked: boolean
          imported_name: string
          is_captain: boolean
          kills: number
          maps: number
          note: string
          other_pending: number
          recused: boolean
          review_note: string
          reviewed_at: string
          reviewer_name: string
          role: string
          status: string
          team_id: string
          team_name: string
          team_tag: string
          user_activision_id: string
          user_avatar_url: string
          user_discord_name: string
          user_id: string
          user_team_tag: string
        }[]
      }
      admin_imported_players: {
        Args: Record<PropertyKey, never>
        Returns: {
          activision_id: string
          claimed_at: string
          deaths: number
          discord_hint: string
          id: string
          is_captain: boolean
          kills: number
          maps: number
          name: string
          note: string
          played_tag: string
          recused: boolean
          role: string
          source: string
          team_has_captain: boolean
          team_id: string
          team_name: string
          team_status: string
          team_tag: string
          user_id: string
          user_name: string
        }[]
      }
      admin_kick_from_discord: {
        Args: { p_reason?: string; p_user: string }
        Returns: undefined
      }
      admin_lift_integrity_restriction: {
        Args: {
          p_division_id?: string
          p_note?: string
          p_restriction_id: string
        }
        Returns: undefined
      }
      admin_link_imported_player: {
        Args: { p_imported_id: string; p_user_id: string }
        Returns: string
      }
      admin_merge_imported_players: {
        Args: { p_drop: string; p_keep: string }
        Returns: undefined
      }
      admin_mismatch_queue: { Args: Record<PropertyKey, never>; Returns: Json }
      admin_overhaul_team: {
        Args: { p_confirm: string; p_reason: string; p_team_id: string }
        Returns: Json
      }
      admin_overturn_no_show: {
        Args: { p_match_id: string; p_reason: string }
        Returns: Json
      }
      admin_overview: { Args: Record<PropertyKey, never>; Returns: Json }
      admin_place_player: {
        Args: { p_division: string; p_reason?: string; p_user: string }
        Returns: undefined
      }
      admin_player_analysis: {
        Args: { p_season_id?: string }
        Returns: {
          activision_id: string
          aliases: string[]
          avatar_url: string
          calling_card: string
          championships: number
          deaths: number
          discord_username: string
          hidden: boolean
          hidden_reason: string
          kd: number
          kills: number
          kind: string
          last_played: string
          map_wins: number
          maps: number
          matches: number
          mvps: number
          name: string
          player_key: string
          recent_deaths: number
          recent_kills: number
          recent_maps: number
          seasons: number
          series_losses: number
          series_wins: number
          team_id: string
          team_logo_url: string
          team_name: string
          team_names: string[]
          team_tag: string
          user_id: string
          win_pct: number
        }[]
      }
      admin_player_career: { Args: { p_player_key: string }; Returns: Json }
      admin_preview_achievement: {
        Args: {
          p_metric: string
          p_mode_id?: string
          p_season_id?: string
          p_target: number
        }
        Returns: number
      }
      admin_remove_account: {
        Args: { p_kick?: boolean; p_reason?: string; p_user: string }
        Returns: Json
      }
      admin_remove_imported_player: {
        Args: { p_imported_id: string }
        Returns: undefined
      }
      admin_remove_match_comment: {
        Args: { p_id: string; p_reason: string }
        Returns: undefined
      }
      admin_remove_scrim: {
        Args: { p_reason: string; p_scrim: string }
        Returns: undefined
      }
      admin_restore_match_comment: {
        Args: { p_id: string }
        Returns: undefined
      }
      admin_return_application: {
        Args: { p_note: string; p_team_id: string }
        Returns: undefined
      }
      admin_review_imported_claim: {
        Args: { p_approve: boolean; p_claim_id: string; p_note?: string }
        Returns: Json
      }
      admin_revoke_achievement: {
        Args: { p_achievement_id: string; p_reason: string; p_user_id: string }
        Returns: undefined
      }
      admin_save_veto_template: {
        Args: { p_key: string; p_seconds: number; p_steps: Json }
        Returns: undefined
      }
      admin_set_checkin: {
        Args: {
          p_in: boolean
          p_match_id: string
          p_reason: string
          p_user_id: string
        }
        Returns: undefined
      }
      admin_set_match_counted: {
        Args: { p_counted: boolean; p_match_id: string; p_reason: string }
        Returns: undefined
      }
      admin_set_match_time: {
        Args: { p_at: string; p_match_id: string; p_override?: boolean; p_reason: string }
        Returns: undefined
      }
      admin_set_playoff_night: {
        Args: { p_season_id: string; p_start: string; p_start_by: string }
        Returns: undefined
      }
      admin_set_result: {
        Args: { p_maps: Json; p_match_id: string; p_reason: string }
        Returns: undefined
      }
      admin_set_team_captain: {
        Args: { p_team_id: string; p_user_id: string }
        Returns: undefined
      }
      admin_set_team_paid: {
        Args: { p_note?: string; p_paid: boolean; p_team_id: string }
        Returns: undefined
      }
      admin_set_xp_rule: {
        Args: { p_key: string; p_points: number }
        Returns: undefined
      }
      admin_team_applications: { Args: { p_season_id: string }; Returns: Json }
      admin_team_payments: {
        Args: { p_season_id: string }
        Returns: {
          marked_by: string | null
          note: string | null
          paid_at: string
          team_id: string
        }[]
      }
      admin_team_ban_preview: { Args: { p_team_id: string }; Returns: Json }
      admin_tournament_build: {
        Args: { p_seeds: string[]; p_tournament: string }
        Returns: undefined
      }
      admin_tournament_cancel: {
        Args: { p_reason?: string; p_tournament: string }
        Returns: undefined
      }
      admin_tournament_open: {
        Args: { p_tournament: string }
        Returns: undefined
      }
      admin_tournament_remove_entry: {
        Args: { p_entry: string; p_reason: string }
        Returns: undefined
      }
      admin_tournament_result: {
        Args: {
          p_away?: number
          p_forfeit?: string
          p_home?: number
          p_match: string
          p_reason?: string
        }
        Returns: undefined
      }
      admin_tournament_save: {
        Args: { p_data?: Json; p_tournament?: string }
        Returns: string
      }
      admin_unhide_from_leaderboard: {
        Args: { p_player_key: string }
        Returns: undefined
      }
      admin_veto: {
        Args: {
          p_action: string
          p_match_id: string
          p_payload?: Json
          p_reason: string
        }
        Returns: undefined
      }
      analysis_aliases: {
        Args: { p_key: string; p_user: string }
        Returns: string[]
      }
      analysis_hidden_reason: {
        Args: { p_key: string; p_user: string }
        Returns: string
      }
      application_for_update: {
        Args: { p_team: string }
        Returns: {
          answers: NonNullable<Json>
          confirmed_ranks: NonNullable<Json>
          discord_answers_message_id: string | null
          discord_channel_id: string | null
          discord_message_id: string | null
          nudges: number
          quiz: NonNullable<Json>
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          signals: NonNullable<Json>
          started_at: string
          status: string
          submitted_at: string | null
          team_id: string
          updated_at: string
          writer_id: string | null
          writer_role: string
        }
        SetofOptions: {
          from: "*"
          to: "team_applications"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      application_open_notify: { Args: { p_team: string }; Returns: undefined }
      application_players: { Args: { p_team: string }; Returns: Json }
      application_questions: { Args: { p_team: string }; Returns: string[] }
      application_quiz_score: { Args: { p_quiz: Json }; Returns: number }
      application_ready: { Args: { p_team: string }; Returns: boolean }
      application_role: {
        Args: { p_team: string; p_user: string }
        Returns: string
      }
      apply_map_resolutions: {
        Args: { p_match_map_id: string }
        Returns: undefined
      }
      apply_reports: {
        Args: {
          p_away: Omit<
            Database["public"]["Tables"]["report_submissions"]["Row"],
            Database["public"]["Tables"]["report_submissions"]["ComputedFields"]
          >
          p_home: Omit<
            Database["public"]["Tables"]["report_submissions"]["Row"],
            Database["public"]["Tables"]["report_submissions"]["ComputedFields"]
          >
          p_match_id: string
          p_source: Database["public"]["Enums"]["result_source"]
        }
        Returns: Database["public"]["Enums"]["match_status"]
      }
      audit_feed_advance: { Args: { p_last_id: number }; Returns: undefined }
      audit_feed_pending: {
        Args: { p_limit?: number }
        Returns: {
          action: string
          actor_role: string
          created_at: string
          id: number
          summary: string
          table_name: string
        }[]
      }
      audit_log_feed: {
        Args: Record<PropertyKey, never>
        Returns: {
          action: string
          actor_id: string
          actor_name: string
          actor_role: string
          created_at: string
          id: number
          new_data: Json
          old_data: Json
          row_id: string
          summary: string
          table_name: string
        }[]
      }
      audit_row_label: {
        Args: { p_data: Json; p_row_id: string; p_table: string }
        Returns: string
      }
      audit_strip: { Args: { p: Json }; Returns: Json }
      audit_summary: {
        Args: {
          p_action: string
          p_actor_name: string
          p_actor_role: string
          p_new: Json
          p_old: Json
          p_row_id: string
          p_table: string
        }
        Returns: string
      }
      auto_confirm_reports: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      availability_open: { Args: { p_match_id: string }; Returns: boolean }
      availability_players: {
        Args: { p_match_id: string }
        Returns: {
          team_id: string
          user_id: string
        }[]
      }
      availability_slots: {
        Args: { p_match_id: string }
        Returns: {
          at: string
          day: string
        }[]
      }
      availability_state: { Args: { p_match_id: string }; Returns: Json }
      available_players: {
        Args: { p_match_id: string; p_team_id: string }
        Returns: number
      }
      award_add: {
        Args: {
          p_category: string
          p_player_key: string
          p_reason: string
          p_season_id: string
        }
        Returns: undefined
      }
      award_audit: {
        Args: { p_action: string; p_data: Json; p_season_id: string }
        Returns: undefined
      }
      award_block: {
        Args: {
          n: Omit<
            Database["public"]["Tables"]["season_award_nominees"]["Row"],
            Database["public"]["Tables"]["season_award_nominees"]["ComputedFields"]
          >
          p_division: string
          p_teams: string[]
          p_user: string
        }
        Returns: string
      }
      award_editable: { Args: { p_season_id: string }; Returns: undefined }
      award_label: { Args: { p_category: string }; Returns: string }
      award_person: {
        Args: {
          n: Omit<
            Database["public"]["Tables"]["season_award_nominees"]["Row"],
            Database["public"]["Tables"]["season_award_nominees"]["ComputedFields"]
          >
        }
        Returns: string
      }
      award_pool: {
        Args: { p_season_id: string }
        Returns: {
          category: string
          division_id: string
          facts: Json
          name: string
          player_key: string
          qualifies: boolean
          sort: number
          team_id: string
          user_id: string
        }[]
      }
      award_reason: { Args: { p_reason: string }; Returns: string }
      award_recused: {
        Args: { p_person: string; p_season_id: string; p_team: string }
        Returns: boolean
      }
      award_seasons: {
        Args: Record<PropertyKey, never>
        Returns: {
          closes_at: string
          season_id: string
          season_name: string
          status: string
        }[]
      }
      award_spots: { Args: { p_category: string }; Returns: number }
      award_tally: {
        Args: { p_season_id: string }
        Returns: {
          nominee_id: string
          result: string
          votes: number
        }[]
      }
      award_teams: {
        Args: { p_season_id: string; p_user: string }
        Returns: string[]
      }
      award_vote_problem: {
        Args: { p_season_id: string; p_user: string }
        Returns: string
      }
      award_winners: {
        Args: { p_season_id?: string; p_user?: string }
        Returns: {
          avatar_url: string
          calling_card: string
          category: string
          division_name: string
          name: string
          season_id: string
          season_name: string
          team_id: string
          team_logo_url: string
          team_name: string
          team_tag: string
          user_id: string
        }[]
      }
      ban_player: {
        Args: { p_reason: string; p_until: string; p_user_id: string }
        Returns: undefined
      }
      banned_teams: {
        Args: Record<PropertyKey, never>
        Returns: {
          banned_at: string
          name: string
          reason: string
          season_id: string
          tag: string
          team_id: string
          user_ids: string[]
        }[]
      }
      bring_back_team: {
        Args: {
          p_as_manager?: boolean
          p_division_id?: string
          p_invites?: string[]
          p_name?: string
          p_tag?: string
          p_team_id: string
        }
        Returns: Json
      }
      broadcast_casters: {
        Args: { p_match_ids: string[] }
        Returns: {
          caster: string
          match_id: string
        }[]
      }
      can_edit_application: { Args: { p_team: string }; Returns: boolean }
      can_emergency_sub: { Args: { p_user_id: string }; Returns: boolean }
      can_enter_stats: { Args: { p_match_id: string }; Returns: boolean }
      can_enter_stats_for: {
        Args: { p_match_id: string; p_user_id: string }
        Returns: boolean
      }
      can_flag_player_stats: {
        Args: { p_season_id: string; p_user_id: string }
        Returns: boolean
      }
      can_staff_match: { Args: { p_match_id: string }; Returns: boolean }
      can_staff_match_for: {
        Args: { p_match_id: string; p_user_id: string }
        Returns: boolean
      }
      can_staff_team: { Args: { p_team_id: string }; Returns: boolean }
      can_staff_team_for: {
        Args: { p_team_id: string; p_user_id: string }
        Returns: boolean
      }
      cancel_imported_claim: {
        Args: { p_claim_id: string }
        Returns: undefined
      }
      cancel_invite: { Args: { p_invite_id: string }; Returns: undefined }
      cancel_reschedule: { Args: { p_request_id: string }; Returns: undefined }
      captain_team_for: { Args: { p_user_id: string }; Returns: string }
      caster_directory: {
        Args: Record<PropertyKey, never>
        Returns: {
          avatar_url: string
          live_match_id: string
          live_url: string
          name: string
          recent: Json
          stream_url: string
          user_id: string
        }[]
      }
      caster_save_stats: {
        Args: { p_match_id: string; p_sheet: Json }
        Returns: Json
      }
      caster_sheet: { Args: { p_match_id: string }; Returns: Json }
      caster_stats_queue: {
        Args: Record<PropertyKey, never>
        Returns: {
          away_name: string
          away_tag: string
          can_edit: boolean
          claimed_by: string
          entered_by: string
          flagged: boolean
          home_name: string
          home_tag: string
          match_id: string
          result_maps: number
          scheduled_at: string
          sheet_maps: number
          stage: string
          week: number
        }[]
      }
      champion_role_holders: {
        Args: { p_user_id?: string }
        Returns: {
          discord_role_id: string
          user_id: string
        }[]
      }
      champion_titles: {
        Args: Record<PropertyKey, never>
        Returns: {
          discord_role_id: string
          division_name: string
          season_id: string
          season_name: string
          team_id: string
        }[]
      }
      check_in: {
        Args: { p_match_id: string; p_player_ids: string[] }
        Returns: Json
      }
      check_in_as: {
        Args: {
          p_match_id: string
          p_player_ids: string[]
          p_source?: Database["public"]["Enums"]["submission_source"]
          p_user_id: string
        }
        Returns: Json
      }
      claim_broadcast: {
        Args: { p_claim: boolean; p_match_id: string }
        Returns: undefined
      }
      claim_broadcast_as: {
        Args: { p_actor: string; p_claim: boolean; p_match_id: string }
        Returns: undefined
      }
      claim_imported_player: {
        Args: { p_imported_id: string; p_note?: string }
        Returns: string
      }
      claimable_imported_players: {
        Args: { p_search?: string }
        Returns: {
          activision_id: string
          id: string
          is_captain: boolean
          name: string
          role: string
          team_id: string
          team_logo_url: string
          team_name: string
          team_tag: string
        }[]
      }
      clear_clashing_proposals: {
        Args: { p_match_id: string }
        Returns: number
      }
      comment_blocked: { Args: { p_text: string }; Returns: boolean }
      comment_mentions: {
        Args: { p_author: string; p_body: string }
        Returns: {
          handle: string
          user_id: string
        }[]
      }
      comment_team_mentions: {
        Args: { p_body: string; p_season: string }
        Returns: {
          handle: string
          team_id: string
        }[]
      }
      comment_term_pattern: { Args: { p_term: string }; Returns: string }
      comment_tokens: { Args: { p_text: string }; Returns: string[] }
      compare_reports: {
        Args: { p_match_id: string }
        Returns: Database["public"]["Enums"]["match_status"]
      }
      create_matches: {
        Args: { p_matches: Json; p_replace?: boolean; p_season_id: string }
        Returns: number
      }
      crimson_tier_required: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      deadline_outcome: {
        Args: {
          p_away_tried: boolean
          p_home_tried: boolean
          p_stage: Database["public"]["Enums"]["match_stage"]
        }
        Returns: string
      }
      delete_match_comment: { Args: { p_id: string }; Returns: undefined }
      delete_team_core: { Args: { p_team_id: string }; Returns: Json }
      desk_audit: {
        Args: { p_action: string; p_match_id: string; p_new: Json; p_old: Json }
        Returns: undefined
      }
      desk_close_pending: { Args: { p_match_id: string }; Returns: undefined }
      desk_match_for_update: {
        Args: { p_match_id: string; p_reason: string }
        Returns: {
          away_series: number | null
          away_team_id: string
          best_of: number
          bracket_slot: string | null
          broadcast_by: string | null
          broadcast_live: boolean
          broadcast_started_at: string | null
          broadcast_url: string | null
          confirmed_at: string | null
          counted: boolean
          created_at: string
          default_at: string
          discord_match_channel_closed_at: string | null
          discord_match_channel_id: string | null
          division_id: string | null
          double_forfeit: boolean
          forfeit_team_id: string | null
          home_series: number | null
          home_team_id: string
          id: string
          play_by: string | null
          playoff_round: number | null
          result_source: Database["public"]["Enums"]["result_source"] | null
          scheduled_at: string
          season_id: string
          stage: Database["public"]["Enums"]["match_stage"]
          status: Database["public"]["Enums"]["match_status"]
          time_tbd: boolean
          updated_at: string
          vod_url: string | null
          week: number
          winner_team_id: string | null
        }
        SetofOptions: {
          from: "*"
          to: "matches"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      disband_team: { Args: { p_team_id: string }; Returns: Json }
      discord_presence_sweep: { Args: { p_limit?: number }; Returns: number }
      discord_scheduler_tick: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      discord_sync_enqueue: {
        Args: { p_action: string; p_payload?: Json }
        Returns: undefined
      }
      discord_sync_secret: { Args: Record<PropertyKey, never>; Returns: string }
      disputable_matches_for: {
        Args: { p_actor: string }
        Returns: {
          match_id: string
          opponent_tag: string
          scheduled_at: string
          team_id: string
          week: number
        }[]
      }
      dispute_thread_people: { Args: { p_dispute_id: string }; Returns: Json }
      division_for_rank: {
        Args: {
          p_rank: Database["public"]["Enums"]["cod_rank"]
          p_season: string
        }
        Returns: string
      }
      division_rank_problem: {
        Args: { p_team: string; p_user: string }
        Returns: string
      }
      division_standings: {
        Args: { p_division_id?: string; p_season_id: string }
        Returns: {
          deciding_diff: number
          h2h_wins: number
          last5: string[]
          logo_url: string
          losses: number
          map_diff: number
          maps_lost: number
          maps_won: number
          name: string
          needs_admin_decision: boolean
          played: number
          rank: number
          tag: string
          team_id: string
          win_pct: number
          wins: number
        }[]
      }
      edit_match_comment: {
        Args: { p_body: string; p_id: string }
        Returns: undefined
      }
      eights_advance_due: {
        Args: Record<PropertyKey, never>
        Returns: string[]
      }
      eights_apply_rating: { Args: { p_match_id: string }; Returns: undefined }
      eights_auto_pick: { Args: { p_match_id: string }; Returns: Json }
      eights_best_split: { Args: { p_ratings: number[] }; Returns: number }
      eights_bo3_available: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      eights_bo3_lineup: { Args: Record<PropertyKey, never>; Returns: Json }
      eights_bo3_modes: {
        Args: Record<PropertyKey, never>
        Returns: {
          id: string
          name: string
          number: number
        }[]
      }
      eights_bo3_slots: { Args: Record<PropertyKey, never>; Returns: number[] }
      eights_close_vote: { Args: { p_match_id: string }; Returns: boolean }
      eights_draft_assign: {
        Args: { p_match_id: string; p_player_id: string }
        Returns: Json
      }
      eights_expected: {
        Args: { p_opp: number; p_team: number }
        Returns: number
      }
      eights_form_teams: {
        Args: { p_match_id: string; p_method: string }
        Returns: undefined
      }
      eights_format_vote: {
        Args: { p_best_of: number; p_match_id: string; p_user_id: string }
        Returns: Json
      }
      eights_join: { Args: { p_user_id: string }; Returns: Json }
      eights_k: { Args: { p_games: number }; Returns: number }
      eights_leaderboard: {
        Args: { p_limit?: number }
        Returns: {
          discord_id: string
          losses: number
          name: string
          played: number
          ranked: boolean
          rating: number
          user_id: string
          win_pct: number
          wins: number
        }[]
      }
      eights_leave: { Args: { p_user_id: string }; Returns: boolean }
      eights_min_games: { Args: Record<PropertyKey, never>; Returns: number }
      eights_pick: {
        Args: { p_match_id: string; p_player_id: string; p_user_id: string }
        Returns: Json
      }
      eights_pick_seconds: { Args: Record<PropertyKey, never>; Returns: number }
      eights_pick_team: { Args: { p_pick: number }; Returns: string }
      eights_player_card: {
        Args: { p_user_id: string }
        Returns: {
          iridescent_place: number
          losses: number
          place: number
          played: number
          rating: number
          win_pct: number
          wins: number
        }[]
      }
      eights_public_state: { Args: Record<PropertyKey, never>; Returns: Json }
      eights_recompute_ratings: {
        Args: Record<PropertyKey, never>
        Returns: undefined
      }
      eights_report: {
        Args: { p_match_id: string; p_user_id: string; p_winner: string }
        Returns: Json
      }
      eights_request_cancel: {
        Args: { p_match_id: string; p_user_id: string }
        Returns: Json
      }
      eights_resolve: {
        Args: { p_actor: string; p_match_id: string; p_winner: string }
        Returns: undefined
      }
      eights_standings: {
        Args: Record<PropertyKey, never>
        Returns: {
          discord_id: string
          losses: number
          name: string
          place: number
          played: number
          ranked: boolean
          rating: number
          user_id: string
          win_pct: number
          wins: number
        }[]
      }
      eights_start_rating: { Args: Record<PropertyKey, never>; Returns: number }
      eights_team_vote: {
        Args: { p_match_id: string; p_method: string; p_user_id: string }
        Returns: Json
      }
      eights_tick: { Args: Record<PropertyKey, never>; Returns: undefined }
      eights_vote: {
        Args: { p_match_id: string; p_mode_id: string; p_user_id: string }
        Returns: Json
      }
      eights_vote_format: { Args: { p_match_id: string }; Returns: number }
      eights_vote_method: { Args: { p_match_id: string }; Returns: string }
      eights_vote_modes: {
        Args: Record<PropertyKey, never>
        Returns: {
          id: string
          name: string
        }[]
      }
      eights_vote_seconds: { Args: Record<PropertyKey, never>; Returns: number }
      eights_votes_complete: { Args: { p_match_id: string }; Returns: boolean }
      eligible_checkin_players: {
        Args: { p_match_id: string; p_team_id: string }
        Returns: {
          is_emergency: boolean
          name: string
          user_id: string
        }[]
      }
      end_stale_broadcasts: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      enforce_match_deadlines: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      enqueue_notification: {
        Args: { p_payload: Json; p_type: string }
        Returns: undefined
      }
      esub_block_reason: { Args: { p_match_id: string }; Returns: string }
      expire_reschedule_requests: {
        Args: Record<PropertyKey, never>
        Returns: number
      }
      free_agent_board: {
        Args: {
          p_division?: string
          p_limit?: number
          p_offset?: number
          p_platform?: Database["public"]["Enums"]["platform"]
          p_role?: string
          p_search?: string
        }
        Returns: {
          activision_id: string
          availability: string
          avatar_url: string
          calling_card: string
          discord_username: string
          division_id: string
          division_name: string
          id: string
          note: string
          platform: Database["public"]["Enums"]["platform"]
          post_id: string
          posted_at: string
          preferred_role: string
          total_count: number
        }[]
      }
      hall_of_champions: {
        Args: Record<PropertyKey, never>
        Returns: {
          champion_series: number
          division_name: string
          final_at: string
          logo_url: string
          opponent_name: string
          opponent_series: number
          opponent_tag: string
          season_id: string
          season_name: string
          starters: string[]
          team_id: string
          team_name: string
          team_tag: string
        }[]
      }
      has_role: {
        Args: { p_role: Database["public"]["Enums"]["staff_role"] }
        Returns: boolean
      }
      has_role_for: {
        Args: {
          p_role: Database["public"]["Enums"]["staff_role"]
          p_user_id: string
        }
        Returns: boolean
      }
      import_apply: {
        Args: { p_apply?: boolean; p_payload: Json }
        Returns: Json
      }
      import_claim_player: {
        Args: { p_imported_id: string; p_user_id: string }
        Returns: string
      }
      import_key_row: { Args: { p_key: string }; Returns: string }
      import_run: { Args: { p: Json; p_batch_id: string }; Returns: Json }
      imported_map_clash: {
        Args: { p_imported_id: string; p_user_id: string }
        Returns: boolean
      }
      imported_note_without_flag: {
        Args: { p_name: string; p_note: string }
        Returns: string
      }
      imported_spots: {
        Args: {
          p_role?: Database["public"]["Enums"]["member_role"]
          p_team_id: string
        }
        Returns: number
      }
      integrity_actor_role: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      integrity_candidates: {
        Args: { p_season_id: string }
        Returns: {
          deaths: number
          division_id: string
          flagged: string
          has_higher: boolean
          has_lower: boolean
          kd_pct: number
          kills: number
          map_wins: number
          maps: number
          pool_size: number
          score: number
          team_id: string
          user_id: string
          win_pct_pct: number
        }[]
      }
      integrity_check_now: { Args: Record<PropertyKey, never>; Returns: number }
      integrity_feed_claim: {
        Args: { p_limit?: number }
        Returns: {
          deaths: number
          direction: string
          division: string
          flagged_at: string
          id: string
          kd_pct: number
          kills: number
          map_wins: number
          maps: number
          player: Json
          pool_size: number
          score: number
          season: string
          win_pct_pct: number
        }[]
      }
      integrity_feed_outcomes: {
        Args: { p_limit?: number }
        Returns: {
          activision_id: string
          discord_channel_id: string
          discord_message_id: string
          discord_username: string
          id: string
          reviewed_at: string
          reviewed_by: string
          status: string
        }[]
      }
      integrity_history: { Args: Record<PropertyKey, never>; Returns: Json }
      integrity_join_block: {
        Args: { p_team_id: string; p_user_id: string }
        Returns: string
      }
      integrity_mark_valid: {
        Args: { p_note?: string; p_review_id: string }
        Returns: undefined
      }
      integrity_min_maps: { Args: Record<PropertyKey, never>; Returns: number }
      integrity_placed_division: {
        Args: { p_season_id: string; p_user_id: string }
        Returns: string
      }
      integrity_player_json: { Args: { p_user_id: string }; Returns: Json }
      integrity_queue: { Args: Record<PropertyKey, never>; Returns: Json }
      integrity_rank_changes: {
        Args: Record<PropertyKey, never>
        Returns: Json
      }
      integrity_rank_feed_claim: { Args: { p_limit?: number }; Returns: Json[] }
      integrity_rank_feed_outcomes: {
        Args: { p_limit?: number }
        Returns: {
          activision_id: string
          discord_channel_id: string
          discord_message_id: string
          discord_username: string
          from_rank: Database["public"]["Enums"]["cod_rank"]
          id: string
          reviewed_by: string
          status: string
          to_rank: Database["public"]["Enums"]["cod_rank"]
        }[]
      }
      integrity_rank_for_update: {
        Args: { p_id: string }
        Returns: {
          changed_at: string
          direction: string
          discord_channel_id: string | null
          discord_claimed_at: string | null
          discord_message_id: string | null
          discord_outcome_at: string | null
          from_rank: Database["public"]["Enums"]["cod_rank"]
          id: string
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          status: string
          steps: number
          team_id: string | null
          to_rank: Database["public"]["Enums"]["cod_rank"]
          user_id: string
        }
        SetofOptions: {
          from: "*"
          to: "rank_change_reviews"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      integrity_rank_json: {
        Args: {
          r: Omit<
            Database["public"]["Tables"]["rank_change_reviews"]["Row"],
            Database["public"]["Tables"]["rank_change_reviews"]["ComputedFields"]
          >
        }
        Returns: Json
      }
      integrity_rank_ok: {
        Args: { p_id: string; p_note?: string }
        Returns: undefined
      }
      integrity_rank_revert: {
        Args: { p_id: string; p_reason: string }
        Returns: undefined
      }
      integrity_recused: { Args: { p_user_id: string }; Returns: boolean }
      integrity_refresh: { Args: Record<PropertyKey, never>; Returns: number }
      integrity_restrict: {
        Args: { p_reason: string; p_review_id: string }
        Returns: undefined
      }
      integrity_restricted: { Args: { p_user_id: string }; Returns: boolean }
      integrity_review_for_update: {
        Args: { p_review_id: string }
        Returns: {
          deaths: number
          direction: string
          discord_channel_id: string | null
          discord_claimed_at: string | null
          discord_message_id: string | null
          discord_outcome_at: string | null
          division_id: string | null
          flagged_at: string
          id: string
          kd_pct: number
          kills: number
          map_wins: number
          maps: number
          pool_size: number
          review_note: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          score: number
          season_id: string
          status: string
          team_id: string | null
          user_id: string
          win_pct_pct: number
        }
        SetofOptions: {
          from: "*"
          to: "integrity_reviews"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      integrity_running_season: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      integrity_status: { Args: Record<PropertyKey, never>; Returns: Json }
      invitable_players: {
        Args: { p_limit?: number; p_search: string }
        Returns: {
          activision_id: string
          avatar_url: string
          calling_card: string
          discord_username: string
          id: string
          listed: boolean
          platform: Database["public"]["Enums"]["platform"]
        }[]
      }
      invite_search_blocked: {
        Args: { p_limit?: number; p_search: string }
        Returns: {
          activision_id: string
          avatar_url: string
          discord_username: string
          id: string
          reason: string
        }[]
      }
      invite_player: {
        Args: {
          p_role?: Database["public"]["Enums"]["member_role"]
          p_team_id: string
          p_user_id: string
        }
        Returns: string
      }
      invite_player_as: {
        Args: {
          p_actor: string
          p_role?: Database["public"]["Enums"]["member_role"]
          p_team_id: string
          p_user_id: string
        }
        Returns: string
      }
      iridescent_exception_required: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      is_admin: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_admin_for: { Args: { p_user_id: string }; Returns: boolean }
      is_captain_in_match: {
        Args: { p_match_id: string; p_team_id: string }
        Returns: boolean
      }
      is_captain_of: { Args: { p_team_id: string }; Returns: boolean }
      is_captain_of_for: {
        Args: { p_team_id: string; p_user_id: string }
        Returns: boolean
      }
      is_caster: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_integrity: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_internal: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_on_team: { Args: { p_team_id: string }; Returns: boolean }
      is_on_team_for: {
        Args: { p_team_id: string; p_user_id: string }
        Returns: boolean
      }
      is_owner: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_party_to_match: { Args: { p_match_id: string }; Returns: boolean }
      is_party_to_match_for: {
        Args: { p_match_id: string; p_user_id: string }
        Returns: boolean
      }
      is_profile_complete: { Args: { p_user_id: string }; Returns: boolean }
      is_staff: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_staff_for: { Args: { p_user_id: string }; Returns: boolean }
      is_stats_staff: { Args: Record<PropertyKey, never>; Returns: boolean }
      is_stream_url: { Args: { p_url: string }; Returns: boolean }
      is_team_manager_for: {
        Args: { p_team_id: string; p_user_id: string }
        Returns: boolean
      }
      leaderboard_hidden_list: {
        Args: Record<PropertyKey, never>
        Returns: {
          hidden_at: string
          hidden_by_name: string
          name: string
          player_key: string
          reason: string
        }[]
      }
      leaderboard_is_hidden: {
        Args: { p_key: string; p_user: string }
        Returns: boolean
      }
      league_play_by: {
        Args: { p_season_id: string; p_week: number }
        Returns: string
      }
      league_records: { Args: { p_season_id?: string }; Returns: Json }
      league_week_start: {
        Args: { p_season_id: string; p_week: number }
        Returns: string
      }
      leave_team: { Args: { p_team_id: string }; Returns: undefined }
      level_for_xp: { Args: { p_xp: number }; Returns: number }
      lfg_remove_as: { Args: { p_user_id: string }; Returns: Json }
      lfg_set_message: {
        Args: { p_channel_id: string; p_message_id: string; p_post_id: string }
        Returns: undefined
      }
      lfg_upsert_as: {
        Args: {
          p_availability: string
          p_note: string
          p_role: string
          p_user_id: string
        }
        Returns: Json
      }
      like_pattern: { Args: { p: string }; Returns: string }
      live_broadcasts: {
        Args: Record<PropertyKey, never>
        Returns: {
          away_name: string
          away_tag: string
          caster: string
          home_name: string
          home_tag: string
          match_id: string
          started_at: string
          url: string
        }[]
      }
      log_client_error: {
        Args: {
          p_message: string
          p_release?: string
          p_session_id?: string
          p_stack?: string
          p_url?: string
          p_user_agent?: string
        }
        Returns: boolean
      }
      mark_notifications_read: { Args: { p_ids?: string[] }; Returns: number }
      match_availability_poll: { Args: { p_match_id: string }; Returns: Json }
      match_cancel_time: { Args: { p_proposal_id: string }; Returns: undefined }
      match_cancel_time_as: {
        Args: { p_actor: string; p_proposal_id: string }
        Returns: undefined
      }
      match_captain_team: { Args: { p_match_id: string }; Returns: string }
      match_caster_stats: {
        Args: { p_match_id: string }
        Returns: {
          deaths: number
          kills: number
          map_number: number
          player_key: string
          player_name: string
          team_id: string
          user_id: string
        }[]
      }
      match_comment_body: { Args: { p_body: string }; Returns: string }
      match_comment_for_staff: {
        Args: { p_id: string }
        Returns: {
          author_id: string | null
          body: string
          created_at: string
          deleted_at: string | null
          deleted_by: string | null
          deleted_kind: string | null
          edited_at: string | null
          id: string
          match_id: string
          parent_id: string | null
          removed_reason: string | null
        }
        SetofOptions: {
          from: "*"
          to: "match_comments"
          isOneToOne: true
          isSetofReturn: false
        }
      }
      match_checkin_state: { Args: { p_match_id: string }; Returns: Json }
      match_comment_thread: {
        Args: { p_match: string }
        Returns: {
          author_activision_id: string
          author_avatar_url: string
          author_discord_username: string
          author_id: string
          author_is_player: boolean
          author_staff_role: string
          author_team_tag: string
          body: string
          created_at: string
          deleted: boolean
          dislikes: number
          edited_at: string
          id: string
          likes: number
          mentions: Json
          mine: boolean
          my_vote: number
          parent_id: string
          removed_body: string
          removed_by_staff: boolean
          removed_reason: string
        }[]
      }
      match_comment_writer: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      match_mode_for: {
        Args: { p_match_id: string; p_n: number }
        Returns: string
      }
      match_mode_slots: { Args: { p_match_id: string }; Returns: number[] }
      match_no_show: { Args: { p_match_id: string }; Returns: Json }
      match_mvps: {
        Args: Record<PropertyKey, never>
        Returns: {
          match_id: string
          player_key: string
          user_id: string
        }[]
      }
      match_of_dispute: { Args: { p_dispute_id: string }; Returns: string }
      match_of_map: { Args: { p_match_map_id: string }; Returns: string }
      match_propose_time: {
        Args: { p_at: string; p_match_id: string }
        Returns: string
      }
      match_propose_time_as: {
        Args: { p_actor: string; p_at: string; p_match_id: string }
        Returns: string
      }
      match_respond_time: {
        Args: { p_accept: boolean; p_proposal_id: string }
        Returns: undefined
      }
      match_respond_time_as: {
        Args: { p_accept: boolean; p_actor: string; p_proposal_id: string }
        Returns: undefined
      }
      match_settled: { Args: { p_match_id: string }; Returns: boolean }
      match_time_history: {
        Args: { p_match_id: string }
        Returns: {
          by_name: string
          created_at: string
          id: string
          kind: string
          proposed_at: string
          responded_at: string
          responded_by_name: string
          status: Database["public"]["Enums"]["reschedule_status"]
          team_id: string
          team_tag: string
        }[]
      }
      match_time_problem: {
        Args: { p_at: string; p_match_id: string; p_min_lead?: string }
        Returns: string
      }
      match_tried_flags: {
        Args: { p_match_id: string }
        Returns: {
          away_tried: boolean
          home_tried: boolean
        }[]
      }
      my_award_ballot: { Args: { p_season_id: string }; Returns: Json }
      my_discord_presence: {
        Args: Record<PropertyKey, never>
        Returns: {
          checked_at: string
          in_server: boolean
        }[]
      }
      my_imported_claims: { Args: Record<PropertyKey, never>; Returns: Json }
      my_match_report_status: { Args: { p_match_id: string }; Returns: Json }
      my_returning_team: { Args: Record<PropertyKey, never>; Returns: Json }
      my_team_application: { Args: Record<PropertyKey, never>; Returns: Json }
      my_team_payment: { Args: { p_team_id: string }; Returns: string }
      my_team_ids: { Args: { p_season_id: string }; Returns: string[] }
      no_show_changed: {
        Args: { p_event: string; p_match_id: string; p_report_id: string }
        Returns: undefined
      }
      no_show_check: {
        Args: { p_actor: string; p_match_id?: string }
        Returns: Json
      }
      notice_dm_claim: {
        Args: { p_min_age?: string; p_people?: number }
        Returns: {
          discord_id: string
          notices: Json
          user_id: string
        }[]
      }
      notice_dm_kind: {
        Args: { p_kind: string; p_ref_key: string; p_user: string }
        Returns: boolean
      }
      notice_dm_release: { Args: { p_ids: string[] }; Returns: undefined }
      notice_match_time_set: {
        Args: { p_body: string; p_match: string }
        Returns: number
      }
      notice_name: { Args: { p_user: string }; Returns: string }
      notice_quarterfinal: {
        Args: { p_season: string; p_team: string }
        Returns: {
          at: string
          id: string
        }[]
      }
      notice_team_captains: { Args: { p_team: string }; Returns: string[] }
      notice_team_invite: { Args: { p_invite_id: string }; Returns: undefined }
      notice_team_members: { Args: { p_team: string }; Returns: string[] }
      notifications_tick: { Args: Record<PropertyKey, never>; Returns: number }
      open_dispute: {
        Args: {
          p_category: Database["public"]["Enums"]["dispute_category"]
          p_description: string
          p_evidence?: Json
          p_match_id: string
        }
        Returns: string
      }
      open_dispute_as: {
        Args: {
          p_actor: string
          p_category: Database["public"]["Enums"]["dispute_category"]
          p_description: string
          p_evidence?: Json
          p_match_id: string
        }
        Returns: string
      }
      pickem_bracket_open: {
        Args: { p_division_id?: string; p_season_id: string }
        Returns: boolean
      }
      pickem_crowd: {
        Args: { p_division_id?: string; p_season_id: string }
        Returns: {
          pick: string
          picks: number
          team_id: string
        }[]
      }
      pickem_leaderboard: {
        Args: {
          p_division_id?: string
          p_season_id: string
          p_stage: string
          p_week?: number
        }
        Returns: {
          avatar_url: string
          calling_card: string
          champion_team_id: string
          correct: number
          decided: number
          final_maps: number
          name: string
          points: number
          rank: number
          user_id: string
        }[]
      }
      pickem_match_open: {
        Args: {
          m: Omit<
            Database["public"]["Tables"]["matches"]["Row"],
            Database["public"]["Tables"]["matches"]["ComputedFields"]
          >
        }
        Returns: boolean
      }
      pickem_pick: {
        Args: { p_match_id: string; p_team_id: string }
        Returns: undefined
      }
      pickem_player: { Args: Record<PropertyKey, never>; Returns: string }
      pickem_save_bracket: {
        Args: {
          p_division_id?: string
          p_final_maps: number
          p_picks: Json
          p_season_id: string
        }
        Returns: undefined
      }
      placed_in: {
        Args: { p_division: string; p_user: string }
        Returns: boolean
      }
      player_breakdown: {
        Args: { p_season_id?: string; p_user_id: string }
        Returns: Json
      }
      player_check_in: {
        Args: { p_in: boolean; p_match_id: string }
        Returns: Json
      }
      player_directory: {
        Args: {
          p_limit?: number
          p_offset?: number
          p_player_id?: string
          p_search?: string
        }
        Returns: {
          activision_id: string
          avatar_url: string
          banned: boolean
          calling_card: string
          discord_username: string
          id: string
          is_captain: boolean
          is_co_captain: boolean
          is_free_agent: boolean
          joined_at: string
          platform: Database["public"]["Enums"]["platform"]
          team_id: string
          team_logo_url: string
          team_name: string
          team_role: Database["public"]["Enums"]["member_role"]
          team_tag: string
          total_count: number
        }[]
      }
      player_division: { Args: { p_user: string }; Returns: string }
      player_match_history: {
        Args: { p_user_id: string }
        Returns: {
          bracket_slot: string
          deaths: number
          kills: number
          maps: number
          match_id: string
          opponent: string
          scheduled_at: string
          stage: string
          won: boolean
        }[]
      }
      player_seasons: {
        Args: { p_stage?: string; p_user_id: string }
        Returns: {
          deaths: number
          kd: number
          kills: number
          map_wins: number
          maps_played: number
          season_id: string
          season_name: string
          team_id: string
          team_name: string
          team_tag: string
          win_pct: number
        }[]
      }
      player_xp: {
        Args: { p_user_id: string }
        Returns: {
          level: number
          level_needs: number
          level_xp: number
          sources: Json
          xp: number
        }[]
      }
      player_xp_lines: {
        Args: { p_user_ids?: string[] }
        Returns: {
          count: number
          key: string
          points: number
          user_id: string
        }[]
      }
      playoff_advance: { Args: { p_season_id: string }; Returns: number }
      playoff_advance_bracket: {
        Args: { p_bracket_id: string }
        Returns: number
      }
      playoff_auto_generate: { Args: { p_season_id: string }; Returns: boolean }
      playoff_bracket_id: {
        Args: { p_division_id?: string; p_season_id: string }
        Returns: string
      }
      playoff_generate: {
        Args: {
          p_deadlines: Json
          p_replace?: boolean
          p_season_id: string
          p_seeds: string[]
        }
        Returns: number
      }
      playoff_groups: {
        Args: { p_season_id: string }
        Returns: {
          division_id: string
          division_name: string
          teams: number
          tier: number
        }[]
      }
      playoff_night: { Args: { p_season_id: string }; Returns: Json }
      playoff_slots: {
        Args: Record<PropertyKey, never>
        Returns: {
          away_src: string
          best_of: number
          bracket: string
          deadline_key: string
          home_src: string
          name: string
          round: number
          slot: string
          sort: number
        }[]
      }
      playoff_source_team: {
        Args: {
          p_division_id: string
          p_season_id: string
          p_seeds: string[]
          p_src: string
        }
        Returns: string
      }
      playoff_time_limit: {
        Args: { p_start: string; p_start_by: string; p_tz: string }
        Returns: string
      }
      post_match_comment: {
        Args: { p_body: string; p_match: string; p_parent?: string }
        Returns: string
      }
      preseason_cancel_pairing: {
        Args: { p_pairing_id: string }
        Returns: undefined
      }
      preseason_cancel_proposal: {
        Args: { p_proposal_id: string }
        Returns: undefined
      }
      preseason_cancel_proposal_as: {
        Args: { p_actor: string; p_proposal_id: string }
        Returns: undefined
      }
      preseason_conflict: {
        Args: { p_at: string; p_ignore_match?: string; p_season_id: string }
        Returns: string
      }
      preseason_division: {
        Args: { p_away: string; p_home: string; p_season_id: string }
        Returns: string
      }
      preseason_generate: {
        Args: { p_replace?: boolean; p_season_id: string }
        Returns: number
      }
      preseason_propose: {
        Args: { p_at: string; p_pairing_id: string }
        Returns: string
      }
      preseason_propose_as: {
        Args: { p_actor: string; p_at: string; p_pairing_id: string }
        Returns: string
      }
      preseason_respond: {
        Args: { p_accept: boolean; p_proposal_id: string }
        Returns: undefined
      }
      preseason_respond_as: {
        Args: { p_accept: boolean; p_actor: string; p_proposal_id: string }
        Returns: undefined
      }
      preseason_send_invites: { Args: { p_season_id: string }; Returns: number }
      preseason_set_interest: {
        Args: { p_interested: boolean; p_team_id: string }
        Returns: undefined
      }
      preseason_set_interest_as: {
        Args: { p_actor: string; p_interested: boolean; p_team_id: string }
        Returns: undefined
      }
      progress_refresh: { Args: { p_user_ids?: string[] }; Returns: number }
      progress_tick: { Args: Record<PropertyKey, never>; Returns: number }
      rank_block_reason: { Args: { p_user_id: string }; Returns: string }
      rank_change_kind: {
        Args: {
          p_from: Database["public"]["Enums"]["cod_rank"]
          p_to: Database["public"]["Enums"]["cod_rank"]
        }
        Returns: string
      }
      rank_in_range: {
        Args: {
          p_max: Database["public"]["Enums"]["cod_rank"]
          p_min: Database["public"]["Enums"]["cod_rank"]
          p_rank: Database["public"]["Enums"]["cod_rank"]
        }
        Returns: boolean
      }
      rank_label: { Args: { p_rank: string }; Returns: string }
      rank_step: {
        Args: { p_rank: Database["public"]["Enums"]["cod_rank"] }
        Returns: number
      }
      record_season_rank: {
        Args: { p_season: string; p_user: string }
        Returns: undefined
      }
      recruit_block_reason: {
        Args: { p_looking_for: string; p_team_id: string }
        Returns: string
      }
      recruit_above_division: { Args: { p_post_id: string }; Returns: string[] }
      recruit_board: {
        Args: Record<PropertyKey, never>
        Returns: {
          above_division: boolean
          availability: string
          banner_url: string
          division_name: string
          flyer_path: string
          logo_url: string
          looking_for: string
          note: string
          open: number
          post_id: string
          roles: string[]
          starters_open: number
          subs_open: number
          team_id: string
          team_name: string
          team_status: Database["public"]["Enums"]["team_status"]
          team_tag: string
          updated_at: string
        }[]
      }
      recruit_close: {
        Args: { p_reason: string; p_team_id: string }
        Returns: undefined
      }
      recruit_close_stale: { Args: Record<PropertyKey, never>; Returns: number }
      recruit_interest: { Args: { p_post_id: string }; Returns: string }
      recruit_interest_as: {
        Args: { p_actor: string; p_post_id: string }
        Returns: string
      }
      recruit_remove: { Args: { p_post_id: string }; Returns: undefined }
      recruit_save: {
        Args: {
          p_availability: string
          p_looking_for: string
          p_note: string
          p_roles: string[]
          p_team_id: string
        }
        Returns: string
      }
      recruit_set_flyer: {
        Args: { p_path?: string; p_post_id: string }
        Returns: string
      }
      regular_matches_left: {
        Args: { p_division_id?: string; p_season_id: string }
        Returns: number
      }
      regular_stat_lines: {
        Args: Record<PropertyKey, never>
        Returns: {
          avatar_url: string
          calling_card: string
          deaths: number
          kills: number
          map_name: string
          map_number: number
          map_won: boolean
          match_id: string
          match_won: boolean
          mode_name: string
          name: string
          opponent_id: string
          player_key: string
          scheduled_at: string
          season_id: string
          stage: Database["public"]["Enums"]["match_stage"]
          team_id: string
          user_id: string
          week: number
        }[]
      }
      remove_player: {
        Args: { p_team_id: string; p_user_id: string }
        Returns: undefined
      }
      report_int: {
        Args: { p: Json; p_key: string; p_label: string; p_max: number }
        Returns: number
      }
      report_no_show: { Args: { p_match_id: string }; Returns: Json }
      report_no_show_as: {
        Args: {
          p_actor: string
          p_match_id: string
          p_source?: Database["public"]["Enums"]["submission_source"]
        }
        Returns: Json
      }
      reportable_matches_for: {
        Args: { p_actor: string }
        Returns: {
          away_tag: string
          home_tag: string
          match_id: string
          opponent_tag: string
          scheduled_at: string
          team_id: string
          week: number
        }[]
      }
      request_emergency_sub: {
        Args: {
          p_match_id: string
          p_note?: string
          p_out_ids?: string[]
          p_reason?: string
          p_team_id: string
          p_user_id: string
        }
        Returns: string
      }
      request_my_discord_sync: {
        Args: Record<PropertyKey, never>
        Returns: boolean
      }
      request_reschedule: {
        Args: { p_match_id: string; p_proposed_at: string }
        Returns: string
      }
      request_reschedule_as: {
        Args: { p_actor: string; p_match_id: string; p_proposed_at: string }
        Returns: string
      }
      reschedulable_matches_for: {
        Args: { p_actor: string }
        Returns: {
          default_at: string
          match_id: string
          opponent_name: string
          opponent_tag: string
          scheduled_at: string
          timezone: string
          week: number
        }[]
      }
      resolve_mismatch: {
        Args: { p_choice: string; p_mismatch_id: string; p_value?: string }
        Returns: Json
      }
      respond_emergency_sub: {
        Args: { p_accept: boolean; p_request_id: string }
        Returns: Json
      }
      respond_emergency_sub_as: {
        Args: { p_accept: boolean; p_actor: string; p_request_id: string }
        Returns: Json
      }
      respond_reschedule: {
        Args: { p_accept: boolean; p_request_id: string }
        Returns: undefined
      }
      respond_reschedule_as: {
        Args: { p_accept: boolean; p_actor: string; p_request_id: string }
        Returns: Database["public"]["Enums"]["reschedule_status"]
      }
      respond_to_invite: {
        Args: { p_accept: boolean; p_invite_id: string }
        Returns: undefined
      }
      respond_to_invite_as: {
        Args: { p_accept: boolean; p_actor: string; p_invite_id: string }
        Returns: string
      }
      result_maps_text: { Args: { p_match_id: string }; Returns: string }
      returning_hold_until: { Args: { p_season_id: string }; Returns: string }
      returning_teams: {
        Args: { p_season_id: string }
        Returns: {
          banned_at: string | null
          banned_by: string | null
          banned_reason: string | null
          banner_url: string | null
          captain_id: string | null
          co_captain_2_id: string | null
          co_captain_id: string | null
          created_as_manager: boolean
          created_at: string
          description: string | null
          discord_channel_id: string | null
          discord_role_id: string | null
          discord_voice_channel_id: string | null
          division_id: string | null
          forfeit_count: number
          id: string
          imported_at: string | null
          logo_url: string | null
          name: string
          previous_team_id: string | null
          requested_division_id: string | null
          review_note: string | null
          role_color: string | null
          roster_changes_used: number
          season_id: string
          status: Database["public"]["Enums"]["team_status"]
          tag: string
          updated_at: string
        }[]
        SetofOptions: {
          from: "*"
          to: "teams"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      role_label: { Args: { p_role: string }; Returns: string }
      save_availability: {
        Args: { p_match_id: string; p_slots: string[] }
        Returns: undefined
      }
      save_availability_as: {
        Args: {
          p_actor: string
          p_day?: string
          p_match_id: string
          p_slots: string[]
        }
        Returns: undefined
      }
      save_award_ballot: {
        Args: { p_admins_can_see?: boolean; p_nominee_ids: string[]; p_season_id: string }
        Returns: undefined
      }
      save_rank_proof: {
        Args: {
          p_kind: string
          p_path: string
          p_team_id: string
          p_url?: string
          p_user_id: string
        }
        Returns: string
      }
      save_team_application: {
        Args: {
          p_answers: Json
          p_quiz?: Json
          p_signals?: Json
          p_team_id: string
        }
        Returns: undefined
      }
      schedulable_matches_for: {
        Args: { p_actor: string }
        Returns: {
          discord_match_channel_id: string
          match_id: string
          opponent_name: string
          opponent_tag: string
          play_by: string
          schedule_by: string
          scheduled_at: string
          stage: Database["public"]["Enums"]["match_stage"]
          team_id: string
          time_set_by_staff: boolean
          time_tbd: boolean
          week: number
        }[]
      }
      scheduling_desk: {
        Args: { p_season_id: string; p_week?: number }
        Returns: {
          away_forfeits: number
          away_logo_url: string
          away_name: string
          away_series: number
          away_tag: string
          away_team_id: string
          away_tried: boolean
          default_at: string
          discord_match_channel_id: string
          division_id: string
          division_name: string
          double_forfeit: boolean
          forfeit_team_id: string
          home_forfeits: number
          home_logo_url: string
          home_name: string
          home_series: number
          home_tag: string
          home_team_id: string
          home_tried: boolean
          match_id: string
          pending_proposal: Json
          play_by: string
          playoff_round: number
          predicted_outcome: string
          proposal_count: number
          recused: boolean
          reschedule: Json
          scheduled_at: string
          stage: Database["public"]["Enums"]["match_stage"]
          status: Database["public"]["Enums"]["match_status"]
          time_tbd: boolean
          week: number
          winner_team_id: string
        }[]
      }
      scrim_accept: { Args: { p_scrim: string }; Returns: undefined }
      scrim_accept_as: {
        Args: { p_actor: string; p_scrim: string }
        Returns: undefined
      }
      scrim_board: { Args: Record<PropertyKey, never>; Returns: Json }
      scrim_cancel: { Args: { p_scrim: string }; Returns: undefined }
      scrim_cancel_as: {
        Args: { p_actor: string; p_scrim: string }
        Returns: undefined
      }
      scrim_post: {
        Args: { p_best_of: number; p_note?: string; p_starts_at: string }
        Returns: string
      }
      scrim_post_as: {
        Args: {
          p_actor: string
          p_best_of: number
          p_note: string
          p_starts_at: string
        }
        Returns: string
      }
      scrims_tidy: { Args: Record<PropertyKey, never>; Returns: number }
      season_awards_page: { Args: { p_season_id: string }; Returns: Json }
      season_champion: { Args: { p_season_id: string }; Returns: string }
      season_champion_old_format: {
        Args: { p_season_id: string }
        Returns: string
      }
      season_champion_problem: {
        Args: { p_season_id: string }
        Returns: string
      }
      season_champions: {
        Args: { p_season_id: string }
        Returns: {
          division_id: string
          team_id: string
        }[]
      }
      season_cleanup_claim: { Args: { p_season_id: string }; Returns: boolean }
      season_cleanup_due: {
        Args: Record<PropertyKey, never>
        Returns: string[]
      }
      season_cleanup_forget_channels: {
        Args: { p_match_ids: string[]; p_pairing_ids: string[] }
        Returns: undefined
      }
      season_cleanup_players: {
        Args: { p_after: string; p_limit: number; p_season_id: string }
        Returns: string[]
      }
      season_cleanup_release: {
        Args: {
          p_counts: Json
          p_cursor: string
          p_error: string
          p_finished: boolean
          p_season_id: string
        }
        Returns: undefined
      }
      season_cleanup_reset: { Args: { p_season_id: string }; Returns: boolean }
      season_cleanup_status: { Args: { p_season_id: string }; Returns: Json }
      season_end_preview: { Args: { p_season_id: string }; Returns: Json }
      season_leaderboard: {
        Args: { p_season_id: string; p_stage?: string }
        Returns: {
          avatar_url: string
          calling_card: string
          deaths: number
          incomplete: boolean
          incomplete_reason: string
          kd: number
          kills: number
          map_wins: number
          maps_played: number
          name: string
          player_key: string
          team_id: string
          team_logo_url: string
          team_name: string
          team_tag: string
          user_id: string
          win_pct: number
        }[]
      }
      series_from_maps: { Args: { p_match_id: string }; Returns: Json }
      series_max_maps: { Args: Record<PropertyKey, never>; Returns: number }
      series_mode_for: { Args: { p_n: number }; Returns: string }
      series_wins_needed: { Args: Record<PropertyKey, never>; Returns: number }
      server_members_synced_at: {
        Args: Record<PropertyKey, never>
        Returns: string
      }
      server_members_upsert: {
        Args: { p_complete?: boolean; p_members: Json; p_started?: string }
        Returns: number
      }
      set_broadcast: {
        Args: { p_live: boolean; p_match_id: string; p_url?: string }
        Returns: undefined
      }
      set_co_captain: {
        Args: { p_on: boolean; p_team_id: string; p_user_id: string }
        Returns: undefined
      }
      set_pinned_achievements: { Args: { p_ids: string[] }; Returns: undefined }
      set_rank_exception: {
        Args: { p_approve: boolean; p_user_id: string }
        Returns: undefined
      }
      set_vod: {
        Args: { p_match_id: string; p_url: string }
        Returns: undefined
      }
      site_counts: {
        Args: Record<PropertyKey, never>
        Returns: {
          matches: number
          players: number
          teams: number
        }[]
      }
      start_team_application: {
        Args: { p_take_over?: boolean; p_team_id: string }
        Returns: undefined
      }
      stat_lines: {
        Args: Record<PropertyKey, never>
        Returns: {
          avatar_url: string
          calling_card: string
          deaths: number
          kills: number
          map_name: string
          map_number: number
          map_won: boolean
          match_id: string
          match_won: boolean
          mode_name: string
          name: string
          opponent_id: string
          player_key: string
          scheduled_at: string
          season_id: string
          stage: Database["public"]["Enums"]["match_stage"]
          team_id: string
          user_id: string
          week: number
        }[]
      }
      stat_player_options: {
        Args: { p_match_id: string; p_search?: string }
        Returns: {
          banned: boolean
          display_name: string
          hint: string
          in_server: boolean
          is_esub: boolean
          is_sub: boolean
          player_key: string
          registered: boolean
          team_id: string
          unlinked: boolean
          user_id: string
        }[]
      }
      stat_sheet_key: { Args: { p_key: string }; Returns: string }
      sub_board: {
        Args: Record<PropertyKey, never>
        Returns: {
          match_id: string
          needed: number
          opponent_name: string
          opponent_tag: string
          scheduled_at: string
          team_channel_id: string
          team_id: string
          team_name: string
          team_tag: string
          volunteers: Json
        }[]
      }
      submit_report: {
        Args: {
          p_match_id: string
          p_report: Json
          p_source?: Database["public"]["Enums"]["submission_source"]
        }
        Returns: Database["public"]["Enums"]["match_status"]
      }
      submit_report_as: {
        Args: {
          p_actor: string
          p_match_id: string
          p_report: Json
          p_source?: Database["public"]["Enums"]["submission_source"]
        }
        Returns: Database["public"]["Enums"]["match_status"]
      }
      submit_team_application: {
        Args: { p_ranks_confirmed: boolean; p_team_id: string }
        Returns: undefined
      }
      take_unlock_news: { Args: Record<PropertyKey, never>; Returns: Json }
      team_application_nudges: {
        Args: Record<PropertyKey, never>
        Returns: {
          hours: number
          name: string
          tag: string
          team_id: string
        }[]
      }
      team_application_post: { Args: { p_team_id: string }; Returns: Json }
      team_ban_discord: { Args: { p_team_id: string }; Returns: Json }
      team_ban_open_matches: {
        Args: { p_team_id: string }
        Returns: {
          away_series: number | null
          away_team_id: string
          best_of: number
          bracket_slot: string | null
          broadcast_by: string | null
          broadcast_live: boolean
          broadcast_started_at: string | null
          broadcast_url: string | null
          confirmed_at: string | null
          counted: boolean
          created_at: string
          default_at: string
          discord_match_channel_closed_at: string | null
          discord_match_channel_id: string | null
          division_id: string | null
          double_forfeit: boolean
          forfeit_team_id: string | null
          home_series: number | null
          home_team_id: string
          id: string
          play_by: string | null
          playoff_round: number | null
          result_source: Database["public"]["Enums"]["result_source"] | null
          scheduled_at: string
          season_id: string
          stage: Database["public"]["Enums"]["match_stage"]
          status: Database["public"]["Enums"]["match_status"]
          time_tbd: boolean
          updated_at: string
          vod_url: string | null
          week: number
          winner_team_id: string | null
        }[]
        SetofOptions: {
          from: "*"
          to: "matches"
          isOneToOne: false
          isSetofReturn: true
        }
      }
      team_discord_presence: {
        Args: { p_team_id: string }
        Returns: {
          checked_at: string
          in_server: boolean
          user_id: string
        }[]
      }
      team_imported_players: {
        Args: { p_team_id: string }
        Returns: {
          id: string
          is_captain: boolean
          name: string
          role: string
        }[]
      }
      team_open_spots: {
        Args: { p_team_id: string }
        Returns: {
          open: number
          starters_open: number
          subs_open: number
        }[]
      }
      team_player_count: { Args: { p_team: string }; Returns: number }
      team_player_stats: {
        Args: { p_stage?: string; p_team_id: string }
        Returns: {
          avatar_url: string
          calling_card: string
          deaths: number
          kd: number
          kills: number
          map_wins: number
          maps_played: number
          name: string
          player_key: string
          user_id: string
          win_pct: number
        }[]
      }
      team_role_color_ok: { Args: { p_color: string }; Returns: boolean }
      team_transactions_feed: {
        Args: {
          p_before?: number
          p_limit?: number
          p_season_id?: string
          p_team_id?: string
        }
        Returns: {
          by_staff: boolean
          created_at: string
          id: number
          kind: string
          prev_user_id: string
          prev_user_name: string
          role: Database["public"]["Enums"]["member_role"]
          season_id: string
          season_name: string
          team_id: string
          team_logo_url: string
          team_name: string
          team_tag: string
          user_avatar_url: string
          user_id: string
          user_name: string
        }[]
      }
      transaction_by_staff: { Args: { p_team_id: string }; Returns: boolean }
      transaction_quiet: { Args: Record<PropertyKey, never>; Returns: boolean }
      transactions_feed_claim: {
        Args: { p_limit?: number }
        Returns: {
          by_staff: boolean
          created_at: string
          id: number
          kind: string
          prev_discord_id: string
          prev_user_name: string
          role: Database["public"]["Enums"]["member_role"]
          roster: Json
          season_name: string
          team_id: string
          team_logo_url: string
          team_name: string
          team_tag: string
          user_discord_id: string
          user_id: string
          user_name: string
        }[]
      }
      transactions_feed_release: {
        Args: { p_ids: number[] }
        Returns: undefined
      }
      transfer_captaincy: {
        Args: { p_new_captain: string; p_team_id: string }
        Returns: undefined
      }
      try_timestamptz: { Args: { p: string }; Returns: string }
      tournament_answer: {
        Args: { p_accept: boolean; p_entry: string }
        Returns: undefined
      }
      tournament_invite: {
        Args: { p_entry: string; p_user: string }
        Returns: undefined
      }
      tournament_invite_options: {
        Args: { p_entry: string; p_search: string }
        Returns: {
          avatar_url: string
          id: string
          name: string
        }[]
      }
      tournament_page: { Args: { p_tournament: string }; Returns: Json }
      tournament_register: {
        Args: {
          p_league_team?: string
          p_name?: string
          p_tag?: string
          p_tournament: string
        }
        Returns: string
      }
      tournament_remove_player: {
        Args: { p_entry: string; p_user: string }
        Returns: undefined
      }
      tournament_report: {
        Args: { p_away: number; p_home: number; p_match: string }
        Returns: string
      }
      tournament_withdraw: { Args: { p_entry: string }; Returns: undefined }
      tournaments_list: { Args: Record<PropertyKey, never>; Returns: Json }
      try_uuid: { Args: { p: string }; Returns: string }
      undo_forfeit_counts: {
        Args: {
          m: Omit<
            Database["public"]["Tables"]["matches"]["Row"],
            Database["public"]["Tables"]["matches"]["ComputedFields"]
          >
        }
        Returns: undefined
      }
      veto_act: {
        Args: { p_choice: string; p_match_id: string; p_position: number }
        Returns: undefined
      }
      veto_act_as: {
        Args: {
          p_actor: string
          p_choice: string
          p_match_id: string
          p_position: number
        }
        Returns: undefined
      }
      veto_apply: {
        Args: {
          p_actor: string
          p_choice: string
          p_match_id: string
          p_staff: boolean
        }
        Returns: undefined
      }
      veto_build_lineup: { Args: { p_match_id: string }; Returns: Json }
      veto_changed: { Args: { p_match_id: string }; Returns: undefined }
      veto_expire: { Args: { p_match_id: string }; Returns: boolean }
      veto_mode_order: { Args: { p_key: string }; Returns: number[] }
      veto_play_absent: { Args: { p_match_id: string }; Returns: undefined }
      veto_problem: { Args: { p_match_id: string }; Returns: string }
      veto_report_problem: {
        Args: { p_maps: Json; p_match_id: string }
        Returns: string
      }
      veto_start: {
        Args: { p_manual?: boolean; p_match_id: string }
        Returns: boolean
      }
      veto_template_for: {
        Args: {
          p_match: Omit<
            Database["public"]["Tables"]["matches"]["Row"],
            Database["public"]["Tables"]["matches"]["ComputedFields"]
          >
        }
        Returns: string
      }
      veto_template_problem: {
        Args: { p_key: string; p_steps: Json }
        Returns: string
      }
      veto_tick: { Args: Record<PropertyKey, never>; Returns: number }
      veto_touch: { Args: { p_match_id: string }; Returns: string }
      veto_turn_team: {
        Args: {
          v: Omit<
            Database["public"]["Tables"]["map_vetoes"]["Row"],
            Database["public"]["Tables"]["map_vetoes"]["ComputedFields"]
          >
        }
        Returns: string
      }
      volunteer_for_sub_as: {
        Args: {
          p_actor: string
          p_available: boolean
          p_match_id: string
          p_team_id: string
        }
        Returns: string
      }
      vote_match_comment: {
        Args: { p_comment: string; p_value: number }
        Returns: {
          dislikes: number
          likes: number
          my_vote: number
        }[]
      }
      week_top_players: {
        Args: { p_from: string; p_limit?: number; p_to: string }
        Returns: {
          deaths: number
          discord_id: string
          kd: number
          kills: number
          maps: number
          name: string
          player_key: string
          team_tag: string
          user_id: string
        }[]
      }
      wins_needed: { Args: { p_best_of: number }; Returns: number }
      xp_for_level: { Args: { p_level: number }; Returns: number }
    }
    Enums: {
      cod_rank:
        | "bronze"
        | "silver"
        | "gold"
        | "platinum"
        | "diamond"
        | "crimson"
        | "crimson_1"
        | "crimson_2"
        | "crimson_3"
        | "iridescent"
        | "top250"
      dispute_category:
        | "score"
        | "stats"
        | "conduct"
        | "cheating"
        | "eligibility"
        | "other"
      dispute_status: "open" | "resolved"
      invite_status:
        | "pending"
        | "accepted"
        | "declined"
        | "cancelled"
        | "expired"
      match_stage: "regular" | "playoff" | "preseason"
      match_status:
        | "scheduled"
        | "checkin_open"
        | "live"
        | "awaiting_reports"
        | "disputed"
        | "confirmed"
        | "forfeit"
        | "cancelled"
      member_role: "starter" | "sub" | "manager"
      mismatch_kind: "map_score" | "player_stat"
      penalty_type:
        | "warning"
        | "map_forfeit"
        | "series_forfeit"
        | "suspension"
        | "ban"
        | "team_removal"
        | "other"
      platform: "playstation" | "xbox" | "pc"
      request_status: "pending" | "approved" | "denied"
      reschedule_status:
        | "pending"
        | "accepted"
        | "declined"
        | "expired"
        | "cancelled"
      result_source: "double_entry" | "single_report" | "admin" | "forfeit"
      roster_request_type: "add" | "drop" | "emergency_sub"
      season_status: "draft" | "signups" | "regular" | "playoffs" | "complete"
      staff_role: "owner" | "admin" | "integrity" | "caster"
      stats_status: "pending" | "confirmed" | "mismatch"
      submission_source: "site" | "discord"
      team_status: "pending" | "approved" | "removed"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      cod_rank: [
        "bronze",
        "silver",
        "gold",
        "platinum",
        "diamond",
        "crimson",
        "crimson_1",
        "crimson_2",
        "crimson_3",
        "iridescent",
        "top250",
      ],
      dispute_category: [
        "score",
        "stats",
        "conduct",
        "cheating",
        "eligibility",
        "other",
      ],
      dispute_status: ["open", "resolved"],
      invite_status: [
        "pending",
        "accepted",
        "declined",
        "cancelled",
        "expired",
      ],
      match_stage: ["regular", "playoff", "preseason"],
      match_status: [
        "scheduled",
        "checkin_open",
        "live",
        "awaiting_reports",
        "disputed",
        "confirmed",
        "forfeit",
        "cancelled",
      ],
      member_role: ["starter", "sub", "manager"],
      mismatch_kind: ["map_score", "player_stat"],
      penalty_type: [
        "warning",
        "map_forfeit",
        "series_forfeit",
        "suspension",
        "ban",
        "team_removal",
        "other",
      ],
      platform: ["playstation", "xbox", "pc"],
      request_status: ["pending", "approved", "denied"],
      reschedule_status: [
        "pending",
        "accepted",
        "declined",
        "expired",
        "cancelled",
      ],
      result_source: ["double_entry", "single_report", "admin", "forfeit"],
      roster_request_type: ["add", "drop", "emergency_sub"],
      season_status: ["draft", "signups", "regular", "playoffs", "complete"],
      staff_role: ["owner", "admin", "integrity", "caster"],
      stats_status: ["pending", "confirmed", "mismatch"],
      submission_source: ["site", "discord"],
      team_status: ["pending", "approved", "removed"],
    },
  },
} as const
