import SwiftUI

/// Alta y edición de la ficha del paciente (datos personales).
struct PacienteFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AgendaStore.self) private var store
    @Environment(SesionStore.self) private var sesion

    let esNuevo: Bool
    @State private var p: Paciente
    @State private var tieneEnfermedad: Bool
    @State private var tieneNacimiento: Bool
    @State private var guardando = false
    @State private var confirmarArchivar = false

    init(paciente: Paciente?) {
        esNuevo = paciente == nil
        let base = paciente ?? Paciente(clinicaId: UUID(), nombre: "")
        _p = State(initialValue: base)
        _tieneEnfermedad = State(initialValue: base.doctorCabeceraId != nil)
        _tieneNacimiento = State(initialValue: base.nacimiento != nil)
    }

    private var rfcValido: Bool {
        guard let r = p.rfc, !r.isEmpty else { return true }
        return r.range(of: "^[A-ZÑ&]{3,4}[0-9]{6}[A-Z0-9]{3}$", options: .regularExpression) != nil
    }
    private var cpValido: Bool {
        guard let cp = p.codigoPostalFiscal, !cp.isEmpty else { return true }
        return cp.range(of: "^[0-9]{5}$", options: .regularExpression) != nil
    }
    private var puedeGuardar: Bool {
        !p.nombre.trimmingCharacters(in: .whitespaces).isEmpty && rfcValido && cpValido && !guardando
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $p.nombre).textContentType(.givenName)
                    TextField("Apellidos", text: texto(\.apellidos)).textContentType(.familyName)
                    Toggle("Fecha de nacimiento", isOn: $tieneNacimiento)
                    if tieneNacimiento {
                        DatePicker("Nació el", selection: Binding(
                            get: { p.nacimiento ?? Calendar.current.date(byAdding: .year, value: -30, to: Date())! },
                            set: { p.nacimiento = $0 }), in: ...Date(), displayedComponents: .date)
                    }
                    Picker("Sexo", selection: $p.sexo) {
                        Text("Sin especificar").tag(Sexo?.none)
                        ForEach(Sexo.allCases) { Text($0.nombre).tag(Sexo?.some($0)) }
                    }
                }

                Section {
                    CampoTelefono("Teléfono / WhatsApp", valor: $p.telefono)
                    TextField("Correo", text: texto(\.correo)).keyboardType(.emailAddress)
                        .textContentType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                }

                Section {
                    TextField("Ej. Alérgico a la penicilina", text: texto(\.alertaMedica), axis: .vertical)
                        .foregroundStyle(.red)
                } header: {
                    Label("Alerta médica", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                } footer: {
                    Text("La ve todo el equipo, también en la cita. Déjala vacía si no aplica.")
                }

                Section {
                    Toggle("Tiene una enfermedad en seguimiento", isOn: $tieneEnfermedad.animation())
                        .onChange(of: tieneEnfermedad) { _, activa in
                            // Si lo llena un doctor, sale él por defecto; puede elegir a cualquier otro.
                            if activa, p.doctorCabeceraId == nil, sesion.rol == .doctor {
                                p.doctorCabeceraId = sesion.perfil?.doctorId
                            }
                        }
                    if tieneEnfermedad {
                        Picker("Doctor de cabecera", selection: $p.doctorCabeceraId) {
                            Text("Elegir").tag(UUID?.none)
                            ForEach(store.doctores.filter { $0.activo || $0.id == p.doctorCabeceraId }) { d in
                                Text(d.nombre).tag(UUID?.some(d.id))
                            }
                        }
                    }
                }

                Section("Contacto de emergencia") {
                    TextField("Nombre", text: texto(\.contactoEmergenciaNombre))
                    CampoTelefono("Teléfono", valor: $p.contactoEmergenciaTelefono)
                }

                Section {
                    Picker("Cómo nos conoció", selection: $p.comoNosConocio) {
                        Text("Sin especificar").tag(ComoNosConocio?.none)
                        ForEach(ComoNosConocio.allCases) { Text($0.nombre).tag(ComoNosConocio?.some($0)) }
                    }
                    Toggle("Aceptó el aviso de privacidad", isOn: Binding(
                        get: { p.avisoPrivacidadAceptadoEn != nil },
                        set: { p.avisoPrivacidadAceptadoEn = $0 ? (p.avisoPrivacidadAceptadoEn ?? Date()) : nil }))
                }

                Section {
                    TextField("RFC", text: Binding(get: { p.rfc ?? "" }, set: { p.rfc = $0.isEmpty ? nil : $0.uppercased() }))
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    TextField("Razón social", text: texto(\.razonSocial))
                    TextField("Código postal fiscal", text: texto(\.codigoPostalFiscal)).keyboardType(.numberPad)
                    Picker("Régimen fiscal", selection: $p.regimenFiscal) {
                        Text("Sin elegir").tag(String?.none)
                        ForEach(RegimenFiscal.catalogo, id: \.codigo) { r in
                            Text("\(r.codigo) · \(r.nombre)").tag(String?.some(r.codigo))
                        }
                    }
                } header: {
                    Text("Facturación (opcional)")
                } footer: {
                    if !rfcValido { Text("El RFC no tiene un formato válido.").foregroundStyle(.red) }
                    else if !cpValido { Text("El código postal debe tener 5 dígitos.").foregroundStyle(.red) }
                }

                Section("Notas") {
                    TextField("Notas administrativas", text: texto(\.notas), axis: .vertical).lineLimit(2...6)
                }

                if !esNuevo && sesion.rol == .admin {
                    Section {
                        Button(p.estaActivo ? "Archivar paciente" : "Reactivar paciente",
                               systemImage: p.estaActivo ? "archivebox" : "arrow.uturn.backward") {
                            if p.estaActivo { confirmarArchivar = true } else { p.activo = true; guardar() }
                        }
                        .tint(p.estaActivo ? .red : .accentColor)
                    } footer: {
                        Text("Archivar lo quita de la lista sin borrar su historial.")
                    }
                }
            }
            .navigationTitle(esNuevo ? "Nuevo paciente" : "Editar ficha")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { guardar() }.disabled(!puedeGuardar)
                }
            }
            .confirmationDialog("¿Archivar a \(p.nombreCompleto)?", isPresented: $confirmarArchivar, titleVisibility: .visible) {
                Button("Archivar", role: .destructive) { p.activo = false; guardar() }
            }
            .interactiveDismissDisabled(guardando)
        }
    }

    private func texto(_ k: WritableKeyPath<Paciente, String?>) -> Binding<String> {
        Binding(get: { p[keyPath: k] ?? "" }, set: { p[keyPath: k] = $0.isEmpty ? nil : $0 })
    }

    private func guardar() {
        var limpio = p
        limpio.nombre = limpio.nombre.trimmingCharacters(in: .whitespaces)
        if !tieneEnfermedad { limpio.doctorCabeceraId = nil }
        if !tieneNacimiento { limpio.fechaNacimiento = nil }
        if let a = limpio.alertaMedica?.trimmingCharacters(in: .whitespacesAndNewlines), a.isEmpty { limpio.alertaMedica = nil }
        if esNuevo, let c = sesion.clinica?.id ?? store.doctores.first?.clinicaId { limpio.clinicaId = c }
        guardando = true
        Task {
            let ok = esNuevo ? (await store.crearPaciente(limpio) != nil) : await store.actualizarPaciente(limpio)
            guardando = false
            if ok { dismiss() }
        }
    }
}
