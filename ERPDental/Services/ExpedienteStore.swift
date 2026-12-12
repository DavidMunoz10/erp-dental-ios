import Foundation
import Observation
import Supabase

/// Expediente clínico de un paciente: historia clínica, notas de evolución y aclaraciones.
/// La base de datos solo lo entrega a doctores y admin (RLS).
@MainActor
@Observable
final class ExpedienteStore {
    let paciente: Paciente
    var historia: HistoriaClinica?
    var versiones: [VersionHistoria] = []
    var notas: [NotaEvolucion] = []
    var aclaraciones: [UUID: [Aclaracion]] = [:]
    var autores: [UUID: String] = [:]
    var cuestionarios: [Cuestionario] = []
    var porRevisar: [Cuestionario] { cuestionarios.filter(\.porRevisar) }
    var cargando = false
    var error: String?

    init(paciente: Paciente) { self.paciente = paciente }

    func nombreAutor(_ id: UUID?) -> String? { id.flatMap { autores[$0] } }

    func cargar() async {
        cargando = true
        defer { cargando = false }
        #if DEBUG
        if ModoDemo.activo { cargarDemo(); return }
        #endif
        do {
            let id = paciente.id
            async let h: [HistoriaClinica] = supabase.from("historias_clinicas").select()
                .eq("paciente_id", value: id).execute().value
            async let v: [VersionHistoria] = supabase.from("historias_clinicas_versiones").select("id, datos, guardada_en")
                .eq("paciente_id", value: id).order("guardada_en", ascending: false).execute().value
            async let n: [NotaEvolucion] = supabase.from("notas_evolucion").select()
                .eq("paciente_id", value: id).order("fecha", ascending: false).execute().value
            async let p: [PerfilCorto] = supabase.from("perfiles").select("id, nombre").execute().value
            async let q: [Cuestionario] = supabase.from("cuestionarios")
                .select("id, paciente_id, cita_id, creado_en, expira_en, abierto_en, enviado_en, respuestas, firma, revisado_en")
                .eq("paciente_id", value: id).order("creado_en", ascending: false).execute().value
            let (hs, vs, ns, ps, qs) = try await (h, v, n, p, q)
            cuestionarios = qs
            historia = hs.first
            versiones = vs
            notas = ns
            autores = Dictionary(uniqueKeysWithValues: ps.map { ($0.id, $0.nombre) })
            if !ns.isEmpty {
                let a: [Aclaracion] = try await supabase.from("notas_aclaraciones").select()
                    .in("nota_id", values: ns.map(\.id)).order("creado_en").execute().value
                aclaraciones = Dictionary(grouping: a, by: \.notaId)
            }
        } catch {
            self.error = "No se pudo cargar el expediente: \(error.localizedDescription)"
        }
    }

