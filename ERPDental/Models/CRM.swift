import Foundation

enum MotivoCRM: String, Codable, CaseIterable, Identifiable {
    case recuperar, presupuesto, cumpleanos, otro
    var id: String { rawValue }
    var nombre: String {
        switch self { case .recuperar: "Recuperar paciente"; case .presupuesto: "Seguimiento de presupuesto"; case .cumpleanos: "Cumpleaños"; case .otro: "Otro" }
    }
    var icono: String {
        switch self { case .recuperar: "arrow.uturn.backward.circle"; case .presupuesto: "doc.text"; case .cumpleanos: "gift"; case .otro: "bubble.left" }
    }
}

enum ResultadoCRM: String, Codable, CaseIterable, Identifiable {
    case mensajeEnviado = "mensaje_enviado", sinRespuesta = "sin_respuesta", agendo, loPensara = "lo_pensara"
    case noInteresado = "no_interesado", llamarDespues = "llamar_despues"
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .mensajeEnviado: "Mensaje enviado"
        case .sinRespuesta: "No contestó"
        case .agendo: "Agendó cita"
        case .loPensara: "Lo va a pensar"
        case .noInteresado: "No le interesa"
        case .llamarDespues: "Llamar después"
        }
    }
    var icono: String {
        switch self {
        case .mensajeEnviado: "paperplane"
        case .sinRespuesta: "phone.down"
        case .agendo: "calendar.badge.checkmark"
        case .loPensara: "hourglass"
        case .noInteresado: "hand.raised"
        case .llamarDespues: "clock.arrow.circlepath"
        }
    }
    /// Cuándo volver a intentar, por omisión.
    var diasParaRecordar: Int? {
        switch self { case .mensajeEnviado, .sinRespuesta: 3; case .loPensara, .llamarDespues: 7; case .agendo, .noInteresado: nil }
    }
}

struct ContactoCRM: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var pacienteId: UUID
    var motivo: MotivoCRM
    var presupuestoId: UUID?
    var resultado: ResultadoCRM
    var nota: String?
    var recordarEn: String?
    var registradoPor: UUID?
    var creadoEn: Date?

    enum CodingKeys: String, CodingKey {
        case id, motivo, resultado, nota
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case presupuestoId = "presupuesto_id"
        case recordarEn = "recordar_en"
        case registradoPor = "registrado_por"
        case creadoEn = "creado_en"
    }
    var recordarFecha: Date? { recordarEn.flatMap { Presupuesto.formato.date(from: $0) } }
}

struct VisitaPaciente: Decodable, Hashable {
    let pacienteId: UUID
    let ultimaVisita: Date?
    let proximaCita: Date?
    let visitas: Int
    enum CodingKeys: String, CodingKey {
        case visitas
        case pacienteId = "paciente_id"
        case ultimaVisita = "ultima_visita"
        case proximaCita = "proxima_cita"
    }
}
