import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class LaboratorioStore {
    var laboratorios: [Laboratorio] = []
    var ordenes: [OrdenLab] = []
    var eventos: [UUID: [EventoLab]] = [:]
    var nombres: [UUID: String] = [:]
    var cargado = false
    var error: String?

    func laboratorio(_ id: UUID?) -> Laboratorio? { laboratorios.first { $0.id == id } }
    func ordenes(de lab: UUID) -> [OrdenLab] { ordenes.filter { $0.laboratorioId == lab } }
    /// Trabajos activos asignados a un doctor que también es técnico.
    func trabajosDeTecnico(_ doctor: UUID?) -> [OrdenLab] {
        guard let doctor else { return [] }
        let labs = Set(laboratorios.filter { $0.doctorId == doctor }.map(\.id))
        return ordenes.filter { labs.contains($0.laboratorioId) && !$0.estado.cerrada }
    }
    var activas: [OrdenLab] { ordenes.filter { !$0.estado.cerrada } }
    /// Trabajos que no han llegado y la cita para colocarlos es en los próximos 2 días, o ya se pasó la fecha prometida.
    var porRevisar: [OrdenLab] { ordenes.filter { $0.enRiesgo() || $0.atrasada } }

    private static let seleccion = "*, cita:citas(inicio)"

    func cargar() async {
        #if DEBUG
        if ModoDemo.activo {
            if !cargado { (laboratorios, ordenes, eventos) = ModoDemo.laboratorio(); nombres[ModoDemo.perfil.id] = ModoDemo.perfil.nombre; cargado = true }
            return
        }
        #endif
        struct Nombre: Decodable { let id: UUID; let nombre: String }
        do {
            async let l: [Laboratorio] = supabase.from("laboratorios").select().order("nombre").execute().value
            async let o: [OrdenLab] = supabase.from("ordenes_lab").select(Self.seleccion)
                .order("actualizado_en", ascending: false).limit(1000).execute().value
            async let p: [Nombre] = supabase.from("perfiles").select("id, nombre").execute().value
            let (ls, os, ps) = try await (l, o, p)
            laboratorios = ls; ordenes = os
            nombres = Dictionary(uniqueKeysWithValues: ps.map { ($0.id, $0.nombre) })
            cargado = true
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = "No se pudo cargar laboratorio: \(error.localizedDescription)"
        }
    }

    func cargarEventos(_ orden: UUID) async {
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        do {
            eventos[orden] = try await supabase.from("eventos_lab").select().eq("orden_id", value: orden)
                .order("ocurrio_en", ascending: false).execute().value
        } catch is CancellationError {
        } catch {
            self.error = "No se pudo cargar el seguimiento: \(error.localizedDescription)"
        }
    }

    private func recargar(_ id: UUID) async {
        do {
            let o: OrdenLab = try await supabase.from("ordenes_lab").select(Self.seleccion).eq("id", value: id).single().execute().value
            if let i = ordenes.firstIndex(where: { $0.id == id }) { ordenes[i] = o } else { ordenes.insert(o, at: 0) }
        } catch {}
    }

    func guardar(_ lab: Laboratorio) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            if let i = laboratorios.firstIndex(where: { $0.id == lab.id }) { laboratorios[i] = lab } else { laboratorios.append(lab) }
            return true
        }
        #endif
        do {
            if laboratorios.contains(where: { $0.id == lab.id }) {
                struct Cambio: Encodable {
                    let nombre: String, contacto: String?, ciudad: String?, telefono: String?, correo: String?
                    let especialidades: String?, dias_entrega: Int?, notas: String?, activo: Bool, doctor_id: UUID?
                }
                let r: Laboratorio = try await supabase.from("laboratorios")
                    .update(Cambio(nombre: lab.nombre, contacto: lab.contacto, ciudad: lab.ciudad, telefono: lab.telefono, correo: lab.correo,
                                   especialidades: lab.especialidades, dias_entrega: lab.diasEntrega, notas: lab.notas, activo: lab.activo, doctor_id: lab.doctorId))
                    .eq("id", value: lab.id).select().single().execute().value
                if let i = laboratorios.firstIndex(where: { $0.id == lab.id }) { laboratorios[i] = r }
            } else {
                let r: Laboratorio = try await supabase.from("laboratorios").insert(lab).select().single().execute().value
                laboratorios.append(r)
                laboratorios.sort { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
            }
            return true
        } catch {
            self.error = "No se pudo guardar el laboratorio: \(error.localizedDescription)"
            return false
        }
    }

    /// Crea la orden. El primer evento de la línea de tiempo lo agrega la base.
    func crear(_ o: OrdenLab) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            var n = o; n.folio = (ordenes.compactMap(\.folio).max() ?? 0) + 1; n.creadoEn = Date(); n.actualizadoEn = Date()
            ordenes.insert(n, at: 0)
            eventos[n.id] = [EventoLab(clinicaId: o.clinicaId, ordenId: o.id, tipo: .estado, estado: o.estado, texto: "Orden creada",
                                       registradoPor: ModoDemo.perfil.id)]
            return true
        }
        #endif
        struct Nueva: Encodable {
            let id: UUID, clinica_id: UUID, laboratorio_id: UUID, paciente_id: UUID, doctor_id: UUID?, cita_id: UUID?
            let trabajo: String, piezas: String?, material: String?, color: String?, indicaciones: String?
            let estado: EstadoLab, fecha_entrega: String?, costo: Decimal?
        }
        do {
            try await supabase.from("ordenes_lab").insert(Nueva(
                id: o.id, clinica_id: o.clinicaId, laboratorio_id: o.laboratorioId, paciente_id: o.pacienteId, doctor_id: o.doctorId,
                cita_id: o.citaId, trabajo: o.trabajo, piezas: o.piezas, material: o.material, color: o.color, indicaciones: o.indicaciones,
                estado: o.estado, fecha_entrega: o.fechaEntrega, costo: o.costo)).execute()
            await recargar(o.id)
            return true
        } catch {
            self.error = "No se pudo crear la orden: \(error.localizedDescription)"
            return false
        }
    }

    func actualizar(_ o: OrdenLab) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { if let i = ordenes.firstIndex(where: { $0.id == o.id }) { ordenes[i] = o }; return true }
        #endif
        struct Cambio: Encodable {
            let laboratorio_id: UUID, doctor_id: UUID?, cita_id: UUID?, trabajo: String, piezas: String?, material: String?
            let color: String?, indicaciones: String?, costo: Decimal?
        }
        do {
            try await supabase.from("ordenes_lab").update(Cambio(
                laboratorio_id: o.laboratorioId, doctor_id: o.doctorId, cita_id: o.citaId, trabajo: o.trabajo, piezas: o.piezas,
                material: o.material, color: o.color, indicaciones: o.indicaciones, costo: o.costo)).eq("id", value: o.id).execute()
            await recargar(o.id)
            return true
        } catch {
            self.error = "No se pudo guardar la orden: \(error.localizedDescription)"
            return false
        }
    }

    /// Agrega un evento a la línea de tiempo; la base actualiza estado, guía y fecha de la orden.
    func registrar(_ e: EventoLab) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            var n = e; n.registradoPor = ModoDemo.perfil.id
            eventos[e.ordenId, default: []].append(n)
            eventos[e.ordenId]?.sort { $0.ocurrioEn > $1.ocurrioEn }
            if let i = ordenes.firstIndex(where: { $0.id == e.ordenId }) {
                if let s = e.estado { ordenes[i].estado = s }
                if let g = e.guia { ordenes[i].guia = g; ordenes[i].paqueteria = e.paqueteria }
                if let f = e.fechaEntrega { ordenes[i].fechaEntrega = f }
                ordenes[i].actualizadoEn = Date()
            }
            return true
        }
        #endif
        struct Nuevo: Encodable {
            let id: UUID, clinica_id: UUID, orden_id: UUID, tipo: TipoEventoLab, estado: EstadoLab?, texto: String?
            let de_laboratorio: Bool, paqueteria: String?, guia: String?, fecha_entrega: String?, fuente: FuenteEventoLab, ocurrio_en: Date
        }
        do {
            try await supabase.from("eventos_lab").insert(Nuevo(
                id: e.id, clinica_id: e.clinicaId, orden_id: e.ordenId, tipo: e.tipo, estado: e.estado, texto: e.texto,
                de_laboratorio: e.deLaboratorio, paqueteria: e.paqueteria, guia: e.guia, fecha_entrega: e.fechaEntrega,
                fuente: e.fuente, ocurrio_en: e.ocurrioEn)).execute()
            await cargarEventos(e.ordenId)
            await recargar(e.ordenId)
            return true
        } catch {
            self.error = "No se pudo registrar: \(error.localizedDescription)"
            return false
        }
    }
}
