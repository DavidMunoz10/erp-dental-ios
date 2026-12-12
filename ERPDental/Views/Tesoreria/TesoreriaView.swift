import SwiftUI
import Supabase

/// Gastos y cortes de caja (solo admin). Los pagos vienen de CobrosStore.
@Observable @MainActor
final class CajaStore {
    var gastos: [Gasto] = []
    var cortes: [CorteCaja] = []
    var nombres: [UUID: String] = [:]
    var error: String?

    func gastos(del dia: String) -> [Gasto] { gastos.filter { $0.fecha == dia } }
    func corte(del dia: String) -> CorteCaja? { cortes.first { $0.fecha == dia } }

    func cargar() async {
        #if DEBUG
        if ModoDemo.activo { nombres[ModoDemo.perfil.id] = ModoDemo.perfil.nombre; return }
        #endif
        struct Nombre: Decodable { let id: UUID; let nombre: String }
        do {
            async let g: [Gasto] = supabase.from("gastos").select().order("registrado_en", ascending: false).limit(2000).execute().value
            async let c: [CorteCaja] = supabase.from("cortes_caja").select().order("fecha", ascending: false).limit(400).execute().value
            async let p: [Nombre] = supabase.from("perfiles").select("id, nombre").execute().value
            let (gs, cs, ps) = try await (g, c, p)
            gastos = gs; cortes = cs
            nombres = Dictionary(uniqueKeysWithValues: ps.map { ($0.id, $0.nombre) })
        } catch is CancellationError {
        } catch {
            self.error = "No se pudo cargar la caja: \(error.localizedDescription)"
        }
    }

    func registrar(_ g: Gasto) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { var n = g; n.registradoPor = ModoDemo.perfil.id; gastos.insert(n, at: 0); return true }
        #endif
        struct Nuevo: Encodable {
            let id: UUID, clinica_id: UUID, fecha: String, concepto: String, categoria: CategoriaGasto
            let monto: Decimal, forma: FormaPago, notas: String?
        }
        do {
            let r: Gasto = try await supabase.from("gastos")
                .insert(Nuevo(id: g.id, clinica_id: g.clinicaId, fecha: g.fecha, concepto: g.concepto, categoria: g.categoria,
                              monto: g.monto, forma: g.forma, notas: g.notas))
                .select().single().execute().value
            gastos.insert(r, at: 0)
            return true
        } catch {
            self.error = "No se pudo registrar el gasto: \(error.localizedDescription)"
            return false
        }
    }

    func cancelar(_ g: Gasto, motivo: String) async {
        #if DEBUG
        if ModoDemo.activo {
            if let i = gastos.firstIndex(where: { $0.id == g.id }) { gastos[i].canceladoEn = Date(); gastos[i].motivoCancelacion = motivo }
            return
        }
        #endif
        struct Cambio: Encodable { let cancelado_en: Date; let motivo_cancelacion: String }
        do {
            let r: Gasto = try await supabase.from("gastos").update(Cambio(cancelado_en: Date(), motivo_cancelacion: motivo))
                .eq("id", value: g.id).select().single().execute().value
            if let i = gastos.firstIndex(where: { $0.id == g.id }) { gastos[i] = r }
        } catch {
            self.error = "No se pudo cancelar: \(error.localizedDescription)"
        }
    }

    func cerrar(clinica: UUID, dia: String, fondo: Decimal, contado: Decimal, notas: String?, esperadoLocal: Decimal,
                ingresosLocal: [String: Decimal], gastosLocal: Decimal) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            cortes.insert(CorteCaja(clinicaId: clinica, fecha: dia, fondoInicial: fondo, efectivoEsperado: esperadoLocal,
                                    efectivoContado: contado, diferencia: contado - esperadoLocal, ingresos: ingresosLocal,
                                    gastos: gastosLocal, notas: notas, cerradoPor: ModoDemo.perfil.id, cerradoEn: Date()), at: 0)
            return true
        }
        #endif
        struct Nuevo: Encodable { let clinica_id: UUID, fecha: String, fondo_inicial: Decimal, efectivo_contado: Decimal, notas: String? }
        do {
            let r: CorteCaja = try await supabase.from("cortes_caja")
                .insert(Nuevo(clinica_id: clinica, fecha: dia, fondo_inicial: fondo, efectivo_contado: contado, notas: notas))
                .select().single().execute().value
            cortes.insert(r, at: 0)
            return true
        } catch {
            self.error = "No se pudo cerrar la caja: \(error.localizedDescription)"
            return false
        }
    }
}

