import Foundation

struct Cuota: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var presupuestoId: UUID
    var pacienteId: UUID
    var numero: Int
    var fecha: String               // yyyy-MM-dd
    var monto: Decimal
    var citaId: UUID?
    /// Cuota que la app supone cuando un presupuesto aceptado no tiene plan: todo, el día que se aceptó.
    var supuesta = false

    enum CodingKeys: String, CodingKey {
        case id, numero, fecha, monto
        case clinicaId = "clinica_id"
        case presupuestoId = "presupuesto_id"
        case pacienteId = "paciente_id"
        case citaId = "cita_id"
    }

    var dia: Date { Presupuesto.formato.date(from: fecha) ?? Date() }
}

/// Cuánto de una cuota ya se cubrió, aplicando los pagos a la cuota más antigua primero.
struct EstadoCuota: Identifiable, Hashable {
    let cuota: Cuota
    let total: Int                  // cuántas cuotas tiene el plan
    let cubierto: Decimal
    var id: UUID { cuota.id }
    var pendiente: Decimal { max(cuota.monto - cubierto, 0) }
    var pagada: Bool { pendiente == 0 }
    var parcial: Bool { cubierto > 0 && !pagada }

    /// Días de atraso (0 si vence hoy o después).
    var atraso: Int {
        let hoy = Calendar.current.startOfDay(for: Date())
        return max(Calendar.current.dateComponents([.day], from: cuota.dia, to: hoy).day ?? 0, 0)
    }
    var vencida: Bool { !pagada && atraso > 0 }
    var esHoy: Bool { !pagada && Calendar.current.isDateInToday(cuota.dia) }
    var tipoRecordatorio: TipoRecordatorio { vencida ? .atrasado : esHoy ? .hoy : .previo }
    var etiqueta: String { total > 1 ? "Pago \(cuota.numero) de \(total)" : "Pago único" }
}

enum TipoRecordatorio: String, Codable { case previo, hoy, atrasado }

struct RecordatorioCobro: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var pacienteId: UUID
    var presupuestoId: UUID?
    var cuotaId: UUID?
    var tipo: TipoRecordatorio
    var enviadoEn: Date?

    enum CodingKeys: String, CodingKey {
        case id, tipo
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case presupuestoId = "presupuesto_id"
        case cuotaId = "cuota_id"
        case enviadoEn = "enviado_en"
    }
}

/// Arma las cuotas de un plan. Montos en pesos cerrados; la última absorbe el redondeo.
enum PlanPagos {
    enum Modalidad: String, CaseIterable, Identifiable {
        case contado = "De contado", parcialidades = "En pagos", porCita = "Por cita"
        var id: String { rawValue }
    }
    enum Frecuencia: String, CaseIterable, Identifiable {
        case semanal = "Cada semana", quincenal = "Cada 15 días", mensual = "Cada mes"
        var id: String { rawValue }
        func sumar(_ n: Int, a fecha: Date) -> Date {
            let cal = Calendar.current
            return switch self {
            case .semanal: cal.date(byAdding: .day, value: 7 * n, to: fecha)!
            case .quincenal: cal.date(byAdding: .day, value: 14 * n, to: fecha)!
            case .mensual: cal.date(byAdding: .month, value: n, to: fecha)!
            }
        }
    }

    struct Linea: Identifiable, Hashable {
        var id = UUID()
        var fecha: Date
        var monto: Decimal
        var citaId: UUID?
    }

    static func dividir(_ total: Decimal, en n: Int) -> [Decimal] {
        guard n > 0 else { return [] }
        let base = NSDecimalNumber(decimal: total / Decimal(n)).doubleValue.rounded(.down)
        var partes = Array(repeating: Decimal(base), count: n)
        partes[n - 1] = total - Decimal(base) * Decimal(n - 1)
        return partes
    }

    static func parcialidades(total: Decimal, anticipo: Decimal, pagos: Int, frecuencia: Frecuencia, primerPago: Date) -> [Linea] {
        var lineas: [Linea] = []
        let anticipo = min(max(anticipo, 0), total)
        if anticipo > 0 { lineas.append(Linea(fecha: Date(), monto: anticipo)) }
        let resto = total - anticipo
        if resto > 0 {
            for (i, m) in dividir(resto, en: max(pagos, 1)).enumerated() {
                lineas.append(Linea(fecha: frecuencia.sumar(i, a: primerPago), monto: m))
            }
        }
        return lineas
    }

    static func porCita(total: Decimal, citas: [Cita]) -> [Linea] {
        zip(citas, dividir(total, en: citas.count)).map { c, m in Linea(fecha: c.inicio, monto: m, citaId: c.id) }
    }
}
