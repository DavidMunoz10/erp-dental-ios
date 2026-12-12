import SwiftUI

/// Mensaje de recordatorio de cita. Lo manda la persona desde WhatsApp; la app solo lo escribe.
enum RecordatorioCita {
    static func mensaje(cita: Cita, paciente: Paciente, doctor: Doctor?, clinica: Clinica?) -> String {
        let nombre = paciente.nombre.split(separator: " ").first.map(String.init) ?? paciente.nombre
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.timeZone = Calendar.clinica.timeZone
        f.dateFormat = "EEEE d 'de' MMMM"
        let h = DateFormatter()
        h.locale = Locale(identifier: "es_MX")
        h.timeZone = Calendar.clinica.timeZone
        h.dateFormat = "h:mm a"
        let cal = Calendar.clinica
        let cuando = cal.isDateInToday(cita.inicio) ? "hoy" : cal.isDateInTomorrow(cita.inicio) ? "mañana \(f.string(from: cita.inicio))" : "el \(f.string(from: cita.inicio))"
        var texto = "Hola \(nombre), te saludamos de \(clinica?.nombre ?? "Diseño Dental") 😊. Te recordamos tu cita \(cuando) a las \(h.string(from: cita.inicio))"
        if let d = doctor { texto += " con \(d.nombre.lowercased().hasPrefix("dr") ? d.nombre : "Dr(a). \(d.nombre)")" }
        texto += "."
        if let dir = clinica?.direccion, !dir.isEmpty { texto += "\n📍 \(dir)" }
        if let u = clinica?.ubicacionUrl, !u.isEmpty { texto += "\n\(u)" }
        texto += "\n\n¿Nos confirmas tu asistencia? Responde *SÍ* para confirmar, o escríbenos si necesitas cambiar el horario."
        return texto
    }
}

struct FilaRecordatorio: View {
    @Environment(AgendaStore.self) private var agenda
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    @Environment(\.openURL) private var openURL
    let cita: Cita
    let paciente: Paciente
    var abrir: () -> Void
    @State private var sinTelefono = false

