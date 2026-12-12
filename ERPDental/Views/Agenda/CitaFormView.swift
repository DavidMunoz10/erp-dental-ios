import SwiftUI

/// Formulario de cita al estilo Google Calendar.
struct CitaFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionStore.self) private var sesion
    @Environment(CobrosStore.self) private var cobros
    let borrador: BorradorCita
    let store: AgendaStore

    @State private var cita: Cita
    @State private var guardando = false
    @State private var confirmarBorrar = false
    @State private var eligiendoPaciente = false
    @State private var escribiendoNota = false

    init(borrador: BorradorCita, store: AgendaStore) {
        self.borrador = borrador
        self.store = store
        _cita = State(initialValue: borrador.cita)
    }

    private var editable: Bool { borrador.nueva ? sesion.puedeCrearCitas : sesion.puedeEditar(borrador.cita) }
    private var duracionMin: Int { Int(cita.duracion / 60) }

    private var doctoresElegibles: [Doctor] {
        let activos = store.doctores.filter { $0.activo || $0.id == cita.doctorId }
        if sesion.rol == .doctor { return activos.filter { $0.id == sesion.perfil?.doctorId } }
        return activos
    }

    var body: some View {
        NavigationStack {
            Form {
                if let alerta = store.alerta(de: cita) {
                    Section {
                        AlertaMedicaBanner(texto: alerta, conFondo: false).filaAlerta()
                    }
                }
                if sesion.puedeVer(.presupuestos), let pid = cita.pacienteId, cobros.saldo(paciente: pid) > 0 {
                    Section {
                        let hoy = cobros.porCobrarHoy(paciente: pid)
                        VStack(alignment: .leading, spacing: 2) {
                            Label(hoy > 0 ? "Hoy toca cobrarle \(Dinero.texto(hoy))" : "Tiene saldo pendiente",
                                  systemImage: "dollarsign.circle.fill")
                                .font(.subheadline.weight(.semibold))
                            Text("Saldo total: \(Dinero.texto(cobros.saldo(paciente: pid)))").font(.caption)
                        }
                        .foregroundStyle(hoy > 0 ? .red : .orange)
                    }
                }
                Section {
                    TextField("Agregar título (opcional)", text: Binding(
                        get: { cita.titulo ?? "" }, set: { cita.titulo = $0.isEmpty ? nil : $0 }))
                        .font(.title3)
                }

                Section {
                    Picker(selection: $cita.tipo) {
                        Text("Sin tipo").tag(TipoCita?.none)
                        ForEach(TipoCita.allCases) { t in Label(t.nombre, systemImage: t.icono).tag(TipoCita?.some(t)) }
                    } label: {
                        Label("Tipo", systemImage: "tag")
                    }
                    Button { eligiendoPaciente = true } label: {
                        HStack {
                            Label("Paciente", systemImage: "person")
                            Spacer()
                            Text(store.paciente(cita.pacienteId)?.nombreCompleto ?? "Elegir")
                                .foregroundStyle(cita.pacienteId == nil ? .secondary : .primary)
                        }
                    }
                    .tint(.primary)

                    Picker(selection: $cita.doctorId) {
                        ForEach(doctoresElegibles) { d in
                            Label { Text(d.nombre) } icon: { Image(systemName: "circle.fill").foregroundStyle(d.colorUI) }
                                .tag(d.id)
                        }
                    } label: {
                        Label("Doctor", systemImage: "stethoscope")
                    }
                    .pickerStyle(.navigationLink)
                }

                Section {
                    DatePicker(selection: Binding(
                        get: { cita.inicio },
                        set: { nuevo in
                            let dur = cita.duracion
                            cita.inicio = nuevo
                            cita.fin = nuevo.addingTimeInterval(dur)
                        }), displayedComponents: [.date, .hourAndMinute]) {
                        Label("Inicio", systemImage: "clock")
                    }
                    DatePicker(selection: $cita.fin, in: cita.inicio.sumando(.minute, 5)..., displayedComponents: [.date, .hourAndMinute]) {
                        Label("Fin", systemImage: "clock.badge.checkmark")
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                                Button(m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60)")) {
                                    cita.fin = cita.inicio.sumando(.minute, m)
                                }
                                .buttonStyle(.bordered)
                                .tint(duracionMin == m ? .accentColor : .secondary)
                            }
                        }
                    }
                } footer: {
                    if let c = ConfigActual.valor, c.fueraDeHorario(inicio: cita.inicio, fin: cita.fin) {
                        Label(c.horario(de: cita.inicio) == nil ? "La clínica no abre este día." : "Fuera del horario de la clínica.",
                              systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    Picker(selection: $cita.estado) {
                        ForEach(EstadoCita.allCases) { e in Label(e.nombre, systemImage: e.icono).tag(e) }
                    } label: {
                        Label("Estado", systemImage: "flag")
                    }
                    TextField("Notas", text: Binding(get: { cita.notas ?? "" }, set: { cita.notas = $0.isEmpty ? nil : $0 }),
                              axis: .vertical)
                        .lineLimit(3...8)
                }

                if !borrador.nueva && sesion.puedeBorrarCitas {
                    Section {
                        Button("Eliminar cita", role: .destructive) { confirmarBorrar = true }
                    }
                }
            }
            .disabled(!editable)
            .safeAreaInset(edge: .bottom) {
                if !borrador.nueva, sesion.puedeEditarExpediente, store.paciente(borrador.cita.pacienteId) != nil {
                    Button { escribiendoNota = true } label: {
                        Label("Nota de evolución", systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glass)
                    .padding(.horizontal).padding(.bottom, 8)
                }
            }
            .sheet(isPresented: $escribiendoNota) {
                if let p = store.paciente(borrador.cita.pacienteId) { NotaDeCitaView(paciente: p, cita: borrador.cita) }
            }
            .navigationTitle(borrador.nueva ? "Nueva cita" : (editable ? "Editar cita" : "Cita"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(editable ? "Cancelar" : "Cerrar", systemImage: "xmark") { dismiss() }
                }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Guardar", systemImage: "checkmark") {
                            guardando = true
                            Task {
                                if await store.guardar(cita, nueva: borrador.nueva) { dismiss() }
                                guardando = false
                            }
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(guardando || cita.fin <= cita.inicio)
                    }
                }
            }
            .confirmationDialog("¿Eliminar esta cita?", isPresented: $confirmarBorrar, titleVisibility: .visible) {
                Button("Eliminar", role: .destructive) {
                    Task { if await store.borrar(borrador.cita) { dismiss() } }
                }
            }
            .sheet(isPresented: $eligiendoPaciente) {
                SelectorPacienteView(store: store, clinicaId: cita.clinicaId, seleccion: $cita.pacienteId)
            }
        }
        .presentationDetents([.large])
    }
}

