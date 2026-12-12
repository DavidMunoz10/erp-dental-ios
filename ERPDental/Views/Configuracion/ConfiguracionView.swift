import SwiftUI

/// Configuración: lo que cada clínica ajusta a su forma de trabajar, más la cuenta propia y soporte.
struct ConfiguracionView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(SesionStore.self) private var sesion
    @Environment(\.openURL) private var openURL
    @State private var cambiandoPIN = false
    @State private var confirmarSalir = false

    private var puedeEditar: Bool { sesion.rol == .admin || sesion.rol == .doctor }
    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] as? String ?? "1.0") (\(i?["CFBundleVersion"] as? String ?? "1"))"
    }

    var body: some View {
        List {
            if let c = store.config {
                Section {
                    NavigationLink { HorarioView() } label: {
                        LabeledContent { Text(resumenHorario(c)).lineLimit(1) } label: { Label("Horario de la clínica", systemImage: "clock") }
                    }
                    NavigationLink { DuracionesView() } label: {
                        Label("Duración de las citas", systemImage: "timer")
                    }
                    NavigationLink { MensajesView() } label: {
                        LabeledContent { Text(c.mensajes.isEmpty ? "Originales" : "\(c.mensajes.count) personalizados") } label: {
                            Label("Mensajes de WhatsApp", systemImage: "message")
                        }
                    }
                } header: {
                    Text("Clínica")
                } footer: {
                    Text(puedeEditar ? "Aplica para todos los usuarios de la clínica." : "Solo los doctores pueden cambiar estos ajustes.")
                }
            }

            Section("Mi cuenta") {
                if let p = sesion.perfil {
                    LabeledContent("Nombre", value: p.nombre)
                    LabeledContent("Usuario", value: "@\(p.usuario)")
                    LabeledContent("Rol", value: p.rol.nombre)
                }
                Button("Cambiar mi PIN", systemImage: "lock.rotation") { cambiandoPIN = true }
                Button("Cerrar sesión", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmarSalir = true }
            }

            Section {
                LabeledContent("Versión", value: version)
                if let tel = store.config?.soporteTelefono, !tel.isEmpty {
                    Button("Reportar un problema por WhatsApp", systemImage: "questionmark.bubble") {
                        let m = "Hola, soy \(sesion.perfil?.nombre ?? "") de \(sesion.clinica?.nombre ?? "la clínica"). Tengo un problema con la app (versión \(version)): "
                        if let u = CuestionarioEnlace.whatsApp(telefono: tel, mensaje: m) { openURL(u) }
                    }
                }
                if sesion.rol == .admin { TelefonoSoporteFila() }
            } header: {
                Text("Soporte")
            } footer: {
                if sesion.rol == .admin { Text("El teléfono de soporte es a donde le llegan los reportes de problemas.") }
            }
        }
        .tint(.marino)
        .navigationTitle("Configuración")
        .task { if store.config == nil { await store.cargar(clinica: sesion.clinica?.id) } }
        .sheet(isPresented: $cambiandoPIN) { CambiarPINView() }
        .confirmationDialog("¿Cerrar sesión?", isPresented: $confirmarSalir, titleVisibility: .visible) {
            Button("Cerrar sesión", role: .destructive) { Task { await sesion.salir() } }
        }
        .alert("Configuración", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.error ?? "") }
    }

    private func resumenHorario(_ c: ConfigClinica) -> String {
        let abiertos = (1...7).filter { c.horario["\($0)"] != nil }.count
        return abiertos == 0 ? "Sin horario" : "\(abiertos) días"
    }
}

private struct TelefonoSoporteFila: View {
    @Environment(ConfigStore.self) private var store
    @State private var tel = ""
    var body: some View {
        HStack {
            TextField("Teléfono de soporte", text: $tel).keyboardType(.phonePad)
            if tel != (store.config?.soporteTelefono ?? "") {
                Button("Guardar") {
                    guard var c = store.config else { return }
                    c.soporteTelefono = tel
                    Task { _ = await store.guardar(c) }
                }
            }
        }
        .onAppear { tel = store.config?.soporteTelefono ?? "" }
    }
}

