import SwiftUI

/// Alguien a quien contactar y por qué.
struct PendienteCRM: Identifiable, Hashable {
    var id: String { "\(motivo.rawValue)-\(paciente.id)-\(presupuesto?.id.uuidString ?? "")" }
    let paciente: Paciente
    let motivo: MotivoCRM
    let razon: String
    var presupuesto: Presupuesto?
    var orden: Double = 0
}

/// CRM: a quién escribir hoy para que regrese, con el mensaje listo, y de dónde llegan los pacientes.
struct CRMView: View {
    @Environment(CRMStore.self) private var crm
    @Environment(AgendaStore.self) private var agenda
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    @State private var abierto: PendienteCRM?

    private var hoy: Date { Date().inicioDelDia() }

    private func dias(_ d: Date) -> Int { Calendar.clinica.dateComponents([.day], from: d, to: Date()).day ?? 0 }
    private func hace(_ d: Date) -> String {
        let n = dias(d)
        if n >= 60 { return "hace \(n / 30) meses" }
        return n == 1 ? "hace 1 día" : "hace \(n) días"
    }

    var paraHoy: [PendienteCRM] {
        crm.paraHoy.compactMap { c in
            guard let p = agenda.paciente(c.pacienteId), p.estaActivo else { return nil }
            return PendienteCRM(paciente: p, motivo: c.motivo,
                                razon: "\(c.resultado.nombre) \(c.creadoEn.map(hace) ?? "")" + (c.nota.map { " · \($0)" } ?? ""),
                                presupuesto: c.presupuestoId.flatMap { id in cobros.presupuestos.first { $0.id == id } })
        }
    }

    /// Quien ya está en "Para hoy" no se repite en otras listas.
    private var yaParaHoy: Set<UUID> { Set(crm.paraHoy.map(\.pacienteId)) }

    var porRecuperar: [PendienteCRM] {
        let excluir = yaParaHoy
        return agenda.pacientesActivos.compactMap { p in
            guard !excluir.contains(p.id), let v = crm.visitas[p.id], v.visitas > 0, v.proximaCita == nil, let u = v.ultimaVisita,
                  !crm.enPausa(p.id, motivo: .recuperar) else { return nil }
            let d = dias(u)
            if d >= 180 { return PendienteCRM(paciente: p, motivo: .recuperar, razon: "Última visita \(hace(u))", orden: -Double(d)) }
            if v.visitas == 1, d >= 30 { return PendienteCRM(paciente: p, motivo: .recuperar, razon: "Vino una vez \(hace(u)) y no regresó", orden: -Double(d)) }
            return nil
        }
        .sorted { $0.orden > $1.orden }
    }

    var presupuestos: [PendienteCRM] {
        let excluir = yaParaHoy
        return cobros.presupuestos.compactMap { pr in
            guard !excluir.contains(pr.pacienteId), pr.estado == .pendiente, let c = pr.creadoEn, c < hoy.sumando(.day, -3), c > hoy.sumando(.day, -120),
                  crm.visitas[pr.pacienteId]?.proximaCita == nil,
                  !crm.enPausa(pr.pacienteId, motivo: .presupuesto), let p = agenda.paciente(pr.pacienteId) else { return nil }
            return PendienteCRM(paciente: p, motivo: .presupuesto, razon: "\(pr.titulo) de \(Dinero.texto(pr.total)), \(hace(c))",
                                presupuesto: pr, orden: NSDecimalNumber(decimal: pr.total).doubleValue)
        }
        .sorted { $0.orden > $1.orden }
    }

    var cumpleanos: [PendienteCRM] {
        let cal = Calendar.clinica
        let anio = cal.component(.year, from: hoy)
        return agenda.pacientesActivos.compactMap { p in
            guard let n = p.nacimiento, p.telefono != nil else { return nil }
            var comp = cal.dateComponents([.month, .day], from: n); comp.year = anio
            guard var cumple = cal.date(from: comp) else { return nil }
            if cumple < hoy { comp.year = anio + 1; cumple = cal.date(from: comp) ?? cumple }
            let faltan = cal.dateComponents([.day], from: hoy, to: cumple).day ?? 99
            guard faltan <= 7 else { return nil }
            if let c = crm.ultimo(p.id, motivo: .cumpleanos), let f = c.creadoEn, f > cumple.sumando(.day, -10) { return nil }
            let edad = cal.component(.year, from: cumple) - cal.component(.year, from: n)
            let cuando = faltan == 0 ? "hoy" : (faltan == 1 ? "mañana" : "el \(cumple.formatted(.dateTime.weekday(.wide)))")
            return PendienteCRM(paciente: p, motivo: .cumpleanos, razon: "Cumple \(edad) años \(cuando)", orden: -Double(faltan))
        }
        .sorted { $0.orden > $1.orden }
    }

