import SwiftUI
import Supabase

/// Administración básica: doctores (con su color) y usuarios con rol.
struct AdministracionView: View {
    @Environment(SesionStore.self) private var sesion
    @State private var doctores: [Doctor] = []
    @State private var perfiles: [Perfil] = []
    @State private var editandoDoctor: Doctor?
    @State private var nuevoUsuario = false
    @State private var cambiandoPin: Perfil?
    @State private var error: String?

    @State private var direccion = ""
    @State private var telefonoClinica = ""
    @State private var ubicacion = ""
    @State private var guardandoClinica = false

    private var clinicaCambio: Bool {
        let c = sesion.clinica
        return direccion != (c?.direccion ?? "") || telefonoClinica != (c?.telefono ?? "") || ubicacion != (c?.ubicacionUrl ?? "")
    }

    var body: some View {
        List {
            Section {
                TextField("Dirección (ej. Av. Juárez 123, Col. Centro)", text: $direccion, axis: .vertical)
                TextField("Teléfono de la clínica", text: $telefonoClinica).keyboardType(.phonePad)
                TextField("Link de Google Maps (https://…)", text: $ubicacion)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if clinicaCambio {
                    Button(guardandoClinica ? "Guardando…" : "Guardar datos de la clínica", systemImage: "checkmark") {
                        Task { await guardarClinica() }
                    }
                    .disabled(guardandoClinica || !(ubicacion.isEmpty || ubicacion.hasPrefix("https://")))
                }
            } header: {
                Text(sesion.clinica?.nombre ?? "Clínica")
            } footer: {
                Text("Van en los recordatorios de cita que se mandan por WhatsApp.")
            }

            Section {
                ForEach(doctores) { d in
                    Button { editandoDoctor = d } label: {
                        HStack {
                            Circle().fill(d.colorUI).frame(width: 14, height: 14)
                            VStack(alignment: .leading) {
                                Text(d.nombre)
                                if let e = d.especialidad, !e.isEmpty { Text(e).font(.caption).foregroundStyle(.secondary) }
                            }
                            Spacer()
                            if !d.activo { Text("Inactivo").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .tint(.primary)
                }
                Button("Agregar doctor", systemImage: "plus") {
                    guard let c = sesion.perfil?.clinicaId else { return }
                    let usados = Set(doctores.map(\.color))
                    let color = PaletaDoctores.colores.first { !usados.contains($0.hex) }?.hex ?? "#039BE5"
                    editandoDoctor = Doctor(clinicaId: c, nombre: "", color: color)
                }
            } header: {
                Text("Doctores")
            } footer: {
                Text("El color de cada doctor es el que se usa en la Agenda.")
            }

            Section("Usuarios") {
                ForEach(perfiles) { p in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(p.nombre)
                            Text("@\(p.usuario) · \(p.rol.nombre)\(p.doctorId.flatMap { id in doctores.first { $0.id == id }?.nombre }.map { " · \($0)" } ?? "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !p.activo { Text("Inactivo").font(.caption).foregroundStyle(.red) }
                    }
                    .swipeActions {
                        Button("PIN", systemImage: "key") { cambiandoPin = p }.tint(.orange)
                        if p.id != sesion.perfil?.id {
                            Button(p.activo ? "Desactivar" : "Activar") { Task { await alternarActivo(p) } }
                                .tint(p.activo ? .red : .green)
                        }
                    }
                }
                Button("Agregar usuario", systemImage: "person.badge.plus") { nuevoUsuario = true }
            }
        }
        .navigationTitle("Administración")
        .task {
            direccion = sesion.clinica?.direccion ?? ""
            telefonoClinica = sesion.clinica?.telefono ?? ""
            ubicacion = sesion.clinica?.ubicacionUrl ?? ""
            await cargar()
        }
        .refreshable { await cargar() }
        .sheet(item: $editandoDoctor) { d in
            DoctorFormView(doctor: d, nuevo: !doctores.contains { $0.id == d.id }) { await cargar() }
        }
        .sheet(isPresented: $nuevoUsuario) {
            UsuarioFormView(doctores: doctores) { await cargar() }
        }
        .sheet(item: $cambiandoPin) { p in CambiarPinView(perfil: p) }
        .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private func guardarClinica() async {
        guard var c = sesion.clinica else { return }
        guardandoClinica = true
        defer { guardandoClinica = false }
        func limpio(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        c.direccion = limpio(direccion); c.telefono = limpio(telefonoClinica); c.ubicacionUrl = limpio(ubicacion)
        #if DEBUG
        if ModoDemo.activo { sesion.clinica = c; return }
        #endif
        struct Cambio: Encodable { let direccion: String?; let telefono: String?; let ubicacion_url: String? }
        do {
            try await supabase.from("clinicas").update(Cambio(direccion: c.direccion, telefono: c.telefono, ubicacion_url: c.ubicacionUrl))
                .eq("id", value: c.id).execute()
            sesion.clinica = c
        } catch {
            self.error = "No se pudo guardar: \(error.localizedDescription)"
        }
    }

    private func cargar() async {
        do {
            doctores = try await supabase.from("doctores").select().order("nombre").execute().value
            perfiles = try await supabase.from("perfiles").select().order("nombre").execute().value
        } catch { self.error = error.localizedDescription }
    }

    private func alternarActivo(_ p: Perfil) async {
        do {
            try await supabase.from("perfiles").update(["activo": !p.activo]).eq("id", value: p.id).execute()
            await cargar()
        } catch { self.error = error.localizedDescription }
    }
}

struct DoctorFormView: View {
    @Environment(\.dismiss) private var dismiss
    @State var doctor: Doctor
    let nuevo: Bool
    var alGuardar: () async -> Void
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre (ej. Dra. Ana López)", text: $doctor.nombre)
                TextField("Especialidad", text: Binding(get: { doctor.especialidad ?? "" },
                                                        set: { doctor.especialidad = $0.isEmpty ? nil : $0 }))
                Section("Color en la agenda") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 14) {
                        ForEach(PaletaDoctores.colores, id: \.hex) { c in
                            Circle().fill(Color(hex: c.hex)).frame(width: 34, height: 34)
                                .overlay {
                                    if doctor.color.uppercased() == c.hex {
                                        Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white)
                                    }
                                }
                                .onTapGesture { doctor.color = c.hex }
                                .accessibilityLabel(c.nombre)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Toggle("Activo", isOn: $doctor.activo)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(nuevo ? "Nuevo doctor" : "Editar doctor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { Task { await guardar() } }
                        .disabled(doctor.nombre.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func guardar() async {
        do {
            if nuevo {
                try await supabase.from("doctores").insert(doctor).execute()
            } else {
                try await supabase.from("doctores").update(doctor).eq("id", value: doctor.id).execute()
            }
            await alGuardar()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}

struct UsuarioFormView: View {
    @Environment(\.dismiss) private var dismiss
    let doctores: [Doctor]
    var alGuardar: () async -> Void
    @State private var nombre = ""
    @State private var usuario = ""
    @State private var rol: Rol = .recepcion
    @State private var doctorId: UUID?
    @State private var pin = ""
    @State private var error: String?
    @State private var guardando = false

    private var valido: Bool {
        !nombre.trimmingCharacters(in: .whitespaces).isEmpty
        && usuario.range(of: "^[a-z0-9._-]{3,30}$", options: .regularExpression) != nil
        && SesionStore.pinValido(pin) && (rol != .doctor || doctorId != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nombre completo", text: $nombre)
                TextField("Usuario (sin espacios)", text: $usuario)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .onChange(of: usuario) { _, v in usuario = v.lowercased() }
                Picker("Rol", selection: $rol) {
                    ForEach(Rol.allCases.filter { $0 != .asistente }) { r in Text(r.nombre).tag(r) }
                }
                if rol == .doctor {
                    Picker("Doctor en la agenda", selection: $doctorId) {
                        Text("Elegir").tag(UUID?.none)
                        ForEach(doctores.filter(\.activo)) { d in Text(d.nombre).tag(UUID?.some(d.id)) }
                    }
                }
                Section {
                    SecureField("PIN de 4 dígitos", text: $pin).keyboardType(.numberPad)
                        .onChange(of: pin) { _, v in pin = String(v.filter(\.isNumber).prefix(4)) }
                } footer: {
                    Text("Compártelo en persona. La persona entra con su usuario y este PIN.")
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Nuevo usuario")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crear", systemImage: "checkmark") { Task { await crear() } }
                        .disabled(!valido || guardando)
                }
            }
        }
    }

    private func crear() async {
        guardando = true
        defer { guardando = false }
        struct Cuerpo: Encodable {
            let accion = "crear"; let nombre: String; let usuario: String; let rol: String; let pin: String; let doctor_id: UUID?
        }
        do {
            let r: RespuestaFuncion = try await supabase.functions.invoke("usuarios", options: FunctionInvokeOptions(
                body: Cuerpo(nombre: nombre, usuario: usuario, rol: rol.rawValue, pin: pin, doctor_id: rol == .doctor ? doctorId : nil)))
            if let e = r.error { error = e; return }
            await alGuardar()
            dismiss()
        } catch { self.error = SesionStore.mensaje(de: error) }
    }
}

struct CambiarPinView: View {
    @Environment(\.dismiss) private var dismiss
    let perfil: Perfil
    @State private var pin = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Nuevo PIN de 4 dígitos", text: $pin).keyboardType(.numberPad)
                        .onChange(of: pin) { _, v in pin = String(v.filter(\.isNumber).prefix(4)) }
                } header: { Text("Usuario @\(perfil.usuario)") }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Cambiar PIN")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") {
                        Task {
                            do {
                                let r: RespuestaFuncion = try await supabase.functions.invoke("usuarios", options: FunctionInvokeOptions(
                                    body: ["accion": "cambiar_pin", "id": perfil.id.uuidString, "pin": pin]))
                                if let e = r.error { error = e } else { dismiss() }
                            } catch { self.error = SesionStore.mensaje(de: error) }
                        }
                    }
                    .disabled(!SesionStore.pinValido(pin))
                }
            }
        }
        .presentationDetents([.medium])
    }
}
