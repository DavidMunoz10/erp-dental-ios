import Foundation

enum CategoriaGasto: String, Codable, CaseIterable, Identifiable {
    case material, laboratorio, servicios, nomina, renta, mensajeria, otro
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .material: "Material"
        case .laboratorio: "Laboratorio"
        case .servicios: "Servicios (luz, agua, internet)"
        case .nomina: "Nómina"
        case .renta: "Renta"
        case .mensajeria: "Mensajería"
        case .otro: "Otro"
        }
    }
    var icono: String {
        switch self {
        case .material: "shippingbox"
        case .laboratorio: "flask"
        case .servicios: "bolt"
        case .nomina: "person.2"
        case .renta: "building.2"
        case .mensajeria: "bicycle"
        case .otro: "ellipsis.circle"
        }
    }
}

struct Gasto: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var fecha: String
    var concepto: String
    var categoria: CategoriaGasto
    var monto: Decimal
    var forma: FormaPago
    var notas: String?
    var registradoPor: UUID?
    var canceladoEn: Date?
    var motivoCancelacion: String?

    enum CodingKeys: String, CodingKey {
        case id, fecha, concepto, categoria, monto, forma, notas
        case clinicaId = "clinica_id"
        case registradoPor = "registrado_por"
        case canceladoEn = "cancelado_en"
        case motivoCancelacion = "motivo_cancelacion"
    }
    var cancelado: Bool { canceladoEn != nil }
}

struct CorteCaja: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var fecha: String
    var fondoInicial: Decimal
    var efectivoEsperado: Decimal?
    var efectivoContado: Decimal
    var diferencia: Decimal?
    var ingresos: [String: Decimal]?
    var gastos: Decimal?
    var notas: String?
    var cerradoPor: UUID?
    var cerradoEn: Date?

    enum CodingKeys: String, CodingKey {
        case id, fecha, ingresos, gastos, notas, diferencia
        case clinicaId = "clinica_id"
        case fondoInicial = "fondo_inicial"
        case efectivoEsperado = "efectivo_esperado"
        case efectivoContado = "efectivo_contado"
        case cerradoPor = "cerrado_por"
        case cerradoEn = "cerrado_en"
    }
}
