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
  api: {
    Tables: {
      [_ in never]: never
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      read_records_v1: { Args: { p_input: Json }; Returns: Json }
      save_record_v1: { Args: { p_input: Json }; Returns: Json }
    }
    Enums: {
      [_ in never]: never
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
  records: {
    Tables: {
      erased_keys: {
        Row: {
          fingerprint: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          fingerprint: string
          user_id: string
        }
        Update: {
          fingerprint?: string
          user_id?: string
        }
        Relationships: []
      }
      exchange_receipts: {
        Row: {
          payload_hash: string
          request_id: string
          result_version: number
          user_id: string
        }
        ComputedFields: never
        Insert: {
          payload_hash: string
          request_id: string
          result_version: number
          user_id: string
        }
        Update: {
          payload_hash?: string
          request_id?: string
          result_version?: number
          user_id?: string
        }
        Relationships: []
      }
      exchange_records: {
        Row: {
          data: NonNullable<Json>
          id: string
          kind: string
          local_date: string
          user_id: string
          version: number
        }
        ComputedFields: never
        Insert: {
          data: NonNullable<Json>
          id: string
          kind: string
          local_date: string
          user_id: string
          version: number
        }
        Update: {
          data?: NonNullable<Json>
          id?: string
          kind?: string
          local_date?: string
          user_id?: string
          version?: number
        }
        Relationships: []
      }
      health_records: {
        Row: {
          data: NonNullable<Json>
          id: string
          kind: string
          local_date: string
          user_id: string
          version: number
        }
        ComputedFields: never
        Insert: {
          data: NonNullable<Json>
          id: string
          kind: string
          local_date: string
          user_id: string
          version: number
        }
        Update: {
          data?: NonNullable<Json>
          id?: string
          kind?: string
          local_date?: string
          user_id?: string
          version?: number
        }
        Relationships: []
      }
      workout_sets: {
        Row: {
          kind: string
          session_id: string
          set_id: string
          set_order: number
          user_id: string
        }
        ComputedFields: never
        Insert: {
          kind?: string
          session_id: string
          set_id: string
          set_order: number
          user_id: string
        }
        Update: {
          kind?: string
          session_id?: string
          set_id?: string
          set_order?: number
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "workout_sets_user_id_kind_session_id_fkey"
            columns: ["user_id", "kind", "session_id"]
            isOneToOne: false
            referencedRelation: "exchange_records"
            referencedColumns: ["user_id", "kind", "id"]
          },
        ]
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      close_own_account_v1: { Args: { p_input: Json }; Returns: Json }
      confirm_owner_v1: {
        Args: { expected_action: string; p_input: Json }
        Returns: string
      }
      erase_account_records_v1: { Args: { p_input: Json }; Returns: Json }
      save_health_record_v1: { Args: { p_input: Json }; Returns: Json }
      valid_exchange_v1: { Args: { body: Json; k: string }; Returns: boolean }
      valid_health_v1: { Args: { body: Json; k: string }; Returns: boolean }
      valid_number_v1: {
        Args: { decimals?: number; hi: number; lo: number; v: Json }
        Returns: boolean
      }
      valid_nutrients_v1: { Args: { n: Json }; Returns: boolean }
      valid_text_v1: { Args: { max_chars: number; v: Json }; Returns: boolean }
      workout_members_v1: {
        Args: { body: Json }
        Returns: {
          set_id: string
          set_order: number
        }[]
      }
    }
    Enums: {
      [_ in never]: never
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
  api: {
    Enums: {},
  },
  records: {
    Enums: {},
  },
} as const
