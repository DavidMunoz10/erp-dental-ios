import Foundation
import Observation
import Supabase

/// Datos ligeros de los últimos meses para los indicadores de los dueños.
/// Pagos, presupuestos y cuotas vienen de CobrosStore; aquí van citas, gastos y altas de pacientes.
@MainActor
@Observable
final class IndicadoresStore {
    struct CitaResumen: Decodable, Hashable {
        let doctorId: UUID
        let pacienteId: UUID?
        let estado: EstadoCita
        let inicio: Date
        enum CodingKeys: String, CodingKey {
            case estado, inicio
            case doctorId = "doctor_id"
            case pacienteId = "paciente_id"
        }
    }
    struct GastoResumen: Decodable, Hashable {
        let fecha: String
        let monto: Decimal
        let categoria: CategoriaGasto
        let canceladoEn: Date?
        enum CodingKeys: String, CodingKey { case fecha, monto, categoria; case canceladoEn = "cancelado_en" }
        var dia: Date { Presupuesto.formato.date(from: fecha) ?? Date() }
    }
    struct Alta: Decodable, Hashable { let creadoEn: Date; enum CodingKeys: String, CodingKey { case creadoEn = "creado_en" } }

    var citas: [CitaResumen] = []
    var gastos: [GastoResumen] = []
    var altas: [Alta] = []
    /// Solo demo: historial de pagos para que la gráfica tenga meses.
    var pagosDemo: [Pago] = []
    var cargado = false
    var error: String?

    /// Desde el primer día de hace 5 meses hasta 90 días adelante.
    nonisolated static var desde: Date { Calendar.clinica.date(from: Calendar.clinica.dateComponents([.year, .month], from: Date()))!.sumando(.month, -5) }

    func cargar() async {
        #if DEBUG
        if ModoDemo.activo { if !cargado { (citas, gastos, altas, pagosDemo) = ModoDemo.indicadores(); cargado = true }; return }
        #endif
        let desde = Self.desde
        let hasta = Date().sumando(.day, 90)
        do {
            async let c: [CitaResumen] = supabase.from("citas").select("doctor_id, paciente_id, estado, inicio")
                .gte("inicio", value: desde.ISO8601Format()).lt("inicio", value: hasta.ISO8601Format()).execute().value
            async let g: [GastoResumen] = supabase.from("gastos").select("fecha, monto, categoria, cancelado_en")
                .gte("fecha", value: Presupuesto.formato.string(from: desde)).execute().value
            async let a: [Alta] = supabase.from("pacientes").select("creado_en")
                .gte("creado_en", value: desde.ISO8601Format()).execute().value
            (citas, gastos, altas) = try await (c, g, a)
            cargado = true
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = "No se pudieron cargar los indicadores: \(error.localizedDescription)"
        }
    }
}
