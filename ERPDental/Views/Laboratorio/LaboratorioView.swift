import SwiftUI

/// Módulo Laboratorio: por laboratorista o todas las órdenes activas.
struct LaboratorioView: View {
    @Environment(LaboratorioStore.self) private var lab
    @Environment(AgendaStore.self) private var agenda
    @State private var vista = 0
    @State private var nuevaOrden = false
    @State private var nuevoLab = false

    var body: some View {
        List {
            Section {
                Picker("Ver", selection: $vista) {
                    Text("Laboratoristas").tag(0)
                    Text("Órdenes").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if vista == 0 { laboratoristas } else { ordenes }
        }
        .navigationTitle("Laboratorio")
        .navigationDestination(for: Laboratorio.self) { l in LaboratoristaView(laboratorioId: l.id) }
        .navigationDestination(for: OrdenLab.self) { o in OrdenLabView(ordenId: o.id) }
        .toolbar {
            Menu {
                Button("Nueva orden", systemImage: "doc.badge.plus") { nuevaOrden = true }
                    .disabled(lab.laboratorios.isEmpty)
                Button("Nuevo laboratorista", systemImage: "person.badge.plus") { nuevoLab = true }
            } label: { Image(systemName: "plus") }
        }
        .sheet(isPresented: $nuevaOrden) { OrdenLabFormView(orden: nil, laboratorioId: nil, pacienteId: nil) }
        .sheet(isPresented: $nuevoLab) { LaboratorioFormView(laboratorio: nil) }
        .task { await lab.cargar() }
        .refreshable { await lab.cargar() }
        .alert("Error", isPresented: Binding(get: { lab.error != nil }, set: { if !$0 { lab.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(lab.error ?? "") }
    }

    @ViewBuilder private var laboratoristas: some View {
        if lab.laboratorios.isEmpty {
            ContentUnavailableView {
                Label("Sin laboratoristas", systemImage: "flask")
            } description: {
                Text("Agrega a los laboratorios con los que trabajas para mandarles órdenes y darles seguimiento.")
            } actions: {
                Button("Agregar laboratorista") { nuevoLab = true }.buttonStyle(.borderedProminent).tint(Color.marino)
            }
        }
        let activos = lab.laboratorios.filter(\.activo)
        if !activos.isEmpty {
            Section {
                ForEach(activos) { l in
                    NavigationLink(value: l) { FilaLaboratorio(laboratorio: l) }
                }
            }
        }
        let inactivos = lab.laboratorios.filter { !$0.activo }
        if !inactivos.isEmpty {
            Section("Ya no trabajamos con ellos") {
                ForEach(inactivos) { l in NavigationLink(value: l) { FilaLaboratorio(laboratorio: l) } }
            }
        }
    }

    @ViewBuilder private var ordenes: some View {
        let revisar = lab.porRevisar
        if !revisar.isEmpty {
            Section {
                ForEach(revisar) { o in NavigationLink(value: o) { FilaOrdenLab(orden: o, mostrarLab: true) } }
            } header: {
                Label("Revisar", systemImage: "exclamationmark.circle")
            } footer: {
                Text("No han llegado y la cita es pronto, o ya pasó la fecha que prometió el laboratorio.")
            }
        }
        let resto = lab.activas.filter { o in !revisar.contains { $0.id == o.id } }
        ForEach(EstadoLab.allCases.filter { !$0.cerrada }) { e in
            let lista = resto.filter { $0.estado == e }
            if !lista.isEmpty {
                Section("\(e.corto) (\(lista.count))") {
                    ForEach(lista) { o in NavigationLink(value: o) { FilaOrdenLab(orden: o, mostrarLab: true) } }
                }
            }
        }
        if lab.activas.isEmpty {
            Text("No hay órdenes activas.").foregroundStyle(.secondary)
        }
    }
}

struct FilaLaboratorio: View {
    @Environment(LaboratorioStore.self) private var lab
    let laboratorio: Laboratorio
    var body: some View {
        let ordenes = lab.ordenes(de: laboratorio.id)
        let activas = ordenes.filter { !$0.estado.cerrada }
        let revisar = ordenes.filter { $0.atrasada || $0.enRiesgo() }
        HStack(spacing: 12) {
            Image(systemName: "flask")
                .foregroundStyle(Color.marino)
                .frame(width: 36, height: 36)
                .background(Color.marino.opacity(0.08), in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(laboratorio.nombre).font(.body)
                Text([laboratorio.contacto, laboratorio.ciudad].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(activas.count) \(activas.count == 1 ? "activa" : "activas")").font(.subheadline).monospacedDigit()
                if !revisar.isEmpty {
                    Text("\(revisar.count) por revisar").font(.caption.weight(.semibold)).foregroundStyle(.red)
                }
            }
        }
    }
}

struct FilaOrdenLab: View {
    @Environment(AgendaStore.self) private var agenda
    @Environment(LaboratorioStore.self) private var lab
    let orden: OrdenLab
    var mostrarLab = false
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: orden.estado.icono)
                .foregroundStyle(Color.marino)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(agenda.paciente(orden.pacienteId)?.nombreCompleto ?? "Paciente")
                Text([orden.trabajo, orden.piezas.map { "pza. \($0)" }, mostrarLab ? lab.laboratorio(orden.laboratorioId)?.nombre : nil]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if orden.enRiesgo(), let c = orden.cita?.inicio {
                    Text("Cita \(OrdenLab.cuando(c)) y no ha llegado")
                        .font(.caption.weight(.semibold)).foregroundStyle(.red)
                } else if orden.atrasada, let e = orden.entrega {
                    Text("Atrasada, prometida \(e.formatted(.dateTime.day().month(.abbreviated)))")
                        .font(.caption.weight(.semibold)).foregroundStyle(.red)
                } else if let e = orden.entrega, orden.estado.pendiente {
                    Text("Entrega \(e.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(orden.estado.corto).font(.caption.weight(.medium)).foregroundStyle(Color.marino)
                if let f = orden.folio { Text("#\(f)").font(.caption2).foregroundStyle(.tertiary) }
            }
        }
    }
}

// MARK: - Laboratorista

struct LaboratoristaView: View {
    @Environment(LaboratorioStore.self) private var lab
    @Environment(\.openURL) private var openURL
    let laboratorioId: UUID
    @State private var editando = false
    @State private var nuevaOrden = false
    @State private var verCerradas = false

    var body: some View {
        if let l = lab.laboratorio(laboratorioId) {
            let ordenes = lab.ordenes(de: l.id)
            let activas = ordenes.filter { !$0.estado.cerrada }
            let cerradas = ordenes.filter(\.estado.cerrada)
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(l.nombre).font(.title2.weight(.semibold))
                        Text([l.contacto, l.ciudad].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.secondary)
                        if let e = l.especialidades, !e.isEmpty { Text(e).font(.subheadline).foregroundStyle(.secondary) }
                        if let d = l.diasEntrega { Text("Suele entregar en \(d) días").font(.caption).foregroundStyle(.secondary) }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
                    if let t = l.telefono, !t.isEmpty {
                        HStack(spacing: 10) {
                            BotonContacto(titulo: "WhatsApp", icono: "message") {
                                if let u = CuestionarioEnlace.whatsApp(telefono: t, mensaje: "Hola \(l.contacto ?? l.nombre), ") { openURL(u) }
                            }
                            BotonContacto(titulo: "Llamar", icono: "phone") {
                                if let u = URL(string: "tel:\(t.filter(\.isNumber))") { openURL(u) }
                            }
                            if let c = l.correo, !c.isEmpty {
                                BotonContacto(titulo: "Correo", icono: "envelope") { if let u = URL(string: "mailto:\(c)") { openURL(u) } }
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    }
                }
                Section {
                    if activas.isEmpty { Text("Sin órdenes activas.").foregroundStyle(.secondary) }
                    ForEach(activas) { o in NavigationLink(value: o) { FilaOrdenLab(orden: o) } }
                    Button("Nueva orden", systemImage: "plus") { nuevaOrden = true }
                } header: { Text("Activas (\(activas.count))") }
                if !cerradas.isEmpty {
                    Section {
                        DisclosureGroup("Historial (\(cerradas.count))", isExpanded: $verCerradas) {
                            ForEach(cerradas) { o in NavigationLink(value: o) { FilaOrdenLab(orden: o) } }
                        }
                    }
                }
                if let n = l.notas, !n.isEmpty { Section("Notas") { Text(n) } }
            }
            .navigationTitle(l.nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Editar") { editando = true } }
            .sheet(isPresented: $editando) { LaboratorioFormView(laboratorio: l) }
            .sheet(isPresented: $nuevaOrden) { OrdenLabFormView(orden: nil, laboratorioId: l.id, pacienteId: nil) }
        }
    }
}

struct BotonContacto: View {
    let titulo: String
    let icono: String
    let accion: () -> Void
    var body: some View {
        Button(action: accion) {
            VStack(spacing: 4) {
                Image(systemName: icono).font(.body.weight(.medium))
                Text(titulo).font(.caption)
            }
            .foregroundStyle(Color.marino)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(.background, in: .rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}

struct LaboratorioFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LaboratorioStore.self) private var lab
    @Environment(SesionStore.self) private var sesion
    @Environment(AgendaStore.self) private var agenda
    let laboratorio: Laboratorio?
    @State private var l = Laboratorio(clinicaId: UUID(), nombre: "")
    @State private var dias = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre del laboratorio", text: $l.nombre)
                    TextField("Laboratorista / contacto", text: opcional(\.contacto))
                    TextField("Ciudad", text: opcional(\.ciudad))
                }
                Section {
                    TextField("Celular (WhatsApp)", text: opcional(\.telefono)).keyboardType(.phonePad)
                    TextField("Correo", text: opcional(\.correo)).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                }
                Section {
                    Picker("Técnico interno", selection: $l.doctorId) {
                        Text("No, es externo").tag(UUID?.none)
                        ForEach(agenda.doctores.filter(\.activo)) { Text($0.nombre).tag(UUID?.some($0.id)) }
                    }
                } footer: {
                    Text("Si uno de nuestros doctores hace este trabajo, sus órdenes le aparecen en Indicadores.")
                }
                Section {
                    TextField("Qué hace (zirconia, prótesis, alineadores…)", text: opcional(\.especialidades), axis: .vertical)
                    TextField("Días que suele tardar", text: $dias).keyboardType(.numberPad)
                    TextField("Notas", text: opcional(\.notas), axis: .vertical)
                }
                if laboratorio != nil {
                    Section { Toggle("Seguimos trabajando con él", isOn: $l.activo) }
                }
            }
            .navigationTitle(laboratorio == nil ? "Nuevo laboratorista" : "Editar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") {
                        l.nombre = l.nombre.trimmingCharacters(in: .whitespaces)
                        l.diasEntrega = Int(dias)
                        Task { if await lab.guardar(l) { dismiss() } }
                    }
                    .disabled(l.nombre.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear {
                if let laboratorio { l = laboratorio; dias = laboratorio.diasEntrega.map(String.init) ?? "" }
                else if let c = sesion.clinica?.id { l.clinicaId = c }
            }
        }
    }

    private func opcional(_ k: WritableKeyPath<Laboratorio, String?>) -> Binding<String> {
        Binding(get: { l[keyPath: k] ?? "" }, set: { l[keyPath: k] = $0.isEmpty ? nil : $0 })
    }
}
