import Foundation
import Observation
import Supabase

/// Presupuestos y pagos de toda la clínica. Lo ven admin, doctores y recepción (recepción solo cobra).
@MainActor
@Observable
final class CobrosStore {
    var presupuestos: [Presupuesto] = []
    var pagos: [Pago] = []
    var cuotas: [Cuota] = []
    var recordatorios: [RecordatorioCobro] = []
    var cargado = false
    var error: String?
    private var cargandoAhora = false

    // MARK: Consultas

    func presupuestos(de paciente: UUID) -> [Presupuesto] { presupuestos.filter { $0.pacienteId == paciente } }
    func pagos(de paciente: UUID) -> [Pago] { pagos.filter { $0.pacienteId == paciente } }
    func pagos(delPresupuesto id: UUID) -> [Pago] { pagos.filter { $0.presupuestoId == id } }

    func pagado(_ p: Presupuesto) -> Decimal {
        pagos.filter { $0.presupuestoId == p.id && !$0.cancelado }.reduce(0) { $0 + $1.monto }
    }
    /// Lo que falta pagar de un presupuesto aceptado (0 si no está aceptado).
    func resta(_ p: Presupuesto) -> Decimal { p.estado == .aceptado ? max(p.total - pagado(p), 0) : 0 }
    func saldo(paciente: UUID) -> Decimal { presupuestos(de: paciente).reduce(0) { $0 + resta($1) } }
    func conSaldo(paciente: UUID) -> [Presupuesto] { presupuestos(de: paciente).filter { resta($0) > 0 } }

    // MARK: Plan de pagos

    /// Cuotas del plan con lo cubierto de cada una. Sin plan, se supone un solo pago el día que se aceptó.
    func estadoCuotas(_ p: Presupuesto) -> [EstadoCuota] {
        guard p.estado == .aceptado else { return [] }
        var lista = cuotas.filter { $0.presupuestoId == p.id }.sorted { $0.numero < $1.numero }
        if lista.isEmpty {
            let dia = Calendar.current.startOfDay(for: p.respondidoEn ?? p.creadoEn ?? Date())
            lista = [Cuota(id: p.id, clinicaId: p.clinicaId, presupuestoId: p.id, pacienteId: p.pacienteId, numero: 1,
                           fecha: Presupuesto.formato.string(from: dia), monto: p.total, supuesta: true)]
        }
        var restante = pagado(p)
        return lista.map { c in
            let cub = min(c.monto, restante)
            restante -= cub
            return EstadoCuota(cuota: c, total: lista.count, cubierto: cub)
        }
    }

    struct Cobro: Identifiable, Hashable {
        let presupuesto: Presupuesto
        let estado: EstadoCuota
        var id: UUID { estado.id }
    }

    /// Cuotas sin pagar que vencen en los próximos `dias` (o ya vencieron).
    func cobranza(dias: Int = 7) -> [Cobro] {
        let limite = Calendar.current.date(byAdding: .day, value: dias, to: Calendar.current.startOfDay(for: Date()))!
        return presupuestos.filter { resta($0) > 0 }
            .flatMap { p in estadoCuotas(p).filter { !$0.pagada && $0.cuota.dia <= limite }.map { Cobro(presupuesto: p, estado: $0) } }
            .sorted { $0.estado.cuota.dia < $1.estado.cuota.dia }
    }

    /// Lo que toca cobrarle hoy a un paciente (vencido + lo de hoy).
    func porCobrarHoy(paciente: UUID) -> Decimal {
        cobranza(dias: 0).filter { $0.presupuesto.pacienteId == paciente }.reduce(0) { $0 + $1.estado.pendiente }
    }

    /// Para el aviso del menú: pacientes con un pago vencido o que toca hoy.
    var pacientesPorCobrarHoy: Int { Set(cobranza(dias: 0).map(\.presupuesto.pacienteId)).count }

    func proximaCuota(_ p: Presupuesto) -> EstadoCuota? { estadoCuotas(p).first { !$0.pagada } }

    func ultimoRecordatorio(paciente: UUID) -> RecordatorioCobro? {
        recordatorios.filter { $0.pacienteId == paciente }.max { ($0.enviadoEn ?? .distantPast) < ($1.enviadoEn ?? .distantPast) }
    }

    /// Reemplaza el plan completo de un presupuesto aceptado.
    func guardarPlan(_ p: Presupuesto, lineas: [PlanPagos.Linea]) async -> Bool {
        let nuevas = lineas.sorted { $0.fecha < $1.fecha }.enumerated().map { i, l in
            Cuota(clinicaId: p.clinicaId, presupuestoId: p.id, pacienteId: p.pacienteId, numero: i + 1,
                  fecha: Presupuesto.formato.string(from: l.fecha), monto: l.monto, citaId: l.citaId)
        }
        #if DEBUG
        if ModoDemo.activo { cuotas.removeAll { $0.presupuestoId == p.id }; cuotas += nuevas; return true }
        #endif
        do {
            try await supabase.from("cuotas").delete().eq("presupuesto_id", value: p.id).execute()
            if !nuevas.isEmpty {
                let r: [Cuota] = try await supabase.from("cuotas").insert(nuevas).select().execute().value
                cuotas.removeAll { $0.presupuestoId == p.id }
                cuotas += r
            } else {
                cuotas.removeAll { $0.presupuestoId == p.id }
            }
            return true
        } catch {
            self.error = "No se pudo guardar el plan de pagos: \(error.localizedDescription)"
            return false
        }
    }