    var body: some View {
        List {
            let hoyL = paraHoy, rec = porRecuperar, pres = presupuestos, cum = cumpleanos
            seccion("Para hoy", "Quedaste de volver a contactarlos.", hoyL)
            seccion("Por recuperar", "Sin cita agendada. Un mensaje a tiempo los regresa.", rec)
            seccion("Presupuestos por cerrar", "Pendientes de respuesta y sin cita.", pres)
            seccion("Cumpleaños esta semana", nil, cum)
            if crm.cargado, hoyL.isEmpty, rec.isEmpty, pres.isEmpty, cum.isEmpty {
                ContentUnavailableView("Nada pendiente", systemImage: "checkmark.circle",
                                       description: Text("Aquí aparecen los pacientes que conviene contactar para que regresen."))
            }
            origen
            Section {
                NavigationLink { HistorialCRMView() } label: { Label("Historial de contactos", systemImage: "clock") }
            }
        }
        .navigationTitle("CRM")
        .task {
            if !crm.cargado { await crm.cargar() }
            if !cobros.cargado { await cobros.cargar() }
        }
        .refreshable { await crm.cargar() }
        .sheet(item: $abierto) { p in ContactoCRMView(pendiente: p) }
        .alert("CRM", isPresented: Binding(get: { crm.error != nil }, set: { if !$0 { crm.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(crm.error ?? "") }
    }

    @ViewBuilder private func seccion(_ titulo: String, _ pie: String?, _ items: [PendienteCRM]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items.prefix(5)) { p in fila(p) }
                if items.count > 5 {
                    NavigationLink {
                        List { ForEach(items) { p in fila(p) } }
                            .navigationTitle(titulo).navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Text("Ver los \(items.count)").foregroundStyle(Color.marino)
                    }
                }
            } header: {
                HStack { Text(titulo); Spacer(); Text("\(items.count)").monospacedDigit() }
            } footer: {
                if let pie { Text(pie) }
            }
        }
    }

    private func fila(_ p: PendienteCRM) -> some View {
        Button { abierto = p } label: {
            HStack(spacing: 12) {
                Image(systemName: p.motivo.icono).foregroundStyle(Color.marino)
                    .frame(width: 34, height: 34).background(Color.marino.opacity(0.08), in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.paciente.nombreCompleto)
                    Text(p.razon).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Image(systemName: "message").foregroundStyle(Color.marino)
            }
        }
        .tint(.primary)
    }

    /// De dónde llegan y cuántos regresan (2 visitas o más).
    @ViewBuilder private var origen: some View {
        let pacientes = agenda.pacientesActivos
        let grupos = Dictionary(grouping: pacientes) { $0.comoNosConocio }
        let total = max(pacientes.count, 1)
        if pacientes.count >= 3 {
            Section {
                ForEach(ComoNosConocio.allCases.map(Optional.some) + [nil], id: \.self) { o in
                    let lista = grupos[o] ?? []
                    if !lista.isEmpty {
                        let regresan = lista.filter { (crm.visitas[$0.id]?.visitas ?? 0) >= 2 }.count
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(o?.nombre ?? "Sin dato")
                                Spacer()
                                Text("\(lista.count)").monospacedDigit().foregroundStyle(Color.marino).fontWeight(.semibold)
                            }
                            GeometryReader { g in
                                Capsule().fill(Color.marino.opacity(o == nil ? 0.25 : 1))
                                    .frame(width: max(g.size.width * Double(lista.count) / Double(total), 4), height: 6)
                            }
                            .frame(height: 6)
                            Text("\(Int(Double(regresan) / Double(lista.count) * 100))% regresó a una segunda visita")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                }
            } header: {
                Text("De dónde llegan")
            } footer: {
                Text("Se llena con \"Cómo nos conoció\" en la ficha del paciente.")
            }
        }
    }
}

// MARK: - Contactar

