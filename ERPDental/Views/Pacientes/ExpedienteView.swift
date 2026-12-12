import SwiftUI

struct ExpedienteView: View {
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    @State private var store: ExpedienteStore
    @State private var pestana = 0
    @State private var editandoHistoria = false
    @State private var notaAbierta: NotaEvolucion?
    /// Niños: se abre en dentición temporal.
    @State private var temporal = false

    init(paciente: Paciente) {
        _store = State(initialValue: ExpedienteStore(paciente: paciente))
        _temporal = State(initialValue: (paciente.edad ?? 99) < 12)
    }

    /// La versión más reciente del paciente (la alerta puede cambiar al revisar un cuestionario).
    private var paciente: Paciente { agenda.pacientes.first { $0.id == store.paciente.id } ?? store.paciente }

    var body: some View {
        List {
            Section {
                Picker("Sección", selection: $pestana) {
                    Text("Historia").tag(0)
                    Text("Dientes").tag(1)
                    Text("Notas").tag(2)
                    Text("Archivos").tag(3)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if let alerta = paciente.alertaMedica, paciente.tieneAlerta {
                Section { AlertaMedicaBanner(texto: alerta, conFondo: false).filaAlerta() }
            }
            switch pestana {
            case 0: historia
            case 1: OdontogramaSecciones(store: store, temporal: $temporal)
            case 2: notas
            default: ArchivosSecciones(store: store)
            }
        }
        .navigationTitle(store.paciente.nombreCompleto)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if sesion.puedeEditarExpediente { ToolbarItem(placement: .topBarTrailing) {
                switch pestana {
                case 0: Button(store.historia == nil ? "Llenar" : "Editar") { editandoHistoria = true }
                case 2: Button("Nueva nota", systemImage: "square.and.pencil") { notaAbierta = nuevaNota() }
                default: EmptyView()
                }
            } }
        }
        .overlay { if store.cargando && store.historia == nil && store.notas.isEmpty { ProgressView() } }
        .sheet(isPresented: $editandoHistoria) { HistoriaFormView(store: store) }
        .sheet(item: $notaAbierta) { n in NotaView(store: store, nota: n) }
        .alert("Error", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.error ?? "") }
        .task { await store.cargar() }
    }

    private func nuevaNota() -> NotaEvolucion {
        NotaEvolucion(clinicaId: store.paciente.clinicaId, pacienteId: store.paciente.id)
    }

    // MARK: Historia