    /// Mensaje de WhatsApp para recordar un pago. Lo manda la persona, no la app.
    func mensaje(_ c: Cobro, paciente: Paciente, clinica: String) -> String {
        let nombre = paciente.nombre.split(separator: " ").first.map(String.init) ?? paciente.nombre
        let monto = Dinero.texto(c.estado.pendiente)
        let fecha = c.estado.cuota.dia.formatted(.dateTime.day().month(.wide))
        let saldo = Dinero.texto(saldo(paciente: paciente.id))
        switch c.estado.tipoRecordatorio {
        case .previo:
            return "Hola \(nombre), te saludamos de \(clinica) 😊. Te recordamos que el \(fecha) toca tu pago de \(monto) de tu tratamiento (saldo total: \(saldo)). Puedes pagar en tu próxima visita o por transferencia. ¡Gracias!"
        case .hoy:
            return "Hola \(nombre), te saludamos de \(clinica) 😊. Te recordamos que hoy toca tu pago de \(monto) de tu tratamiento (saldo total: \(saldo)). Puedes pagar en la clínica o por transferencia. ¡Gracias!"
        case .atrasado:
            return "Hola \(nombre), te saludamos de \(clinica). Notamos que tu pago de \(monto) del \(fecha) sigue pendiente. ¿Nos ayudas a ponerte al corriente? Puedes pagar en tu próxima visita o por transferencia. Si tienes cualquier duda o necesitas ajustar las fechas, con gusto te ayudamos."
        }
    }

    func registrarRecordatorio(_ c: Cobro) async {
        let r = RecordatorioCobro(clinicaId: c.presupuesto.clinicaId, pacienteId: c.presupuesto.pacienteId, presupuestoId: c.presupuesto.id,
                                  cuotaId: c.estado.cuota.supuesta ? nil : c.estado.cuota.id, tipo: c.estado.tipoRecordatorio, enviadoEn: Date())
        recordatorios.insert(r, at: 0)
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        struct Nuevo: Encodable { let id: UUID, clinica_id: UUID, paciente_id: UUID, presupuesto_id: UUID?, cuota_id: UUID?, tipo: TipoRecordatorio }
        _ = try? await supabase.from("recordatorios_cobro")
            .insert(Nuevo(id: r.id, clinica_id: r.clinicaId, paciente_id: r.pacienteId, presupuesto_id: r.presupuestoId, cuota_id: r.cuotaId, tipo: r.tipo))
            .execute()
    }

    // MARK: Carga

    func cargar() async {
        guard !cargandoAhora else { return }
        cargandoAhora = true
        defer { cargandoAhora = false }
        #if DEBUG
        if ModoDemo.activo { if !cargado { (presupuestos, pagos, cuotas) = ModoDemo.cobros(); cargado = true }; return }
        #endif
        do {
            async let pr: [Presupuesto] = supabase.from("presupuestos").select("*, presupuesto_partidas(*)")
                .order("creado_en", ascending: false).execute().value
            async let pg: [Pago] = supabase.from("pagos").select()
                .order("fecha", ascending: false).order("registrado_en", ascending: false).execute().value
            async let cu: [Cuota] = supabase.from("cuotas").select().order("numero").execute().value
            async let re: [RecordatorioCobro] = supabase.from("recordatorios_cobro").select()
                .order("enviado_en", ascending: false).limit(1000).execute().value
            (presupuestos, pagos, cuotas, recordatorios) = try await (pr, pg, cu, re)
            cargado = true
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = "No se pudieron cargar los cobros: \(error.localizedDescription)"
        }
    }

    // MARK: Presupuestos

    /// Crea o actualiza un presupuesto pendiente (las partidas se reemplazan completas).
    func guardar(_ p: Presupuesto) async -> Presupuesto? {
        var p = p
        for i in p.partidas.indices { p.partidas[i].orden = i; p.partidas[i].presupuestoId = p.id }
        #if DEBUG
        if ModoDemo.activo {
            if p.folio == nil { p.folio = (presupuestos.compactMap(\.folio).max() ?? 0) + 1; p.creadoEn = Date() }
            if let i = presupuestos.firstIndex(where: { $0.id == p.id }) { presupuestos[i] = p } else { presupuestos.insert(p, at: 0) }
            return p
        }
        #endif
        struct Cabecera: Encodable {
            let id: UUID, clinica_id: UUID, paciente_id: UUID, doctor_id: UUID, descuento: Decimal, notas: String?, vigente_hasta: String
        }
        struct Cambio: Encodable { let doctor_id: UUID, descuento: Decimal, notas: String?, vigente_hasta: String }
        do {
            if presupuestos.contains(where: { $0.id == p.id }) {
                try await supabase.from("presupuestos")
                    .update(Cambio(doctor_id: p.doctorId, descuento: p.descuento, notas: p.notas, vigente_hasta: p.vigenteHasta))
                    .eq("id", value: p.id).execute()
                try await supabase.from("presupuesto_partidas").delete().eq("presupuesto_id", value: p.id).execute()
            } else {
                try await supabase.from("presupuestos")
                    .insert(Cabecera(id: p.id, clinica_id: p.clinicaId, paciente_id: p.pacienteId, doctor_id: p.doctorId,
                                     descuento: p.descuento, notas: p.notas, vigente_hasta: p.vigenteHasta))
                    .execute()
            }
            if !p.partidas.isEmpty {
                try await supabase.from("presupuesto_partidas").insert(p.partidas).execute()
            }
            let r: Presupuesto = try await supabase.from("presupuestos").select("*, presupuesto_partidas(*)")
                .eq("id", value: p.id).single().execute().value
            reemplazar(r)
            return r
        } catch {
            self.error = "No se pudo guardar el presupuesto: \(error.localizedDescription)"
            return nil
        }
    }

