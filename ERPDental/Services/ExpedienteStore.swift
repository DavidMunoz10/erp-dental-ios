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
    var odontograma: [RegistroDental] = []
    var archivos: [ArchivoPaciente] = []
    var presupuestos: [Presupuesto] = []
    /// Imágenes ya descargadas (miniaturas y vista completa), por ruta.
    var imagenes: [String: Data] = [:]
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
            async let o = cargarOdontogramaYArchivos()
            let (hs, vs, ns, ps, qs) = try await (h, v, n, p, q)
            await o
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

    // MARK: Odontograma

    /// Se carga aparte: si falla, el resto del expediente se muestra igual.
    private func cargarOdontogramaYArchivos() async {
        let id = paciente.id
        do {
            async let o: [RegistroDental] = supabase.from("odontograma").select()
                .eq("paciente_id", value: id).is("quitado_en", value: nil).order("registrado_en").execute().value
            async let a: [ArchivoPaciente] = supabase.from("archivos_paciente").select()
                .eq("paciente_id", value: id).is("quitado_en", value: nil)
                .order("fecha", ascending: false).order("subido_en", ascending: false).execute().value
            (odontograma, archivos) = try await (o, a)
        } catch {
            self.error = "No se pudo cargar el odontograma ni los archivos: \(error.localizedDescription)"
        }
        await cargarPresupuestos()
    }

    // MARK: Presupuestos

    func cargarPresupuestos() async {
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        do {
            presupuestos = try await supabase.from("presupuestos").select("*, presupuesto_partidas(*)")
                .eq("paciente_id", value: paciente.id).order("creado_en", ascending: false).execute().value
        } catch {
            self.error = "No se pudieron cargar los presupuestos: \(error.localizedDescription)"
        }
    }

    /// Borrador con lo pendiente del odontograma y el precio que el doctor tiene para cada cosa.
    func borradorPresupuesto(doctor: UUID, precios: [Precio]) -> Presupuesto {
        var p = Presupuesto(clinicaId: paciente.clinicaId, pacienteId: paciente.id, doctorId: doctor)
        p.partidas = planTratamiento.enumerated().map { i, r in partida(de: r, presupuesto: p.id, precios: precios, orden: i) }
        return p
    }

    /// Vuelve a poner los precios de otro doctor a las partidas que vienen del odontograma.
    func repreciar(_ p: inout Presupuesto, precios: [Precio]) {
        for i in p.partidas.indices {
            guard let oid = p.partidas[i].odontogramaId, let r = odontograma.first(where: { $0.id == oid }) else { continue }
            let n = partida(de: r, presupuesto: p.id, precios: precios, orden: i)
            p.partidas[i].precioId = n.precioId
            p.partidas[i].descripcion = n.descripcion
            p.partidas[i].precioUnitario = n.precioUnitario
        }
    }

    private func partida(de r: RegistroDental, presupuesto: UUID, precios: [Precio], orden: Int) -> Partida {
        let d = Diente(numero: r.diente)
        let precio = r.condicion.claves(diente: d, caras: r.caras.count)
            .lazy.compactMap { c in precios.first { $0.clave == c && $0.precio != nil } }.first
        let caras = r.caras.isEmpty ? "" : " (" + r.caras.map { $0.nombre(anterior: d.anterior, superior: d.superior) }.joined(separator: ", ") + ")"
        return Partida(clinicaId: paciente.clinicaId, presupuestoId: presupuesto, precioId: precio?.id, odontogramaId: r.id,
                       descripcion: (precio?.nombre ?? r.condicion.nombre) + caras, diente: r.diente,
                       precioUnitario: precio?.precio ?? 0, orden: orden)
    }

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
            let existe = presupuestos.contains { $0.id == p.id }
            if existe {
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
            if let i = presupuestos.firstIndex(where: { $0.id == p.id }) { presupuestos[i] = r } else { presupuestos.insert(r, at: 0) }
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
            if let i = presupuestos.firstIndex(where: { $0.id == p.id }) { presupuestos[i] = r }
            return r
        } catch {
            self.error = "No se pudo actualizar el presupuesto: \(error.localizedDescription)"
            return nil
        }
    }

    func registros(de diente: Int) -> [RegistroDental] { odontograma.filter { $0.diente == diente } }
    var planTratamiento: [RegistroDental] { odontograma.filter { $0.estado == .porHacer }.sorted { $0.diente < $1.diente } }

    func agregar(_ r: RegistroDental) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { var n = r; n.registradoEn = Date(); odontograma.append(n); return true }
        #endif
        do {
            let creado: RegistroDental = try await supabase.from("odontograma").insert(RegistroDental.Nuevo(r))
                .select().single().execute().value
            odontograma.append(creado)
            return true
        } catch {
            self.error = "No se pudo guardar en el odontograma: \(error.localizedDescription)"
            return false
        }
    }

    func marcarRealizado(_ r: RegistroDental) async {
        #if DEBUG
        if ModoDemo.activo {
            if let i = odontograma.firstIndex(where: { $0.id == r.id }) { odontograma[i].estado = .realizado; odontograma[i].realizadoEn = Date() }
            return
        }
        #endif
        struct Cambio: Encodable { let estado: EstadoDental }
        do {
            let nuevo: RegistroDental = try await supabase.from("odontograma").update(Cambio(estado: .realizado))
                .eq("id", value: r.id).select().single().execute().value
            if let i = odontograma.firstIndex(where: { $0.id == r.id }) { odontograma[i] = nuevo }
        } catch {
            self.error = "No se pudo marcar como realizado: \(error.localizedDescription)"
        }
    }

    /// Lo quita del odontograma. En la base queda guardado quién y cuándo lo quitó.
    func quitar(_ r: RegistroDental) async {
        #if DEBUG
        if ModoDemo.activo { odontograma.removeAll { $0.id == r.id }; return }
        #endif
        struct Cambio: Encodable { let quitado_en: Date }
        do {
            try await supabase.from("odontograma").update(Cambio(quitado_en: Date())).eq("id", value: r.id).execute()
            odontograma.removeAll { $0.id == r.id }
        } catch {
            self.error = "No se pudo quitar: \(error.localizedDescription)"
        }
    }

    // MARK: Archivos

    func subirArchivo(datos: Data, mime: String, extension ext: String, tipo: TipoArchivo,
                      nombre: String?, fecha: Date, nota: String?) async -> Bool {
        let id = UUID()
        let ruta = "\(paciente.clinicaId.uuidString.lowercased())/\(paciente.id.uuidString.lowercased())/\(id.uuidString.lowercased()).\(ext)"
        let dia = fecha.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let nuevo = ArchivoPaciente(id: id, clinicaId: paciente.clinicaId, pacienteId: paciente.id, ruta: ruta, tipo: tipo,
                                    nombre: nombre, mime: mime, tamano: datos.count, nota: nota, fecha: dia, subidoEn: Date())
        #if DEBUG
        if ModoDemo.activo { imagenes[ruta] = datos; archivos.insert(nuevo, at: 0); return true }
        #endif
        do {
            try await supabase.storage.from("expedientes").upload(ruta, data: datos, options: FileOptions(contentType: mime))
            struct Nuevo: Encodable {
                let id: UUID, clinica_id: UUID, paciente_id: UUID, ruta: String, tipo: TipoArchivo
                let nombre: String?, mime: String, tamano: Int, nota: String?, fecha: String
            }
            let creado: ArchivoPaciente = try await supabase.from("archivos_paciente")
                .insert(Nuevo(id: id, clinica_id: paciente.clinicaId, paciente_id: paciente.id, ruta: ruta, tipo: tipo,
                              nombre: nombre, mime: mime, tamano: datos.count, nota: nota, fecha: dia))
                .select().single().execute().value
            imagenes[ruta] = datos
            archivos.insert(creado, at: 0)
            archivos.sort { ($0.fecha, $0.subidoEn ?? .distantPast) > ($1.fecha, $1.subidoEn ?? .distantPast) }
            return true
        } catch {
            self.error = "No se pudo subir el archivo: \(error.localizedDescription)"
            return false
        }
    }

    /// Descarga el archivo (con la sesión del usuario; el bucket es privado).
    func datos(de a: ArchivoPaciente) async -> Data? {
        if let d = imagenes[a.ruta] { return d }
        #if DEBUG
        if ModoDemo.activo { return nil }
        #endif
        guard let d = try? await supabase.storage.from("expedientes").download(path: a.ruta) else { return nil }
        imagenes[a.ruta] = d
        return d
    }

    func quitar(_ a: ArchivoPaciente) async {
        #if DEBUG
        if ModoDemo.activo { archivos.removeAll { $0.id == a.id }; return }
        #endif
        struct Cambio: Encodable { let quitado_en: Date }
        do {
            try await supabase.from("archivos_paciente").update(Cambio(quitado_en: Date())).eq("id", value: a.id).execute()
            archivos.removeAll { $0.id == a.id }
        } catch {
            self.error = "No se pudo quitar el archivo: \(error.localizedDescription)"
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
        let base = RegistroDental(clinicaId: paciente.clinicaId, pacienteId: paciente.id, diente: 46,
                                  condicion: .endodoncia, estado: .realizado, registradoEn: Date().addingTimeInterval(-86400 * 30))
        odontograma = [
            base,
            { var r = base; r.id = UUID(); r.diente = 46; r.condicion = .corona; r.estado = .porHacer; return r }(),
            { var r = base; r.id = UUID(); r.diente = 16; r.caras = [.o, .m]; r.condicion = .resina; r.estado = .existente; return r }(),
            { var r = base; r.id = UUID(); r.diente = 25; r.caras = [.d]; r.condicion = .caries; r.estado = .porHacer; return r }(),
            { var r = base; r.id = UUID(); r.diente = 38; r.condicion = .ausente; r.estado = .existente; return r }(),
            { var r = base; r.id = UUID(); r.diente = 48; r.condicion = .extraccion; r.estado = .porHacer; return r }(),
        ]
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
