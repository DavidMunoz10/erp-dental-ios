import SwiftUI

/// Nota de evolución: se edita mientras es borrador de su autor; firmada queda fija y solo admite aclaraciones.
struct NotaView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionStore.self) private var sesion
    @Environment(AgendaStore.self) private var agenda
    let store: ExpedienteStore
    @State private var n: NotaEvolucion
    @State private var guardando = false
    @State private var confirmarFirma = false
    @State private var confirmarBorrar = false
    @State private var aclaracion = ""

    init(store: ExpedienteStore, nota: NotaEvolucion) {
        self.store = store
        _n = State(initialValue: nota)
    }

    private var esNueva: Bool { !store.notas.contains { $0.id == n.id } }
    private var editable: Bool { !n.firmada && (esNueva || n.autorId == sesion.perfil?.id) }

    var body: some View {
        NavigationStack {
            Form {
                encabezado
                if editable { formulario } else { lectura }
            }
            .navigationTitle(esNueva ? "Nueva nota" : (n.firmada ? "Nota firmada" : "Borrador"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(editable ? "Cancelar" : "Cerrar", systemImage: "xmark") { dismiss() }
                }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Guardar borrador", systemImage: "tray.and.arrow.down") { guardar(firmar: false) }
                            .disabled(guardando || vacia)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if editable {
                    Button { confirmarFirma = true } label: {
                        Label("Firmar nota", systemImage: "signature").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(guardando || vacia)
                    .padding()
                }
            }
            .confirmationDialog("Al firmarla ya no se podrá modificar ni borrar.", isPresented: $confirmarFirma,
                                titleVisibility: .visible) {
                Button("Firmar") { guardar(firmar: true) }
            }
            .confirmationDialog("¿Borrar este borrador?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) { Task { await store.borrarBorrador(n); dismiss() } }
            }
            .interactiveDismissDisabled(guardando)
            .onAppear {
                if esNueva && n.doctorId == nil {
                    n.doctorId = sesion.perfil?.doctorId ?? agenda.doctores.first(where: \.activo)?.id
                }
            }
        }
    }

    private var vacia: Bool {
        [n.motivo, n.exploracion, n.diagnostico, n.tratamiento, n.indicaciones].allSatisfy { ($0 ?? "").isEmpty }
    }

    // MARK: Secciones

    private var encabezado: some View {
        Section {
            LabeledContent("Paciente", value: store.paciente.nombreCompleto)
            if editable && sesion.rol == .admin {
                Picker("Doctor", selection: $n.doctorId) {
                    Text("Sin asignar").tag(UUID?.none)
                    ForEach(agenda.doctores.filter { $0.activo || $0.id == n.doctorId }) { d in Text(d.nombre).tag(UUID?.some(d.id)) }
                }
            } else if let d = n.doctorId.flatMap(agenda.doctor) {
                LabeledContent("Doctor") {
                    HStack(spacing: 6) { Circle().fill(d.colorUI).frame(width: 8, height: 8); Text(d.nombre) }
                }
            }
            if editable {
                DatePicker("Fecha", selection: $n.fecha, in: ...Date().addingTimeInterval(3600))
            } else {
                LabeledContent("Fecha", value: n.fecha.formatted(.dateTime.day().month(.wide).year().hour().minute()))
            }
            if let f = n.firmadaEn {
                LabeledContent("Firmada") {
                    Text([store.nombreAutor(n.autorId), f.formatted(.dateTime.day().month(.abbreviated).hour().minute())]
                        .compactMap { $0 }.joined(separator: " · "))
                }
            }
        }
    }

    @ViewBuilder
    private var formulario: some View {
        Section("Signos vitales (opcional)") {
            HStack {
                TextField("Presión (120/80)", text: texto(\.presionArterial)).keyboardType(.numbersAndPunctuation)
                Divider()
                TextField("FC (lpm)", value: $n.frecuenciaCardiaca, format: .number).keyboardType(.numberPad)
            }
            HStack {
                TextField("Temp. (°C)", value: $n.temperatura, format: .number).keyboardType(.decimalPad)
                Divider()
                TextField("Peso (kg)", value: $n.pesoKg, format: .number).keyboardType(.decimalPad)
            }
        }
        Section("Qué refiere el paciente") { TextField("Motivo", text: texto(\.motivo), axis: .vertical) }
        Section("Exploración") { TextField("Hallazgos", text: texto(\.exploracion), axis: .vertical) }
        Section("Diagnóstico") { TextField("Diagnóstico", text: texto(\.diagnostico), axis: .vertical) }
        Section("Tratamiento realizado") { TextField("Lo que se hizo hoy", text: texto(\.tratamiento), axis: .vertical).lineLimit(2...8) }
        Section("Indicaciones") { TextField("Medicamentos, cuidados, próxima cita", text: texto(\.indicaciones), axis: .vertical) }
        if !esNueva {
            Section { Button("Borrar borrador", role: .destructive) { confirmarBorrar = true } }
        }
    }

    @ViewBuilder
    private var lectura: some View {
        let vitales = [n.presionArterial.map { "PA \($0)" }, n.frecuenciaCardiaca.map { "FC \($0)" },
                       n.temperatura.map { "\($0.formatted()) °C" }, n.pesoKg.map { "\($0.formatted()) kg" }].compactMap { $0 }
        if !vitales.isEmpty { Section("Signos vitales") { Text(vitales.joined(separator: " · ")) } }
        bloque("Qué refiere el paciente", n.motivo)
        bloque("Exploración", n.exploracion)
        bloque("Diagnóstico", n.diagnostico)
        bloque("Tratamiento realizado", n.tratamiento)
        bloque("Indicaciones", n.indicaciones)

        if n.firmada {
            Section {
                ForEach(store.aclaraciones[n.id] ?? []) { a in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.texto)
                        Text([store.nombreAutor(a.autorId), a.creadoEn.formatted(.dateTime.day().month(.abbreviated).hour().minute())]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if sesion.puedeEditarExpediente { HStack(alignment: .bottom) {
                    TextField("Agregar aclaración", text: $aclaracion, axis: .vertical)
                    Button("Agregar", systemImage: "arrow.up.circle.fill") {
                        let t = aclaracion.trimmingCharacters(in: .whitespacesAndNewlines)
                        Task { if await store.agregarAclaracion(a: n, texto: t) { aclaracion = "" } }
                    }
                    .labelStyle(.iconOnly).font(.title2)
                    .disabled(aclaracion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } }
            } header: {
                Text("Aclaraciones")
            } footer: {
                Text("La nota firmada no cambia. Las aclaraciones quedan con tu nombre y la fecha.")
            }
        }
    }

    @ViewBuilder
    private func bloque(_ titulo: String, _ texto: String?) -> some View {
        if let t = texto, !t.isEmpty { Section(titulo) { Text(t) } }
    }

    private func texto(_ k: WritableKeyPath<NotaEvolucion, String?>) -> Binding<String> {
        Binding(get: { n[keyPath: k] ?? "" }, set: { n[keyPath: k] = $0.isEmpty ? nil : $0 })
    }

    private func guardar(firmar: Bool) {
        guardando = true
        Task {
            if let g = await store.guardarNota(n, firmar: firmar) {
                n = g
                dismiss()
            }
            guardando = false
        }
    }
}

/// Abre la nota ligada a una cita (o una nueva si aún no existe).
struct NotaDeCitaView: View {
    @State private var store: ExpedienteStore
    @State private var listo = false
    let cita: Cita

    init(paciente: Paciente, cita: Cita) {
        _store = State(initialValue: ExpedienteStore(paciente: paciente))
        self.cita = cita
    }

    var body: some View {
        Group {
            if listo {
                let existente = store.notas.first { $0.citaId == cita.id }
                NotaView(store: store, nota: existente ?? NotaEvolucion(
                    clinicaId: store.paciente.clinicaId, pacienteId: store.paciente.id,
                    citaId: cita.id, doctorId: cita.doctorId, fecha: min(cita.inicio, Date())))
            } else {
                ProgressView().task { await store.cargar(); listo = true }
            }
        }
    }
}