// MARK: - Horario

struct HorarioView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(SesionStore.self) private var sesion
    @State private var horario: [String: HorarioDia] = [:]
    private var puedeEditar: Bool { sesion.rol == .admin || sesion.rol == .doctor }
    /// Lunes primero, domingo al final.
    private let orden = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        Form {
            Section {
                ForEach(orden, id: \.self) { d in
                    let clave = "\(d)"
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(nombre(d), isOn: Binding(
                            get: { horario[clave] != nil },
                            set: { horario[clave] = $0 ? (horario[clave] ?? HorarioDia()) : nil }))
                        if horario[clave] != nil {
                            HStack {
                                DatePicker("Abre", selection: hora(clave, \.abre), displayedComponents: .hourAndMinute).labelsHidden()
                                Text("a").foregroundStyle(.secondary)
                                DatePicker("Cierra", selection: hora(clave, \.cierra), displayedComponents: .hourAndMinute).labelsHidden()
                            }
                        }
                    }
                    .disabled(!puedeEditar)
                }
            } footer: {
                Text("En la Agenda las horas en que la clínica está cerrada se ven sombreadas, y la app avisa si alguien agenda fuera del horario.")
            }
        }
        .tint(.marino)
        .navigationTitle("Horario")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { horario = store.config?.horario ?? ConfigClinica.horarioInicial }
        .onDisappear {
            guard puedeEditar, var c = store.config, c.horario != horario else { return }
            c.horario = horario
            Task { _ = await store.guardar(c) }
        }
    }

    private func nombre(_ d: Int) -> String {
        Calendar.clinica.weekdaySymbols[d - 1].capitalized(with: Locale(identifier: "es_MX"))
    }

    private func hora(_ clave: String, _ campo: WritableKeyPath<HorarioDia, String>) -> Binding<Date> {
        Binding(
            get: {
                let h = HorarioDia.horas(horario[clave]?[keyPath: campo] ?? "09:00")
                return Calendar.clinica.date(bySettingHour: Int(h), minute: Int((h - floor(h)) * 60), second: 0, of: Date()) ?? Date()
            },
            set: { d in
                let c = Calendar.clinica.dateComponents([.hour, .minute], from: d)
                horario[clave]?[keyPath: campo] = String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
            })
    }
}

// MARK: - Duraciones