/// Módulo Tesorería: el día de caja (ingresos por forma de pago, gastos) y el corte.
struct TesoreriaView: View {
    @Environment(CobrosStore.self) private var cobros
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    @State private var caja = CajaStore()
    @State private var fecha = Date().inicioDelDia()
    @State private var registrandoGasto = false
    @State private var cerrando = false
    @State private var pagoAbierto: Pago?
    @State private var gastoPorCancelar: Gasto?
    @State private var motivo = ""
    @State private var pdf: URL?

    private var dia: String { Presupuesto.formato.string(from: fecha) }
    private var pagos: [Pago] { cobros.pagos.filter { $0.fecha == dia }.sorted { ($0.registradoEn ?? .distantPast) > ($1.registradoEn ?? .distantPast) } }
    private var activos: [Pago] { pagos.filter { !$0.cancelado } }
    private var gastos: [Gasto] { caja.gastos(del: dia) }
    private var gastosActivos: [Gasto] { gastos.filter { !$0.cancelado } }
    private var corte: CorteCaja? { caja.corte(del: dia) }

    private func total(_ f: FormaPago) -> Decimal { activos.filter { $0.forma == f }.reduce(0) { $0 + $1.monto } }
    private var ingresos: Decimal { activos.reduce(0) { $0 + $1.monto } }
    private var totalGastos: Decimal { gastosActivos.reduce(0) { $0 + $1.monto } }
    private var gastosEfectivo: Decimal { gastosActivos.filter { $0.forma == .efectivo }.reduce(0) { $0 + $1.monto } }

