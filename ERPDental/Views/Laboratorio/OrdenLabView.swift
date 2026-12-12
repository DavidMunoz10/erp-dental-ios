import SwiftUI

/// Una orden de laboratorio con su línea de tiempo.
struct OrdenLabView: View {
    @Environment(LaboratorioStore.self) private var lab
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    @Environment(\.openURL) private var openURL
    let ordenId: UUID
    @State private var agregando: NuevoEvento?
    struct NuevoEvento: Identifiable { let tipo: TipoEventoLab; var estado: EstadoLab? = nil; var id: String { tipo.rawValue + (estado?.rawValue ?? "") } }
    @State private var editando = false
    @State private var verPaciente: UUID?

    var body: some View {
        if let o = lab.ordenes.first(where: { $0.id == ordenId }) {
            let l = lab.laboratorio(o.laboratorioId)
            let p = agenda.paciente(o.pacienteId)
            List {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label(o.estado.nombre, systemImage: o.estado.icono)
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.marino)
                            Spacer()
                            if let f = o.folio { Text("Orden #\(f)").font(.caption).foregroundStyle(.secondary) }
                        }
                        Text(o.trabajo).font(.title2.weight(.semibold))
                        Text([o.piezas.map { "Pieza \($0)" }, o.material, o.color.map { "Color \($0)" }].compactMap { $0 }.joined(separator: " · "))
                            .foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))

                    if o.enRiesgo(), let c = o.cita?.inicio {
                        Label("La cita es \(OrdenLab.cuando(c)) y el trabajo no ha llegado", systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red).font(.subheadline)
                    } else if o.atrasada {
                        Label("Ya pasó la fecha que prometió el laboratorio", systemImage: "exclamationmark.circle")
                            .foregroundStyle(.red).font(.subheadline)
                    }
                    Button { verPaciente = o.pacienteId } label: {
                        LabeledContent("Paciente", value: p?.nombreCompleto ?? "—")
                    }
                    .tint(.primary)
                    LabeledContent("Laboratorio", value: [l?.nombre, l?.ciudad].compactMap { $0 }.joined(separator: " · "))
                    if let d = o.doctorId.flatMap(agenda.doctor) { LabeledContent("Doctor", value: d.nombre) }
                    if let e = o.fechaEnvio.flatMap({ Presupuesto.formato.date(from: $0) }) {
                        LabeledContent("Enviada", value: e.formatted(.dateTime.day().month(.abbreviated)))
                    }
                    if let e = o.entrega { LabeledContent("Entrega prometida", value: e.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))) }
                    if let c = o.cita?.inicio { LabeledContent("Cita para colocar", value: c.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())) }
                    if sesion.veTotalesDinero, let c = o.costo { LabeledContent("Costo del laboratorio", value: Dinero.texto(c)) }
                    if let i = o.indicaciones, !i.isEmpty { Text(i).font(.subheadline).foregroundStyle(.secondary) }
                }

                if let g = o.guia {
                    Section("Paquete") {
                        HStack {
                            Image(systemName: "shippingbox").foregroundStyle(Color.marino)
                            VStack(alignment: .leading) {
                                Text(o.paqueteria ?? "Paquetería")
                                Text(g).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                            Spacer()
                            Button("Rastrear") { if let u = Paqueteria.rastreo(paqueteria: o.paqueteria, guia: g) { openURL(u) } }
                                .buttonStyle(.bordered).tint(Color.marino)
                        }
                    }
                }

                Section {
                    acciones(o, l, p)
                }

                Section("Seguimiento") {
                    let eventos = lab.eventos[o.id] ?? []
                    if eventos.isEmpty { Text("Sin movimientos todavía.").foregroundStyle(.secondary) }
                    ForEach(Array(eventos.enumerated()), id: \.element.id) { i, e in
                        FilaEventoLab(evento: e, ultimo: i == eventos.count - 1, quien: e.registradoPor.flatMap { lab.nombres[$0] })
                            .listRowSeparator(.hidden)
                    }
                }
            }
            .navigationTitle(p?.nombre ?? "Orden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Editar") { editando = true }.disabled(o.estado.cerrada) }
            .task { await lab.cargarEventos(o.id) }
            .refreshable { await lab.cargarEventos(o.id) }
            .sheet(item: $agregando) { a in EventoLabFormView(orden: o, tipo: a.tipo, estado: a.estado) }
            .sheet(isPresented: $editando) { OrdenLabFormView(orden: o, laboratorioId: nil, pacienteId: nil) }
            .navigationDestination(item: $verPaciente) { id in FichaPacienteView(pacienteId: id) }
        } else {
            ContentUnavailableView("Orden no encontrada", systemImage: "doc.questionmark")
        }
    }

    @ViewBuilder private func acciones(_ o: OrdenLab, _ l: Laboratorio?, _ p: Paciente?) -> some View {
        if !o.estado.cerrada {
            Menu {
                ForEach(EstadoLab.allCases.filter { $0 != o.estado && $0 != .porEnviar }) { e in
                    Button(e.nombre, systemImage: e.icono) {
                        agregando = NuevoEvento(tipo: (e == .enviada || e == .enCamino) ? .envio : .estado, estado: e)
                    }
                }
            } label: {
                Label("Cambiar estado", systemImage: "arrow.forward.circle")
            }
            Button("Agregar guía de paquetería", systemImage: "shippingbox") { agregando = NuevoEvento(tipo: .envio) }
        }
        Button("Pegar mensaje del laboratorista", systemImage: "text.bubble") { agregando = NuevoEvento(tipo: .mensaje) }
        Button("Agregar nota", systemImage: "square.and.pencil") { agregando = NuevoEvento(tipo: .nota) }
        if let t = l?.telefono, !t.isEmpty, !o.estado.cerrada {
            Button("Preguntar por WhatsApp", systemImage: "message") {
                let texto = Plantilla.labPregunta.llenar(["contacto": l?.contacto ?? l?.nombre ?? "", "folio": "\(o.folio ?? 0)",
                                                         "paciente": p?.nombreCompleto ?? "nuestro paciente", "trabajo": o.trabajo.lowercased()])
                if let u = CuestionarioEnlace.whatsApp(telefono: t, mensaje: texto) { openURL(u) }
            }
        }
    }
}


