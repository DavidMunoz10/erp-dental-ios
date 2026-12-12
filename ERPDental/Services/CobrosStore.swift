import Foundation
import Observation
import Supabase

/// Presupuestos y pagos de toda la clínica. Lo ven admin, doctores y recepción (recepción solo cobra).
@MainActor
@Observable
final class CobrosStore {
    var presupuestos: [Presupuesto] = []
    var pagos: [Pago] = []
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

    // MARK: Carga

    func cargar() async {
        guard !cargandoAhora else { return }
        cargandoAhora = true
        defer { cargandoAhora = false }
        #if DEBUG
        if ModoDemo.activo { if !cargado { (presupuestos, pagos) = ModoDemo.cobros(); cargado = true }; return }
        #endif
        do {
            async let pr: [Presupuesto] = supabase.from("presupuestos").select("*, presupuesto_partidas(*)")
                .order("creado_en", ascending: false).execute().value
            async let pg: [Pago] = supabase.from("pagos").select()
                .order("fecha", ascending: false).order("registrado_en", ascending: false).execute().value
            (presupuestos, pagos) = try await (pr, pg)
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
