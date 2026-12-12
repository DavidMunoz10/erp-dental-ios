import Foundation
import Supabase

/// Genera el link del cuestionario de historia clínica y el mensaje de WhatsApp.
/// Cualquier persona del consultorio puede generarlo; las respuestas solo las ven doctores y admin.
enum CuestionarioEnlace {
    static func crear(paciente: Paciente, cita: Cita?) async throws -> URL {
        #if DEBUG
        if ModoDemo.activo { return URL(string: SupabaseConfig.paginaCuestionario + "?t=demo-token-0123456789abcdef")! }
        #endif
        struct Params: Encodable { let p_paciente: UUID; let p_cita: UUID? }
        let token: String = try await supabase.rpc("crear_cuestionario",
                                                   params: Params(p_paciente: paciente.id, p_cita: cita?.id))
            .execute().value
        return URL(string: SupabaseConfig.paginaCuestionario + "?t=" + token)!
    }

    static func mensaje(paciente: Paciente, cita: Cita?, enlace: URL) -> String {
        var texto = "Hola \(paciente.nombre.split(separator: " ").first.map(String.init) ?? paciente.nombre), te saludamos de Diseño Dental."
        if let c = cita {
            let f = DateFormatter()
            f.locale = Locale(identifier: "es_MX")
            f.dateFormat = "EEEE d 'de' MMMM 'a las' h:mm a"
            texto += " Te esperamos el \(f.string(from: c.inicio))."
        }
        texto += "\n\nAntes de tu consulta, por favor llena tu historia clínica (toma unos 5 minutos):\n\(enlace.absoluteString)\n\nEl link es personal y vence en 7 días."
        return texto
    }

    /// URL de WhatsApp con el mensaje escrito. Números de 10 dígitos se asumen de México.
    static func whatsApp(telefono: String, mensaje: String) -> URL? {
        guard let numero = Telefono.internacional(telefono) else { return nil }
        var c = URLComponents(string: "https://wa.me/\(numero)")
        c?.queryItems = [URLQueryItem(name: "text", value: mensaje)]
        return c?.url
    }
}