    func responder(_ p: Presupuesto, _ estado: EstadoPresupuesto) async -> Presupuesto? {
        #if DEBUG
        if ModoDemo.activo {
            guard let i = presupuestos.firstIndex(where: { $0.id == p.id }) else { return nil }
            presupuestos[i].estado = estado; presupuestos[i].respondidoEn = Date()
            return presupuestos[i]
        }
        #endif
        struct Cambio: Encodable { let estado: EstadoPresupuesto }
        do {
            let r: Presupuesto = try await supabase.from("presupuestos").update(Cambio(estado: estado))
                .eq("id", value: p.id).select("*, presupuesto_partidas(*)").single().execute().value
            reemplazar(r)
            return r
        } catch {
            self.error = "No se pudo actualizar el presupuesto: \(error.localizedDescription)"
            return nil
        }
    }

    /// Regresa un presupuesto aceptado a pendiente para corregirlo. Los pagos siguen ligados; al aceptarlo de nuevo se rehace el plan.
    func corregir(_ p: Presupuesto, motivo: String) async -> Presupuesto? {
        #if DEBUG
        if ModoDemo.activo {
            guard let i = presupuestos.firstIndex(where: { $0.id == p.id }) else { return nil }
            presupuestos[i].estado = .pendiente; presupuestos[i].respondidoEn = nil
            return presupuestos[i]
        }
        #endif
        struct Cambio: Encodable { let estado: EstadoPresupuesto; let motivo_correccion: String }
        do {
            let r: Presupuesto = try await supabase.from("presupuestos").update(Cambio(estado: .pendiente, motivo_correccion: motivo))
                .eq("id", value: p.id).select("*, presupuesto_partidas(*)").single().execute().value
            reemplazar(r)
            return r
        } catch {
            self.error = "No se pudo regresar a pendiente: \(error.localizedDescription)"
            return nil
        }
    }

    private func reemplazar(_ r: Presupuesto) {
        if let i = presupuestos.firstIndex(where: { $0.id == r.id }) { presupuestos[i] = r } else { presupuestos.insert(r, at: 0) }
    }

    // MARK: Pagos

    func registrar(_ pago: Pago) async -> Pago? {
        #if DEBUG
        if ModoDemo.activo {
            var n = pago
            n.folio = (pagos.compactMap(\.folio).max() ?? 0) + 1
            n.registradoEn = Date(); n.registradoPor = ModoDemo.perfil.id
            pagos.insert(n, at: 0)
            return n
        }
        #endif
        struct Nuevo: Encodable {
            let id: UUID, clinica_id: UUID, paciente_id: UUID, presupuesto_id: UUID?, monto: Decimal
            let forma: FormaPago, referencia: String?, notas: String?, fecha: String
        }
        do {
            let r: Pago = try await supabase.from("pagos")
                .insert(Nuevo(id: pago.id, clinica_id: pago.clinicaId, paciente_id: pago.pacienteId, presupuesto_id: pago.presupuestoId,
                              monto: pago.monto, forma: pago.forma, referencia: pago.referencia, notas: pago.notas, fecha: pago.fecha))
                .select().single().execute().value
            pagos.insert(r, at: 0)
            return r
        } catch {
            self.error = "No se pudo registrar el pago: \(error.localizedDescription)"
            return nil
        }
    }

    func cancelar(_ pago: Pago, motivo: String) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            if let i = pagos.firstIndex(where: { $0.id == pago.id }) { pagos[i].canceladoEn = Date(); pagos[i].motivoCancelacion = motivo }
            return true
        }
        #endif
        struct Cambio: Encodable { let cancelado_en: Date; let motivo_cancelacion: String }
        do {
            let r: Pago = try await supabase.from("pagos").update(Cambio(cancelado_en: Date(), motivo_cancelacion: motivo))
                .eq("id", value: pago.id).select().single().execute().value
            if let i = pagos.firstIndex(where: { $0.id == pago.id }) { pagos[i] = r }
            return true
        } catch {
            self.error = "No se pudo cancelar el pago: \(error.localizedDescription)"
            return false
        }
    }
}
