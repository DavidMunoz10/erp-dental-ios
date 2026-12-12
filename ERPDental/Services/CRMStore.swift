import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class CRMStore {
    var visitas: [UUID: VisitaPaciente] = [:]
    var contactos: [ContactoCRM] = []
    var cargado = false
    var error: String?

    func cargar() async {
        #if DEBUG
        if ModoDemo.activo { if !cargado { (visitas, contactos) = ModoDemo.crm(); cargado = true }; return }
        #endif
        do {
            async let v: [VisitaPaciente] = supabase.from("visitas_pacientes").select().execute().value
            async let c: [ContactoCRM] = supabase.from("contactos_crm").select()
                .gte("creado_en", value: Date().sumando(.year, -1).ISO8601Format())
                .order("creado_en", ascending: false).limit(3000).execute().value
            let (vs, cs) = try await (v, c)
            visitas = Dictionary(vs.map { ($0.pacienteId, $0) }, uniquingKeysWith: { a, _ in a })
            contactos = cs
            cargado = true
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = "No se pudo cargar el CRM: \(error.localizedDescription)"
        }
    }

    func registrar(_ c: ContactoCRM) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { var n = c; n.creadoEn = Date(); n.registradoPor = ModoDemo.perfil.id; contactos.insert(n, at: 0); return true }
        #endif
        struct Fila: Encodable {
            let id: UUID, clinica_id: UUID, paciente_id: UUID, motivo: MotivoCRM, presupuesto_id: UUID?
            let resultado: ResultadoCRM, nota: String?, recordar_en: String?
        }
        let nota = c.nota?.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            let r: ContactoCRM = try await supabase.from("contactos_crm")
                .insert(Fila(id: c.id, clinica_id: c.clinicaId, paciente_id: c.pacienteId, motivo: c.motivo, presupuesto_id: c.presupuestoId,
                             resultado: c.resultado, nota: (nota?.isEmpty ?? true) ? nil : nota, recordar_en: c.recordarEn))
                .select().single().execute().value
            contactos.insert(r, at: 0)
            return true
        } catch {
            self.error = "No se pudo guardar el contacto: \(error.localizedDescription)"
            return false
        }
    }

    // MARK: Listas

    func ultimo(_ paciente: UUID, motivo: MotivoCRM? = nil) -> ContactoCRM? {
        contactos.first { $0.pacienteId == paciente && (motivo == nil || $0.motivo == motivo) }
    }

    /// Ya se le contactó y todavía no toca volver a intentar.
    func enPausa(_ paciente: UUID, motivo: MotivoCRM) -> Bool {
        guard let c = ultimo(paciente, motivo: motivo), let cuando = c.creadoEn else { return false }
        let hoy = Date().inicioDelDia()
        switch c.resultado {
        case .agendo: return cuando > hoy.sumando(.day, -60)
        case .noInteresado: return cuando > hoy.sumando(.day, -180)
        default:
            if let r = c.recordarFecha { return r > hoy }
            return cuando > hoy.sumando(.day, -30)
        }
    }

    /// Contactos con fecha para volver a intentar que ya llegó (y sin un contacto más nuevo).
    var paraHoy: [ContactoCRM] {
        let hoy = Date().inicioDelDia()
        var vistos = Set<UUID>()
        return contactos.filter { c in
            defer { vistos.insert(c.pacienteId) }
            guard !vistos.contains(c.pacienteId), let r = c.recordarFecha else { return false }
            return r <= hoy && c.resultado != .agendo && c.resultado != .noInteresado
                && visitas[c.pacienteId]?.proximaCita == nil
        }
    }
}
