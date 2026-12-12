import Foundation

struct Laboratorio: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var nombre: String
    var contacto: String?
    var ciudad: String?
    var telefono: String?
    var correo: String?
    var especialidades: String?
    var diasEntrega: Int?
    var notas: String?
    var activo: Bool = true
    /// Si el laboratorio es uno de nuestros doctores (técnico interno).
    var doctorId: UUID?

    enum CodingKeys: String, CodingKey {
        case id, nombre, contacto, ciudad, telefono, correo, especialidades, notas, activo
        case clinicaId = "clinica_id"
        case doctorId = "doctor_id"
        case diasEntrega = "dias_entrega"
    }
}

enum EstadoLab: String, Codable, CaseIterable, Identifiable {
    case porEnviar = "por_enviar", enviada, enProceso = "en_proceso", prueba, enCamino = "en_camino", recibida, colocada, cancelada
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .porEnviar: "Por enviar"
        case .enviada: "Enviada al laboratorio"
        case .enProceso: "En proceso"
        case .prueba: "En prueba"
        case .enCamino: "En camino"
        case .recibida: "Recibida en clínica"
        case .colocada: "Colocada"
        case .cancelada: "Cancelada"
        }
    }
    var corto: String {
        switch self {
        case .enviada: "Enviada"
        case .recibida: "Recibida"
        default: nombre
        }
    }
    var icono: String {
        switch self {
        case .porEnviar: "tray"
        case .enviada: "paperplane"
        case .enProceso: "hammer"
        case .prueba: "arrow.triangle.2.circlepath"
        case .enCamino: "shippingbox"
        case .recibida: "checkmark.circle"
        case .colocada: "face.smiling"
        case .cancelada: "xmark.circle"
        }
    }
    /// Aún no está en la clínica.
    var pendiente: Bool { ![.recibida, .colocada, .cancelada].contains(self) }
    var cerrada: Bool { self == .colocada || self == .cancelada }
}

struct OrdenLab: Codable, Identifiable, Hashable {
    var id = UUID()
    var folio: Int?
    var clinicaId: UUID
    var laboratorioId: UUID
    var pacienteId: UUID
    var doctorId: UUID?
    var citaId: UUID?
    var trabajo: String
    var piezas: String?
    var material: String?
    var color: String?
    var indicaciones: String?
    var estado: EstadoLab = .porEnviar
    var fechaEnvio: String?
    var fechaEntrega: String?
    var costo: Decimal?
    var paqueteria: String?
    var guia: String?
    var creadoEn: Date?
    var actualizadoEn: Date?
    var cita: CitaRef?

    struct CitaRef: Codable, Hashable { var inicio: Date }

    enum CodingKeys: String, CodingKey {
        case id, folio, trabajo, piezas, material, color, indicaciones, estado, costo, paqueteria, guia, cita
        case clinicaId = "clinica_id"
        case laboratorioId = "laboratorio_id"
        case pacienteId = "paciente_id"
        case doctorId = "doctor_id"
        case citaId = "cita_id"
        case fechaEnvio = "fecha_envio"
        case fechaEntrega = "fecha_entrega"
        case creadoEn = "creado_en"
        case actualizadoEn = "actualizado_en"
    }

    var entrega: Date? { fechaEntrega.flatMap { Presupuesto.formato.date(from: $0) } }
    /// Ya pasó la fecha prometida y no ha llegado.
    var atrasada: Bool {
        guard estado.pendiente, let e = entrega else { return false }
        return e < Date().inicioDelDia()
    }
    /// "hoy a las 10:00", "mañana a las 10:00", "el lunes a las 10:00".
    static func cuando(_ d: Date) -> String {
        let cal = Calendar.current
        let hora = d.formatted(date: .omitted, time: .shortened)
        if cal.isDateInToday(d) { return "hoy a las \(hora)" }
        if cal.isDateInTomorrow(d) { return "mañana a las \(hora)" }
        return "el \(d.formatted(.dateTime.weekday(.wide))) a las \(hora)"
    }
    /// La cita para colocarla es pronto y no ha llegado.
    func enRiesgo(dias: Int = 2) -> Bool {
        guard estado.pendiente, let c = cita?.inicio else { return false }
        return c < Date().inicioDelDia().sumando(.day, dias + 1) && c > Date().addingTimeInterval(-3600)
    }
}

enum TipoEventoLab: String, Codable { case estado, mensaje, envio, nota }
enum FuenteEventoLab: String, Codable { case app, whatsapp, agente }

struct EventoLab: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var ordenId: UUID
    var tipo: TipoEventoLab
    var estado: EstadoLab?
    var texto: String?
    var deLaboratorio: Bool = false
    var paqueteria: String?
    var guia: String?
    var fechaEntrega: String?
    var fuente: FuenteEventoLab = .app
    var ocurrioEn: Date = Date()
    var registradoPor: UUID?

    enum CodingKeys: String, CodingKey {
        case id, tipo, estado, texto, paqueteria, guia, fuente
        case clinicaId = "clinica_id"
        case ordenId = "orden_id"
        case deLaboratorio = "de_laboratorio"
        case fechaEntrega = "fecha_entrega"
        case ocurrioEn = "ocurrio_en"
        case registradoPor = "registrado_por"
    }
}

enum Paqueteria: String, CaseIterable, Identifiable {
    case dhl = "DHL", fedex = "FedEx", estafeta = "Estafeta", paquetexpress = "Paquetexpress", redpack = "Redpack",
         noventaYNueve = "99 Minutos", ups = "UPS", otra = "Otra"
    var id: String { rawValue }

    /// Página de rastreo. DHL y FedEx tienen enlace directo; las demás van por 17TRACK.
    static func rastreo(paqueteria: String?, guia: String) -> URL? {
        let g = guia.trimmingCharacters(in: .whitespaces).addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? guia
        switch Paqueteria(rawValue: paqueteria ?? "") {
        case .dhl: return URL(string: "https://www.dhl.com/mx-es/home/rastreo.html?tracking-id=\(g)&submit=1")
        case .fedex: return URL(string: "https://www.fedex.com/fedextrack/?trknbr=\(g)")
        case .ups: return URL(string: "https://www.ups.com/track?loc=es_MX&tracknum=\(g)")
        default: return URL(string: "https://t.17track.net/es#nums=\(g)")
        }
    }
}
