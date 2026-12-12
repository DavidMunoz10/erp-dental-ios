import Foundation
import SwiftUI

enum Rol: String, Codable, CaseIterable, Identifiable {
    case admin, recepcion, doctor, asistente
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .admin: "Administrador"
        case .recepcion: "Asistente"
        case .doctor: "Doctor"
        case .asistente: "Sin acceso"
        }
    }
}

struct Perfil: Codable, Identifiable, Hashable {
    let id: UUID
    let clinicaId: UUID
    var usuario: String
    var nombre: String
    var rol: Rol
    var doctorId: UUID?
    var activo: Bool

    enum CodingKeys: String, CodingKey {
        case id, usuario, nombre, rol, activo
        case clinicaId = "clinica_id"
        case doctorId = "doctor_id"
    }
}

struct Clinica: Codable, Identifiable, Hashable {
    let id: UUID
    var nombre: String
    var zonaHoraria: String
    var direccion: String?
    var telefono: String?
    var ubicacionUrl: String?
    enum CodingKeys: String, CodingKey {
        case id, nombre, direccion, telefono
        case zonaHoraria = "zona_horaria"
        case ubicacionUrl = "ubicacion_url"
    }
}

struct Doctor: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var clinicaId: UUID
    var nombre: String
    var especialidad: String?
    var color: String
    var activo: Bool = true

    var colorUI: Color { Color(hex: color) }

    enum CodingKeys: String, CodingKey {
        case id, nombre, especialidad, color, activo
        case clinicaId = "clinica_id"
    }
}

enum Sexo: String, Codable, CaseIterable, Identifiable {
    case femenino, masculino, otro
    var id: String { rawValue }
    var nombre: String { rawValue.capitalized }
}

enum ComoNosConocio: String, Codable, CaseIterable, Identifiable {
    case recomendacion, redesSociales = "redes_sociales", google, pasoPorLaClinica = "paso_por_la_clinica", otro
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .recomendacion: "Recomendación"
        case .redesSociales: "Redes sociales"
        case .google: "Google"
        case .pasoPorLaClinica: "Pasó por la clínica"
        case .otro: "Otro"
        }
    }
}

struct Paciente: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var clinicaId: UUID
    var nombre: String
    var apellidos: String?
    var telefono: String?
    var fechaNacimiento: String?   // "yyyy-MM-dd"
    var notas: String?
    var sexo: Sexo?
    var correo: String?
    var contactoEmergenciaNombre: String?
    var contactoEmergenciaTelefono: String?
    var doctorCabeceraId: UUID?
    var comoNosConocio: ComoNosConocio?
    var rfc: String?
    var razonSocial: String?
    var codigoPostalFiscal: String?
    var regimenFiscal: String?
    var avisoPrivacidadAceptadoEn: Date?
    var alertaMedica: String?
    var activo: Bool?

    var nombreCompleto: String {
        [nombre, apellidos ?? ""].joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }
    var iniciales: String {
        let a = nombre.first.map(String.init) ?? ""
        let b = apellidos?.first.map(String.init) ?? ""
        return (a + b).uppercased()
    }
    var estaActivo: Bool { activo ?? true }
    var tieneAlerta: Bool { !(alertaMedica ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    static let formatoFecha: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    var nacimiento: Date? {
        get { fechaNacimiento.flatMap(Self.formatoFecha.date(from:)) }
        set { fechaNacimiento = newValue.map(Self.formatoFecha.string(from:)) }
    }
    var edad: Int? {
        nacimiento.flatMap { Calendar.current.dateComponents([.year], from: $0, to: Date()).year }
    }

    enum CodingKeys: String, CodingKey {
        case id, nombre, apellidos, telefono, notas, sexo, correo, rfc, activo
        case clinicaId = "clinica_id"
        case fechaNacimiento = "fecha_nacimiento"
        case contactoEmergenciaNombre = "contacto_emergencia_nombre"
        case contactoEmergenciaTelefono = "contacto_emergencia_telefono"
        case doctorCabeceraId = "doctor_cabecera_id"
        case comoNosConocio = "como_nos_conocio"
        case razonSocial = "razon_social"
        case codigoPostalFiscal = "codigo_postal_fiscal"
        case regimenFiscal = "regimen_fiscal"
        case avisoPrivacidadAceptadoEn = "aviso_privacidad_aceptado_en"
        case alertaMedica = "alerta_medica"
    }

    /// Manda los vacíos como null, para que borrar un campo en la ficha sí lo borre en la base.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(clinicaId, forKey: .clinicaId)
        try c.encode(nombre, forKey: .nombre)
        try c.encode(apellidos, forKey: .apellidos)
        try c.encode(telefono, forKey: .telefono)
        try c.encode(fechaNacimiento, forKey: .fechaNacimiento)
        try c.encode(notas, forKey: .notas)
        try c.encode(sexo, forKey: .sexo)
        try c.encode(correo, forKey: .correo)
        try c.encode(contactoEmergenciaNombre, forKey: .contactoEmergenciaNombre)
        try c.encode(contactoEmergenciaTelefono, forKey: .contactoEmergenciaTelefono)
        try c.encode(doctorCabeceraId, forKey: .doctorCabeceraId)
        try c.encode(comoNosConocio, forKey: .comoNosConocio)
        try c.encode(rfc, forKey: .rfc)
        try c.encode(razonSocial, forKey: .razonSocial)
        try c.encode(codigoPostalFiscal, forKey: .codigoPostalFiscal)
        try c.encode(regimenFiscal, forKey: .regimenFiscal)
        try c.encode(avisoPrivacidadAceptadoEn, forKey: .avisoPrivacidadAceptadoEn)
        try c.encode(alertaMedica, forKey: .alertaMedica)
        try c.encode(activo ?? true, forKey: .activo)
    }
}

