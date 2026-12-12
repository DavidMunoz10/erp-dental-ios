import Foundation

enum FormaPago: String, Codable, CaseIterable, Identifiable {
    case efectivo, tarjetaDebito = "tarjeta_debito", tarjetaCredito = "tarjeta_credito", transferencia, otro
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .efectivo: "Efectivo"
        case .tarjetaDebito: "Débito"
        case .tarjetaCredito: "Crédito"
        case .transferencia: "Transferencia"
        case .otro: "Otro"
        }
    }
    var icono: String {
        switch self {
        case .efectivo: "banknote"
        case .tarjetaDebito, .tarjetaCredito: "creditcard"
        case .transferencia: "arrow.left.arrow.right"
        case .otro: "ellipsis.circle"
        }
    }
    /// Pide referencia (últimos 4 dígitos, folio de la transferencia…).
    var conReferencia: Bool { self != .efectivo }
}

struct Pago: Codable, Identifiable, Hashable {
    var id = UUID()
    var folio: Int?
    var clinicaId: UUID
    var pacienteId: UUID
    var presupuestoId: UUID?
    var monto: Decimal
    var forma: FormaPago
    var referencia: String?
    var notas: String?
    var fecha: String               // yyyy-MM-dd
    var registradoPor: UUID?
    var registradoEn: Date?
    var canceladoEn: Date?
    var motivoCancelacion: String?

    enum CodingKeys: String, CodingKey {
        case id, folio, monto, forma, referencia, notas, fecha
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case presupuestoId = "presupuesto_id"
        case registradoPor = "registrado_por"
        case registradoEn = "registrado_en"
        case canceladoEn = "cancelado_en"
        case motivoCancelacion = "motivo_cancelacion"
    }

    var cancelado: Bool { canceladoEn != nil }
    var dia: Date { Presupuesto.formato.date(from: fecha) ?? Date() }
}