struct DuracionesView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(SesionStore.self) private var sesion
    @State private var duraciones: [String: Int] = [:]
    private var puedeEditar: Bool { sesion.rol == .admin || sesion.rol == .doctor }

    var body: some View {
        Form {
            Section {
                ForEach(TipoCita.allCases) { t in
                    let m = duraciones[t.rawValue] ?? t.duracionInicial
                    Stepper(value: Binding(get: { m }, set: { duraciones[t.rawValue] = $0 }), in: 15...480, step: 15) {
                        LabeledContent {
                            Text(m < 60 ? "\(m) min" : (m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"))
                                .monospacedDigit().foregroundStyle(Color.marino)
                        } label: {
                            Label(t.nombre, systemImage: t.icono)
                        }
                    }
                    .disabled(!puedeEditar)
                }
            } footer: {
                Text("Al crear una cita, la hora de fin se llena con esta duración. Se puede cambiar en cada cita.")
            }
        }
        .navigationTitle("Duración de las citas")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { duraciones = store.config?.duraciones ?? [:] }
        .onDisappear {
            guard puedeEditar, var c = store.config, c.duraciones != duraciones else { return }
            c.duraciones = duraciones
            Task { _ = await store.guardar(c) }
        }
    }
}

// MARK: - Mensajes

struct MensajesView: View {
    @Environment(ConfigStore.self) private var store
    var body: some View {
        List {
            ForEach(["Citas", "Cobros", "CRM", "Laboratorio"], id: \.self) { g in
                Section(g) {
                    ForEach(Plantilla.allCases.filter { $0.grupo == g }) { p in
                        NavigationLink { EditarMensajeView(plantilla: p) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(p.nombre)
                                    if store.config?.mensajes[p.rawValue] != nil {
                                        Text("Personalizado").font(.caption2.weight(.semibold)).foregroundStyle(Color.marino)
                                    }
                                }
                                Text(p.texto).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Mensajes de WhatsApp")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct EditarMensajeView: View {
    @Environment(ConfigStore.self) private var store
    @Environment(SesionStore.self) private var sesion
    @Environment(\.dismiss) private var dismiss
    let plantilla: Plantilla
    @State private var texto = ""
    private var puedeEditar: Bool { sesion.rol == .admin || sesion.rol == .doctor }
    private var cambiado: Bool { texto != plantilla.texto }

    var body: some View {
        Form {
            Section {
                TextField("Mensaje", text: $texto, axis: .vertical).lineLimit(5...14).disabled(!puedeEditar)
            } footer: {
                Text("Toca un campo para agregarlo. Se reemplaza por el dato real al mandar el mensaje.")
            }
            if puedeEditar {
                Section("Campos") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(plantilla.campos, id: \.0) { k, nombre in
                                Button { texto += "{\(k)}" } label: {
                                    VStack(spacing: 1) {
                                        Text("{\(k)}").font(.caption.monospaced().weight(.semibold))
                                        Text(nombre).font(.caption2).foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Color.marino.opacity(0.08), in: .rect(cornerRadius: 8))
                                }
                                .buttonStyle(.plain).foregroundStyle(Color.marino)
                            }
                        }
                    }
                }
            }
            Section("Así se verá") {
                Text(plantilla.llenar(plantilla.ejemplo, texto: texto)).font(.subheadline)
            }
            if puedeEditar, store.config?.mensajes[plantilla.rawValue] != nil {
                Section {
                    Button("Volver al texto original", systemImage: "arrow.uturn.backward") {
                        guard var c = store.config else { return }
                        c.mensajes[plantilla.rawValue] = nil
                        Task { if await store.guardar(c) { texto = plantilla.porDefecto } }
                    }
                }
            }
        }
        .tint(.marino)
        .navigationTitle(plantilla.nombre)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if puedeEditar, cambiado {
                Button("Guardar") {
                    guard var c = store.config else { return }
                    let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
                    c.mensajes[plantilla.rawValue] = (t.isEmpty || t == plantilla.porDefecto) ? nil : t
                    Task { if await store.guardar(c) { dismiss() } }
                }
            }
        }
        .onAppear { texto = plantilla.texto }
    }
}

// MARK: - PIN

struct CambiarPINView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionStore.self) private var sesion
    @State private var actual = ""
    @State private var nuevo = ""
    @State private var confirmar = ""
    @State private var error: String?
    @State private var guardando = false
    @State private var listo = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("PIN actual", text: $actual).keyboardType(.numberPad)
                }
                Section {
                    SecureField("PIN nuevo (4 números)", text: $nuevo).keyboardType(.numberPad)
                    SecureField("Repite el PIN nuevo", text: $confirmar).keyboardType(.numberPad)
                } footer: {
                    if let error { Text(error).foregroundStyle(.red) }
                    else if !confirmar.isEmpty, confirmar != nuevo { Text("Los PIN no coinciden.").foregroundStyle(.red) }
                }
            }
            .navigationTitle("Cambiar mi PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") {
                        guardando = true; error = nil
                        Task {
                            error = await sesion.cambiarPIN(actual: actual, nuevo: nuevo)
                            guardando = false
                            if error == nil { listo = true }
                        }
                    }
                    .disabled(actual.count != 4 || !SesionStore.pinValido(nuevo) || nuevo != confirmar || guardando)
                }
            }
            .alert("PIN cambiado", isPresented: $listo) { Button("OK") { dismiss() } } message: {
                Text("La próxima vez entra con tu PIN nuevo.")
            }
        }
    }
}
