import SwiftUI
import Charts

/// Indicadores para los dueños (doctores): focos rojos concretos, dinero del mes, pronóstico,
/// desempeño por doctor, pendientes y trabajos de técnico.
struct IndicadoresView: View {
    @Environment(CobrosStore.self) private var cobros
    @Environment(LaboratorioStore.self) private var lab
    @Environment(InventarioStore.self) private var inv
    @Environment(CasosStore.self) private var casos
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    @State private var ind = IndicadoresStore()
    @State private var lista: ListaFoco?
    @State private var verCobranza = false

    private let cal = Calendar.clinica
    private var hoy: Date { Date().inicioDelDia() }
    private var inicioMes: Date { cal.date(from: cal.dateComponents([.year, .month], from: Date()))! }
    private var finMes: Date { inicioMes.sumando(.month, 1) }
    private var diaDelMes: Int { cal.component(.day, from: Date()) }
    private var diasDelMes: Int { cal.range(of: .day, in: .month, for: Date())!.count }

    // MARK: Datos base

    private var pagos: [Pago] { (cobros.pagos + ind.pagosDemo).filter { !$0.cancelado } }
    private func enRango(_ d: Date, _ a: Date, _ b: Date) -> Bool { d >= a && d < b }
    private func ingresos(_ a: Date, _ b: Date) -> Decimal { pagos.filter { enRango($0.dia, a, b) }.reduce(0) { $0 + $1.monto } }
    private func gastos(_ a: Date, _ b: Date) -> Decimal {
        ind.gastos.filter { $0.canceladoEn == nil && enRango($0.dia, a, b) }.reduce(0) { $0 + $1.monto }
    }
    private var meses: [Date] { (0..<6).map { inicioMes.sumando(.month, $0 - 5) } }

    private var citasMes: [IndicadoresStore.CitaResumen] { ind.citas.filter { enRango($0.inicio, inicioMes, Date()) } }
    private var citasFuturas: [IndicadoresStore.CitaResumen] {
        ind.citas.filter { $0.inicio > Date() && ($0.estado == .programada || $0.estado == .confirmada) }
    }

    // MARK: Focos rojos

    enum ListaFoco: Identifiable {
        case presupuestos(String, String, [(Presupuesto, Decimal)])
        case ordenes([OrdenLab])
        case casos([CasoClinico])
        var id: String {
            switch self { case .presupuestos(let t, _, _): t; case .ordenes: "lab"; case .casos: "casos" }
        }
    }

    struct Foco: Identifiable {
        let id: String
        let icono: String
        let valor: String
        let titulo: String
        let detalle: String
        let accion: (() -> Void)?
    }