    private var doctor: Doctor? { agenda.doctor(cita.doctorId) }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: abrir) {
                HStack(spacing: 12) {
                    Text(cita.inicio.formatted(date: .omitted, time: .shortened))
                        .font(.subheadline.weight(.semibold).monospacedDigit()).frame(width: 70, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(paciente.nombreCompleto).font(.body.weight(.medium))
                        HStack(spacing: 4) {
                            if let d = doctor { Circle().fill(d.colorUI).frame(width: 8, height: 8); Text(d.nombre) }
                            if let t = cita.tipo { Text("· \(t.nombre)") }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                        if sesion.puedeVer(.presupuestos), cobros.porCobrarHoy(paciente: paciente.id) > 0 {
                            Text("\(Image(systemName: "dollarsign.circle")) Cobrar hoy \(Dinero.texto(cobros.porCobrarHoy(paciente: paciente.id)))")
                                .font(.caption.weight(.semibold)).foregroundStyle(Color.marino)
                        }
                        if cita.estado != .programada {
                            Text("\(Image(systemName: cita.estado.icono)) \(cita.estado.nombre)").font(.caption.weight(.semibold)).foregroundStyle(Color.marino)
                        } else if let r = cita.recordadoEn {
                            Text("\(Image(systemName: "bell")) Recordada \(r.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            Button { recordar() } label: {
                Image(systemName: "message").font(.body).padding(9)
                    .background(Color.marino.opacity(0.08), in: .circle).foregroundStyle(Color.marino)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Recordar por WhatsApp")
        }
        .swipeActions(edge: .trailing) {
            if Calendar.clinica.isDateInToday(cita.inicio) && (cita.estado == .programada || cita.estado == .confirmada) {
                Button("Llegó", systemImage: "figure.walk.arrival") { Task { await agenda.cambiarEstado(cita, a: .llego) } }.tint(.gray)
            }
            if cita.estado == .programada {
                Button("Confirmó", systemImage: "checkmark") { Task { await agenda.cambiarEstado(cita, a: .confirmada) } }.tint(Color.marino)
            }
            if sesion.puedeEditar(cita) {
                Button("Canceló", systemImage: "xmark") { Task { await agenda.cambiarEstado(cita, a: .cancelada) } }.tint(.red)
            }
        }
        .alert("Sin teléfono", isPresented: $sinTelefono) { Button("OK", role: .cancel) {} } message: {
            Text("\(paciente.nombre) no tiene un celular registrado. Agrégalo en su ficha.")
        }
    }

    private func recordar() {
        let texto = RecordatorioCita.mensaje(cita: cita, paciente: paciente, doctor: doctor, clinica: sesion.clinica)
        guard let tel = paciente.telefono, let url = CuestionarioEnlace.whatsApp(telefono: tel, mensaje: texto) else {
            sinTelefono = true; return
        }
        openURL(url)
        Task { await agenda.marcarRecordada(cita) }
    }
}


/// Lo primero que ven asistentes y admin: citas de hoy, recordatorios de mañana y cobros del día.
struct DashboardView: View {
    @Environment(AgendaStore.self) private var agenda
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    @Environment(LaboratorioStore.self) private var lab
    @Environment(InventarioStore.self) private var inv
    @State private var productoAbierto: UUID?
    @State private var ordenAbierta: UUID?
    @State private var pacienteAbierto: UUID?
    @State private var presupuestoAbierto: Presupuesto?
    @State private var detalle: DetalleTarjeta?

    private var hoy: Date { Date().inicioDelDia() }
    private func delDia(_ dia: Date) -> [Cita] {
        let todas = agenda.citasParaRecordar(dia)
        guard sesion.rol == .doctor, let d = sesion.perfil?.doctorId else { return todas }
        return todas.filter { $0.doctorId == d }
    }

    var body: some View {
        let citasHoy = delDia(hoy)
        let manana = delDia(hoy.sumando(.day, 1))
        let porRecordar = manana.filter { $0.recordadoEn == nil && $0.estado == .programada }
        let cobrosHoy = sesion.puedeVer(.presupuestos) ? cobros.cobranza(dias: 0) : []
        List {
            Section {
                HStack(spacing: 10) {
                    Indicador(valor: "\(citasHoy.count)", titulo: "Citas hoy", icono: "calendar") { detalle = .hoy }
                    Indicador(valor: "\(porRecordar.count)", titulo: "Por recordar", icono: "bell.badge") { detalle = .recordar }
                    if sesion.puedeVer(.presupuestos) {
                        Indicador(valor: "\(Set(cobrosHoy.map(\.presupuesto.pacienteId)).count)", titulo: "Cobrar hoy",
                                  icono: "dollarsign.circle") { detalle = .cobrar }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text({ let t = Date().formatted(.dateTime.weekday(.wide).day().month(.wide)); return t.prefix(1).uppercased() + t.dropFirst() }())
                    .font(.title3.weight(.semibold)).foregroundStyle(.primary).textCase(nil)
            }

            Section {
                if citasHoy.isEmpty { Text("No hay citas hoy.").foregroundStyle(.secondary) }
                ForEach(citasHoy) { fila($0) }
            } header: {
                Text("Hoy")
            } footer: {
                if !citasHoy.isEmpty { Text("Toca un paciente para ver su ficha. Desliza a la izquierda: Llegó, Confirmó o Canceló.") }
            }

            Section {
                if manana.isEmpty { Text("No hay citas mañana.").foregroundStyle(.secondary) }
                ForEach(porRecordar + manana.filter { !porRecordar.contains($0) }) { fila($0) }
            } header: {
                HStack {
                    Text("Mañana")
                    Spacer()
                    if !manana.isEmpty {
                        Text("\(manana.filter { $0.recordadoEn != nil }.count) de \(manana.count) recordadas")
                    }
                }
            } footer: {
                if !manana.isEmpty { Text("El botón de mensaje abre WhatsApp con el mensaje listo. Cuando conteste, desliza: Confirmó o Canceló.") }
            }

            if sesion.puedeVer(.laboratorio), !lab.porRevisar.isEmpty {
                Section {
                    ForEach(lab.porRevisar) { o in
                        Button { ordenAbierta = o.id } label: { FilaOrdenLab(orden: o, mostrarLab: true) }.tint(.primary)
                    }
                } header: {
                    Text("Laboratorio")
                } footer: {
                    Text("Trabajos que no han llegado y su cita es pronto, o ya pasó la fecha prometida.")
                }
            }

            if sesion.puedeVer(.inventario), !inv.stockBajo.isEmpty {
                Section {
                    ForEach(inv.stockBajo.prefix(5)) { p in
                        Button { productoAbierto = p.id } label: { FilaProducto(producto: p) }.tint(.primary)
                    }
                } header: {
                    Text("Por pedir")
                } footer: {
                    Text(inv.stockBajo.count > 5 ? "Y \(inv.stockBajo.count - 5) más en Inventario." : "Material en su mínimo o agotado.")
                }
            }

            if !cobrosHoy.isEmpty {
                Section("Cobros de hoy y atrasados") {
                    ForEach(cobrosHoy) { c in
                        if let p = agenda.paciente(c.presupuesto.pacienteId) {
                            FilaCobro(cobro: c, paciente: p) { presupuestoAbierto = c.presupuesto }
                        }
                    }
                }
            }
        }
        .navigationTitle("Dashboard")
        .navigationDestination(item: $pacienteAbierto) { id in FichaPacienteView(pacienteId: id) }
        .navigationDestination(item: $ordenAbierta) { id in OrdenLabView(ordenId: id) }
        .navigationDestination(item: $productoAbierto) { id in ProductoView(productoId: id) }
        .sheet(item: $presupuestoAbierto) { pr in
            if let p = agenda.paciente(pr.pacienteId) { PresupuestoView(paciente: p, presupuesto: pr) }
        }
        .sheet(item: $detalle) { d in DetalleDashboardView(tipo: d) }
        .task { await agenda.cargarCitas(hoy..<hoy.sumando(.day, 2)) }
        .refreshable {
            await agenda.recargar()
            if sesion.puedeVer(.presupuestos) { await cobros.cargar() }
        }
    }

    @ViewBuilder private func fila(_ c: Cita) -> some View {
        if let p = agenda.paciente(c.pacienteId) {
            FilaRecordatorio(cita: c, paciente: p, abrir: { pacienteAbierto = p.id })
        }
    }
}

private struct Indicador: View {
    let valor: String
    let titulo: String
    let icono: String
    var accion: () -> Void
    var body: some View {
        Button(action: accion) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icono).font(.body.weight(.medium))
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .foregroundStyle(Color.marino)
                Text(valor).font(.title.weight(.semibold)).foregroundStyle(Color.marino).monospacedDigit()
                Text(titulo).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(.background, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

enum DetalleTarjeta: String, Identifiable { case hoy, recordar, cobrar; var id: String { rawValue } }

/// Lo que hay detrás de cada tarjeta del Dashboard.
struct DetalleDashboardView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(AgendaStore.self) private var agenda
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    let tipo: DetalleTarjeta
    @State private var pacienteAbierto: UUID?
    @State private var presupuestoAbierto: Presupuesto?
    @State private var cobrando: CobrosStore.Cobro?
    @State private var sinTelefono: String?

    private var hoy: Date { Date().inicioDelDia() }
    private func delDia(_ dia: Date) -> [Cita] {
        let todas = agenda.citasParaRecordar(dia)
        guard sesion.rol == .doctor, let d = sesion.perfil?.doctorId else { return todas }
        return todas.filter { $0.doctorId == d }
    }

    var body: some View {
        NavigationStack {
            List {
                switch tipo {
                case .hoy: citasDeHoy
                case .recordar: recordatorios
                case .cobrar: cobrosDeHoy
                }
            }
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } } }
            .navigationDestination(item: $pacienteAbierto) { id in FichaPacienteView(pacienteId: id) }
            .sheet(item: $presupuestoAbierto) { pr in
                if let p = agenda.paciente(pr.pacienteId) { PresupuestoView(paciente: p, presupuesto: pr) }
            }
            .sheet(item: $cobrando) { c in
                if let p = agenda.paciente(c.presupuesto.pacienteId) {
                    RegistrarPagoView(paciente: p, presupuestoInicial: c.presupuesto.id)
                }
            }
            .alert("Sin teléfono", isPresented: Binding(get: { sinTelefono != nil }, set: { if !$0 { sinTelefono = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text("\(sinTelefono ?? "") no tiene un celular registrado. Agrégalo en su ficha.") }
        }
    }

    private var titulo: String {
        switch tipo {
        case .hoy: "Citas de hoy"
        case .recordar: "Recordatorios de mañana"
        case .cobrar: "Cobrar hoy"
        }
    }

    // MARK: Citas de hoy

    @ViewBuilder private var citasDeHoy: some View {
        let citas = delDia(hoy)
        if citas.isEmpty { Text("No hay citas hoy.").foregroundStyle(.secondary) }
        let porEstado: [(String, [Cita])] = [
            ("Por llegar", citas.filter { $0.estado == .programada || $0.estado == .confirmada }),
            ("En la clínica", citas.filter { $0.estado == .llego }),
            ("Atendidas", citas.filter { $0.estado == .atendida || $0.estado == .noAsistio }),
        ]
        ForEach(porEstado.filter { !$0.1.isEmpty }, id: \.0) { t, lista in
            Section {
                ForEach(lista) { c in
                    if let p = agenda.paciente(c.pacienteId) { FilaRecordatorio(cita: c, paciente: p) { pacienteAbierto = p.id } }
                }
            } header: { Text("\(t) (\(lista.count))") }
        }
    }

    // MARK: Recordatorios de mañana

    @ViewBuilder private var recordatorios: some View {
        let citas = delDia(hoy.sumando(.day, 1))
        let pendientes = citas.filter { $0.recordadoEn == nil && $0.estado == .programada }
        let esperando = citas.filter { $0.recordadoEn != nil && $0.estado == .programada }
        let confirmadas = citas.filter { $0.estado != .programada }
        if citas.isEmpty {
            Text("No hay citas mañana.").foregroundStyle(.secondary)
        } else {
            Section {
                if let sig = pendientes.first, let p = agenda.paciente(sig.pacienteId) {
                    Button { recordar(sig, p) } label: {
                        HStack {
                            Image(systemName: "message.fill")
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Enviar a \(p.nombreCompleto)").font(.headline)
                                Text("\(citas.count - pendientes.count + 1) de \(citas.count) · \(sig.inicio.formatted(date: .omitted, time: .shortened))")
                                    .font(.caption)
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right")
                        }
                        .foregroundStyle(.white)
                        .padding(14)
                        .background(Color.marino, in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } else {
                    Label("Todas las citas de mañana ya se recordaron", systemImage: "checkmark.circle")
                        .foregroundStyle(Color.marino)
                }
            } footer: {
                Text("Abre WhatsApp con el mensaje listo; solo dale enviar y regresa a la app para mandar el siguiente.")
            }
            grupo("Por recordar", pendientes)
            grupo("Recordadas, sin respuesta", esperando,
                  pie: "Cuando conteste, desliza la cita a la izquierda: Confirmó o Canceló.")
            grupo("Confirmadas", confirmadas)
        }
    }

    @ViewBuilder private func grupo(_ t: String, _ citas: [Cita], pie: String? = nil) -> some View {
        if !citas.isEmpty {
            Section {
                ForEach(citas) { c in
                    if let p = agenda.paciente(c.pacienteId) { FilaRecordatorio(cita: c, paciente: p) { pacienteAbierto = p.id } }
                }
            } header: { Text("\(t) (\(citas.count))") } footer: { if let pie { Text(pie) } }
        }
    }

    private func recordar(_ c: Cita, _ p: Paciente) {
        let texto = RecordatorioCita.mensaje(cita: c, paciente: p, doctor: agenda.doctor(c.doctorId), clinica: sesion.clinica)
        guard let tel = p.telefono, let url = CuestionarioEnlace.whatsApp(telefono: tel, mensaje: texto) else {
            sinTelefono = p.nombre; return
        }
        openURL(url)
        Task { await agenda.marcarRecordada(c) }
    }

    // MARK: Cobros de hoy

    @ViewBuilder private var cobrosDeHoy: some View {
        let lista = cobros.cobranza(dias: 0)
        let porPaciente = Dictionary(grouping: lista, by: \.presupuesto.pacienteId)
        if lista.isEmpty {
            Label("Nadie tiene pagos pendientes para hoy", systemImage: "checkmark.circle").foregroundStyle(Color.marino)
        } else {
            Section {
                LabeledContent("\(porPaciente.count) \(porPaciente.count == 1 ? "paciente" : "pacientes")") {
                    Text(Dinero.texto(lista.reduce(Decimal(0)) { $0 + $1.estado.pendiente }))
                        .font(.title3.weight(.semibold)).foregroundStyle(Color.marino)
                }
            } footer: {
                Text("Toca para ver el presupuesto. Desliza a la izquierda para registrar el pago.")
            }
            Section {
                ForEach(lista) { c in
                    if let p = agenda.paciente(c.presupuesto.pacienteId) {
                        FilaCobro(cobro: c, paciente: p) { presupuestoAbierto = c.presupuesto }
                            .swipeActions {
                                Button("Cobrar", systemImage: "dollarsign.circle") { cobrando = c }.tint(Color.marino)
                            }
                    }
                }
            }
        }
    }
}
