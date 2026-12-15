import SwiftUI

/// Inventario: lo que hay, lo que falta pedir y quién usó qué. El stock solo cambia con movimientos.
struct InventarioView: View {
    @Environment(InventarioStore.self) private var inv
    @Environment(SesionStore.self) private var sesion
    @State private var busqueda = ""
    @State private var editando: Producto?
    @State private var movimiento: NuevoMovimiento?
    @State private var recibiendo = false

    private var filtrados: [Producto] {
        let q = busqueda.trimmingCharacters(in: .whitespaces)
        return inv.activos.filter { q.isEmpty || $0.nombre.localizedCaseInsensitiveContains(q) || ($0.proveedor ?? "").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        List {
            if busqueda.isEmpty, !inv.stockBajo.isEmpty {
                Section {
                    ForEach(inv.stockBajo) { p in fila(p) }
                } header: {
                    Label("Por pedir", systemImage: "cart")
                } footer: {
                    Text("Están en su mínimo o debajo. Comparte la lista para hacer el pedido.")
                }
            }
            ForEach(CategoriaProducto.allCases) { c in
                let items = filtrados.filter { $0.categoria == c && (!busqueda.isEmpty || !$0.bajo) }
                if !items.isEmpty {
                    Section { ForEach(items) { p in fila(p) } } header: { Label(c.nombre, systemImage: c.icono) }
                }
            }
            if inv.cargado, inv.activos.isEmpty {
                ContentUnavailableView("Sin productos", systemImage: "shippingbox",
                                       description: Text("Agrega los materiales que usan y su mínimo para que la app avise cuando haya que pedir."))
            }
        }
        .navigationTitle("Inventario")
        .searchable(text: $busqueda, prompt: "Buscar material o proveedor")
        .navigationDestination(for: Producto.self) { p in ProductoView(productoId: p.id) }
        .toolbar {
            if !inv.stockBajo.isEmpty {
                ToolbarItem {
                    ShareLink(item: Self.listaPedido(inv.stockBajo)) { Label("Lista para pedir", systemImage: "square.and.arrow.up") }
                }
            }
            ToolbarItem {
                Button("Recibir pedido", systemImage: "doc.text.viewfinder") { recibiendo = true }
            }
            ToolbarItem(placement: .primaryAction) {
                if let clinica = sesion.clinica?.id {
                    Button("Agregar producto", systemImage: "plus") { editando = Producto(clinicaId: clinica) }
                }
            }
        }
        .task { if !inv.cargado { await inv.cargar() } }
        .refreshable { await inv.cargar() }
        .sheet(item: $editando) { p in ProductoFormView(producto: p) }
        .sheet(item: $movimiento) { m in MovimientoFormView(producto: m.producto, tipo: m.tipo) }
        .sheet(isPresented: $recibiendo) {
            if let clinica = sesion.clinica?.id { RecibirPedidoView(clinicaId: clinica) }
        }
        .alert("Inventario", isPresented: Binding(get: { inv.error != nil }, set: { if !$0 { inv.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(inv.error ?? "") }
    }

    private func fila(_ p: Producto) -> some View {
        NavigationLink(value: p) { FilaProducto(producto: p) }
            .swipeActions(edge: .trailing) {
                Button("Usar", systemImage: "arrow.up.circle") { movimiento = .init(producto: p, tipo: .salida) }.tint(.marino)
            }
            .swipeActions(edge: .leading) {
                Button("Entrada", systemImage: "arrow.down.circle") { movimiento = .init(producto: p, tipo: .entrada) }.tint(.gray)
            }
    }

    /// Texto para mandar por WhatsApp al proveedor, agrupado por proveedor.
    static func listaPedido(_ productos: [Producto]) -> String {
        let grupos = Dictionary(grouping: productos) { $0.proveedor ?? "Sin proveedor" }
        var t = "Pedido de material\n"
        for (prov, items) in grupos.sorted(by: { $0.key < $1.key }) {
            t += "\n\(prov):\n"
            for p in items { t += "• \(p.nombre): \(Unidad.texto(p.sugeridoPedir, p.unidad))\n" }
        }
        return t
    }
}

struct NuevoMovimiento: Identifiable {
    let id = UUID()
    let producto: Producto
    let tipo: TipoMovimiento
}

struct FilaProducto: View {
    let producto: Producto
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(producto.nombre)
                Text(detalle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(producto.stock.formatted()).font(.title3.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(producto.agotado ? Color.red : Color.marino)
                Text(Unidad.plural(producto.stock, producto.unidad)).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private var detalle: String {
        if producto.agotado { return "Agotado · mínimo \(producto.minimo.formatted())" }
        if producto.bajo { return "Pedir \(Unidad.texto(producto.sugeridoPedir, producto.unidad)) · mínimo \(producto.minimo.formatted())" }
        return [producto.proveedor, producto.ubicacion].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - Detalle

struct ProductoView: View {
    @Environment(InventarioStore.self) private var inv
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    @Environment(LaboratorioStore.self) private var lab
    let productoId: UUID
    @State private var movimiento: NuevoMovimiento?
    @State private var editando = false

    var body: some View {
        if let p = inv.producto(productoId) {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Label(p.categoria.nombre, systemImage: p.categoria.icono).font(.subheadline).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(p.stock.formatted()).font(.system(size: 44, weight: .semibold)).monospacedDigit()
                                .foregroundStyle(p.agotado ? Color.red : Color.marino)
                            Text(Unidad.plural(p.stock, p.unidad)).foregroundStyle(.secondary)
                        }
                        Text(p.agotado ? "Agotado" : (p.bajo ? "\(p.stock < p.minimo ? "Debajo del" : "En su") mínimo: pedir \(Unidad.texto(p.sugeridoPedir, p.unidad))" : "Mínimo \(Unidad.texto(p.minimo, p.unidad))"))
                            .font(.subheadline).foregroundStyle(p.bajo ? Color.red : .secondary)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 8, trailing: 20))
                }
                Section {
                    HStack(spacing: 10) {
                        accion("Usar", "arrow.up.circle", .salida, p)
                        accion("Entrada", "arrow.down.circle", .entrada, p)
                        accion("Contar", "slider.horizontal.3", .ajuste, p)
                    }
                    .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
                }
                Section("Datos") {
                    if let v = p.proveedor { LabeledContent("Proveedor", value: v) }
                    if let v = p.ubicacion { LabeledContent("Dónde está", value: v) }
                    if let v = p.codigo { LabeledContent("Código", value: v) }
                    if sesion.veTotalesDinero, let c = p.costoUnitario {
                        LabeledContent("Costo por \(p.unidad)", value: Dinero.texto(c))
                        LabeledContent("Valor en stock", value: Dinero.texto(p.valor))
                    }
                    if let v = p.notas { Text(v).foregroundStyle(.secondary) }
                }
                Section("Movimientos") {
                    let movs = inv.movimientos[p.id] ?? []
                    if movs.isEmpty { Text("Sin movimientos todavía.").foregroundStyle(.secondary) }
                    ForEach(movs) { m in FilaMovimiento(m: m, unidad: p.unidad, quien: lab.nombres[m.registradoPor ?? UUID()],
                                                        paciente: agenda.paciente(m.pacienteId)?.nombreCompleto) }
                }
            }
            .navigationTitle(p.nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Editar") { editando = true } }
            .task { await inv.cargarMovimientos(p.id) }
            .sheet(item: $movimiento) { m in MovimientoFormView(producto: m.producto, tipo: m.tipo) }
            .sheet(isPresented: $editando) { ProductoFormView(producto: p) }
        } else {
            ContentUnavailableView("Producto no encontrado", systemImage: "shippingbox")
        }
    }

    private func accion(_ t: String, _ i: String, _ tipo: TipoMovimiento, _ p: Producto) -> some View {
        Button { movimiento = .init(producto: p, tipo: tipo) } label: {
            VStack(spacing: 6) {
                Image(systemName: i).font(.title3)
                Text(t).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(.background, in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain).foregroundStyle(Color.marino)
    }
}

struct FilaMovimiento: View {
    let m: MovimientoInventario
    let unidad: String
    let quien: String?
    let paciente: String?
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: m.tipo.icono).foregroundStyle(Color.marino).frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(titulo)
                Text([paciente, m.nota?.isEmpty == false ? m.nota : nil, quien, m.creadoEn?.formatted(.dateTime.day().month().hour().minute())].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if let r = m.stockResultante { Text("Quedan \(r.formatted())").font(.caption).foregroundStyle(.secondary) }
        }
    }
    private var titulo: String {
        switch m.tipo {
        case .entrada: "\(m.cantidad == 1 ? "Entró" : "Entraron") \(Unidad.texto(m.cantidad, unidad))"
        case .salida: "\(m.cantidad == 1 ? "Se usó" : "Se usaron") \(Unidad.texto(m.cantidad, unidad))"
        case .ajuste: "Conteo: \(m.cantidad > 0 ? "+" : "")\(m.cantidad.formatted())"
        }
    }
}

// MARK: - Formularios

struct MovimientoFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(InventarioStore.self) private var inv
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    let producto: Producto
    let tipo: TipoMovimiento
    @State private var cantidad = ""
    @State private var costo = ""
    @State private var nota = ""
    @State private var paciente: UUID?
    @State private var eligiendoPaciente = false
    @State private var guardando = false
    @FocusState private var enfocado: Bool

    private var numero: Decimal? { CerrarCajaView.numero(cantidad) }
    private func paso(_ d: Decimal) { cantidad = max((numero ?? (tipo == .ajuste ? producto.stock : 0)) + d, 0).formatted() }
    /// En un ajuste se escribe lo que se contó; se registra la diferencia.
    private var delta: Decimal? {
        guard let n = numero else { return nil }
        return tipo == .ajuste ? n - producto.stock : n
    }
    private var valido: Bool {
        guard let d = delta else { return false }
        switch tipo {
        case .ajuste: return d != 0
        case .salida: return d > 0 && d <= producto.stock
        case .entrada: return d > 0
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        Button("Menos", systemImage: "minus.circle") { paso(-1) }
                            .labelStyle(.iconOnly).font(.title2).disabled((numero ?? 0) <= 0)
                        TextField(tipo == .ajuste ? "¿Cuántos hay?" : "Cantidad", text: $cantidad)
                            .keyboardType(.decimalPad).font(.title2.weight(.semibold)).monospacedDigit()
                            .multilineTextAlignment(.center).focused($enfocado)
                        Button("Más", systemImage: "plus.circle") { paso(1) }
                            .labelStyle(.iconOnly).font(.title2)
                    }
                    .buttonStyle(.borderless).foregroundStyle(Color.marino)
                } header: {
                    Text((tipo == .ajuste ? "Conteo real" : (tipo == .salida ? "Cuánto se usó" : "Cuánto llegó")) + " · \(producto.unidad)")
                } footer: {
                    Text(pie)
                }
                if tipo == .entrada, sesion.veTotalesDinero {
                    Section("Costo por \(producto.unidad) (opcional)") {
                        TextField(producto.costoUnitario.map { Dinero.texto($0) } ?? "$0", text: $costo).keyboardType(.decimalPad)
                    }
                }
                if tipo == .salida {
                    Section("Paciente (opcional)") {
                        Button { eligiendoPaciente = true } label: {
                            LabeledContent("Paciente", value: agenda.paciente(paciente)?.nombreCompleto ?? "Ninguno")
                        }
                        .tint(.primary)
                    }
                }
                Section { TextField(tipo == .ajuste ? "Motivo (caducó, se rompió…)" : "Nota", text: $nota) }
            }
            .navigationTitle("\(tipo.nombre) · \(producto.nombre)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { guardar() }.disabled(!valido || guardando)
                }
            }
            .sheet(isPresented: $eligiendoPaciente) {
                SelectorPacienteView(store: agenda, clinicaId: producto.clinicaId, seleccion: $paciente)
            }
            .onAppear { if tipo == .ajuste { cantidad = producto.stock.formatted() }; enfocado = true }
        }
        .presentationDetents([.medium, .large])
    }

    private var pie: String {
        let hay = "Hay \(Unidad.texto(producto.stock, producto.unidad))."
        guard let d = delta else { return hay }
        switch tipo {
        case .salida: return d > producto.stock ? "Solo hay \(Unidad.texto(producto.stock, producto.unidad))." : "Quedarán \((producto.stock - d).formatted())."
        case .entrada: return "Quedarán \((producto.stock + d).formatted())."
        case .ajuste: return d == 0 ? "Coincide con lo registrado." : "\(hay) Se registra una diferencia de \(d > 0 ? "+" : "")\(d.formatted())."
        }
    }

    private func guardar() {
        guard let d = delta else { return }
        guardando = true
        let m = MovimientoInventario(clinicaId: producto.clinicaId, productoId: producto.id, tipo: tipo, cantidad: d,
                                     costoUnitario: CerrarCajaView.numero(costo), nota: nota, pacienteId: paciente)
        Task {
            if await inv.registrar(m) { dismiss() }
            guardando = false
        }
    }
}