    @ViewBuilder
    private var historia: some View {
        ForEach(store.porRevisar) { c in
            Section {
                NavigationLink {
                    RevisionCuestionarioView(store: store, cuestionario: c, alertaActual: paciente.alertaMedica)
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Cuestionario por revisar").fontWeight(.semibold)
                            if let e = c.enviadoEn {
                                Text("El paciente lo envió \(e.formatted(.relative(presentation: .named)))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    } icon: {
                        Image(systemName: "tray.and.arrow.down.fill").foregroundStyle(.blue)
                    }
                }
            }
        }
        if let h = store.historia {
            if !h.padecimientos.isEmpty || !(h.otrosPadecimientos ?? "").isEmpty {
                Section("Padecimientos") {
                    ForEach(h.padecimientosConocidos) { p in Label(p.nombre, systemImage: "circle.fill").labelStyle(Punto()) }
                    if let o = h.otrosPadecimientos, !o.isEmpty { Text(o) }
                }
            }
            seccion("Alergias", h.alergias, rojo: true)
            seccion("Medicamentos actuales", h.medicamentos)
            seccion("Motivo de la primera consulta", h.motivoConsulta)
            seccion("Antecedentes familiares", h.antecedentesHeredofamiliares)
            seccion("Cirugías u hospitalizaciones", h.cirugiasHospitalizaciones)
            let habitos = [(h.embarazada, "Embarazada"), (h.lactancia, "Lactancia"), (h.tabaquismo, "Tabaquismo"),
                           (h.alcoholismo, "Alcohol"), (h.bruxismo, "Bruxismo")]
                .filter { $0.0 == true }.map(\.1) + [h.otrosHabitos].compactMap { $0 }.filter { !$0.isEmpty }
            if !habitos.isEmpty { Section("Hábitos y condiciones") { Text(habitos.joined(separator: " · ")) } }
            seccion("Observaciones", h.observaciones)
            Section {
                if let f = h.actualizadoEn {
                    LabeledContent("Última actualización", value: f.formatted(.dateTime.day().month(.abbreviated).year()))
                        .foregroundStyle(.secondary)
                }
                if !store.versiones.isEmpty {
                    NavigationLink {
                        VersionesHistoriaView(versiones: store.versiones)
                    } label: {
                        Text(store.versiones.count == 1 ? "1 versión anterior" : "\(store.versiones.count) versiones anteriores")
                    }
                }
                ForEach(store.cuestionarios.filter { $0.revisadoEn != nil }) { c in
                    NavigationLink {
                        RevisionCuestionarioView(store: store, cuestionario: c, alertaActual: paciente.alertaMedica)
                    } label: {
                        Text("Cuestionario del \((c.enviadoEn ?? c.creadoEn).formatted(.dateTime.day().month(.abbreviated).year()))")
                    }
                }
            }
            .font(.footnote)
        } else if !store.cargando {
            Section {
                ContentUnavailableView {
                    Label("Sin historia clínica", systemImage: "list.clipboard")
                } description: {
                    Text("Llénala en la primera consulta.")
                } actions: {
                    if sesion.puedeEditarExpediente {
                        Button("Llenar historia clínica") { editandoHistoria = true }.buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func seccion(_ titulo: String, _ texto: String?, rojo: Bool = false) -> some View {
        if let t = texto, !t.isEmpty {
            Section(titulo) { Text(t).foregroundStyle(rojo ? .red : .primary) }
        }
    }

    // MARK: Notas

    @ViewBuilder
    private var notas: some View {
        if store.notas.isEmpty && !store.cargando {
            Section {
                ContentUnavailableView {
                    Label("Sin notas", systemImage: "note.text")
                } description: {
                    Text("Cada consulta lleva su nota de evolución.")
                } actions: {
                    if sesion.puedeEditarExpediente {
                        Button("Escribir nota") { notaAbierta = nuevaNota() }.buttonStyle(.bordered)
                    }
                }
            }
        }
        ForEach(store.notas) { n in
            Section {
                Button { notaAbierta = n } label: { FilaNota(nota: n, doctor: n.doctorId.flatMap(agenda.doctor),
                                                             aclaraciones: store.aclaraciones[n.id]?.count ?? 0) }
                    .tint(.primary)
            }
        }
    }
}

private struct Punto: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) {
            configuration.icon.font(.system(size: 6)).foregroundStyle(.secondary)
            configuration.title
        }
    }
}

struct FilaNota: View {
    let nota: NotaEvolucion
    let doctor: Doctor?
    let aclaraciones: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if let d = doctor { Circle().fill(d.colorUI).frame(width: 8, height: 8) }
                Text(nota.fecha.formatted(.dateTime.day().month(.abbreviated).year()))
                    .font(.subheadline.weight(.semibold))
                if let d = doctor { Text("· \(d.nombre)").font(.subheadline).foregroundStyle(.secondary) }
                Spacer()
                if !nota.firmada {
                    Text("Borrador").font(.caption.weight(.medium)).foregroundStyle(.orange)
                } else {
                    Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(.secondary)
                        .accessibilityLabel("Firmada")
                }
            }
            Text(nota.resumen).font(.subheadline).lineLimit(2)
            if aclaraciones > 0 {
                Text(aclaraciones == 1 ? "1 aclaración" : "\(aclaraciones) aclaraciones")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

struct VersionesHistoriaView: View {
    let versiones: [VersionHistoria]
    var body: some View {
        List(versiones) { v in
            NavigationLink {
                List {
                    let h = v.datos
                    if !h.padecimientos.isEmpty {
                        Section("Padecimientos") { Text(h.padecimientosConocidos.map(\.nombre).joined(separator: ", ")) }
                    }
                    ForEach([("Alergias", h.alergias), ("Medicamentos", h.medicamentos), ("Motivo", h.motivoConsulta),
                             ("Antecedentes familiares", h.antecedentesHeredofamiliares),
                             ("Cirugías", h.cirugiasHospitalizaciones), ("Observaciones", h.observaciones)], id: \.0) { t, v in
                        if let v, !v.isEmpty { Section(t) { Text(v) } }
                    }
                }
                .navigationTitle("Versión anterior")
            } label: {
                Text("Hasta el \(v.guardadaEn.formatted(.dateTime.day().month(.wide).year().hour().minute()))")
            }
        }
        .navigationTitle("Versiones anteriores")
    }
}