    var body: some View {
        List {
            Section {
                HStack {
                    Button { fecha = fecha.sumando(.day, -1) } label: { Image(systemName: "chevron.left") }
                    Spacer()
                    DatePicker("", selection: $fecha, in: ...Date(), displayedComponents: .date).labelsHidden()
                    Spacer()
                    Button { fecha = fecha.sumando(.day, 1) } label: { Image(systemName: "chevron.right") }
                        .disabled(Calendar.clinica.isDateInToday(fecha))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(Color.marino)
                .listRowBackground(Color.clear)
            }

            Section {
                LabeledContent("Ingresos") { Text(Dinero.texto(ingresos)).font(.title3.weight(.semibold)).foregroundStyle(Color.marino) }
                ForEach(FormaPago.allCases) { f in
                    let t = total(f)
                    if t > 0 {
                        LabeledContent { Text(Dinero.texto(t)).monospacedDigit() } label: {
                            Label(f.nombre, systemImage: f.icono).foregroundStyle(.secondary)
                        }
                    }
                }
                LabeledContent("Gastos") { Text(totalGastos > 0 ? "−\(Dinero.texto(totalGastos))" : Dinero.texto(0)).monospacedDigit() }
                LabeledContent("Neto del día") { Text(Dinero.texto(ingresos - totalGastos)).fontWeight(.semibold).monospacedDigit() }
            } header: {
                HStack {
                    Text("Resumen")
                    Spacer()
                    if corte != nil { Label("Caja cerrada", systemImage: "lock.fill").foregroundStyle(Color.marino) }
                }
            }

            if let c = corte {
                corteCerrado(c)
            } else {
                Section {
                    Button { cerrando = true } label: {
                        Label("Cerrar caja del día", systemImage: "lock")
                            .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(Color.marino)
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                } footer: {
                    Text("Cuenta el efectivo del cajón y compáralo con lo que dice la app. Después de cerrar ya no se pueden registrar ni cancelar pagos o gastos de este día.")
                }
            }

            Section {
                if pagos.isEmpty { Text("Sin cobros este día.").foregroundStyle(.secondary) }
                ForEach(pagos) { p in
                    Button { pagoAbierto = p } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            FilaPago(pago: p, paciente: agenda.paciente(p.pacienteId)?.nombreCompleto)
                            Text("Cobró: \(caja.nombres[p.registradoPor ?? UUID()] ?? "—")\(p.registradoEn.map { " · " + $0.formatted(date: .omitted, time: .shortened) } ?? "")")
                                .font(.caption2).foregroundStyle(.secondary).padding(.leading, 32)
                        }
                    }
                    .tint(.primary)
                }
            } header: {
                Text("Cobros (\(activos.count))")
            }

            Section {
                if gastos.isEmpty { Text("Sin gastos este día.").foregroundStyle(.secondary) }
                ForEach(gastos) { g in
                    HStack {
                        Image(systemName: g.categoria.icono).foregroundStyle(.secondary).frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.concepto)
                            Text([g.categoria.nombre, g.forma.nombre, g.cancelado ? "Cancelado: \(g.motivoCancelacion ?? "")" : nil]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("−\(Dinero.texto(g.monto))").monospacedDigit()
                            .strikethrough(g.cancelado).foregroundStyle(g.cancelado ? .secondary : .primary)
                    }
                    .swipeActions {
                        if !g.cancelado && corte == nil {
                            Button("Cancelar", systemImage: "xmark") { gastoPorCancelar = g }.tint(.red)
                        }
                    }
                }
                if corte == nil {
                    Button("Registrar gasto", systemImage: "plus") { registrandoGasto = true }
                }
            } header: {
                Text("Gastos")
            }
        }
        .navigationTitle("Corte de caja")
        .task { await caja.cargar(); if !cobros.cargado { await cobros.cargar() } }
        .refreshable { await caja.cargar(); await cobros.cargar() }
        .onChange(of: fecha) { pdf = nil }
        .sheet(isPresented: $registrandoGasto) { GastoFormView(caja: caja, dia: dia) }
        .sheet(isPresented: $cerrando) {
            CerrarCajaView(caja: caja, dia: dia, fecha: fecha, efectivo: total(.efectivo), gastosEfectivo: gastosEfectivo,
                           ingresos: Dictionary(uniqueKeysWithValues: FormaPago.allCases.map { ($0.rawValue, total($0)) }.filter { $0.1 > 0 }),
                           totalGastos: totalGastos)
        }
        .sheet(item: $pagoAbierto) { p in
            if let pac = agenda.paciente(p.pacienteId) { PagoView(pago: p, paciente: pac) }
        }
        .alert("¿Cancelar este gasto?", isPresented: Binding(get: { gastoPorCancelar != nil }, set: { if !$0 { gastoPorCancelar = nil } }),
               presenting: gastoPorCancelar) { g in
            TextField("Motivo", text: $motivo)
            Button("Cancelar gasto", role: .destructive) {
                let m = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !m.isEmpty else { return }
                Task { await caja.cancelar(g, motivo: m); motivo = "" }
            }
            Button("No", role: .cancel) {}
        } message: { g in Text("\(g.concepto) por \(Dinero.texto(g.monto)). Queda registrado quién lo canceló.") }
        .alert("Error", isPresented: Binding(get: { caja.error != nil }, set: { if !$0 { caja.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(caja.error ?? "") }
    }

    @ViewBuilder private func corteCerrado(_ c: CorteCaja) -> some View {
        Section {
            LabeledContent("Fondo inicial", value: Dinero.texto(c.fondoInicial))
            LabeledContent("Efectivo esperado", value: Dinero.texto(c.efectivoEsperado ?? 0))
            LabeledContent("Efectivo contado", value: Dinero.texto(c.efectivoContado))
            let dif = c.diferencia ?? 0
            LabeledContent("Diferencia") {
                Text(dif == 0 ? "Cuadra" : (dif > 0 ? "Sobran \(Dinero.texto(dif))" : "Faltan \(Dinero.texto(-dif))"))
                    .fontWeight(.semibold).foregroundStyle(dif < 0 ? .red : Color.marino)
            }
            if let n = c.notas, !n.isEmpty { Text(n).font(.subheadline).foregroundStyle(.secondary) }
            if let pdf {
                ShareLink(item: pdf) { Label("Compartir PDF del corte", systemImage: "square.and.arrow.up") }
            } else {
                Button("Generar PDF del corte", systemImage: "doc.richtext") { pdf = generarPDF(c) }
            }
        } header: {
            Text("Corte")
        } footer: {
            Text("Cerró \(caja.nombres[c.cerradoPor ?? UUID()] ?? "—")\(c.cerradoEn.map { " el " + $0.formatted(date: .abbreviated, time: .shortened) } ?? "").")
        }
    }

    @MainActor private func generarPDF(_ c: CorteCaja) -> URL? {
        let vista = CortePDF(clinica: sesion.clinica?.nombre ?? "Diseño Dental", fecha: fecha, corte: c,
                             pagos: activos.map { p in (agenda.paciente(p.pacienteId)?.nombreCompleto ?? "Paciente", p, caja.nombres[p.registradoPor ?? UUID()] ?? "") },
                             gastos: gastosActivos)
        return HojaPDF.generar(vista, nombre: "Corte de caja \(dia)")
    }
}

struct GastoFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionStore.self) private var sesion
    let caja: CajaStore
    let dia: String
    @State private var concepto = ""
    @State private var categoria: CategoriaGasto = .material
    @State private var monto: Decimal?
    @State private var forma: FormaPago = .efectivo
    @State private var notas = ""
    @State private var guardando = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Concepto (ej. resinas 3M)", text: $concepto)
                    HStack {
                        Text("$").foregroundStyle(.secondary)
                        TextField("Monto", value: $monto, format: .number.precision(.fractionLength(0...2))).keyboardType(.decimalPad)
                    }
                }
                Section {
                    Picker("Categoría", selection: $categoria) {
                        ForEach(CategoriaGasto.allCases) { Label($0.nombre, systemImage: $0.icono).tag($0) }
                    }
                    Picker("Se pagó con", selection: $forma) {
                        ForEach(FormaPago.allCases) { Text($0.nombre).tag($0) }
                    }
                } footer: {
                    Text("Si se pagó en efectivo, se descuenta de lo que debe haber en el cajón.")
                }
                Section { TextField("Notas (opcional)", text: $notas, axis: .vertical) }
            }
            .navigationTitle("Registrar gasto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") {
                        guard let c = sesion.clinica?.id, let monto, monto > 0 else { return }
                        guardando = true
                        Task {
                            let n = notas.trimmingCharacters(in: .whitespacesAndNewlines)
                            let ok = await caja.registrar(Gasto(clinicaId: c, fecha: dia, concepto: concepto.trimmingCharacters(in: .whitespaces),
                                                                categoria: categoria, monto: monto, forma: forma, notas: n.isEmpty ? nil : n))
                            guardando = false
                            if ok { dismiss() }
                        }
                    }
                    .disabled(concepto.trimmingCharacters(in: .whitespaces).isEmpty || (monto ?? 0) <= 0 || guardando)
                }
            }
        }
    }
}