struct SelectorPacienteView: View {
    @Environment(\.dismiss) private var dismiss
    let store: AgendaStore
    let clinicaId: UUID
    @Binding var seleccion: UUID?
    @State private var busqueda = ""
    @State private var creando = false

    private var filtrados: [Paciente] {
        let q = busqueda.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return store.pacientes }
        return store.pacientes.filter {
            $0.nombreCompleto.localizedCaseInsensitiveContains(q) || (!q.filter(\.isNumber).isEmpty && ($0.telefono ?? "").filter(\.isNumber).contains(q.filter(\.isNumber)))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Button { creando = true } label: {
                    Label(busqueda.isEmpty ? "Nuevo paciente" : "Crear «\(busqueda)»", systemImage: "person.badge.plus")
                }
                if seleccion != nil {
                    Button("Quitar paciente", role: .destructive) { seleccion = nil; dismiss() }
                }
                ForEach(filtrados) { p in
                    Button {
                        seleccion = p.id
                        dismiss()
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(p.nombreCompleto)
                                if let t = Telefono.mostrar(p.telefono) { Text(t).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if seleccion == p.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                    }
                    .tint(.primary)
                }
            }
            .searchable(text: $busqueda, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar por nombre o teléfono")
            .navigationTitle("Paciente")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
            }
            .sheet(isPresented: $creando) {
                NuevoPacienteView(store: store, clinicaId: clinicaId, nombreInicial: busqueda) { p in
                    seleccion = p.id
                    dismiss()
                }
            }
        }
    }
}

struct NuevoPacienteView: View {
    @Environment(\.dismiss) private var dismiss
    let store: AgendaStore
    let clinicaId: UUID
    var nombreInicial: String
    var alCrear: (Paciente) -> Void

    @State private var nombre = ""
    @State private var apellidos = ""
    @State private var telefono: String?
    @State private var guardando = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre", text: $nombre)
                TextField("Apellidos", text: $apellidos)
                CampoTelefono("Teléfono", valor: $telefono)
            }
            .navigationTitle("Nuevo paciente")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { if nombre.isEmpty { nombre = nombreInicial } }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") {
                        guardando = true
                        Task {
                            let p = Paciente(clinicaId: clinicaId, nombre: nombre.trimmingCharacters(in: .whitespaces),
                                             apellidos: apellidos.isEmpty ? nil : apellidos,
                                             telefono: telefono)
                            if let creado = await store.crearPaciente(p) {
                                dismiss()
                                alCrear(creado)
                            }
                            guardando = false
                        }
                    }
                    .disabled(nombre.trimmingCharacters(in: .whitespaces).isEmpty || guardando)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