struct FilaEventoLab: View {
    let evento: EventoLab
    let ultimo: Bool
    let quien: String?

    private var icono: String {
        switch evento.tipo {
        case .estado: evento.estado?.icono ?? "circle"
        case .mensaje: evento.deLaboratorio ? "text.bubble" : "bubble.right"
        case .envio: "shippingbox"
        case .nota: "square.and.pencil"
        }
    }
    private var titulo: String {
        switch evento.tipo {
        case .estado: evento.estado?.nombre ?? "Estado"
        case .mensaje: evento.deLaboratorio ? "Mensaje del laboratorio" : "Mensaje al laboratorio"
        case .envio: [evento.estado?.nombre, "Guía \(evento.paqueteria ?? "")".trimmingCharacters(in: .whitespaces)].compactMap { $0 }.joined(separator: " · ")
        case .nota: "Nota"
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: icono)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Color.marino)
                    .frame(width: 30, height: 30)
                    .background(Color.marino.opacity(0.08), in: .circle)
                if !ultimo {
                    Rectangle().fill(Color.marino.opacity(0.15)).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(titulo).font(.subheadline.weight(.semibold))
                if let t = evento.texto, !t.isEmpty, !(evento.tipo == .estado && t == "Orden creada" && evento.estado == .porEnviar) {
                    Text(t).font(.subheadline)
                        .padding(evento.tipo == .mensaje ? 8 : 0)
                        .background(evento.tipo == .mensaje ? Color(.secondarySystemBackground) : .clear, in: .rect(cornerRadius: 10))
                }
                if let g = evento.guia { Text(g).font(.caption.monospaced()).foregroundStyle(.secondary) }
                if let f = evento.fechaEntrega.flatMap({ Presupuesto.formato.date(from: $0) }) {
                    Text("Nueva entrega: \(f.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))").font(.caption).foregroundStyle(.secondary)
                }
                Text([evento.ocurrioEn.formatted(.dateTime.day().month(.abbreviated).hour().minute()),
                      quien, evento.fuente == .whatsapp ? "WhatsApp" : (evento.fuente == .agente ? "Agente" : nil)]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .padding(.bottom, ultimo ? 0 : 10)
            Spacer(minLength: 0)
        }
    }
}