    private var focos: [Foco] {
        var f: [Foco] = []
        // 1. Pagos vencidos
        let atrasados = cobros.cobranza(dias: -1)
        if !atrasados.isEmpty {
            let total = atrasados.reduce(Decimal(0)) { $0 + $1.estado.pendiente }
            let n = Set(atrasados.map(\.presupuesto.pacienteId)).count
            let viejos = atrasados.filter { $0.estado.cuota.dia < hoy.sumando(.day, -30) }.reduce(Decimal(0)) { $0 + $1.estado.pendiente }
            f.append(Foco(id: "atrasado", icono: "clock.badge.exclamationmark", valor: Dinero.texto(total),
                          titulo: "Pagos vencidos de \(n) \(n == 1 ? "paciente" : "pacientes")",
                          detalle: viejos > 0 ? "\(Dinero.texto(viejos)) llevan más de 30 días: cada semana es más difícil cobrarlos." : "Mandar recordatorio hoy evita que se vuelvan incobrables.",
                          accion: { verCobranza = true }))
        }
        // 2. Tratamiento aceptado y sin cita próxima
        let futuros = Set(citasFuturas.compactMap(\.pacienteId))
        let sinCita = cobros.presupuestos.filter { $0.estado == .aceptado && cobros.resta($0) > 0 && !futuros.contains($0.pacienteId) }
        if !sinCita.isEmpty {
            let total = sinCita.reduce(Decimal(0)) { $0 + cobros.resta($1) }
            f.append(Foco(id: "sincita", icono: "calendar.badge.exclamationmark", valor: Dinero.texto(total),
                          titulo: "Aceptaron tratamiento y no tienen cita",
                          detalle: "\(sinCita.count) \(sinCita.count == 1 ? "paciente aceptó" : "pacientes aceptaron") pero no hay cita agendada. Es el dinero más fácil de recuperar: solo hay que llamarles.",
                          accion: { lista = .presupuestos("Sin cita próxima", "Por cobrar", sinCita.map { ($0, cobros.resta($0)) }) }))
        }
        // 3. Presupuestos sin respuesta
        let sinRespuesta = cobros.presupuestos.filter { $0.estado == .pendiente && ($0.creadoEn ?? Date()) < hoy.sumando(.day, -7) }
        if !sinRespuesta.isEmpty {
            let total = sinRespuesta.reduce(Decimal(0)) { $0 + $1.total }
            f.append(Foco(id: "sinrespuesta", icono: "doc.badge.clock", valor: Dinero.texto(total),
                          titulo: "Presupuestos sin respuesta hace más de una semana",
                          detalle: "\(sinRespuesta.count) \(sinRespuesta.count == 1 ? "presupuesto" : "presupuestos"). Un seguimiento a tiempo sube la aceptación.",
                          accion: { lista = .presupuestos("Sin respuesta", "Total", sinRespuesta.map { ($0, $0.total) }) }))
        }
        // 4. Inasistencias del mes
        let pasadas = citasMes.filter { $0.inicio < Date() }
        let faltas = pasadas.filter { $0.estado == .noAsistio || $0.estado == .cancelada }
        if pasadas.count >= 10, Double(faltas.count) / Double(pasadas.count) >= 0.1 {
            let pct = Int((Double(faltas.count) / Double(pasadas.count) * 100).rounded())
            let repetidos = Dictionary(grouping: ind.citas.filter { $0.estado == .noAsistio }, by: \.pacienteId).filter { $0.value.count >= 2 }.count
            f.append(Foco(id: "faltas", icono: "person.crop.circle.badge.xmark", valor: "\(pct)%",
                          titulo: "De las citas del mes no se atendieron",
                          detalle: "\(faltas.count) de \(pasadas.count) citas faltaron o se cancelaron. "
                              + (repetidos > 0 ? "\(repetidos) \(repetidos == 1 ? "paciente ha faltado" : "pacientes han faltado") 2 veces o más: pídeles confirmar un día antes." : "Recordar un día antes reduce las faltas."),
                          accion: nil))
        }
        // 4b. Casos clínicos activos sin cita
        if !casos.sinCita.isEmpty {
            let n = casos.sinCita.count
            f.append(Foco(id: "casos", icono: "cross.case", valor: "\(n)",
                          titulo: n == 1 ? "Tratamiento largo sin cita agendada" : "Tratamientos largos sin cita agendada",
                          detalle: "Casos clínicos activos (ortodoncia, implantes…) sin próxima cita. Si no se agendan, el tratamiento se queda a medias.",
                          accion: { lista = .casos(casos.sinCita) }))
        }
        // 5. Laboratorio
        if !lab.porRevisar.isEmpty {
            f.append(Foco(id: "lab", icono: "flask", valor: "\(lab.porRevisar.count)",
                          titulo: lab.porRevisar.count == 1 ? "Trabajo de laboratorio en riesgo" : "Trabajos de laboratorio en riesgo",
                          detalle: "No han llegado y la cita es pronto, o ya pasó la fecha prometida. Si no llegan, hay que reagendar.",
                          accion: { lista = .ordenes(lab.porRevisar) }))
        }
        // 6. Gastos que suben (mismo corte de días que el mes pasado)
        let mesPasado = inicioMes.sumando(.month, -1)
        let gAhora = gastos(inicioMes, Date())
        let gAntes = gastos(mesPasado, mesPasado.sumando(.day, diaDelMes))
        if gAntes > 0, gAhora - gAntes > 1_000, gAhora > gAntes * Decimal(1.25) {
            let pct = Int((NSDecimalNumber(decimal: (gAhora - gAntes) / gAntes).doubleValue * 100).rounded())
            f.append(Foco(id: "gastos", icono: "arrow.up.right", valor: "+\(pct)%",
                          titulo: "Gastos arriba del mes pasado",
                          detalle: "\(Dinero.texto(gAhora)) contra \(Dinero.texto(gAntes)) al mismo día del mes pasado. Revisa los gastos en Tesorería.",
                          accion: nil))
        }
        return f
    }

    // MARK: Vista

