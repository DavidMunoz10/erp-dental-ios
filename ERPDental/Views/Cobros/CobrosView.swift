import SwiftUI

/// Sección "Cuenta" en la ficha del paciente: lo que debe, sus presupuestos y sus pagos.
struct CuentaPacienteSeccion: View {
    @Environment(CobrosStore.self) private var cobros
    @Environment(AgendaStore.self) private var agenda
    let paciente: Paciente
    @State private var cobrando = false
    @State private var presupuestoAbierto: Presupuesto?
    @State private var pagoAbierto: Pago?
    @State private var verTodos = false

    var body: some View {
        let saldo = cobros.saldo(paciente: paciente.id)
        let presupuestos = cobros.presupuestos(de: paciente.id).filter { $0.estado == .aceptado || $0.estado == .pendiente }
        let pagos = cobros.pagos(de: paciente.id)

        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saldo pendiente").font(.subheadline).foregroundStyle(.secondary)
                    Text(Dinero.texto(saldo)).font(.title2.weight(.bold)).monospacedDigit()
                        .foregroundStyle(saldo > 0 ? .orange : .primary)
                }
                Spacer()
                Button { cobrando = true } label: {
                    HStack(spacing: 6) { Image(systemName: "plus"); Text("Cobrar") }
                        .font(.body.weight(.semibold)).padding(.horizontal, 6)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
            }
            .padding(.vertical, 4)

            ForEach(presupuestos) { p in
                Button { presupuestoAbierto = p } label: {
                    FilaPresupuesto(presupuesto: p, doctor: agenda.doctores.first { $0.id == p.doctorId }?.nombre)
                }
                .tint(.primary)
            }
            ForEach(verTodos ? pagos : Array(pagos.prefix(3))) { p in
                Button { pagoAbierto = p } label: { FilaPago(pago: p) }.tint(.primary)
            }
            if pagos.count > 3 && !verTodos {
                Button("Ver los \(pagos.count) pagos") { verTodos = true }
            }
        } header: {
            Text("Cuenta")
                .sheet(isPresented: $cobrando) { RegistrarPagoView(paciente: paciente, presupuestoInicial: cobros.conSaldo(paciente: paciente.id).first?.id) }
                .sheet(item: $presupuestoAbierto) { p in PresupuestoView(paciente: paciente, presupuesto: p) }
                .sheet(item: $pagoAbierto) { p in PagoView(pago: p, paciente: paciente) }
        }
        .task { if !cobros.cargado { await cobros.cargar() } }
    }
}