struct CerrarCajaView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionStore.self) private var sesion
    let caja: CajaStore
    let dia: String
    let fecha: Date
    let efectivo: Decimal
    let gastosEfectivo: Decimal
    let ingresos: [String: Decimal]
    let totalGastos: Decimal
    @State private var fondoTexto = ""
    @State private var contadoTexto = ""
    private var fondo: Decimal? { CerrarCajaView.numero(fondoTexto) }
    private var contado: Decimal? { CerrarCajaView.numero(contadoTexto) }
    /// Se lee en cada tecla para que la diferencia se vea mientras se escribe.
    static func numero(_ t: String) -> Decimal? {
        let limpio = t.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "$", with: "").trimmingCharacters(in: .whitespaces)
        return limpio.isEmpty ? nil : Decimal(string: limpio, locale: Locale(identifier: "en_US"))
    }
    @State private var notas = ""
    @State private var confirmar = false
    @State private var guardando = false

    private var esperado: Decimal { (fondo ?? 0) + efectivo - gastosEfectivo }
    private var diferencia: Decimal? { contado.map { $0 - esperado } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("Fondo inicial (cambio)")
                        Spacer()
                        TextField("$0", text: $fondoTexto)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                    }
                    LabeledContent("Cobros en efectivo", value: Dinero.texto(efectivo))
                    LabeledContent("Gastos en efectivo", value: gastosEfectivo > 0 ? "−\(Dinero.texto(gastosEfectivo))" : Dinero.texto(0))
                    LabeledContent("Debe haber en el cajón") {
                        Text(Dinero.texto(esperado)).font(.title3.weight(.semibold)).foregroundStyle(Color.marino)
                    }
                }
                Section {
                    HStack {
                        Text("Efectivo contado").font(.headline)
                        Spacer()
                        TextField("$0", text: $contadoTexto)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).font(.title3.weight(.semibold)).frame(maxWidth: 140)
                    }
                    if let d = diferencia {
                        LabeledContent("Diferencia") {
                            Text(d == 0 ? "Cuadra" : (d > 0 ? "Sobran \(Dinero.texto(d))" : "Faltan \(Dinero.texto(-d))"))
                                .fontWeight(.semibold).foregroundStyle(d < 0 ? .red : Color.marino)
                        }
                    }
                } footer: {
                    Text("Cuenta los billetes y monedas del cajón. Tarjeta y transferencia no se cuentan aquí.")
                }
                if let d = diferencia, d != 0 {
                    Section("¿Por qué no cuadra?") { TextField("Explica la diferencia", text: $notas, axis: .vertical) }
                }
            }
            .navigationTitle("Cerrar caja")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button { confirmar = true } label: {
                    Text("Cerrar caja").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent).tint(Color.marino)
                .disabled(contado == nil || guardando || ((diferencia ?? 0) != 0 && notas.trimmingCharacters(in: .whitespaces).isEmpty))
                .padding()
                .background(Color(.systemGroupedBackground))
            }
            .confirmationDialog("¿Cerrar la caja del \(fecha.formatted(.dateTime.day().month(.wide)))?", isPresented: $confirmar, titleVisibility: .visible) {
                Button("Cerrar caja") {
                    guard let c = sesion.clinica?.id, let contado else { return }
                    guardando = true
                    Task {
                        let n = notas.trimmingCharacters(in: .whitespacesAndNewlines)
                        let ok = await caja.cerrar(clinica: c, dia: dia, fondo: fondo ?? 0, contado: contado, notas: n.isEmpty ? nil : n,
                                                   esperadoLocal: esperado, ingresosLocal: ingresos, gastosLocal: totalGastos)
                        guardando = false
                        if ok { dismiss() }
                    }
                }
            } message: {
                Text("Después ya no se podrán registrar ni cancelar pagos o gastos de ese día.")
            }
        }
    }
}