    var body: some View {
        List {
            Section {
                Text({ let t = Date().formatted(.dateTime.month(.wide).year()); return t.prefix(1).uppercased() + t.dropFirst() }())
                    .font(.headline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 20))
            }
            focosRojos
            dinero
            pronostico
            porDoctor
            pendientes
            tecnico
            inventario
        }
        .navigationTitle("Indicadores")
        .navigationDestination(for: OrdenLab.self) { o in OrdenLabView(ordenId: o.id) }
        .navigationDestination(for: Producto.self) { p in ProductoView(productoId: p.id) }
        .task {
            await ind.cargar()
            if !cobros.cargado { await cobros.cargar() }
            if !lab.cargado { await lab.cargar() }
            if !casos.cargado { await casos.cargar() }
        }
        .refreshable { await ind.cargar(); await cobros.cargar(); await lab.cargar() }
        .sheet(isPresented: $verCobranza) { DetalleDashboardView(tipo: .cobrar) }
        .sheet(item: $lista) { l in ListaFocoView(lista: l) }
        .alert("Error", isPresented: Binding(get: { ind.error != nil }, set: { if !$0 { ind.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(ind.error ?? "") }
    }

    @ViewBuilder private var focosRojos: some View {
        let f = focos
        Section {
            if f.isEmpty {
                Label("Sin focos rojos por ahora", systemImage: "checkmark.circle").foregroundStyle(Color.marino)
            }
            ForEach(f) { foco in
                let fila =
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: foco.icono)
                            .font(.body.weight(.medium)).foregroundStyle(.red)
                            .frame(width: 34, height: 34).background(Color.red.opacity(0.08), in: .circle)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(foco.valor).font(.title3.weight(.semibold)).monospacedDigit()
                            Text(foco.titulo).font(.subheadline.weight(.medium))
                            Text(foco.detalle).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        if foco.accion != nil {
                            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.vertical, 4)
                if let accion = foco.accion {
                    Button(action: accion) { fila }.tint(.primary)
                } else {
                    fila
                }
            }
        } header: {
            Text("Focos rojos")
        } footer: {
            if f.contains(where: { $0.accion != nil }) { Text("Toca uno para ver a quién atender.") }
        }
    }

    @ViewBuilder private var dinero: some View {
        let ing = ingresos(inicioMes, finMes)
        let gas = gastos(inicioMes, finMes)
        let mesPasado = inicioMes.sumando(.month, -1)
        let ingAntes = ingresos(mesPasado, mesPasado.sumando(.day, diaDelMes))
        Section {
            HStack(spacing: 10) {
                Cifra(titulo: "Ingresos", valor: Dinero.texto(ing), nota: comparacion(ing, ingAntes))
                Cifra(titulo: "Gastos", valor: Dinero.texto(gas), nota: nil)
                Cifra(titulo: "Utilidad", valor: Dinero.texto(ing - gas), nota: nil, rojo: ing - gas < 0)
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            Chart {
                ForEach(meses, id: \.self) { m in
                    let fin = m.sumando(.month, 1)
                    BarMark(x: .value("Mes", m, unit: .month), y: .value("Monto", NSDecimalNumber(decimal: ingresos(m, fin)).doubleValue))
                        .foregroundStyle(by: .value("Tipo", "Ingresos"))
                        .position(by: .value("Tipo", "Ingresos"))
                    BarMark(x: .value("Mes", m, unit: .month), y: .value("Monto", NSDecimalNumber(decimal: gastos(m, fin)).doubleValue))
                        .foregroundStyle(by: .value("Tipo", "Gastos"))
                        .position(by: .value("Tipo", "Gastos"))
                }
            }
            .chartForegroundStyleScale(["Ingresos": Color.marino, "Gastos": Color.marino.opacity(0.3)])
            .chartXAxis { AxisMarks(values: .stride(by: .month)) { _ in AxisValueLabel(format: .dateTime.month(.abbreviated)) } }
            .chartYAxis { AxisMarks { v in AxisGridLine(); AxisValueLabel { if let d = v.as(Double.self) { Text(abreviado(d)) } } } }
            .frame(height: 180)
            .padding(.vertical, 6)
        } header: {
            Text("Dinero del mes")
        } footer: {
            Text("Ingresos son los pagos registrados; gastos, los de Tesorería. El mes actual va al día de hoy.")
        }
    }

    @ViewBuilder private var pronostico: some View {
        let ing = ingresos(inicioMes, finMes)
        let pendientes = cobros.presupuestos.filter { cobros.resta($0) > 0 }.flatMap { cobros.estadoCuotas($0) }.filter { !$0.pagada }
        let restoMes = pendientes.filter { $0.cuota.dia >= hoy && $0.cuota.dia < finMes }.reduce(Decimal(0)) { $0 + $1.pendiente }
        let prox30 = pendientes.filter { $0.cuota.dia >= hoy && $0.cuota.dia < hoy.sumando(.day, 30) }.reduce(Decimal(0)) { $0 + $1.pendiente }
        let ritmo = diaDelMes > 0 ? ing / Decimal(diaDelMes) * Decimal(diasDelMes) : 0
        let citasSemana = citasFuturas.filter { $0.inicio < hoy.sumando(.day, 7) }.count
        Section {
            LabeledContent("Cierre del mes al ritmo actual") { Text(Dinero.texto(ritmo.redondeado)).fontWeight(.semibold).foregroundStyle(Color.marino) }
            LabeledContent("Programado por cobrar este mes", value: Dinero.texto(restoMes))
            LabeledContent("Programado próximos 30 días", value: Dinero.texto(prox30))
            LabeledContent("Citas en los próximos 7 días", value: "\(citasSemana)")
        } header: {
            Text("Pronóstico")
        } footer: {
            Text("\"Al ritmo actual\" proyecta lo cobrado hasta hoy al mes completo. Lo programado sale de los planes de pago.")
        }
    }

    @ViewBuilder private var porDoctor: some View {
        let hace90 = hoy.sumando(.day, -90)
        let doctores = agenda.doctores.filter(\.activo)
        if !doctores.isEmpty {
            Section {
                ForEach(doctores) { d in
                    let presupuestosD = cobros.presupuestos.filter { $0.doctorId == d.id && ($0.creadoEn ?? Date()) >= hace90 && $0.estado != .cancelado }
                    let aceptados = presupuestosD.filter { $0.estado == .aceptado }.count
                    let decididos = presupuestosD.filter { $0.estado != .pendiente || $0.vencido }.count
                    let idsPres = Set(cobros.presupuestos.filter { $0.doctorId == d.id }.map(\.id))
                    let cobrado = pagos.filter { enRango($0.dia, inicioMes, finMes) && $0.presupuestoId.map(idsPres.contains) == true }
                        .reduce(Decimal(0)) { $0 + $1.monto }
                    let atendidas = citasMes.filter { $0.doctorId == d.id && $0.estado == .atendida }.count
                    let faltas = citasMes.filter { $0.doctorId == d.id && ($0.estado == .noAsistio || $0.estado == .cancelada) }.count
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Circle().fill(d.colorUI).frame(width: 8, height: 8)
                            Text(d.nombre).font(.body.weight(.medium))
                            Spacer()
                            Text(Dinero.texto(cobrado)).monospacedDigit().foregroundStyle(Color.marino)
                        }
                        HStack(spacing: 14) {
                            Text("\(atendidas) atendidas")
                            Text("\(faltas) faltas")
                            Text(decididos > 0 ? "Aceptación \(Int(Double(aceptados) / Double(decididos) * 100))%" : "Sin presupuestos")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("Por doctor")
            } footer: {
                Text("Cobrado del mes en presupuestos de cada doctor. La aceptación es de los presupuestos de los últimos 90 días ya respondidos.")
            }
        }
    }

    @ViewBuilder private var pendientes: some View {
        let conSaldo = cobros.presupuestos.filter { cobros.resta($0) > 0 }
        let porCobrar = conSaldo.reduce(Decimal(0)) { $0 + cobros.resta($1) }
        let mesPasado = inicioMes.sumando(.month, -1)
        let nuevos = ind.altas.filter { enRango($0.creadoEn, inicioMes, finMes) }.count
        let nuevosAntes = ind.altas.filter { enRango($0.creadoEn, mesPasado, mesPasado.sumando(.day, diaDelMes)) }.count
        Section("Casos pendientes") {
            LabeledContent("Tratamientos con saldo") { Text("\(conSaldo.count) · \(Dinero.texto(porCobrar))").monospacedDigit() }
            LabeledContent("Presupuestos esperando respuesta", value: "\(cobros.presupuestos.filter { $0.estado == .pendiente && !$0.vencido }.count)")
            LabeledContent("Trabajos en laboratorio", value: "\(lab.activas.filter(\.estado.pendiente).count)")
            LabeledContent("Pacientes nuevos este mes") {
                Text("\(nuevos)").monospacedDigit()
                + Text(nuevosAntes > 0 || nuevos > 0 ? "  (\(nuevosAntes) al mismo día del mes pasado)" : "").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var tecnico: some View {
        let tecnicos = lab.laboratorios.filter { $0.doctorId != nil && $0.activo }
        let propios = sesion.rol == .doctor ? tecnicos.filter { $0.doctorId == sesion.perfil?.doctorId } : tecnicos
        ForEach(propios) { l in
            let trabajos = lab.ordenes(de: l.id).filter { !$0.estado.cerrada }
            Section {
                if trabajos.isEmpty { Text("Sin trabajos pendientes.").foregroundStyle(.secondary) }
                ForEach(trabajos) { o in NavigationLink(value: o) { FilaOrdenLab(orden: o) } }
            } header: {
                Text(sesion.rol == .doctor ? "Mis trabajos de técnico" : "Trabajos de técnico · \(agenda.doctor(l.doctorId!)?.nombre ?? l.nombre)")
            }
        }
    }

    @ViewBuilder private var inventario: some View {
        Section {
            if inv.stockBajo.isEmpty {
                Label(inv.activos.isEmpty ? "Aún no hay productos en Inventario" : "Todo arriba de su mínimo", systemImage: "shippingbox")
                    .foregroundStyle(.secondary)
            }
            ForEach(inv.stockBajo) { p in NavigationLink(value: p) { FilaProducto(producto: p) } }
        } header: {
            Text("Stock bajo")
        } footer: {
            if !inv.stockBajo.isEmpty, sesion.veTotalesDinero {
                let costo = inv.stockBajo.reduce(Decimal(0)) { $0 + $1.sugeridoPedir * ($1.costoUnitario ?? 0) }
                if costo > 0 { Text("Reponerlo cuesta alrededor de \(Dinero.texto(costo)).") }
            }
        }
    }

    // MARK: Ayudas

    private func comparacion(_ ahora: Decimal, _ antes: Decimal) -> String? {
        guard antes > 0 else { return nil }
        let pct = Int((NSDecimalNumber(decimal: (ahora - antes) / antes).doubleValue * 100).rounded())
        return "\(pct >= 0 ? "+" : "")\(pct)% vs. mes pasado"
    }

    private func abreviado(_ d: Double) -> String {
        d >= 1_000_000 ? String(format: "$%.1fM", d / 1_000_000) : (d >= 1_000 ? "$\(Int(d / 1_000))k" : "$\(Int(d))")
    }
}

private extension Decimal {
    var redondeado: Decimal {
        var r = Decimal(); var s = self / 100
        NSDecimalRound(&r, &s, 0, .plain)
        return r * 100
    }
}

private struct Cifra: View {
    let titulo: String
    let valor: String
    let nota: String?
    var rojo = false
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            Text(valor).font(.headline).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                .foregroundStyle(rojo ? Color.red : Color.marino)
            Text(nota ?? " ").font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background, in: .rect(cornerRadius: 14))
    }
}

/// Lista detrás de un foco rojo.
struct ListaFocoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AgendaStore.self) private var agenda
    let lista: IndicadoresView.ListaFoco
    @State private var abierto: Presupuesto?

    var body: some View {
        NavigationStack {
            List {
                switch lista {
                case .presupuestos(_, let etiqueta, let items):
                    Section {
                        ForEach(items, id: \.0.id) { p, monto in
                            Button { abierto = p } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(agenda.paciente(p.pacienteId)?.nombreCompleto ?? "Paciente")
                                        Text([p.titulo, agenda.doctor(p.doctorId)?.nombre].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Dinero.texto(monto)).monospacedDigit().foregroundStyle(Color.marino)
                                }
                            }
                            .tint(.primary)
                        }
                    } header: {
                        Text("\(items.count) · \(etiqueta) \(Dinero.texto(items.reduce(Decimal(0)) { $0 + $1.1 }))")
                    }
                case .ordenes(let ordenes):
                    ForEach(ordenes) { o in NavigationLink(value: o) { FilaOrdenLab(orden: o, mostrarLab: true) } }
                case .casos(let lista):
                    ForEach(lista) { c in NavigationLink(value: c) { FilaCaso(caso: c, alerta: "Sin cita agendada") } }
                }
            }
            .navigationTitle({ switch lista { case .presupuestos(let t, _, _): t; case .ordenes: "Laboratorio"; case .casos: "Casos sin cita" } }())
            .navigationDestination(for: CasoClinico.self) { c in CasoView(casoId: c.id) }
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: OrdenLab.self) { o in OrdenLabView(ordenId: o.id) }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } } }
            .sheet(item: $abierto) { pr in
                if let p = agenda.paciente(pr.pacienteId) { PresupuestoView(paciente: p, presupuesto: pr) }
            }
        }
    }
}