struct ProductoFormView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(InventarioStore.self) private var inv
    @Environment(SesionStore.self) private var sesion
    @State var producto: Producto
    /// Se crea al recibir un pedido: la entrada se registra ahí mismo.
    var desdePedido = false
    @State private var minimo = ""
    @State private var costo = ""
    @State private var guardando = false
    private var nuevo: Bool { inv.producto(producto.id) == nil }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre (ej. Resina A2)", text: $producto.nombre)
                    Picker("Categoría", selection: $producto.categoria) {
                        ForEach(CategoriaProducto.allCases) { Label($0.nombre, systemImage: $0.icono).tag($0) }
                    }
                    TextField("Unidad (pieza, caja, jeringa…)", text: $producto.unidad)
                }
                Section {
                    LabeledContent("Mínimo") {
                        TextField("0", text: $minimo).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } footer: {
                    Text("Cuando quede esta cantidad o menos, aparece en \"Por pedir\" y en los indicadores."
                         + (nuevo && !desdePedido ? " Después de guardar, registra una entrada con lo que hay hoy." : ""))
                }
                Section {
                    TextField("Proveedor", text: Binding($producto.proveedor, ""))
                    TextField("Dónde está (gaveta, consultorio 2…)", text: Binding($producto.ubicacion, ""))
                    TextField("Código", text: Binding($producto.codigo, ""))
                    if sesion.veTotalesDinero {
                        LabeledContent("Costo por unidad") {
                            TextField("$0", text: $costo).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                    }
                    TextField("Notas", text: Binding($producto.notas, ""), axis: .vertical)
                }
                if !nuevo {
                    Section { Toggle("Ya no lo usamos", isOn: Binding(get: { !producto.activo }, set: { producto.activo = !$0 })) }
                }
            }
            .navigationTitle(nuevo ? "Nuevo producto" : "Editar producto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") { guardar() }
                        .disabled(producto.nombre.trimmingCharacters(in: .whitespaces).isEmpty || producto.unidad.isEmpty || guardando)
                }
            }
            .onAppear {
                minimo = producto.minimo > 0 ? producto.minimo.formatted() : ""
                costo = producto.costoUnitario.map { "\($0)" } ?? ""
            }
        }
    }

    private func guardar() {
        producto.minimo = CerrarCajaView.numero(minimo) ?? 0
        if sesion.veTotalesDinero { producto.costoUnitario = CerrarCajaView.numero(costo) }
        guardando = true
        Task {
            if await inv.guardar(producto) { dismiss() }
            guardando = false
        }
    }
}

private extension Binding where Value == String {
    init(_ base: Binding<String?>, _ vacio: String) {
        self.init(get: { base.wrappedValue ?? vacio }, set: { base.wrappedValue = $0.isEmpty ? nil : $0 })
    }
}

/// "1 jeringa", "6 jeringas", "2 cajas", "3 pzas".
enum Unidad {
    static func plural(_ n: Decimal, _ u: String) -> String {
        guard n != 1, let ultima = u.last, u.count > 3, !u.hasSuffix("s") else { return u }
        return "aeiouáéó".contains(ultima) ? u + "s" : u + "es"
    }
    static func texto(_ n: Decimal, _ u: String) -> String { "\(n.formatted()) \(plural(n, u))" }
}