struct FilaPago: View {
    let pago: Pago
    var paciente: String?
    var body: some View {
        HStack {
            Image(systemName: pago.forma.icono).foregroundStyle(.secondary).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(paciente ?? "Pago #\(pago.folio ?? 0)").font(.body)
                Text([pago.dia.formatted(.dateTime.day().month(.abbreviated).year()), pago.forma.nombre, pago.referencia]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if pago.cancelado {
                Text(Dinero.texto(pago.monto)).strikethrough().foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text(Dinero.texto(pago.monto)).foregroundStyle(Color.marino).monospacedDigit()
            }
        }
    }
}

/// Registrar un cobro. Por defecto se abona al presupuesto con saldo y propone lo que resta.
struct RegistrarPagoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CobrosStore.self) private var cobros
    let paciente: Paciente
    @State private var presupuestoId: UUID?
    @State private var monto: Decimal?
    @State private var forma: FormaPago = .efectivo
    @State private var referencia = ""
    @State private var notas = ""
    @State private var fecha = Date()
    @State private var guardando = false
    @State private var registrado: Pago?

    init(paciente: Paciente, presupuestoInicial: UUID?) {
        self.paciente = paciente
        _presupuestoId = State(initialValue: presupuestoInicial)
    }

    private var conSaldo: [Presupuesto] { cobros.conSaldo(paciente: paciente.id) }
    private var resta: Decimal? { presupuestoId.flatMap { id in conSaldo.first { $0.id == id } }.map(cobros.resta) }
    private var excede: Bool { if let r = resta, let m = monto { return m > r } else { return false } }
    private var valido: Bool { (monto ?? 0) > 0 && !excede }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Concepto", selection: $presupuestoId) {
                        ForEach(conSaldo) { p in
                            Text("\(p.titulo) · resta \(Dinero.texto(cobros.resta(p)))").tag(Optional(p.id))
                        }
                        Text("Consulta u otro (sin presupuesto)").tag(UUID?.none)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("¿Qué paga \(paciente.nombre)?")
                }

                Section {
                    HStack {
                        Text("$").font(.largeTitle.weight(.semibold)).foregroundStyle(.secondary)
                        TextField("0", value: $monto, format: .number.precision(.fractionLength(0...2)))
                            .font(.largeTitle.weight(.semibold)).keyboardType(.decimalPad)
                    }
                    if let r = resta {
                        HStack(spacing: 8) {
                            Button("Todo lo que resta (\(Dinero.texto(r)))") { monto = r }.buttonStyle(.bordered)
                            if r >= 1000 { Button("La mitad") { monto = (r / 2).rounded() }.buttonStyle(.bordered) }
                        }
                        .font(.subheadline)
                    }
                } header: {
                    Text("Monto")
                } footer: {
                    if excede { Text("Es más de lo que resta del presupuesto.").foregroundStyle(.red) }
                }

                Section("Forma de pago") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(FormaPago.allCases) { f in
                            Button { forma = f } label: {
                                Label(f.nombre, systemImage: f.icono).font(.subheadline.weight(forma == f ? .semibold : .regular))
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity).padding(.vertical, 10)
                                    .background(forma == f ? Color.accentColor.opacity(0.15) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
                                    .foregroundStyle(forma == f ? Color.accentColor : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    if forma.conReferencia {
                        TextField(forma == .transferencia ? "Banco o folio (opcional)" : "Últimos 4 dígitos (opcional)", text: $referencia)
                    }
                }

                Section {
                    DatePicker("Fecha", selection: $fecha, in: ...Date(), displayedComponents: .date)
                    TextField("Notas (opcional)", text: $notas, axis: .vertical)
                }
            }
            .navigationTitle("Registrar pago")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .keyboard) {
                    HStack { Spacer(); Button("Listo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await registrar() }
                } label: {
                    Group {
                        if guardando { ProgressView() } else { Text("Registrar \(Dinero.texto(monto ?? 0))") }
                    }
                    .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!valido || guardando)
                .padding()
            }
            .onAppear { if monto == nil { monto = resta } }
            .onChange(of: presupuestoId) { monto = resta }
            .sheet(item: $registrado, onDismiss: { dismiss() }) { p in PagoView(pago: p, paciente: paciente, recienRegistrado: true) }
        }
    }

    private func registrar() async {
        guard let m = monto, valido else { return }
        guardando = true
        defer { guardando = false }
        let ref = referencia.trimmingCharacters(in: .whitespaces), nota = notas.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = Pago(clinicaId: paciente.clinicaId, pacienteId: paciente.id, presupuestoId: presupuestoId, monto: m, forma: forma,
                     referencia: forma.conReferencia && !ref.isEmpty ? ref : nil, notas: nota.isEmpty ? nil : nota,
                     fecha: Presupuesto.formato.string(from: fecha))
        if let r = await cobros.registrar(p) { registrado = r }
    }
}