/// Agregar algo a la línea de tiempo: cambio de estado, guía, mensaje pegado o nota.
struct EventoLabFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LaboratorioStore.self) private var lab
    let orden: OrdenLab
    let tipo: TipoEventoLab
    let estado: EstadoLab?
    @State private var texto = ""
    @State private var deLaboratorio = true
    @State private var paqueteria: Paqueteria = .estafeta
    @State private var guia = ""
    @State private var cambiarFecha = false
    @State private var fechaEntrega = Date()
    @State private var cuando = Date()
    @State private var otroMomento = false
    @State private var guardando = false

    private var titulo: String {
        switch tipo {
        case .estado: estado?.nombre ?? "Cambiar estado"
        case .envio: estado?.nombre ?? "Guía de paquetería"
        case .mensaje: "Mensaje"
        case .nota: "Nota"
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if tipo == .envio {
                    Section {
                        Picker("Paquetería", selection: $paqueteria) { ForEach(Paqueteria.allCases) { Text($0.rawValue).tag($0) } }
                        TextField("Número de guía", text: $guia).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    } footer: {
                        Text(estado == .enviada ? "La guía con la que mandamos el trabajo al laboratorio." : "La guía con la que el laboratorio nos manda el trabajo.")
                    }
                }
                if tipo == .mensaje {
                    Section {
                        Picker("", selection: $deLaboratorio) {
                            Text("Del laboratorio").tag(true)
                            Text("Nuestro").tag(false)
                        }
                        .pickerStyle(.segmented)
                        TextField("Pega o escribe el mensaje", text: $texto, axis: .vertical).lineLimit(4...12)
                        PasteButton(payloadType: String.self) { t in
                            if let s = t.first { Task { @MainActor in texto = texto.isEmpty ? s : texto + "\n" + s } }
                        }
                        .labelStyle(.titleAndIcon)
                    } footer: {
                        Text("Copia el mensaje en WhatsApp (mantén presionado → Copiar) y pégalo aquí para que quede en el historial de la orden.")
                    }
                } else {
                    Section { TextField(tipo == .nota ? "Nota" : "Comentario (opcional)", text: $texto, axis: .vertical).lineLimit(2...8) }
                }
                if tipo != .nota && (estado?.pendiente ?? true) {
                    Section {
                        Toggle("Cambió la fecha de entrega", isOn: $cambiarFecha)
                        if cambiarFecha {
                            DatePicker("Nueva fecha", selection: $fechaEntrega, in: Date().inicioDelDia()..., displayedComponents: .date)
                        }
                    }
                }
                Section {
                    Toggle("Pasó en otro momento", isOn: $otroMomento)
                    if otroMomento { DatePicker("Cuándo", selection: $cuando, in: ...Date()) }
                }
            }
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { guardar() }.disabled(!valido || guardando)
                }
            }
            .onAppear { if let e = orden.entrega, e > Date() { fechaEntrega = e } }
        }
    }

    private var valido: Bool {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        switch tipo {
        case .envio: return !guia.trimmingCharacters(in: .whitespaces).isEmpty
        case .mensaje, .nota: return !t.isEmpty
        case .estado: return estado != nil
        }
    }

    private func guardar() {
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        let g = guia.trimmingCharacters(in: .whitespaces)
        let e = EventoLab(clinicaId: orden.clinicaId, ordenId: orden.id, tipo: tipo, estado: estado, texto: t.isEmpty ? nil : t,
                          deLaboratorio: tipo == .mensaje && deLaboratorio,
                          paqueteria: tipo == .envio ? paqueteria.rawValue : nil, guia: tipo == .envio ? g : nil,
                          fechaEntrega: cambiarFecha ? Presupuesto.formato.string(from: fechaEntrega) : nil,
                          fuente: tipo == .mensaje ? .whatsapp : .app, ocurrioEn: otroMomento ? cuando : Date())
        guardando = true
        Task {
            let ok = await lab.registrar(e)
            guardando = false
            if ok { dismiss() }
        }
    }
}

