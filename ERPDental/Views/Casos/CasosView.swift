import SwiftUI

/// Casos clínicos: tratamientos largos por fases. Arriba, los que necesitan atención.
struct CasosView: View {
    @Environment(CasosStore.self) private var casos
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    @State private var vista = 0
    @State private var nuevo: CasoClinico?
    @State private var soloMios = false

    private var base: [CasoClinico] {
        let mio = sesion.perfil?.doctorId
        return casos.casos.filter { !soloMios || $0.doctorId == mio }
    }
    private func motivo(_ c: CasoClinico) -> String? {
        guard c.estado == .activo else { return nil }
        if casos.proximaCita(c.pacienteId) == nil { return "Sin cita agendada" }
        if c.retrasado { return "Pasó la fecha estimada de término" }
        if c.diasSinMovimiento >= 30 { return "Sin avance hace \(c.diasSinMovimiento) días" }
        return nil
    }

    var body: some View {
        List {
            Picker("Vista", selection: $vista) {
                Text("En tratamiento").tag(0)
                Text("Cerrados").tag(1)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())

            if vista == 0 {
                let abiertos = base.filter { !$0.estado.cerrado }
                let atencion = abiertos.filter { motivo($0) != nil }
                let resto = abiertos.filter { motivo($0) == nil }
                    .sorted { (casos.proximaCita($0.pacienteId) ?? .distantFuture) < (casos.proximaCita($1.pacienteId) ?? .distantFuture) }
                if !atencion.isEmpty {
                    Section {
                        ForEach(atencion) { c in NavigationLink(value: c) { FilaCaso(caso: c, alerta: motivo(c)) } }
                    } header: {
                        Text("Requieren atención")
                    } footer: {
                        Text("Un caso sin cita o sin avance es un tratamiento que se puede quedar a medias.")
                    }
                }
                if !resto.isEmpty {
                    Section("En tratamiento") {
                        ForEach(resto) { c in NavigationLink(value: c) { FilaCaso(caso: c, alerta: nil) } }
                    }
                }
                if casos.cargado, abiertos.isEmpty {
                    ContentUnavailableView("Sin casos en tratamiento", systemImage: "cross.case",
                                           description: Text("Crea un caso para tratamientos de varias citas: ortodoncia, implantes, rehabilitación…"))
                }
            } else {
                let cerrados = base.filter(\.estado.cerrado).sorted { ($0.cerradoEn ?? .distantPast) > ($1.cerradoEn ?? .distantPast) }
                ForEach(cerrados) { c in NavigationLink(value: c) { FilaCaso(caso: c, alerta: nil) } }
                if cerrados.isEmpty { Text("Todavía no hay casos cerrados.").foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("Casos clínicos")
        .navigationDestination(for: CasoClinico.self) { c in CasoView(casoId: c.id) }
        .toolbar {
            if sesion.rol == .doctor {
                ToolbarItem {
                    Toggle(isOn: $soloMios) { Label("Solo mis casos", systemImage: "person") }.toggleStyle(.button)
                }
            }
            ToolbarItem(placement: .primaryAction) {
                if let clinica = sesion.clinica?.id {
                    Button("Nuevo caso", systemImage: "plus") {
                        nuevo = CasoClinico(clinicaId: clinica, pacienteId: UUID(),
                                            doctorId: sesion.perfil?.doctorId ?? agenda.doctores.first(where: \.activo)?.id ?? UUID())
                    }
                }
            }
        }
        .task { if !casos.cargado { await casos.cargar() } }
        .refreshable { await casos.cargar() }
        .sheet(item: $nuevo) { c in CasoFormView(caso: c, nuevo: true) }
        .alert("Casos", isPresented: Binding(get: { casos.error != nil }, set: { if !$0 { casos.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(casos.error ?? "") }
    }
}

struct FilaCaso: View {
    @Environment(AgendaStore.self) private var agenda
    @Environment(CasosStore.self) private var casos
    let caso: CasoClinico
    let alerta: String?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: caso.tipo.icono)
                .foregroundStyle(Color.marino).frame(width: 34, height: 34)
                .background(Color.marino.opacity(0.08), in: .circle)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(agenda.paciente(caso.pacienteId)?.nombreCompleto ?? "Paciente").font(.body.weight(.medium))
                    Spacer()
                    Text("\(caso.hechas)/\(caso.fases.count)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(Color.marino)
                }
                Text([caso.titulo, agenda.doctor(caso.doctorId)?.nombre].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                ProgressView(value: caso.avance).tint(.marino)
                if let alerta {
                    Text(alerta).font(.caption).foregroundStyle(.red)
                } else if caso.estado.cerrado {
                    Text(caso.estado.nombre + (caso.cerradoEn.map { " · \($0.formatted(.dateTime.day().month().year()))" } ?? ""))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(detalle).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var detalle: String {
        var partes: [String] = []
        if caso.estado == .pausado { partes.append("En pausa") }
        if let f = caso.faseActual { partes.append("Sigue: \(f.nombre)") }
        if let d = casos.proximaCita(caso.pacienteId) { partes.append("Cita \(OrdenLab.cuando(d))") }
        return partes.joined(separator: " · ")
    }
}

// MARK: - Detalle

struct CasoView: View {
    @Environment(CasosStore.self) private var casos
    @Environment(AgendaStore.self) private var agenda
    @Environment(CobrosStore.self) private var cobros
    @Environment(LaboratorioStore.self) private var lab
    @Environment(SesionStore.self) private var sesion
    let casoId: UUID
    @State private var nuevaFase = ""
    @State private var siguiente = ""
    @State private var editando = false
    @State private var cerrando: EstadoCaso?
    @State private var motivo = ""
    @State private var ordenAbierta: UUID?

    var body: some View {
        if let c = casos.caso(casoId) {
            List {
                encabezado(c)
                Section {
                    ForEach(c.fases) { f in
                        Button { Task { await casos.marcar(f, hecha: !f.hecha) } } label: {
                            HStack(spacing: 12) {
                                Image(systemName: f.hecha ? "checkmark.circle.fill" : (f.id == c.faseActual?.id ? "circle.dashed" : "circle"))
                                    .font(.title3).foregroundStyle(f.hecha || f.id == c.faseActual?.id ? Color.marino : Color.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.nombre).foregroundStyle(f.hecha ? .secondary : .primary)
                                    if let h = f.hechaEn {
                                        Text("Hecha el \(h.formatted(.dateTime.day().month(.abbreviated).year()))").font(.caption).foregroundStyle(.secondary)
                                    } else if f.id == c.faseActual?.id {
                                        Text("Fase actual").font(.caption).foregroundStyle(Color.marino)
                                    }
                                }
                            }
                        }
                        .tint(.primary)
                        .disabled(c.estado.cerrado)
                        .swipeActions {
                            if !f.hecha, !c.estado.cerrado {
                                Button("Quitar", systemImage: "trash", role: .destructive) { Task { await casos.quitar(f) } }
                            }
                        }
                    }
                    if !c.estado.cerrado {
                        HStack {
                            TextField("Agregar fase", text: $nuevaFase).onSubmit { agregar(c) }
                            if !nuevaFase.trimmingCharacters(in: .whitespaces).isEmpty {
                                Button("Agregar", systemImage: "plus.circle.fill") { agregar(c) }.labelStyle(.iconOnly).foregroundStyle(Color.marino)
                            }
                        }
                    }
                } header: {
                    Text("Fases")
                } footer: {
                    if !c.estado.cerrado { Text("Toca una fase para marcarla como hecha.") }
                }

                if !c.estado.cerrado {
                    Section("Siguiente paso") {
                        TextField("Qué toca en la próxima cita", text: $siguiente, axis: .vertical)
                            .onSubmit { guardarSiguiente(c) }
                        if siguiente != (c.siguientePaso ?? "") {
                            Button("Guardar") { guardarSiguiente(c) }
                        }
                    }
                }

                dinero(c)

                let ordenes = lab.ordenes.filter { $0.pacienteId == c.pacienteId && !$0.estado.cerrada }
                if !ordenes.isEmpty {
                    Section("Laboratorio") {
                        ForEach(ordenes) { o in
                            Button { ordenAbierta = o.id } label: { FilaOrdenLab(orden: o, mostrarLab: true) }.tint(.primary)
                        }
                    }
                }

                if let p = agenda.paciente(c.pacienteId) {
                    Section {
                        NavigationLink { FotosCasoView(paciente: p) } label: {
                            Label("Fotos de antes y después", systemImage: "photo.on.rectangle")
                        }
                        NavigationLink { FichaPacienteView(pacienteId: p.id) } label: {
                            Label("Expediente del paciente", systemImage: "person.text.rectangle")
                        }
                    }
                }

                if let n = c.notas { Section("Notas") { Text(n) } }
                if c.estado == .abandonado, let m = c.motivoCierre { Section("Por qué se abandonó") { Text(m) } }
            }
            .navigationTitle(c.titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { menu(c) }
            .onAppear { siguiente = c.siguientePaso ?? "" }
            .navigationDestination(item: $ordenAbierta) { id in OrdenLabView(ordenId: id) }
            .sheet(isPresented: $editando) { CasoFormView(caso: c, nuevo: false) }
            .alert(cerrando == .abandonado ? "¿Por qué se abandonó?" : "¿Terminar el caso?",
                   isPresented: Binding(get: { cerrando != nil }, set: { if !$0 { cerrando = nil } })) {
                if cerrando == .abandonado { TextField("Motivo", text: $motivo) }
                Button("Cancelar", role: .cancel) {}
                Button(cerrando == .abandonado ? "Marcar abandonado" : "Terminar") { cambiar(c, a: cerrando ?? .terminado) }
            } message: {
                if cerrando == .terminado, c.hechas < c.fases.count {
                    Text("Faltan \(c.fases.count - c.hechas) fases por marcar.")
                }
            }
        } else {
            ContentUnavailableView("Caso no encontrado", systemImage: "cross.case")
        }
    }

    @ViewBuilder private func encabezado(_ c: CasoClinico) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label(c.tipo.nombre + (c.estado == .activo ? "" : " · \(c.estado.nombre)"), systemImage: c.tipo.icono)
                    .font(.subheadline).foregroundStyle(.secondary)
                Text(agenda.paciente(c.pacienteId)?.nombreCompleto ?? "Paciente").font(.title2.weight(.semibold))
                Text("Dr(a). \(agenda.doctor(c.doctorId)?.nombre ?? "") · desde \(c.inicioFecha.formatted(.dateTime.day().month(.abbreviated).year()))")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int(c.avance * 100))%").font(.system(size: 34, weight: .semibold)).monospacedDigit().foregroundStyle(Color.marino)
                    Text("\(c.hechas) de \(c.fases.count) fases").foregroundStyle(.secondary)
                }
                .padding(.top, 4)
                ProgressView(value: c.avance).tint(.marino)
                if !c.estado.cerrado {
                    if let d = casos.proximaCita(c.pacienteId) {
                        Label("Próxima cita \(OrdenLab.cuando(d))", systemImage: "calendar").font(.subheadline).foregroundStyle(Color.marino)
                    } else {
                        Label("Sin cita agendada", systemImage: "calendar.badge.exclamationmark").font(.subheadline).foregroundStyle(.red)
                    }
                    if let fin = c.finFecha {
                        Text((c.retrasado ? "Debía terminar el " : "Termina aprox. el ") + fin.formatted(.dateTime.day().month(.wide).year()))
                            .font(.caption).foregroundStyle(c.retrasado ? Color.red : .secondary)
                    }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
        }
    }

    @ViewBuilder private func dinero(_ c: CasoClinico) -> some View {
        if sesion.veTotalesDinero, let id = c.presupuestoId, let p = cobros.presupuestos.first(where: { $0.id == id }) {
            let resta = cobros.resta(p)
            Section("Presupuesto") {
                LabeledContent("Total", value: Dinero.texto(p.total))
                LabeledContent("Pagado", value: Dinero.texto(p.total - resta))
                LabeledContent("Falta") { Text(Dinero.texto(resta)).foregroundStyle(resta > 0 ? Color.marino : .secondary).fontWeight(.semibold) }
            }
        }
    }

    @ToolbarContentBuilder private func menu(_ c: CasoClinico) -> some ToolbarContent {
        ToolbarItem {
            Menu("Opciones", systemImage: "ellipsis") {
                Button("Editar", systemImage: "pencil") { editando = true }
                switch c.estado {
                case .activo:
                    Button("Pausar", systemImage: "pause.circle") { cambiar(c, a: .pausado) }
                    Button("Terminar", systemImage: "checkmark.seal") { cerrando = .terminado }
                    Button("Abandonado", systemImage: "xmark.circle", role: .destructive) { motivo = ""; cerrando = .abandonado }
                case .pausado:
                    Button("Reanudar", systemImage: "play.circle") { cambiar(c, a: .activo) }
                    Button("Abandonado", systemImage: "xmark.circle", role: .destructive) { motivo = ""; cerrando = .abandonado }
                case .terminado, .abandonado:
                    Button("Reabrir", systemImage: "arrow.uturn.backward") { cambiar(c, a: .activo) }
                }
            }
        }
    }

    private func cambiar(_ c: CasoClinico, a estado: EstadoCaso) {
        var n = c; n.estado = estado
        if estado == .abandonado { n.motivoCierre = motivo }
        Task { _ = await casos.actualizar(n) }
    }
    private func agregar(_ c: CasoClinico) {
        let n = nuevaFase.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else { return }
        nuevaFase = ""
        Task { await casos.agregarFase(n, a: c) }
    }
    private func guardarSiguiente(_ c: CasoClinico) {
        var n = c; n.siguientePaso = siguiente
        Task { _ = await casos.actualizar(n) }
    }
}

/// Fotos del paciente (antes y después, radiografías) desde el caso.
struct FotosCasoView: View {
    let paciente: Paciente
    @State private var store: ExpedienteStore?
    var body: some View {
        List { if let store { ArchivosSecciones(store: store) } }
            .navigationTitle("Fotos")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                if store == nil { let s = ExpedienteStore(paciente: paciente); store = s; await s.cargar() }
            }
    }
}

// MARK: - Formulario

struct CasoFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CasosStore.self) private var casos
    @Environment(AgendaStore.self) private var agenda
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    @State var caso: CasoClinico
    let nuevo: Bool
    @State private var paciente: UUID?
    @State private var eligiendoPaciente = false
    @State private var inicio = Date()
    @State private var conFin = false
    @State private var fin = Date().sumando(.month, 6)
    @State private var fases: [String] = []
    @State private var guardando = false

    private var presupuestos: [Presupuesto] {
        cobros.presupuestos.filter { $0.pacienteId == paciente && $0.estado != .cancelado }
    }
    private var valido: Bool {
        paciente != nil && !caso.titulo.trimmingCharacters(in: .whitespaces).isEmpty
            && (!nuevo || fases.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if nuevo {
                        Button { eligiendoPaciente = true } label: {
                            LabeledContent("Paciente", value: agenda.paciente(paciente)?.nombreCompleto ?? "Elegir")
                        }
                        .tint(.primary)
                    } else {
                        LabeledContent("Paciente", value: agenda.paciente(paciente)?.nombreCompleto ?? "")
                    }
                    Picker("Doctor", selection: $caso.doctorId) {
                        ForEach(agenda.doctores.filter(\.activo)) { Text($0.nombre).tag($0.id) }
                    }
                    Picker("Tipo", selection: $caso.tipo) {
                        ForEach(TipoCaso.allCases) { Label($0.nombre, systemImage: $0.icono).tag($0) }
                    }
                    TextField("Título (ej. Implante pieza 36)", text: $caso.titulo)
                }
                if !presupuestos.isEmpty {
                    Section {
                        Picker("Presupuesto", selection: $caso.presupuestoId) {
                            Text("Ninguno").tag(UUID?.none)
                            ForEach(presupuestos) { p in
                                Text("#\(p.folio ?? 0) · \(Dinero.texto(p.total))").tag(UUID?.some(p.id))
                            }
                        }
                    } footer: {
                        Text("Ligarlo muestra en el caso cuánto falta por pagar.")
                    }
                }
                Section {
                    DatePicker("Inicio", selection: $inicio, displayedComponents: .date)
                    Toggle("Fecha estimada de término", isOn: $conFin)
                    if conFin { DatePicker("Termina", selection: $fin, in: inicio..., displayedComponents: .date) }
                }
                if nuevo {
                    Section {
                        ForEach(fases.indices, id: \.self) { i in
                            HStack {
                                Text("\(i + 1)").font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(width: 18)
                                TextField("Fase", text: $fases[i])
                            }
                        }
                        .onDelete { fases.remove(atOffsets: $0) }
                        .onMove { fases.move(fromOffsets: $0, toOffset: $1) }
                        Button("Agregar fase", systemImage: "plus") { fases.append("") }
                    } header: {
                        Text("Fases")
                    } footer: {
                        Text((caso.tipo == .otro ? "Fases sugeridas." : "Sugeridas para \(caso.tipo.nombre.lowercased()).") + " Cámbialas como lo trabajen en la clínica.")
                    }
                }
                Section { TextField("Notas", text: Binding(get: { caso.notas ?? "" }, set: { caso.notas = $0 }), axis: .vertical) }
            }
            .navigationTitle(nuevo ? "Nuevo caso" : "Editar caso")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { guardar() }.disabled(!valido || guardando)
                }
            }
            .sheet(isPresented: $eligiendoPaciente) {
                SelectorPacienteView(store: agenda, clinicaId: caso.clinicaId, seleccion: $paciente)
            }
            .onAppear {
                if !nuevo { paciente = caso.pacienteId }
                inicio = caso.inicioFecha
                if let f = caso.finFecha { conFin = true; fin = f }
                if nuevo { fases = caso.tipo.plantilla }
            }
            .onChange(of: caso.tipo) { _, t in if nuevo { fases = t.plantilla } }
            .onChange(of: paciente) { _, _ in
                if nuevo, caso.presupuestoId == nil { caso.presupuestoId = presupuestos.first { $0.estado == .aceptado }?.id }
            }
        }
    }

    private func guardar() {
        guard let paciente else { return }
        caso.pacienteId = paciente
        caso.inicio = Presupuesto.formato.string(from: inicio)
        caso.finEstimado = conFin ? Presupuesto.formato.string(from: fin) : nil
        if nuevo {
            caso.fases = fases.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.enumerated().map { i, n in
                FaseCaso(clinicaId: caso.clinicaId, casoId: caso.id, orden: i, nombre: n)
            }
        }
        guardando = true
        Task {
            let ok = nuevo ? await casos.crear(caso) : await casos.actualizar(caso)
            if ok { dismiss() }
            guardando = false
        }
    }
}
