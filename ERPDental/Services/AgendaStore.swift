import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class AgendaStore {
    var doctores: [Doctor] = []
    var pacientes: [Paciente] = []
    var citas: [Cita] = []
    /// Historias clínicas que los pacientes ya enviaron y nadie ha revisado. Solo doctores y admin las ven (RLS).
    var porRevisar: [CuestionarioPendiente] = []
    var doctoresOcultos: Set<UUID> = []
    var cargando = false
    var error: String?

    private var canal: RealtimeChannelV2?

    var doctoresVisibles: [Doctor] { doctores.filter { $0.activo && !doctoresOcultos.contains($0.id) } }

    func doctor(_ id: UUID) -> Doctor? { doctores.first { $0.id == id } }
    func paciente(_ id: UUID?) -> Paciente? { id.flatMap { i in pacientes.first { $0.id == i } } }

    func citasVisibles(en rango: Range<Date>) -> [Cita] {
        citas.filter { c in
            !doctoresOcultos.contains(c.doctorId) && c.inicio < rango.upperBound && c.fin > rango.lowerBound
        }
        .sorted { $0.inicio < $1.inicio }
    }

    /// Como en Google Calendar: lo primero que se lee es el paciente, luego el motivo.
    func titulo(de c: Cita) -> String {
        let detalle = (c.titulo?.isEmpty == false ? c.titulo : nil) ?? c.tipo?.nombre
        if let p = paciente(c.pacienteId) {
            return [p.nombreCompleto, detalle].compactMap { $0 }.joined(separator: " · ")
        }
        return detalle ?? "(Sin título)"
    }

    func alerta(de c: Cita) -> String? {
        guard let p = paciente(c.pacienteId), p.tieneAlerta else { return nil }
        return p.alertaMedica
    }

    func cargarCatalogos() async {
        #if DEBUG
        if ModoDemo.activo {
            (doctores, pacientes) = (ModoDemo.doctores, ModoDemo.pacientes)
            if porRevisar.isEmpty, let ceci = pacientes.first(where: \.tieneAlerta) {
                porRevisar = [CuestionarioPendiente(id: UUID(), pacienteId: ceci.id, enviadoEn: Date().addingTimeInterval(-3600))]
            }
            return
        }
        #endif
        do {
            async let d: [Doctor] = supabase.from("doctores").select().order("nombre").execute().value
            async let p: [Paciente] = supabase.from("pacientes").select().order("nombre").execute().value
            (doctores, pacientes) = try await (d, p)
        } catch {
            if error.esCancelacion { return }
            self.error = error.localizedDescription
        }
        await cargarPorRevisar()
    }

    func cargarPorRevisar() async {
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        if let q: [CuestionarioPendiente] = try? await supabase.from("cuestionarios")
            .select("id, paciente_id, enviado_en")
            .not("enviado_en", operator: .is, value: "null")
            .is("revisado_en", value: nil)
            .order("enviado_en").execute().value {
            porRevisar = q
        }
    }

    /// Quita el cuestionario recién revisado y vuelve a consultar por si el paciente tenía otro.
    func quitarPorRevisar(_ c: Cuestionario) {
        #if DEBUG
        if ModoDemo.activo { porRevisar.removeAll { $0.pacienteId == c.pacienteId }; return }
        #endif
        porRevisar.removeAll { $0.id == c.id }
        Task { await cargarPorRevisar() }
    }

    private var rangosCargados: [Range<Date>] = []
    private var ultimoRango: Range<Date>?

    /// Carga las citas del rango pedido (con margen) y las suma a las que ya había.
    func cargarCitas(_ rango: Range<Date>, forzar: Bool = false) async {
        #if DEBUG
        if ModoDemo.activo { if citas.isEmpty { citas = ModoDemo.citas() }; return }
        #endif
        ultimoRango = rango
        if !forzar, rangosCargados.contains(where: { $0.lowerBound <= rango.lowerBound && $0.upperBound >= rango.upperBound }) { return }
        let desde = rango.lowerBound.sumando(.day, -21)
        let hasta = rango.upperBound.sumando(.day, 21)
        cargando = true
        defer { cargando = false }
        do {
            let nuevas: [Cita] = try await supabase.from("citas").select()
                .lt("inicio", value: hasta.ISO8601Format())
                .gt("fin", value: desde.ISO8601Format())
                .order("inicio")
                .execute().value
            citas.removeAll { $0.inicio < hasta && $0.fin > desde }
            citas.append(contentsOf: nuevas)
            rangosCargados.append(desde..<hasta)
        } catch {
            if error.esCancelacion { return }
            self.error = error.localizedDescription
        }
    }

    func recargar() async {
        guard let r = ultimoRango else { return }
        rangosCargados.removeAll()
        await cargarCitas(r, forzar: true)
    }

    // MARK: CRUD

    func guardar(_ cita: Cita, nueva: Bool) async -> Bool {
        error = nil
        #if DEBUG
        if ModoDemo.activo {
            if let i = citas.firstIndex(where: { $0.id == cita.id }) { citas[i] = cita } else { citas.append(cita) }
            return true
        }
        #endif
        do {
            if nueva {
                let creada: Cita = try await supabase.from("citas").insert(cita).select().single().execute().value
                citas.append(creada)
            } else {
                struct Cambios: Encodable {
                    let doctor_id: UUID; let paciente_id: UUID?; let titulo: String?; let tipo: TipoCita?
                    let inicio: Date; let fin: Date; let estado: EstadoCita; let notas: String?
                }
                let c = Cambios(doctor_id: cita.doctorId, paciente_id: cita.pacienteId, titulo: cita.titulo, tipo: cita.tipo,
                                inicio: cita.inicio, fin: cita.fin, estado: cita.estado, notas: cita.notas)
                let act: Cita = try await supabase.from("citas").update(c).eq("id", value: cita.id).select().single().execute().value
                if let i = citas.firstIndex(where: { $0.id == act.id }) { citas[i] = act }
            }
            return true
        } catch {
            self.error = "No se pudo guardar la cita: \(error.localizedDescription)"
            return false
        }
    }

    /// Anota que se le mandó el recordatorio (la base pone la hora y quién).
    func marcarRecordada(_ cita: Cita) async {
        if let i = citas.firstIndex(where: { $0.id == cita.id }) { citas[i].recordadoEn = Date() }
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        struct Cambio: Encodable { let recordado_en: Date }
        if let act: Cita = try? await supabase.from("citas").update(Cambio(recordado_en: Date()))
            .eq("id", value: cita.id).select().single().execute().value,
           let i = citas.firstIndex(where: { $0.id == act.id }) {
            citas[i] = act
        }
    }

    func cambiarEstado(_ cita: Cita, a estado: EstadoCita) async {
        var c = cita
        c.estado = estado
        _ = await guardar(c, nueva: false)
    }

    /// Citas con paciente de un día, para recordar (sin canceladas).
    func citasParaRecordar(_ dia: Date) -> [Cita] {
        let ini = dia.inicioDelDia(), fin = ini.sumando(.day, 1)
        return citas.filter { $0.inicio >= ini && $0.inicio < fin && $0.pacienteId != nil && $0.estado != .cancelada }
            .sorted { $0.inicio < $1.inicio }
    }

    /// Para el aviso del menú: citas de mañana que nadie ha recordado.
    var sinRecordarManana: Int {
        citasParaRecordar(Date().sumando(.day, 1)).filter { $0.recordadoEn == nil && $0.estado == .programada }.count
    }

    /// Movimiento rápido (arrastrar en la cuadrícula). Actualiza en pantalla al instante.
    func mover(_ cita: Cita, inicio: Date, fin: Date) async {
        guard let i = citas.firstIndex(where: { $0.id == cita.id }) else { return }
        let anterior = citas[i]
        citas[i].inicio = inicio
        citas[i].fin = fin
        var nueva = citas[i]
        nueva.inicio = inicio; nueva.fin = fin
        if !(await guardar(nueva, nueva: false)) {
            if let j = citas.firstIndex(where: { $0.id == cita.id }) { citas[j] = anterior }
        }
    }

    func borrar(_ cita: Cita) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { citas.removeAll { $0.id == cita.id }; return true }
        #endif
        do {
            try await supabase.from("citas").delete().eq("id", value: cita.id).execute()
            citas.removeAll { $0.id == cita.id }
            return true
        } catch {
            self.error = "No se pudo borrar: \(error.localizedDescription)"
            return false
        }
    }

    /// Pacientes activos, en orden alfabético.
    var pacientesActivos: [Paciente] { pacientes.filter(\.estaActivo) }

    func citas(dePaciente id: UUID) -> [Cita] {
        citas.filter { $0.pacienteId == id }.sorted { $0.inicio > $1.inicio }
    }

    /// Trae todas las citas del paciente (no solo las del rango del calendario).
    func cargarCitas(dePaciente id: UUID) async {
        #if DEBUG
        if ModoDemo.activo { if citas.isEmpty { citas = ModoDemo.citas() }; return }
        #endif
        do {
            let nuevas: [Cita] = try await supabase.from("citas").select()
                .eq("paciente_id", value: id).order("inicio", ascending: false).execute().value
            let ids = Set(nuevas.map(\.id))
            citas.removeAll { ids.contains($0.id) }
            citas.append(contentsOf: nuevas)
        } catch {
            if error.esCancelacion { return }
            self.error = "No se pudo cargar el historial: \(error.localizedDescription)"
        }
    }

    func actualizarPaciente(_ p: Paciente) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { reemplazar(p); return true }
        #endif
        do {
            let guardado: Paciente = try await supabase.from("pacientes").update(p)
                .eq("id", value: p.id).select().single().execute().value
            reemplazar(guardado)
            return true
        } catch {
            self.error = "No se pudo guardar el paciente: \(error.localizedDescription)"
            return false
        }
    }

    private func reemplazar(_ p: Paciente) {
        if let i = pacientes.firstIndex(where: { $0.id == p.id }) { pacientes[i] = p } else { pacientes.append(p) }
        pacientes.sort { $0.nombreCompleto.localizedCompare($1.nombreCompleto) == .orderedAscending }
    }

    func crearPaciente(_ p: Paciente) async -> Paciente? {
        #if DEBUG
        if ModoDemo.activo { reemplazar(p); return p }
        #endif
        do {
            let creado: Paciente = try await supabase.from("pacientes").insert(p).select().single().execute().value
            pacientes.append(creado)
            pacientes.sort { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
            return creado
        } catch {
            self.error = "No se pudo crear el paciente: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: Tiempo real

    func escucharCambios() async {
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        guard canal == nil else { return }
        let ch = supabase.channel("agenda-citas")
        canal = ch
        let cambios = ch.postgresChange(AnyAction.self, schema: "public", table: "citas")
        try? await ch.subscribeWithError()
        for await _ in cambios {
            await recargar()
        }
    }

    func dejarDeEscuchar() async {
        if let canal { await supabase.removeChannel(canal) }
        canal = nil
    }
}

extension Error {
    /// Carga cancelada porque la vista cambió o desapareció: no es un error que mostrar.
    var esCancelacion: Bool {
        if self is CancellationError { return true }
        if let u = self as? URLError, u.code == .cancelled { return true }
        return (self as NSError).domain == NSURLErrorDomain && (self as NSError).code == NSURLErrorCancelled
    }
}
