import Foundation

enum EstadoPresupuesto: String, Codable, CaseIterable, Identifiable {
    case pendiente, aceptado, rechazado, cancelado
    var id: String { rawValue }
    var nombre: String { rawValue.capitalized }
}

struct Partida: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var presupuestoId: UUID
    var precioId: UUID?
    var odontogramaId: UUID?
    var descripcion: String
    var diente: Int?
    var cantidad: Int = 1
    var precioUnitario: Decimal
    var orden: Int = 0

    enum CodingKeys: String, CodingKey {
        case id, descripcion, diente, cantidad, orden
        case clinicaId = "clinica_id"
        case presupuestoId = "presupuesto_id"
        case precioId = "precio_id"
        case odontogramaId = "odontograma_id"
        case precioUnitario = "precio_unitario"
    }

    var importe: Decimal { precioUnitario * Decimal(cantidad) }
}

struct Presupuesto: Codable, Identifiable, Hashable {
    var id = UUID()
    var folio: Int?
    var clinicaId: UUID
    var pacienteId: UUID
    var doctorId: UUID
    var estado: EstadoPresupuesto = .pendiente
    var descuento: Decimal = 0
    var notas: String?
    var vigenteHasta: String          // yyyy-MM-dd
    var creadoEn: Date?
    var respondidoEn: Date?
    var partidas: [Partida] = []

    enum CodingKeys: String, CodingKey {
        case id, folio, estado, descuento, notas
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case doctorId = "doctor_id"
        case vigenteHasta = "vigente_hasta"
        case creadoEn = "creado_en"
        case respondidoEn = "respondido_en"
        case partidas = "presupuesto_partidas"
    }

    init(clinicaId: UUID, pacienteId: UUID, doctorId: UUID) {
        self.clinicaId = clinicaId; self.pacienteId = pacienteId; self.doctorId = doctorId
        vigenteHasta = Presupuesto.formato.string(from: Calendar.current.date(byAdding: .day, value: 30, to: Date())!)
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        folio = try c.decodeIfPresent(Int.self, forKey: .folio)
        clinicaId = try c.decode(UUID.self, forKey: .clinicaId)
        pacienteId = try c.decode(UUID.self, forKey: .pacienteId)
        doctorId = try c.decode(UUID.self, forKey: .doctorId)
        estado = try c.decode(EstadoPresupuesto.self, forKey: .estado)
        descuento = try c.decode(Decimal.self, forKey: .descuento)
        notas = try c.decodeIfPresent(String.self, forKey: .notas)
        vigenteHasta = try c.decode(String.self, forKey: .vigenteHasta)
        creadoEn = try c.decodeIfPresent(Date.self, forKey: .creadoEn)
        respondidoEn = try c.decodeIfPresent(Date.self, forKey: .respondidoEn)
        partidas = (try c.decodeIfPresent([Partida].self, forKey: .partidas) ?? []).sorted { $0.orden < $1.orden }
    }

    static let formato: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    var subtotal: Decimal { partidas.reduce(0) { $0 + $1.importe } }
    var total: Decimal { max(subtotal - descuento, 0) }
    var vigencia: Date { Presupuesto.formato.date(from: vigenteHasta) ?? Date() }
    var vencido: Bool { estado == .pendiente && vigencia < Calendar.current.startOfDay(for: Date()) }
    var editable: Bool { estado == .pendiente }
    var titulo: String { folio.map { "Presupuesto #\($0)" } ?? "Presupuesto nuevo" }
}

extension CondicionDental {
    /// Procedimiento del catálogo que corresponde a lo marcado en el odontograma, para buscar su precio.
    func claves(diente: Diente, caras: Int) -> [String] {
        switch self {
        case .caries, .resina, .fractura: caras > 1 ? ["resina_2", "resina_1"] : ["resina_1", "resina_2"]
        case .amalgama: ["amalgama"]
        case .sellador: ["sellador"]
        case .endodoncia:
            diente.temporal ? ["pulpotomia"]
            : diente.anterior ? ["endo_anterior"] : diente.posicion <= 5 ? ["endo_premolar"] : ["endo_molar"]
        case .corona: diente.temporal ? ["corona_acero"] : ["corona_zirconia", "corona_emax", "corona_metal_porcelana"]
        case .implante: ["implante", "corona_implante"]
        case .extraccion:
            diente.temporal ? ["extraccion_temporal"]
            : diente.posicion == 8 ? ["tercer_molar", "extraccion_quirurgica", "extraccion_simple"] : ["extraccion_simple", "extraccion_quirurgica"]
        case .protesis: ["puente", "protesis_removible", "protesis_total"]
        case .ausente: ["implante"]
        }
    }
}