/// Detalle de un pago: recibo para mandar y, si hubo un error, cancelarlo con motivo.
struct PagoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    let pago: Pago
    let paciente: Paciente
    var recienRegistrado = false
    @State private var recibo: URL?
    @State private var cancelando = false
    @State private var motivo = ""

    private var actual: Pago { cobros.pagos.first { $0.id == pago.id } ?? pago }
    private var presupuesto: Presupuesto? { actual.presupuestoId.flatMap { id in cobros.presupuestos.first { $0.id == id } } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 6) {
                        if recienRegistrado {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
                        }
                        Text(Dinero.texto(actual.monto)).font(.largeTitle.weight(.bold)).monospacedDigit()
                            .strikethrough(actual.cancelado)
                        Text(paciente.nombreCompleto).foregroundStyle(.secondary)
                        if actual.cancelado {
                            Text("Cancelado").font(.caption.weight(.semibold)).foregroundStyle(.red)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section {
                    LabeledContent("Folio", value: "#\(actual.folio ?? 0)")
                    LabeledContent("Fecha", value: actual.dia.formatted(.dateTime.day().month(.wide).year()))
                    LabeledContent("Forma de pago", value: actual.forma.nombre)
                    if let r = actual.referencia { LabeledContent("Referencia", value: r) }
                    if let p = presupuesto {
                        LabeledContent("Abono a", value: p.titulo)
                        LabeledContent("Resta del presupuesto", value: Dinero.texto(cobros.resta(p)))
                    }
                    if let n = actual.notas { Text(n) }
                }
                if actual.cancelado, let m = actual.motivoCancelacion {
                    Section("Motivo de la cancelación") { Text(m) }
                }
                if !actual.cancelado {
                    Section {
                        if let recibo {
                            ShareLink(item: recibo) {
                                Label("Enviar recibo (WhatsApp, correo…)", systemImage: "square.and.arrow.up").font(.body.weight(.semibold))
                            }
                        }
                    }
                    Section {
                        Button("Cancelar este pago", systemImage: "xmark.circle", role: .destructive) { cancelando = true }
                    } footer: {
                        Text("Solo si se registró por error. El pago no se borra: queda tachado con el motivo.")
                    }
                }
            }
            .navigationTitle(recienRegistrado ? "Pago registrado" : "Pago")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo", systemImage: "checkmark") { dismiss() } }
            }
            .onAppear { recibo = generarRecibo() }
            .alert("Cancelar pago", isPresented: $cancelando) {
                TextField("Motivo", text: $motivo)
                Button("Cancelar pago", role: .destructive) {
                    let m = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !m.isEmpty else { return }
                    Task { _ = await cobros.cancelar(actual, motivo: m) }
                }
                Button("No", role: .cancel) {}
            } message: {
                Text("Escribe por qué se cancela, por ejemplo \"se registró dos veces\".")
            }
        }
    }

    @MainActor private func generarRecibo() -> URL? {
        let vista = ReciboPDF(pago: actual, clinica: sesion.clinica?.nombre ?? "Diseño Dental", paciente: paciente.nombreCompleto,
                              presupuesto: presupuesto, pagado: presupuesto.map(cobros.pagado), resta: presupuesto.map(cobros.resta))
        return HojaPDF.generar(vista, nombre: "Recibo \(actual.folio.map(String.init) ?? "") \(paciente.nombreCompleto)")
    }
}

struct ReciboPDF: View {
    let pago: Pago
    let clinica: String
    let paciente: String
    let presupuesto: Presupuesto?
    let pagado: Decimal?
    let resta: Decimal?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(clinica).font(.system(size: 22, weight: .bold))
                    Text("Recibo de pago").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Folio #\(pago.folio ?? 0)").font(.system(size: 13, weight: .semibold))
                    Text(pago.dia.formatted(.dateTime.day().month(.wide).year())).font(.system(size: 12))
                }
            }
            Divider()
            Text("Recibimos de \(paciente) la cantidad de").font(.system(size: 13))
            Text(Dinero.texto(pago.monto)).font(.system(size: 30, weight: .bold))
            VStack(alignment: .leading, spacing: 4) {
                Text("Forma de pago: \(pago.forma.nombre)\(pago.referencia.map { " (\($0))" } ?? "")")
                if let p = presupuesto {
                    Text("Concepto: abono al \(p.titulo.lowercased()) de \(Dinero.texto(p.total))")
                    if let pagado, let resta {
                        Text("Pagado a la fecha: \(Dinero.texto(pagado)) · Saldo pendiente: \(Dinero.texto(resta))")
                    }
                } else if let n = pago.notas {
                    Text("Concepto: \(n)")
                }
            }
            .font(.system(size: 12))
            Text("Este recibo no es un comprobante fiscal. Si necesitas factura, solicítala en recepción.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(40)
        .foregroundStyle(.black)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}

/// Módulo "Presupuestos": todos los de la clínica, con lo que falta cobrar.
struct PresupuestosView: View {
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    @Environment(AgendaStore.self) private var agenda
    @State private var filtro = Filtro.cobranza
    @State private var abierto: Presupuesto?
    @State private var busqueda = ""

    enum Filtro: String, CaseIterable { case cobranza = "Cobranza", porCobrar = "Por cobrar", pendientes = "Sin respuesta", todos = "Todos" }

    private func paciente(_ id: UUID) -> Paciente? { agenda.pacientes.first { $0.id == id } }

    private var lista: [Presupuesto] {
        cobros.presupuestos.filter { p in
            let pasa = switch filtro {
            case .cobranza, .porCobrar: cobros.resta(p) > 0
            case .pendientes: p.estado == .pendiente
            case .todos: true
            }
            guard pasa else { return false }
            if busqueda.isEmpty { return true }
            return PreciosStore.normalizar(paciente(p.pacienteId)?.nombreCompleto ?? "").contains(PreciosStore.normalizar(busqueda))
        }
    }