struct ContactoCRMView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(CRMStore.self) private var crm
    @Environment(SesionStore.self) private var sesion
    let pendiente: PendienteCRM
    @State private var mensaje = ""
    @State private var resultado: ResultadoCRM?
    @State private var nota = ""
    @State private var recordar = false
    @State private var fecha = Date().sumando(.day, 7)
    @State private var guardando = false

    private var nombre: String { pendiente.paciente.nombre.components(separatedBy: " ").first ?? pendiente.paciente.nombre }
    private var clinica: String { sesion.clinica?.nombre ?? "la clínica" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(pendiente.motivo.nombre, systemImage: pendiente.motivo.icono).font(.subheadline).foregroundStyle(.secondary)
                        Text(pendiente.paciente.nombreCompleto).font(.title3.weight(.semibold))
                        Text(pendiente.razon).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
                }
                if let tel = pendiente.paciente.telefono {
                    Section {
                        TextField("Mensaje", text: $mensaje, axis: .vertical).lineLimit(3...8)
                        HStack(spacing: 10) {
                            boton("WhatsApp", "message.fill") {
                                if let u = CuestionarioEnlace.whatsApp(telefono: tel, mensaje: mensaje) {
                                    openURL(u); if resultado == nil { elegir(.mensajeEnviado) }
                                }
                            }
                            boton("Llamar", "phone.fill") {
                                if let u = URL(string: "tel:\(tel.filter { $0.isNumber || $0 == "+" })") { openURL(u) }
                            }
                        }
                        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                    } header: {
                        Text("Mensaje")
                    }
                } else {
                    Section { Text("Este paciente no tiene teléfono registrado.").foregroundStyle(.secondary) }
                }
                Section("¿Qué pasó?") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(ResultadoCRM.allCases) { r in
                            Button { elegir(r) } label: {
                                Label(r.nombre, systemImage: r.icono).font(.subheadline)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading).padding(10)
                                    .background(resultado == r ? Color.marino : Color.marino.opacity(0.06), in: .rect(cornerRadius: 10))
                                    .foregroundStyle(resultado == r ? Color.white : Color.marino)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    TextField("Nota (opcional)", text: $nota)
                    Toggle("Volver a contactar", isOn: $recordar)
                    if recordar { DatePicker("El", selection: $fecha, in: Date()..., displayedComponents: .date) }
                }
            }
            .tint(.marino)
            .navigationTitle("Contactar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { guardar() }.disabled(resultado == nil || guardando)
                }
            }
            .onAppear { mensaje = plantilla }
        }
    }

    private func boton(_ t: String, _ i: String, _ accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Label(t, systemImage: i).font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(Color.marino, in: .rect(cornerRadius: 12)).foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func elegir(_ r: ResultadoCRM) {
        resultado = r
        if let d = r.diasParaRecordar { recordar = true; fecha = Date().sumando(.day, d) } else { recordar = false }
    }

    private var plantilla: String {
        switch pendiente.motivo {
        case .recuperar:
            "Hola \(nombre), te saludamos de \(clinica). Ya pasó un tiempo desde tu última visita y te recomendamos una revisión y limpieza. ¿Te agendamos una cita esta semana?"
        case .presupuesto:
            "Hola \(nombre), te escribimos de \(clinica) sobre tu plan de tratamiento. ¿Tienes alguna duda? Con gusto te ayudamos a agendar o a ver opciones de pago."
        case .cumpleanos:
            "¡Feliz cumpleaños, \(nombre)! Todo el equipo de \(clinica) te desea un gran día."
        case .otro:
            "Hola \(nombre), te saludamos de \(clinica)."
        }
    }

    private func guardar() {
        guard let resultado else { return }
        let clinica = pendiente.paciente.clinicaId
        guardando = true
        let c = ContactoCRM(clinicaId: clinica, pacienteId: pendiente.paciente.id, motivo: pendiente.motivo,
                            presupuestoId: pendiente.presupuesto?.id, resultado: resultado, nota: nota,
                            recordarEn: recordar ? Presupuesto.formato.string(from: fecha) : nil)
        Task {
            if await crm.registrar(c) { dismiss() }
            guardando = false
        }
    }
}

struct HistorialCRMView: View {
    @Environment(CRMStore.self) private var crm
    @Environment(AgendaStore.self) private var agenda
    @Environment(LaboratorioStore.self) private var lab
    var body: some View {
        List {
            if crm.contactos.isEmpty { Text("Todavía no hay contactos registrados.").foregroundStyle(.secondary) }
            ForEach(crm.contactos) { c in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: c.resultado.icono).foregroundStyle(Color.marino).frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(agenda.paciente(c.pacienteId)?.nombreCompleto ?? "Paciente")
                        Text([c.resultado.nombre, c.motivo.nombre, c.nota].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                        Text([lab.nombres[c.registradoPor ?? UUID()], c.creadoEn?.formatted(.dateTime.day().month().hour().minute())]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .navigationTitle("Historial").navigationBarTitleDisplayMode(.inline)
    }
}
