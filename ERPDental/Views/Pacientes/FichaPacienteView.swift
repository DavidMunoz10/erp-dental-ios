import SwiftUI

struct FichaPacienteView: View {
    @Environment(AgendaStore.self) private var store
    @Environment(SesionStore.self) private var sesion
    @Environment(\.openURL) private var openURL
    let pacienteId: UUID

    @State private var editando = false
    @State private var borrador: BorradorCita?
    @State private var verTodasPasadas = false
    @State private var enviandoCuestionario = false
    @State private var enlaceParaCompartir: EnlaceCompartir?
    @State private var errorCuestionario: String?

    private var paciente: Paciente? { store.pacientes.first { $0.id == pacienteId } }

    var body: some View {
        Group {
            if let p = paciente { contenido(p) } else { ContentUnavailableView("Paciente no encontrado", systemImage: "person.slash") }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if paciente != nil {
                ToolbarItem(placement: .topBarTrailing) { Button("Editar") { editando = true } }
            }
        }
        .sheet(isPresented: $editando) { if let p = paciente { PacienteFormView(paciente: p) } }
        .sheet(item: $borrador) { b in CitaFormView(borrador: b, store: store) }
        .task { await store.cargarCitas(dePaciente: pacienteId) }
        .sheet(item: $enlaceParaCompartir) { e in CompartirTexto(texto: e.texto).presentationDetents([.medium, .large]) }
        .alert("No se pudo generar el link", isPresented: Binding(get: { errorCuestionario != nil },
                                                                 set: { if !$0 { errorCuestionario = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorCuestionario ?? "") }
    }

    private func enviarCuestionario(_ p: Paciente, cita: Cita?) async {
        enviandoCuestionario = true
        defer { enviandoCuestionario = false }
        do {
            let enlace = try await CuestionarioEnlace.crear(paciente: p, cita: cita)
            let texto = CuestionarioEnlace.mensaje(paciente: p, cita: cita, enlace: enlace)
            if let tel = p.telefono, Telefono.completo(tel),
               let wa = CuestionarioEnlace.whatsApp(telefono: tel, mensaje: texto) {
                openURL(wa)
            } else {
                enlaceParaCompartir = EnlaceCompartir(texto: texto)
            }
        } catch {
            errorCuestionario = error.localizedDescription
        }
    }

    private func contenido(_ p: Paciente) -> some View {
        let citas = store.citas(dePaciente: p.id)
        let ahora = Date()
        let proximas = citas.filter { $0.inicio >= ahora && $0.estado != .cancelada }.reversed()
        let pasadas = citas.filter { $0.inicio < ahora }
        let faltas = pasadas.filter { $0.estado == .noAsistio }.count

        return List {
            // Encabezado
            Section {
                VStack(spacing: 10) {
                    AvatarPaciente(paciente: p, tam: 72)
                    Text(p.nombreCompleto).font(.title2.weight(.semibold)).multilineTextAlignment(.center)
                    let sub = [p.edad.map { "\($0) años" }, p.sexo?.nombre].compactMap { $0 }
                    if !sub.isEmpty { Text(sub.joined(separator: " · ")).foregroundStyle(.secondary) }
                    if !p.estaActivo {
                        Label("Archivado", systemImage: "archivebox").font(.caption).foregroundStyle(.secondary)
                    }
                    if let tel = p.telefono, !tel.isEmpty { accionesContacto(tel) }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
            }

            if p.tieneAlerta, let alerta = p.alertaMedica {
                Section {
                    AlertaMedicaBanner(texto: alerta, conFondo: false).filaAlerta()
                }
            }

            // Datos
            Section {
                fila("Teléfono", Telefono.mostrar(p.telefono))
                fila("Correo", p.correo)
                fila("Nacimiento", p.nacimiento.map { $0.formatted(.dateTime.day().month(.wide).year()) })
                if let d = p.doctorCabeceraId.flatMap(store.doctor) {
                    LabeledContent("Doctor de cabecera") {
                        HStack(spacing: 6) { Circle().fill(d.colorUI).frame(width: 8, height: 8); Text(d.nombre) }
                    }
                }
                fila("Cómo nos conoció", p.comoNosConocio?.nombre)
            }

            if p.contactoEmergenciaNombre != nil || p.contactoEmergenciaTelefono != nil {
                Section("Contacto de emergencia") {
                    fila("Nombre", p.contactoEmergenciaNombre)
                    fila("Teléfono", Telefono.mostrar(p.contactoEmergenciaTelefono))
                }
            }

            if p.rfc != nil || p.razonSocial != nil {
                Section("Facturación") {
                    fila("RFC", p.rfc)
                    fila("Razón social", p.razonSocial)
                    fila("C.P. fiscal", p.codigoPostalFiscal)
                    fila("Régimen", RegimenFiscal.nombre(p.regimenFiscal))
                }
            }

            Section {
                LabeledContent("Aviso de privacidad") {
                    if let f = p.avisoPrivacidadAceptadoEn {
                        Text("Aceptado · \(f.formatted(.dateTime.day().month(.abbreviated).year()))")
                    } else {
                        Text("Pendiente").foregroundStyle(.orange)
                    }
                }
            }

            Section {
                Button {
                    Task { await enviarCuestionario(p, cita: proximas.first) }
                } label: {
                    HStack {
                        Label("Enviar historia clínica por WhatsApp", systemImage: "list.clipboard")
                        Spacer()
                        if enviandoCuestionario { ProgressView() }
                    }
                }
                .disabled(enviandoCuestionario)
            } footer: {
                Text("El paciente la llena desde su celular y el doctor la revisa antes de pasarla al expediente.")
            }

            if let n = p.notas, !n.isEmpty {
                Section("Notas") { Text(n) }
            }

            // Citas
            Section {
                if proximas.isEmpty { Text("Sin citas próximas").foregroundStyle(.secondary) }
                ForEach(Array(proximas)) { c in filaCita(c) }
            } header: {
                Text("Próximas citas")
            }

            if !pasadas.isEmpty {
                Section {
                    ForEach(verTodasPasadas ? pasadas : Array(pasadas.prefix(5))) { c in filaCita(c) }
                    if pasadas.count > 5 && !verTodasPasadas {
                        Button("Ver las \(pasadas.count)") { verTodasPasadas = true }
                    }
                } header: {
                    HStack {
                        Text("Historial")
                        Spacer()
                        if faltas > 0 {
                            Text(faltas == 1 ? "1 inasistencia" : "\(faltas) inasistencias").foregroundStyle(.orange)
                        }
                    }
                }
            }

            if sesion.puedeVer(.presupuestos) {
                CuentaPacienteSeccion(paciente: p)
            }

            if sesion.puedeVerExpediente {
                Section {
                    NavigationLink {
                        ExpedienteView(paciente: p)
                    } label: {
                        Label("Expediente clínico", systemImage: "folder.badge.person.crop")
                    }
                    NavigationLink {
                        HistorialCambiosView(paciente: p)
                    } label: {
                        Label("Historial de cambios", systemImage: "clock.arrow.circlepath")
                    }
                } footer: {
                    Text(sesion.puedeEditarExpediente ? "Historia clínica, odontograma, notas y archivos."
                         : "Puedes consultarlo. Solo doctores y administración lo editan.")
                }
            }
        }
    }

    @ViewBuilder
    private func fila(_ titulo: String, _ valor: String?) -> some View {
        if let v = valor, !v.isEmpty { LabeledContent(titulo, value: v) }
    }

    private func accionesContacto(_ tel: String) -> some View {
        let wa = Telefono.internacional(tel) ?? tel.filter(\.isNumber)
        return HStack(spacing: 12) {
            botonContacto("Llamar", "phone.fill") { if let u = URL(string: "tel:+\(wa)") { openURL(u) } }
            botonContacto("WhatsApp", "message.fill") { if let u = URL(string: "https://wa.me/\(wa)") { openURL(u) } }
        }
        .padding(.top, 4)
    }

    private func botonContacto(_ t: String, _ icono: String, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            VStack(spacing: 4) {
                Image(systemName: icono).font(.body)
                Text(t).font(.caption2)
            }
            .frame(width: 80, height: 52)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.roundedRectangle(radius: 12))
    }

    private func filaCita(_ c: Cita) -> some View {
        Button { borrador = BorradorCita(cita: c, nueva: false) } label: {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(store.doctor(c.doctorId)?.colorUI ?? .gray)
                    .frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.inicio.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
                        .font(.subheadline.weight(.medium))
                    Text([Formatos.hora.string(from: c.inicio), c.tipo?.nombre ?? c.titulo, store.doctor(c.doctorId)?.nombre]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if c.estado != .programada {
                    Text(c.estado.nombre).font(.caption)
                        .foregroundStyle(c.estado == .noAsistio || c.estado == .cancelada ? .orange : .secondary)
                }
            }
            .strikethrough(c.estado == .cancelada)
        }
        .tint(.primary)
    }
}

private struct EnlaceCompartir: Identifiable { let id = UUID(); let texto: String }

/// Hoja del sistema para compartir (cuando el paciente no tiene teléfono registrado).
private struct CompartirTexto: UIViewControllerRepresentable {
    let texto: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [texto], applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