/// Nueva orden o editar sus datos (el estado se cambia desde la línea de tiempo).
struct OrdenLabFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(LaboratorioStore.self) private var lab
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    let orden: OrdenLab?
    let laboratorioId: UUID?
    let pacienteId: UUID?
    @State private var o = OrdenLab(clinicaId: UUID(), laboratorioId: UUID(), pacienteId: UUID(), trabajo: "")
    @State private var paciente: UUID?
    @State private var eligiendoPaciente = false
    @State private var conEntrega = false
    @State private var entrega = Date()
    @State private var costo = ""
    @State private var guardando = false

    private var citasFuturas: [Cita] {
        guard let paciente else { return [] }
        return agenda.citas.filter { $0.pacienteId == paciente && $0.inicio > Date() && $0.estado != .cancelada }.sorted { $0.inicio < $1.inicio }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Laboratorio", selection: $o.laboratorioId) {
                        ForEach(lab.laboratorios.filter { $0.activo || $0.id == o.laboratorioId }) { Text($0.nombre).tag($0.id) }
                    }
                    Button { eligiendoPaciente = true } label: {
                        LabeledContent("Paciente", value: agenda.paciente(paciente)?.nombreCompleto ?? "Elegir")
                    }
                    .tint(.primary)
                    .disabled(orden != nil)
                    Picker("Doctor", selection: $o.doctorId) {
                        Text("Sin asignar").tag(UUID?.none)
                        ForEach(agenda.doctores.filter(\.activo)) { Text($0.nombre).tag(UUID?.some($0.id)) }
                    }
                }
                Section("Trabajo") {
                    TextField("Qué se pide (corona, guarda, prótesis…)", text: $o.trabajo)
                    TextField("Piezas", text: opcional(\.piezas))
                    TextField("Material", text: opcional(\.material))
                    TextField("Color", text: opcional(\.color))
                    TextField("Indicaciones para el laboratorio", text: opcional(\.indicaciones), axis: .vertical).lineLimit(2...6)
                }
                Section {
                    if orden == nil {
                        Toggle("Fecha de entrega prometida", isOn: $conEntrega)
                        if conEntrega { DatePicker("Entrega", selection: $entrega, displayedComponents: .date) }
                    }
                    Picker("Cita para colocar", selection: $o.citaId) {
                        Text("Sin cita").tag(UUID?.none)
                        ForEach(citasFuturas) { c in
                            Text(c.inicio.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())).tag(UUID?.some(c.id))
                        }
                    }
                    if sesion.veTotalesDinero {
                        HStack {
                            Text("Costo del laboratorio")
                            Spacer()
                            TextField("$0", text: $costo).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                        }
                    }
                } footer: {
                    Text("Si eliges la cita, el Dashboard avisa cuando se acerque y el trabajo no haya llegado.")
                }
            }
            .navigationTitle(orden == nil ? "Nueva orden" : "Editar orden")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { guardar() }
                        .disabled(paciente == nil || o.trabajo.trimmingCharacters(in: .whitespaces).isEmpty
                                  || lab.laboratorio(o.laboratorioId) == nil || guardando)
                }
            }
            .sheet(isPresented: $eligiendoPaciente) {
                SelectorPacienteView(store: agenda, clinicaId: sesion.clinica?.id ?? o.clinicaId, seleccion: $paciente)
            }
            .onAppear(perform: preparar)
            .task(id: paciente) { if let paciente { await agenda.cargarCitas(dePaciente: paciente) } }
        }
    }

    private func preparar() {
        if let orden {
            o = orden; paciente = orden.pacienteId
            costo = orden.costo.map { "\($0)" } ?? ""
            return
        }
        o.clinicaId = sesion.clinica?.id ?? o.clinicaId
        o.laboratorioId = laboratorioId ?? lab.laboratorios.first(where: \.activo)?.id ?? o.laboratorioId
        paciente = pacienteId
        o.doctorId = sesion.rol == .doctor ? sesion.perfil?.doctorId : nil
        if let d = lab.laboratorio(o.laboratorioId)?.diasEntrega { entrega = Date().sumando(.day, d) }
    }

    private func guardar() {
        guard let paciente else { return }
        o.pacienteId = paciente
        o.trabajo = o.trabajo.trimmingCharacters(in: .whitespaces)
        o.costo = CerrarCajaView.numero(costo)
        if orden == nil, conEntrega { o.fechaEntrega = Presupuesto.formato.string(from: entrega) }
        if let c = o.citaId, let cita = agenda.citas.first(where: { $0.id == c }) { o.cita = .init(inicio: cita.inicio) } else { o.cita = nil }
        guardando = true
        Task {
            let ok = orden == nil ? await lab.crear(o) : await lab.actualizar(o)
            guardando = false
            if ok { dismiss() }
        }
    }

    private func opcional(_ k: WritableKeyPath<OrdenLab, String?>) -> Binding<String> {
        Binding(get: { o[keyPath: k] ?? "" }, set: { o[keyPath: k] = $0.isEmpty ? nil : $0 })
    }
}
