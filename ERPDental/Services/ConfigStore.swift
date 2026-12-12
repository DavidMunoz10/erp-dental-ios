import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class ConfigStore {
    var config: ConfigClinica?
    var error: String?

    func cargar(clinica: UUID?) async {
        guard let clinica else { return }
        #if DEBUG
        if ModoDemo.activo { if config == nil { var c = ConfigClinica(clinicaId: clinica); c.soporteTelefono = "5215500000000"; aplicar(c) }; return }
        #endif
        do {
            let r: [ConfigClinica] = try await supabase.from("configuracion_clinica").select().eq("clinica_id", value: clinica).execute().value
            aplicar(r.first ?? ConfigClinica(clinicaId: clinica))
        } catch is CancellationError {
        } catch {
            aplicar(ConfigClinica(clinicaId: clinica))
        }
    }

    func guardar(_ c: ConfigClinica) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { aplicar(c); return true }
        #endif
        struct Fila: Encodable {
            let clinica_id: UUID, horario: [String: HorarioDia], duraciones: [String: Int], mensajes: [String: String], soporte_telefono: String?
        }
        do {
            try await supabase.from("configuracion_clinica")
                .upsert(Fila(clinica_id: c.clinicaId, horario: c.horario, duraciones: c.duraciones, mensajes: c.mensajes,
                             soporte_telefono: c.soporteTelefono?.isEmpty == true ? nil : c.soporteTelefono), onConflict: "clinica_id")
                .execute()
            aplicar(c)
            return true
        } catch {
            self.error = "No se pudo guardar la configuración: \(error.localizedDescription)"
            return false
        }
    }

    private func aplicar(_ c: ConfigClinica) {
        config = c
        ConfigActual.valor = c
    }
}