/// Regímenes fiscales más comunes del catálogo del SAT (CFDI 4.0).
enum RegimenFiscal {
    static let catalogo: [(codigo: String, nombre: String)] = [
        ("605", "Sueldos y salarios"),
        ("612", "Actividades empresariales y profesionales"),
        ("626", "Régimen Simplificado de Confianza"),
        ("606", "Arrendamiento"),
        ("616", "Sin obligaciones fiscales"),
        ("601", "General de Ley Personas Morales"),
        ("603", "Personas Morales sin fines de lucro"),
        ("621", "Incorporación Fiscal"),
        ("625", "Plataformas tecnológicas"),
    ]
    static func nombre(_ codigo: String?) -> String? {
        guard let codigo else { return nil }
        return catalogo.first { $0.codigo == codigo }.map { "\($0.codigo) · \($0.nombre)" } ?? codigo
    }
}

enum EstadoCita: String, Codable, CaseIterable, Identifiable {
    case programada, confirmada, llego, atendida, cancelada, noAsistio = "no_asistio"
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .programada: "Programada"
        case .confirmada: "Confirmada"
        case .llego: "Llegó"
        case .atendida: "Atendida"
        case .cancelada: "Cancelada"
        case .noAsistio: "No asistió"
        }
    }
    var icono: String {
        switch self {
        case .programada: "calendar"
        case .confirmada: "checkmark.circle"
        case .llego: "figure.walk.arrival"
        case .atendida: "checkmark.seal.fill"
        case .cancelada: "xmark.circle"
        case .noAsistio: "person.crop.circle.badge.xmark"
        }
    }
}

enum TipoCita: String, Codable, CaseIterable, Identifiable {
    case limpieza, primeraVez = "primera_vez", revision, rehabilitacion, otros
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .limpieza: "Limpieza"
        case .primeraVez: "Paciente de primera vez"
        case .revision: "Revisión"
        case .rehabilitacion: "Rehabilitación"
        case .otros: "Otros tratamientos"
        }
    }
    var icono: String {
        switch self {
        case .limpieza: "sparkles"
        case .primeraVez: "person.badge.plus"
        case .revision: "magnifyingglass"
        case .rehabilitacion: "cross.case"
        case .otros: "ellipsis.circle"
        }
    }
    /// Duración sugerida en minutos.
    var duracion: Int {
        if let m = ConfigActual.valor?.duraciones[rawValue], m > 0 { return m }
        return duracionInicial
    }
    var duracionInicial: Int {
        switch self {
        case .limpieza, .revision: 60
        case .primeraVez: 60
        case .rehabilitacion: 90
        case .otros: 60
        }
    }
}

struct Cita: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var clinicaId: UUID
    var doctorId: UUID
    var pacienteId: UUID?
    var titulo: String?
    var tipo: TipoCita?
    var inicio: Date
    var fin: Date
    var estado: EstadoCita = .programada
    var notas: String?
    var creadoPor: UUID?
    /// Cuándo se le mandó el recordatorio por WhatsApp (lo pone la base).
    var recordadoEn: Date?

    var duracion: TimeInterval { fin.timeIntervalSince(inicio) }

    enum CodingKeys: String, CodingKey {
        case id, titulo, tipo, inicio, fin, estado, notas
        case clinicaId = "clinica_id"
        case doctorId = "doctor_id"
        case pacienteId = "paciente_id"
        case creadoPor = "creado_por"
        case recordadoEn = "recordado_en"
    }
}