    @ViewBuilder private var cobranza: some View {
        let todos = cobros.cobranza(dias: 7).filter { c in
            busqueda.isEmpty || PreciosStore.normalizar(paciente(c.presupuesto.pacienteId)?.nombreCompleto ?? "").contains(PreciosStore.normalizar(busqueda))
        }
        let grupos: [(String, [CobrosStore.Cobro])] = [
            ("Atrasados", todos.filter { $0.estado.vencida }),
            ("Hoy", todos.filter { $0.estado.esHoy }),
            ("Próximos 7 días", todos.filter { !$0.estado.vencida && !$0.estado.esHoy }),
        ]
        if todos.isEmpty {
            Section { Text("No hay cobros pendientes esta semana.").foregroundStyle(.secondary) }
        }
        ForEach(grupos.filter { !$0.1.isEmpty }, id: \.0) { titulo, lista in
            Section {
                ForEach(lista) { c in
                    if let pac = paciente(c.presupuesto.pacienteId) {
                        FilaCobro(cobro: c, paciente: pac) { abierto = c.presupuesto }
                    }
                }
            } header: {
                HStack {
                    Text(titulo).foregroundStyle(titulo == "Atrasados" ? .red : .secondary)
                    Spacer()
                    Text(Dinero.texto(lista.reduce(Decimal(0)) { $0 + $1.estado.pendiente }))
                }
            }
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Filtro", selection: $filtro) {
                    ForEach(Filtro.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } footer: {
                if (filtro == .porCobrar || filtro == .cobranza) && sesion.veTotalesDinero {
                    let total = cobros.presupuestos.reduce(Decimal(0)) { $0 + cobros.resta($1) }
                    Text("Por cobrar en total: \(Dinero.texto(total))").font(.subheadline.weight(.semibold))
                }
            }
            if filtro == .cobranza {
                cobranza
            } else {
            Section {
                if lista.isEmpty {
                    Text(filtro == .porCobrar ? "Nadie debe nada." : "No hay presupuestos.").foregroundStyle(.secondary)
                }
                ForEach(lista) { p in
                    Button { abierto = p } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(paciente(p.pacienteId)?.nombreCompleto ?? "Paciente").font(.headline)
                            FilaPresupuesto(presupuesto: p, doctor: agenda.doctores.first { $0.id == p.doctorId }?.nombre)
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text(filtro.rawValue)
            }
            }
        }
        .sheet(item: $abierto) { p in
            if let pac = paciente(p.pacienteId) { PresupuestoView(paciente: pac, presupuesto: p) }
        }
        .searchable(text: $busqueda, prompt: "Buscar paciente")
        .navigationTitle("Presupuestos")
        .refreshable { cobros.cargado = false; await cobros.cargar() }
        .task { if !cobros.cargado { await cobros.cargar() } }
        .overlay {
            if let e = cobros.error {
                ContentUnavailableView("No se pudo cargar", systemImage: "exclamationmark.triangle", description: Text(e))
            }
        }
    }
}


struct FilaCobro: View {
    @Environment(CobrosStore.self) private var cobros
    let cobro: CobrosStore.Cobro
    let paciente: Paciente
    var abrir: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: abrir) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(paciente.nombreCompleto).font(.body.weight(.medium))
                    Text(detalle).font(.caption).foregroundStyle(cobro.estado.vencida ? .red : .secondary)
                    if let r = cobros.ultimoRecordatorio(paciente: paciente.id), let f = r.enviadoEn {
                        Text("Recordado \(f.formatted(.relative(presentation: .named)))").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Text(Dinero.texto(cobro.estado.pendiente)).font(.body.weight(.semibold)).monospacedDigit()
            BotonRecordar(cobro: cobro, paciente: paciente, compacto: true)
        }
    }

    private var detalle: String {
        let e = cobro.estado
        let cuando = e.vencida ? "atrasado \(e.atraso) \(e.atraso == 1 ? "día" : "días")"
            : e.esHoy ? "toca hoy" : e.cuota.dia.formatted(.dateTime.weekday(.wide).day())
        return "\(e.etiqueta) · \(cuando)"
    }
}
