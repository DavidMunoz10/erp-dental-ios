import Foundation
import Supabase

/// Configuración del backend. La llave publicable es segura en la app: los datos se protegen con RLS.
enum SupabaseConfig {
    static let url = URL(string: "https://baokctujoblyusubysdx.supabase.co")!
    static let llavePublicable = "sb_publishable_pqgBoTJfdGcjqScikOI03g_dIw9WiOY"
    /// Dominio interno para el correo sintético de cada usuario (nadie lo ve ni recibe correos).
    static let dominioUsuarios = "diseno-dental.local"
    /// Página pública donde el paciente llena su historia clínica (se le agrega ?t=<token>).
    static let paginaCuestionario = "https://historia.disenodental.workers.dev/"
}

let supabase = SupabaseClient(supabaseURL: SupabaseConfig.url, supabaseKey: SupabaseConfig.llavePublicable)
