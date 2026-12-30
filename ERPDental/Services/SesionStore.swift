import Foundation
import Observation
import Supabase

/// Estado de la sesión: quién está dentro, con qué rol y de qué clínica.
@MainActor
@Observable
final class SesionStore {
    enum Estado: Equatable { case cargando, requiereConfiguracion, sinSesion, conSesion }

    var estado: Estado = .cargando
    var perfil: Perfil?
    var clinica: Clinica?
    var error: String?

    private var escuchaIniciada = false

    func iniciar() async {
        guard !escuchaIniciada else { return }
        escuchaIniciada = true
        #if DEBUG
        if ModoDemo.activo {
            perfil = ModoDemo.perfil
            clinica = Clinica(id: ModoDemo.clinicaId, nombre: "Diseño Dental (demo)", zonaHoraria: "America/Mexico_City")
            estado = .conSesion
            return
        }
        #endif
        await revisarConfiguracion()
        for await (evento, sesion) in supabase.auth.authStateChanges {
            switch evento {
            case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                if let sesion, !sesion.isExpired { await cargarPerfil(userId: sesion.user.id) }
                else if estado != .requiereConfiguracion { estado = .sinSesion }
            case .signedOut:
                perfil = nil; clinica = nil
                if estado != .requiereConfiguracion { estado = .sinSesion }
            default: break
            }
        }
    }

    private func revisarConfiguracion() async {
        struct Respuesta: Decodable { let requiere_configuracion: Bool }
        do {
            let r: Respuesta = try await supabase.functions.invoke(
                "usuarios", options: FunctionInvokeOptions(body: ["accion": "estado"]))
            if r.requiere_configuracion { estado = .requiereConfiguracion }
        } catch {
            // Si la función no responde, seguimos al login normal.
        }
    }

    private func cargarPerfil(userId: UUID) async {
        do {
            let p: Perfil = try await supabase.from("perfiles").select().eq("id", value: userId).single().execute().value
            guard p.activo else {
                error = "Tu usuario está desactivado. Habla con el administrador."
                try? await supabase.auth.signOut()
                return
            }
            perfil = p
            clinica = try? await supabase.from("clinicas").select().eq("id", value: p.clinicaId).single().execute().value
            estado = .conSesion
        } catch {
            self.error = "No se encontró tu perfil en la clínica."
            try? await supabase.auth.signOut()
            estado = .sinSesion
        }
    }

    static func correo(de usuario: String) -> String {
        "\(usuario.trimmingCharacters(in: .whitespaces).lowercased())@\(SupabaseConfig.dominioUsuarios)"
    }

    /// Supabase pide mínimo 6 caracteres: el PIN de 4 dígitos se extiende igual que en la función `usuarios`.
    static func clave(_ pin: String) -> String { "dd-pin-\(pin)" }

    static func pinValido(_ pin: String) -> Bool { pin.count == 4 && pin.allSatisfy(\.isNumber) }

    func entrar(usuario: String, pin: String) async {
        error = nil
        do {
            try await supabase.auth.signIn(email: Self.correo(de: usuario), password: Self.clave(pin))
        } catch {
            self.error = "Usuario o PIN incorrectos."
        }
    }

    /// Cambia el PIN propio. Primero comprueba el actual. Devuelve un error legible o nil.
    func cambiarPIN(actual: String, nuevo: String) async -> String? {
        guard Self.pinValido(nuevo) else { return "El PIN nuevo debe tener 4 números." }
        #if DEBUG
        if ModoDemo.activo { return nil }
        #endif
        guard let usuario = perfil?.usuario else { return "No hay sesión." }
        do {
            try await supabase.auth.signIn(email: Self.correo(de: usuario), password: Self.clave(actual))
        } catch {
            return "El PIN actual no es correcto."
        }
        do {
            try await supabase.auth.update(user: UserAttributes(password: Self.clave(nuevo)))
            return nil
        } catch {
            return "No se pudo cambiar el PIN: \(error.localizedDescription)"
        }
    }

    func salir() async {
        try? await supabase.auth.signOut()
    }

    /// Primera vez: crea el administrador y entra.
    func configurarInicial(nombre: String, usuario: String, pin: String) async {
        error = nil
        do {
            let r: RespuestaFuncion = try await supabase.functions.invoke(
                "usuarios",
                options: FunctionInvokeOptions(body: ["accion": "configurar_inicial", "nombre": nombre, "usuario": usuario, "pin": pin]))
            if let e = r.error { error = e; return }
            estado = .sinSesion
            await entrar(usuario: usuario, pin: pin)
        } catch {
            self.error = Self.mensaje(de: error)
        }
    }

    static func mensaje(de error: Error) -> String {
        if case let FunctionsError.httpError(_, data) = error,
           let r = try? JSONDecoder().decode(RespuestaFuncion.self, from: data), let e = r.error {
            return e
        }
        return error.localizedDescription
    }

    // MARK: Permisos por rol
    var rol: Rol { perfil?.rol ?? .asistente }
    /// Expediente clínico: solo doctores y admin (igual que la RLS de la base).
    /// Consultar el expediente: también asistentes (en la base, rol "recepcion").
    var puedeVerExpediente: Bool { rol == .admin || rol == .doctor || rol == .recepcion }
    /// Editar lo clínico (historia, odontograma, notas, archivos, presupuestos): solo doctores y admin.
    var puedeEditarExpediente: Bool { rol == .admin || rol == .doctor }
    /// Totales de dinero de la clínica: no para asistentes.
    var veTotalesDinero: Bool { rol == .admin || rol == .doctor }

    func puedeVer(_ m: Modulo) -> Bool { m.roles.contains(rol) }

    func puedeEditar(_ cita: Cita) -> Bool {
        switch rol {
        case .admin, .recepcion: true
        // Las suyas y las que él agendó para otro doctor (igual que la RLS de la base).
        case .doctor: perfil.map { cita.doctorId == $0.doctorId || cita.creadoPor == $0.id } ?? false
        case .asistente: false
        }
    }
    var puedeCrearCitas: Bool { rol != .asistente && (rol != .doctor || perfil?.doctorId != nil) }
    var puedeBorrarCitas: Bool { rol == .admin || rol == .recepcion }
}

struct RespuestaFuncion: Decodable {
    let ok: Bool?
    let error: String?
    let id: UUID?
}