    func guardarHistoria(_ h: HistoriaClinica) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            if let previa = historia { versiones.insert(VersionHistoria(id: versiones.count + 1, datos: previa, guardadaEn: Date()), at: 0) }
            var nueva = h; nueva.actualizadoEn = Date(); historia = nueva; return true
        }
        #endif
        do {
            let guardada: HistoriaClinica = try await supabase.from("historias_clinicas")
                .upsert(HistoriaClinica.Cambios(h: h), onConflict: "paciente_id")
                .select().single().execute().value
            historia = guardada
            await recargarVersiones()
            return true
        } catch {
            self.error = "No se pudo guardar la historia clínica: \(error.localizedDescription)"
            return false
        }
    }

    private func recargarVersiones() async {
        versiones = (try? await supabase.from("historias_clinicas_versiones").select("id, datos, guardada_en")
            .eq("paciente_id", value: paciente.id).order("guardada_en", ascending: false).execute().value) ?? versiones
    }

    /// Guarda (o actualiza) un borrador. Si `firmar`, la nota queda fija.
    func guardarNota(_ nota: NotaEvolucion, firmar: Bool) async -> NotaEvolucion? {
        var n = nota
        if firmar { n.firmadaEn = Date() }
        #if DEBUG
        if ModoDemo.activo { reemplazar(n); return n }
        #endif
        do {
            let existe = notas.contains { $0.id == n.id }
            let guardada: NotaEvolucion = existe
                ? try await supabase.from("notas_evolucion").update(n).eq("id", value: n.id).select().single().execute().value
                : try await supabase.from("notas_evolucion").insert(n).select().single().execute().value
            reemplazar(guardada)
            return guardada
        } catch {
            self.error = "No se pudo guardar la nota: \(error.localizedDescription)"
            return nil
        }
    }

    func borrarBorrador(_ nota: NotaEvolucion) async {
        #if DEBUG
        if ModoDemo.activo { notas.removeAll { $0.id == nota.id }; return }
        #endif
        do {
            try await supabase.from("notas_evolucion").delete().eq("id", value: nota.id).execute()
            notas.removeAll { $0.id == nota.id }
        } catch {
            self.error = "No se pudo borrar el borrador: \(error.localizedDescription)"
        }
    }

    func agregarAclaracion(a nota: NotaEvolucion, texto: String) async -> Bool {
        let a = Aclaracion(notaId: nota.id, clinicaId: nota.clinicaId, texto: texto)
        #if DEBUG
        if ModoDemo.activo { aclaraciones[nota.id, default: []].append(a); return true }
        #endif
        do {
            let creada: Aclaracion = try await supabase.from("notas_aclaraciones").insert(a).select().single().execute().value
            aclaraciones[nota.id, default: []].append(creada)
            return true
        } catch {
            self.error = "No se pudo agregar la aclaración: \(error.localizedDescription)"
            return false
        }
    }

    /// Marca el cuestionario como revisado (las respuestas ya se pasaron a la historia o se descartaron).
    func marcarRevisado(_ c: Cuestionario) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            if let i = cuestionarios.firstIndex(where: { $0.id == c.id }) { cuestionarios[i].revisadoEn = Date() }
            return true
        }
        #endif
        struct Cambio: Encodable { let revisado_en: Date; let revisado_por: UUID? }
        do {
            let uid = try? await supabase.auth.session.user.id
            try await supabase.from("cuestionarios").update(Cambio(revisado_en: Date(), revisado_por: uid))
                .eq("id", value: c.id).execute()
            if let i = cuestionarios.firstIndex(where: { $0.id == c.id }) { cuestionarios[i].revisadoEn = Date() }
            return true
        } catch {
            self.error = "No se pudo marcar como revisado: \(error.localizedDescription)"
            return false
        }
    }

    private func reemplazar(_ n: NotaEvolucion) {
        if let i = notas.firstIndex(where: { $0.id == n.id }) { notas[i] = n } else { notas.append(n) }
        notas.sort { $0.fecha > $1.fecha }
    }

    private struct PerfilCorto: Decodable { let id: UUID; let nombre: String }

    #if DEBUG
    private func cargarDemo() {
        guard notas.isEmpty, historia == nil, paciente.tieneAlerta else { return }
        historia = HistoriaClinica(pacienteId: paciente.id, clinicaId: paciente.clinicaId,
                                   motivoConsulta: "Dolor en molar inferior derecho",
                                   padecimientos: ["hipertension"], alergias: "Penicilina",
                                   medicamentos: "Losartán 50 mg", tabaquismo: false, bruxismo: true,
                                   actualizadoEn: Date().addingTimeInterval(-86400 * 30))
        notas = [
            NotaEvolucion(clinicaId: paciente.clinicaId, pacienteId: paciente.id, doctorId: ModoDemo.doctores[2].id,
                          fecha: Date().addingTimeInterval(-86400 * 30), presionArterial: "130/85",
                          motivo: "Dolor al masticar", exploracion: "Caries profunda en 46",
                          diagnostico: "Pulpitis irreversible 46", tratamiento: "Apertura y primera fase de endodoncia",
                          indicaciones: "Ibuprofeno 400 mg c/8 h por 3 días", firmadaEn: Date().addingTimeInterval(-86400 * 30)),
        ]
        autores = [ModoDemo.perfil.id: ModoDemo.perfil.nombre]
        cuestionarios = [Cuestionario(
            id: UUID(), pacienteId: paciente.id, creadoEn: Date().addingTimeInterval(-86400 * 2),
            expiraEn: Date().addingTimeInterval(86400 * 5), abiertoEn: Date().addingTimeInterval(-86400),
            enviadoEn: Date().addingTimeInterval(-3600),
            respuestas: RespuestasCuestionario(
                nombreCompleto: "Cecilia Gómez Ruiz", fechaNacimiento: "1988-04-12", sexo: .femenino,
                correo: "ceci@ejemplo.com", comoNosConocio: .recomendacion,
                contactoEmergenciaNombre: "Jorge Gómez", contactoEmergenciaTelefono: "55 8765 4321",
                padecimientos: Dictionary(uniqueKeysWithValues: Padecimiento.allCases.map {
                    ($0.rawValue, $0 == .hipertension || $0 == .gastritis) }),
                tratamientoMedico: true, tratamientoCual: "Losartán 50 mg diario",
                alergias: true, alergiasCual: "Penicilina", fuma: false, embarazada: false, lactancia: false,
                estadoSalud: "bueno", familiares: ["diabetes", "hipertension"],
                problemasDentales: "Me mareé con la anestesia una vez", motivoConsulta: "Revisión de la endodoncia",
                factura: true, rfc: "GORC880412AB1", razonSocial: "Cecilia Gómez Ruiz",
                codigoPostalFiscal: "03100", regimenFiscal: "605", firmante: "Cecilia Gómez Ruiz"),
            firma: nil)]
    }
    #endif
}
