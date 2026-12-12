import SwiftUI

/// Sección del expediente (pestaña Dientes) con los presupuestos del paciente.
struct PresupuestosSeccion: View {
    let store: ExpedienteStore
    @Environment(SesionStore.self) private var sesion
    @Environment(AgendaStore.self) private var agenda
    @Environment(PreciosStore.self) private var precios
    @Environment(CobrosStore.self) private var cobros
    @State private var abierto: Presupuesto?

    private var doctorInicial: UUID? {
        if sesion.rol == .doctor, let d = sesion.perfil?.doctorId { return d }
        // El doctor de la próxima o última cita del paciente; si no, el primero.
        let citas = agenda.citas.filter { $0.pacienteId == store.paciente.id }.sorted { $0.inicio > $1.inicio }
        return citas.first?.doctorId ?? agenda.doctores.first { !precios.de($0.id).isEmpty }?.id ?? agenda.doctores.first?.id
    }

    var body: some View {
        Section {
            if !store.planTratamiento.isEmpty, let d = doctorInicial {
                Button {
                    abierto = store.borradorPresupuesto(doctor: d, precios: precios.de(d))
                } label: {
                    Label("Hacer presupuesto del plan", systemImage: "doc.text.fill").font(.body.weight(.semibold))
                }
            }
            ForEach(cobros.presupuestos(de: store.paciente.id)) { p in
                Button { abierto = p } label: { FilaPresupuesto(presupuesto: p, doctor: agenda.doctores.first { $0.id == p.doctorId }?.nombre) }
                    .tint(.primary)
            }
            if cobros.presupuestos(de: store.paciente.id).isEmpty && store.planTratamiento.isEmpty {
                Text("Marca en el odontograma lo que hay por hacer y desde aquí armas el presupuesto.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        } header: {
            Text("Presupuestos")
                .sheet(item: $abierto) { p in PresupuestoView(paciente: store.paciente, presupuesto: p, expediente: store) }
        }
        .task {
            if !precios.cargado { await precios.cargar() }
            if !cobros.cargado { await cobros.cargar() }
        }
    }
}

struct FilaPresupuesto: View {
    @Environment(CobrosStore.self) private var cobros
    let presupuesto: Presupuesto
    let doctor: String?
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(presupuesto.titulo).font(.body.weight(.medium))
                Text([presupuesto.creadoEn?.formatted(.dateTime.day().month(.abbreviated).year()), doctor.map { "Dr(a). \($0)" },
                      "\(presupuesto.partidas.count) conceptos"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text(Dinero.texto(presupuesto.total)).monospacedDigit()
                let resta = cobros.resta(presupuesto)
                if resta > 0 {
                    Text("Resta \(Dinero.texto(resta))").font(.caption.weight(.semibold)).foregroundStyle(.orange)
                } else {
                    EtiquetaEstado(presupuesto: presupuesto, pagado: presupuesto.estado == .aceptado && cobros.pagado(presupuesto) > 0)
                }
            }
        }
    }
}

struct EtiquetaEstado: View {
    let presupuesto: Presupuesto
    var pagado = false
    private var estilo: (String, Color) {
        if presupuesto.vencido { return ("Vencido", .gray) }
        if pagado { return ("Pagado", .green) }
        return switch presupuesto.estado {
        case .pendiente: ("Pendiente", .orange)
        case .aceptado: ("Aceptado", .green)
        case .rechazado: ("Rechazado", .red)
        case .cancelado: ("Cancelado", .gray)
        }
    }
    var body: some View {
        let (texto, color) = estilo
        Text(texto).font(.caption.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 2)
            .background(color.opacity(0.12), in: .capsule)
    }
}

/// Crear, editar (si está pendiente), responder y compartir un presupuesto.
struct PresupuestoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionStore.self) private var sesion
    @Environment(AgendaStore.self) private var agenda
    @Environment(PreciosStore.self) private var precios
    @Environment(CobrosStore.self) private var cobros
    let paciente: Paciente
    /// Solo desde el expediente: permite volver a poner precios al cambiar de doctor.
    let expediente: ExpedienteStore?
    @State var presupuesto: Presupuesto
    @State private var descuentoPorcentaje = false
    @State private var descuentoTexto: Decimal?
    @State private var guardando = false
    @State private var agregando = false
    @State private var pdf: URL?
    @State private var confirmar: EstadoPresupuesto?
    @State private var cobrando = false
    @State private var aceptando = false
    @State private var corrigiendo = false
    @State private var motivoCorreccion = ""
    @State private var ajustandoPlan = false
    @State private var pagoAbierto: Pago?

    init(paciente: Paciente, presupuesto: Presupuesto, expediente: ExpedienteStore? = nil) {
        self.paciente = paciente
        self.expediente = expediente
        _presupuesto = State(initialValue: presupuesto)
        _descuentoTexto = State(initialValue: presupuesto.descuento > 0 ? presupuesto.descuento : nil)
    }

    private var nuevo: Bool { !cobros.presupuestos.contains { $0.id == presupuesto.id } }
    /// Recepción solo consulta y cobra; el presupuesto lo arman y responden doctores y admin.
    private var editable: Bool { presupuesto.editable && sesion.puedeEditarExpediente }
    private var listaPrecios: [Precio] { precios.de(presupuesto.doctorId).filter { $0.precio != nil } }
    private var sinPrecio: Int { presupuesto.partidas.filter { $0.precioUnitario == 0 }.count }
    private var doctorNombre: String { agenda.doctores.first { $0.id == presupuesto.doctorId }?.nombre ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if editable && sesion.rol == .admin {
                        Picker("Doctor", selection: $presupuesto.doctorId) {
                            ForEach(agenda.doctores) { Text($0.nombre).tag($0.id) }
                        }
                    } else {
                        LabeledContent("Doctor", value: doctorNombre)
                    }
                    if !editable { LabeledContent("Estado") { EtiquetaEstado(presupuesto: presupuesto) } }
                }

                Section {
                    ForEach($presupuesto.partidas) { $p in
                        FilaPartida(partida: $p, precios: listaPrecios, editable: editable)
                    }
                    .onDelete(perform: editable ? { presupuesto.partidas.remove(atOffsets: $0) } : nil)
                    if editable {
                        Button("Agregar concepto", systemImage: "plus") { agregando = true }
                    }
                } header: {
                    Text("Conceptos")
                } footer: {
                    if editable && sinPrecio > 0 {
                        Text("\(sinPrecio) concepto(s) sin precio. Toca el precio para escribirlo o elige un procedimiento de la lista de \(doctorNombre).")
                            .foregroundStyle(.orange)
                    }
                }

                Section("Total") {
                    LabeledContent("Subtotal", value: Dinero.texto(presupuesto.subtotal))
                    if editable {
                        HStack {
                            Text("Descuento")
                            Spacer()
                            TextField(descuentoPorcentaje ? "0 %" : "$0", value: $descuentoTexto, format: .number.precision(.fractionLength(0...2)))
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 110)
                            Picker("", selection: $descuentoPorcentaje) {
                                Text("$").tag(false)
                                Text("%").tag(true)
                            }
                            .pickerStyle(.segmented).frame(width: 90)
                        }
                    } else if presupuesto.descuento > 0 {
                        LabeledContent("Descuento", value: "−" + Dinero.texto(presupuesto.descuento))
                    }
                    LabeledContent("Total") {
                        Text(Dinero.texto(presupuesto.total)).font(.title3.weight(.bold)).foregroundStyle(.primary)
                    }
                }

                Section {
                    if editable {
                        DatePicker("Vigente hasta", selection: Binding(get: { presupuesto.vigencia },
                                                                        set: { presupuesto.vigenteHasta = Presupuesto.formato.string(from: $0) }),
                                   displayedComponents: .date)
                        TextField("Notas para el paciente (opcional)", text: Binding(get: { presupuesto.notas ?? "" },
                                                                                    set: { presupuesto.notas = $0.isEmpty ? nil : $0 }),
                                  axis: .vertical)
                    } else {
                        LabeledContent("Vigente hasta", value: presupuesto.vigencia.formatted(.dateTime.day().month(.wide).year()))
                        if let n = presupuesto.notas { Text(n) }
                    }
                }

                if presupuesto.estado == .aceptado {
                    Section {
                        LabeledContent("Pagado", value: Dinero.texto(cobros.pagado(presupuesto)))
                        LabeledContent("Resta") {
                            Text(Dinero.texto(cobros.resta(presupuesto))).font(.title3.weight(.bold))
                                .foregroundStyle(cobros.resta(presupuesto) > 0 ? .orange : .green)
                        }
                        if cobros.resta(presupuesto) > 0 {
                            Button { cobrando = true } label: {
                                Label("Registrar pago", systemImage: "plus.circle.fill").font(.body.weight(.semibold))
                            }
                        }
                        if let c = cobros.proximaCuota(presupuesto) {
                            BotonRecordar(cobro: .init(presupuesto: presupuesto, estado: c), paciente: paciente)
                        }
                        ForEach(cobros.pagos(delPresupuesto: presupuesto.id)) { p in
                            Button { pagoAbierto = p } label: { FilaPago(pago: p) }.tint(.primary)
                        }
                    } header: {
                        Text("Pagos")
                    }

                    Section {
                        ForEach(cobros.estadoCuotas(presupuesto)) { FilaCuota(estado: $0) }
                        if cobros.resta(presupuesto) > 0 {
                            Button("Ajustar plan de pagos", systemImage: "calendar.badge.clock") { ajustandoPlan = true }
                        }
                    } header: {
                        Text("Plan de pagos")
                    } footer: {
                        if cobros.estadoCuotas(presupuesto).first?.cuota.supuesta == true {
                            Text("No tiene plan: se espera el pago completo. Ajústalo si va a pagar en partes.")
                        }
                    }
                }

                if !nuevo && sesion.puedeEditarExpediente {
                    Section {
                        if let pdf, sinPrecio == 0 {
                            ShareLink(item: pdf) { Label("Enviar PDF (WhatsApp, correo…)", systemImage: "square.and.arrow.up") }
                        } else if sinPrecio > 0 {
                            Label("Ponle precio a todo para poder enviarlo", systemImage: "square.and.arrow.up")
                                .foregroundStyle(.secondary)
                        }
                        if presupuesto.estado == .pendiente {
                            Button("El paciente lo aceptó", systemImage: "checkmark.circle") { aceptando = true }
                            Button("El paciente lo rechazó", systemImage: "xmark.circle", role: .destructive) { confirmar = .rechazado }
                        } else if presupuesto.estado == .aceptado {
                            Button("Corregir presupuesto", systemImage: "pencil.circle") { corrigiendo = true }
                            if cobros.pagado(presupuesto) == 0 {
                                Button("Cancelar presupuesto", systemImage: "nosign", role: .destructive) { confirmar = .cancelado }
                            }
                        }
                    } footer: {
                        if presupuesto.estado == .pendiente {
                            Text("Al marcarlo como aceptado o rechazado ya no se puede editar.")
                        } else if presupuesto.estado == .aceptado {
                            Text("Corregir lo regresa a pendiente para arreglar conceptos o precios. Los pagos se conservan y al aceptarlo de nuevo se rehace el plan de pagos. Queda registrado quién lo corrigió y por qué.")
                        }
                    }
                }
            }
            .navigationTitle(presupuesto.titulo)
            .navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $cobrando) {
                RegistrarPagoView(paciente: paciente, presupuestoInicial: presupuesto.id)
            }
            .sheet(item: $pagoAbierto) { p in PagoView(pago: p, paciente: paciente) }
            .sheet(isPresented: $aceptando) {
                PlanPagosView(presupuesto: presupuesto, titulo: "¿Cómo va a pagar?",
                              boton: "Confirmar: aceptó \(Dinero.texto(presupuesto.total))") { lineas in
                    guard let r = await cobros.responder(presupuesto, .aceptado) else { return false }
                    presupuesto = r
                    pdf = generarPDF()
                    return await cobros.guardarPlan(r, lineas: lineas)
                }
            }
            .alert("¿Corregir el presupuesto?", isPresented: $corrigiendo) {
                TextField("Motivo (ej. precio equivocado)", text: $motivoCorreccion)
                Button("Regresar a pendiente") {
                    let m = motivoCorreccion.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !m.isEmpty else { return }
                    Task {
                        if let r = await cobros.corregir(presupuesto, motivo: m) { presupuesto = r; pdf = nil; motivoCorreccion = "" }
                    }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Vuelve a quedar pendiente para editarlo. Escribe por qué.")
            }
            .sheet(isPresented: $ajustandoPlan) {
                PlanPagosView(presupuesto: presupuesto, titulo: "Ajustar plan", boton: "Guardar plan",
                              lineasIniciales: cobros.estadoCuotas(presupuesto).filter { !$0.cuota.supuesta }
                                .map { PlanPagos.Linea(fecha: $0.cuota.dia, monto: $0.cuota.monto, citaId: $0.cuota.citaId) }) { lineas in
                    await cobros.guardarPlan(presupuesto, lineas: lineas)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .keyboard) {
                    HStack { Spacer(); Button("Listo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
                }
                if editable {
                    ToolbarItem(placement: .confirmationAction) {
                        if guardando { ProgressView() } else {
                            Button("Guardar", systemImage: "checkmark") { Task { await guardar() } }
                                .disabled(presupuesto.partidas.isEmpty)
                        }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: descuentoTexto) { aplicarDescuento() }
            .onChange(of: descuentoPorcentaje) { aplicarDescuento() }
            .onChange(of: presupuesto.partidas) { aplicarDescuento(); pdf = nil }
            .onChange(of: presupuesto.doctorId) { if editable { expediente?.repreciar(&presupuesto, precios: listaPrecios) } }
            .sheet(isPresented: $agregando) {
                AgregarConceptoView(precios: listaPrecios) { p in
                    presupuesto.partidas.append(Partida(clinicaId: presupuesto.clinicaId, presupuestoId: presupuesto.id,
                                                        precioId: p.id, descripcion: p.nombre, precioUnitario: p.precio ?? 0))
                }
            }
            .confirmationDialog(confirmar.map(textoConfirmar) ?? "", isPresented: Binding(get: { confirmar != nil }, set: { if !$0 { confirmar = nil } }),
                                titleVisibility: .visible) {
                if let e = confirmar {
                    Button(e == .aceptado ? "Sí, lo aceptó" : e == .rechazado ? "Sí, lo rechazó" : "Cancelar presupuesto",
                           role: e == .aceptado ? nil : .destructive) {
                        Task { if let r = await cobros.responder(presupuesto, e) { presupuesto = r; pdf = generarPDF() } }
                    }
                }
            }
            .onAppear { if !nuevo { pdf = generarPDF() } }
        }
    }

    private func textoConfirmar(_ e: EstadoPresupuesto) -> String {
        switch e {
        case .aceptado: "¿El paciente aceptó el presupuesto por \(Dinero.texto(presupuesto.total))?"
        case .rechazado: "¿El paciente rechazó el presupuesto?"
        default: "¿Cancelar este presupuesto aceptado?"
        }
    }

    private func aplicarDescuento() {
        guard editable else { return }
        let v = descuentoTexto ?? 0
        presupuesto.descuento = descuentoPorcentaje ? (presupuesto.subtotal * min(v, 100) / 100).rounded() : min(v, presupuesto.subtotal)
    }

    private func guardar() async {
        guardando = true
        defer { guardando = false }
        if let r = await cobros.guardar(presupuesto) {
            presupuesto = r
            pdf = generarPDF()
        }
    }

    @MainActor private func generarPDF() -> URL? {
        let vista = PresupuestoPDF(presupuesto: presupuesto, clinica: sesion.clinica?.nombre ?? "Diseño Dental",
                                   paciente: paciente.nombreCompleto, doctor: doctorNombre)
        return HojaPDF.generar(vista, nombre: "Presupuesto \(presupuesto.folio.map(String.init) ?? "") \(paciente.nombreCompleto)")
    }
}

struct FilaPartida: View {
    @Binding var partida: Partida
    let precios: [Precio]
    let editable: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if let d = partida.diente {
                    Text("\(d)").font(.caption.weight(.bold)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: .capsule)
                }
                if editable && !precios.isEmpty {
                    Menu {
                        ForEach(precios) { p in
                            Button("\(p.nombre) · \(Dinero.texto(p.precio))") {
                                partida.precioId = p.id
                                let caras = partida.descripcion.range(of: " (").map { String(partida.descripcion[$0.lowerBound...]) } ?? ""
                                partida.descripcion = p.nombre + caras
                                partida.precioUnitario = p.precio ?? 0
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(partida.descripcion).multilineTextAlignment(.leading)
                            Image(systemName: "chevron.up.chevron.down").font(.caption2)
                        }
                        .foregroundStyle(.primary)
                    }
                } else {
                    Text(partida.descripcion)
                }
                Spacer()
            }
            HStack {
                if editable {
                    Stepper("× \(partida.cantidad)", value: $partida.cantidad, in: 1...99).fixedSize()
                    Spacer()
                    TextField("Precio", value: Binding(get: { partida.precioUnitario == 0 ? nil : partida.precioUnitario },
                                                      set: { partida.precioUnitario = $0 ?? 0 }),
                              format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(partida.precioUnitario == 0 ? Color.orange.opacity(0.15) : Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
                } else {
                    Text(partida.cantidad > 1 ? "\(partida.cantidad) × \(Dinero.texto(partida.precioUnitario))" : "")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(Dinero.texto(partida.importe)).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Elegir un procedimiento de la lista de precios del doctor.
struct AgregarConceptoView: View {
    @Environment(\.dismiss) private var dismiss
    let precios: [Precio]
    var alElegir: (Precio) -> Void
    @State private var busqueda = ""

    var body: some View {
        NavigationStack {
            List {
                if precios.isEmpty {
                    Text("Este doctor aún no tiene precios. Ponlos en Negocio → Precios.").foregroundStyle(.secondary)
                }
                ForEach(precios.filter { busqueda.isEmpty || PreciosStore.normalizar($0.nombre).contains(PreciosStore.normalizar(busqueda)) }) { p in
                    Button { alElegir(p); dismiss() } label: {
                        HStack {
                            Text(p.nombre).foregroundStyle(.primary)
                            Spacer()
                            Text(Dinero.texto(p.precio)).foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
            .searchable(text: $busqueda, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar procedimiento")
            .navigationTitle("Agregar concepto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } } }
        }
    }
}

/// Hoja carta para el PDF que se le manda al paciente.
struct PresupuestoPDF: View {
    let presupuesto: Presupuesto
    let clinica: String
    let paciente: String
    let doctor: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(clinica).font(.system(size: 22, weight: .bold))
                    Text("Presupuesto de tratamiento").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(presupuesto.folio.map { "Folio #\($0)" } ?? "").font(.system(size: 13, weight: .semibold))
                    Text((presupuesto.creadoEn ?? Date()).formatted(.dateTime.day().month(.wide).year())).font(.system(size: 12))
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 3) {
                Text("Paciente: \(paciente)")
                Text("Doctor(a): \(doctor)")
            }
            .font(.system(size: 12))

            VStack(spacing: 0) {
                HStack {
                    Text("Diente").frame(width: 50, alignment: .leading)
                    Text("Concepto")
                    Spacer()
                    Text("Cant.").frame(width: 40, alignment: .trailing)
                    Text("Precio").frame(width: 80, alignment: .trailing)
                    Text("Importe").frame(width: 90, alignment: .trailing)
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.vertical, 6)
                Divider()
                ForEach(presupuesto.partidas) { p in
                    HStack(alignment: .top) {
                        Text(p.diente.map(String.init) ?? "—").frame(width: 50, alignment: .leading)
                        Text(p.descripcion)
                        Spacer()
                        Text("\(p.cantidad)").frame(width: 40, alignment: .trailing)
                        Text(Dinero.texto(p.precioUnitario)).frame(width: 80, alignment: .trailing)
                        Text(Dinero.texto(p.importe)).frame(width: 90, alignment: .trailing)
                    }
                    .font(.system(size: 12))
                    .padding(.vertical, 6)
                    Divider()
                }
            }

            HStack {
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Subtotal: \(Dinero.texto(presupuesto.subtotal))").font(.system(size: 12))
                    if presupuesto.descuento > 0 {
                        Text("Descuento: −\(Dinero.texto(presupuesto.descuento))").font(.system(size: 12))
                    }
                    Text("Total: \(Dinero.texto(presupuesto.total))").font(.system(size: 16, weight: .bold))
                }
            }

            if let n = presupuesto.notas, !n.isEmpty {
                Text(n).font(.system(size: 12))
            }
            Text("Precios en pesos mexicanos. Presupuesto válido hasta el \(presupuesto.vigencia.formatted(.dateTime.day().month(.wide).year())). El plan puede cambiar según lo que se encuentre durante el tratamiento.")
                .font(.system(size: 10)).foregroundStyle(.secondary)
        }
        .padding(40)
        .foregroundStyle(.black)
        .background(.white)
        .environment(\.colorScheme, .light)
    }
}


/// Convierte una vista en un PDF tamaño carta en la carpeta temporal, listo para compartir.
enum HojaPDF {
    @MainActor static func generar(_ vista: some View, nombre: String) -> URL? {
        let renderer = ImageRenderer(content: vista.frame(width: 612))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(nombre.replacingOccurrences(of: "/", with: "-") + ".pdf")
        renderer.render { size, dibujar in
            var caja = CGRect(origin: .zero, size: CGSize(width: 612, height: max(size.height, 792)))
            guard let ctx = CGContext(url as CFURL, mediaBox: &caja, nil) else { return }
            ctx.beginPDFPage(nil)
            ctx.translateBy(x: 0, y: caja.height - size.height)
            dibujar(ctx)
            ctx.endPDFPage()
            ctx.closePDF()
        }
        return url
    }
}
