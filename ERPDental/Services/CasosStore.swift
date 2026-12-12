import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class CasosStore {
    var casos: [CasoClinico] = []
    /// Próxima cita (programada o confirmada) de cada paciente.
    var proximas: [UUID: Date] = [:]
    var cargado = false
    var error: String?

    func caso(_ id: UUID) -> CasoClinico? { casos.first { $0.id == id } }
    var abiertos: [CasoClinico] { casos.filter { !$0.estado.cerrado } }
    func casos(de paciente: UUID) -> [CasoClinico] { casos.filter { $0.pacienteId == paciente } }
    func proximaCita(_ paciente: UUID) -> Date? { proximas[paciente] }
    /// Casos activos sin cita agendada: el tratamiento se puede quedar a medias.
    var sinCita: [CasoClinico] { casos.filter { $0.estado == .activo && proximas[$0.pacienteId] == nil } }

    private static let seleccion = "*, fases:fases_caso(*)"

    func cargar() async {
        #if DEBUG
        if ModoDemo.activo { if !cargado { (casos, proximas) = ModoDemo.casos(); cargado = true }; return }
        #endif
        struct Prox: Decodable { let paciente_id: UUID?; let inicio: Date }
        do {
            async let c: [CasoClinico] = supabase.from("casos_clinicos").select(Self.seleccion)
                .order("actualizado_en", ascending: false).limit(1000).execute().value
            async let p: [Prox] = supabase.from("citas").select("paciente_id, inicio")
                .gte("inicio", value: Date().ISO8601Format()).in("estado", values: ["programada", "confirmada"])
                .order("inicio").limit(2000).execute().value
            let (cs, ps) = try await (c, p)
            casos = cs
            var prox: [UUID: Date] = [:]
            for x in ps { if let id = x.paciente_id, prox[id] == nil { prox[id] = x.inicio } }
            proximas = prox
            cargado = true
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = "No se pudieron cargar los casos: \(error.localizedDescription)"
        }
    }

    private struct FilaCaso: Encodable {
        let doctor_id: UUID, presupuesto_id: UUID?, tipo: TipoCaso, titulo: String, estado: EstadoCaso
        let inicio: String, fin_estimado: String?, siguiente_paso: String?, notas: String?
    }
    private func fila(_ c: CasoClinico) -> FilaCaso {
        FilaCaso(doctor_id: c.doctorId, presupuesto_id: c.presupuestoId, tipo: c.tipo, titulo: c.titulo.trimmingCharacters(in: .whitespaces),
                 estado: c.estado, inicio: c.inicio, fin_estimado: c.finEstimado, siguiente_paso: c.siguientePaso.limpio, notas: c.notas.limpio)
    }

    /// Crea el caso con sus fases.
    func crear(_ c: CasoClinico) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { var n = c; n.creadoEn = Date(); n.actualizadoEn = Date(); casos.insert(n, at: 0); return true }
        #endif
        struct Nuevo: Encodable {
            let id: UUID, clinica_id: UUID, paciente_id: UUID; let f: FilaCaso
            enum K: String, CodingKey { case id, clinica_id, paciente_id }
            func encode(to e: Encoder) throws {
                try f.encode(to: e)
                var k = e.container(keyedBy: K.self)
                try k.encode(id, forKey: .id); try k.encode(clinica_id, forKey: .clinica_id); try k.encode(paciente_id, forKey: .paciente_id)
            }
        }
        struct NuevaFase: Encodable { let id: UUID, clinica_id: UUID, caso_id: UUID, orden: Int, nombre: String }
        do {
            try await supabase.from("casos_clinicos").insert(Nuevo(id: c.id, clinica_id: c.clinicaId, paciente_id: c.pacienteId, f: fila(c))).execute()
            if !c.fases.isEmpty {
                try await supabase.from("fases_caso").insert(c.fases.map {
                    NuevaFase(id: $0.id, clinica_id: c.clinicaId, caso_id: c.id, orden: $0.orden, nombre: $0.nombre)
                }).execute()
            }
            await recargar(c.id)
            return true
        } catch {
            self.error = "No se pudo crear el caso: \(error.localizedDescription)"
            return false
        }
    }

    func actualizar(_ c: CasoClinico) async -> Bool {
        let motivo = c.estado == .abandonado ? c.motivoCierre : nil
        #if DEBUG
        if ModoDemo.activo {
            var n = c; n.actualizadoEn = Date(); n.motivoCierre = motivo
            n.cerradoEn = c.estado.cerrado ? (caso(c.id)?.cerradoEn ?? Date()) : nil
            if let i = casos.firstIndex(where: { $0.id == c.id }) { casos[i] = n }
            return true
        }
        #endif
        struct Cambio: Encodable { let f: FilaCaso; let motivo_cierre: String?
            enum K: String, CodingKey { case motivo_cierre }
            func encode(to e: Encoder) throws { try f.encode(to: e); var k = e.container(keyedBy: K.self); try k.encode(motivo_cierre, forKey: .motivo_cierre) }
        }
        do {
            try await supabase.from("casos_clinicos").update(Cambio(f: fila(c), motivo_cierre: motivo.limpio)).eq("id", value: c.id).execute()
            await recargar(c.id)
            return true
        } catch {
            let t = "\(error)"
            self.error = t.contains("abandonó") ? "Escribe por qué se abandonó el caso." : "No se pudo guardar: \(error.localizedDescription)"
            return false
        }
    }

    /// Marca o desmarca una fase. La base registra quién y cuándo.
    func marcar(_ f: FaseCaso, hecha: Bool) async {
        #if DEBUG
        if ModoDemo.activo { cambiarLocal(f.casoId) { c in
            if let i = c.fases.firstIndex(where: { $0.id == f.id }) { c.fases[i].hechaEn = hecha ? Date() : nil; c.fases[i].hechaPor = hecha ? ModoDemo.perfil.id : nil }
        }; return }
        #endif
        struct Cambio: Encodable { let hecha_en: Date? }
        do {
            try await supabase.from("fases_caso").update(Cambio(hecha_en: hecha ? Date() : nil)).eq("id", value: f.id).execute()
            await recargar(f.casoId)
        } catch {
            self.error = "No se pudo actualizar la fase: \(error.localizedDescription)"
        }
    }

    func agregarFase(_ nombre: String, a caso: CasoClinico) async {
        let f = FaseCaso(clinicaId: caso.clinicaId, casoId: caso.id, orden: (caso.fases.map(\.orden).max() ?? -1) + 1, nombre: nombre)
        #if DEBUG
        if ModoDemo.activo { cambiarLocal(caso.id) { $0.fases.append(f) }; return }
        #endif
        struct NuevaFase: Encodable { let id: UUID, clinica_id: UUID, caso_id: UUID, orden: Int, nombre: String }
        do {
            try await supabase.from("fases_caso").insert(NuevaFase(id: f.id, clinica_id: f.clinicaId, caso_id: f.casoId, orden: f.orden, nombre: f.nombre)).execute()
            await recargar(caso.id)
        } catch {
            self.error = "No se pudo agregar la fase: \(error.localizedDescription)"
        }
    }

    func quitar(_ f: FaseCaso) async {
        #if DEBUG
        if ModoDemo.activo { cambiarLocal(f.casoId) { $0.fases.removeAll { $0.id == f.id } }; return }
        #endif
        do {
            try await supabase.from("fases_caso").delete().eq("id", value: f.id).execute()
            await recargar(f.casoId)
        } catch {
            self.error = "No se pudo quitar la fase: \(error.localizedDescription)"
        }
    }

    private func cambiarLocal(_ id: UUID, _ cambio: (inout CasoClinico) -> Void) {
        guard let i = casos.firstIndex(where: { $0.id == id }) else { return }
        cambio(&casos[i]); casos[i].actualizadoEn = Date()
    }

    private func recargar(_ id: UUID) async {
        guard let c: CasoClinico = try? await supabase.from("casos_clinicos").select(Self.seleccion).eq("id", value: id).single().execute().value else { return }
        if let i = casos.firstIndex(where: { $0.id == id }) { casos[i] = c } else { casos.insert(c, at: 0) }
    }
}

private extension Optional where Wrapped == String {
    var limpio: String? {
        guard let s = self?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