struct CortePDF: View {
    let clinica: String
    let fecha: Date
    let corte: CorteCaja
    let pagos: [(String, Pago, String)]
    let gastos: [Gasto]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(clinica).font(.system(size: 22, weight: .bold))
                    Text("Corte de caja").font(.system(size: 13)).foregroundStyle(.secondary)
                }
                Spacer()
                Text(fecha.formatted(.dateTime.weekday(.wide).day().month(.wide).year())).font(.system(size: 12))
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                ForEach(FormaPago.allCases) { f in
                    if let t = corte.ingresos?[f.rawValue], t > 0 { fila(f.nombre, Dinero.texto(t)) }
                }
                fila("Total ingresos", Dinero.texto(corte.ingresos?.values.reduce(0, +) ?? 0), negrita: true)
                fila("Gastos", "−" + Dinero.texto(corte.gastos ?? 0))
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                fila("Fondo inicial", Dinero.texto(corte.fondoInicial))
                fila("Efectivo esperado", Dinero.texto(corte.efectivoEsperado ?? 0))
                fila("Efectivo contado", Dinero.texto(corte.efectivoContado))
                let d = corte.diferencia ?? 0
                fila("Diferencia", d == 0 ? "Cuadra" : (d > 0 ? "Sobran " : "Faltan ") + Dinero.texto(abs(d)), negrita: true)
                if let n = corte.notas, !n.isEmpty { Text("Nota: \(n)").font(.system(size: 11)) }
            }
            if !pagos.isEmpty {
                Divider()
                Text("Cobros").font(.system(size: 13, weight: .semibold))
                ForEach(pagos, id: \.1.id) { nombre, p, quien in
                    fila("#\(p.folio ?? 0) · \(nombre) · \(p.forma.nombre)\(quien.isEmpty ? "" : " · cobró \(quien)")", Dinero.texto(p.monto))
                }
            }
            if !gastos.isEmpty {
                Divider()
                Text("Gastos").font(.system(size: 13, weight: .semibold))
                ForEach(gastos) { g in fila("\(g.concepto) · \(g.categoria.nombre) · \(g.forma.nombre)", "−" + Dinero.texto(g.monto)) }
            }
        }
        .padding(40)
        .foregroundStyle(.black)
        .background(.white)
    }

    private func fila(_ a: String, _ b: String, negrita: Bool = false) -> some View {
        HStack {
            Text(a)
            Spacer()
            Text(b).monospacedDigit()
        }
        .font(.system(size: 12, weight: negrita ? .semibold : .regular))
    }
}
