import SwiftUI
import PhotosUI
import VisionKit

/// Recibir pedido: foto de la nota del proveedor → la app la lee → se revisa → se registran las entradas.
/// Nada cambia en el inventario hasta tocar "Registrar".
struct RecibirPedidoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(InventarioStore.self) private var inv
    @Environment(SesionStore.self) private var sesion
    let clinicaId: UUID

    enum Fase { case elegir, leyendo, revisar }
    @State private var fase = Fase.elegir
    @State private var nota = NotaLeida()
    @State private var filas: [FilaPedido] = []
    @State private var foto: PhotosPickerItem?
    @State private var escaneando = false
    @State private var editando: FilaPedido.ID?
    @State private var yaRegistrada = false
    @State private var guardando = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Group {
                switch fase {
                case .elegir: elegir
                case .leyendo: ProgressView("Leyendo la nota…").frame(maxWidth: .infinity, maxHeight: .infinity)
                case .revisar: revisar
                }
            }
            .navigationTitle("Recibir pedido")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                if fase == .revisar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Registrar", systemImage: "checkmark") { registrar() }
                            .disabled(filas.isEmpty || filas.contains { $0.producto == nil } || guardando)
                    }
                }
            }
            .fullScreenCover(isPresented: $escaneando) {
                EscanerNota { imagenes in
                    escaneando = false
                    if !imagenes.isEmpty { Task { await leer(imagenes) } }
                }
                .ignoresSafeArea()
            }
            .sheet(item: Binding(get: { editando.flatMap { id in filas.first { $0.id == id } } }, set: { editando = $0?.id })) { f in
                LigarProductoView(fila: f, clinicaId: clinicaId, proveedor: nota.proveedor) { nueva in
                    if let i = filas.firstIndex(where: { $0.id == nueva.id }) { filas[i] = nueva }
                }
            }
            .onChange(of: foto) { _, item in
                guard let item else { return }
                Task {
                    fase = .leyendo
                    if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                        await leer([img])
                    } else {
                        error = "No se pudo abrir la foto."; fase = .elegir
                    }
                    foto = nil
                }
            }
            .alert("Recibir pedido", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }

    // MARK: Elegir foto

    private var elegir: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "doc.text.viewfinder").font(.system(size: 56, weight: .light)).foregroundStyle(Color.marino)
            VStack(spacing: 8) {
                Text("Foto de la nota del proveedor").font(.title3.weight(.semibold))
                Text("Que se vea completa, de \"VENTA\" hasta el total. La app lee los productos y tú confirmas antes de que cambie el inventario.")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)
            VStack(spacing: 12) {
                if VNDocumentCameraViewController.isSupported {
                    Button { escaneando = true } label: {
                        Label("Escanear nota", systemImage: "camera.viewfinder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                PhotosPicker(selection: $foto, matching: .images) {
                    Label("Elegir foto", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
            .tint(.marino)
            .padding(.horizontal, 32)
            Spacer()
            Spacer()
        }
    }

    private func leer(_ imagenes: [UIImage]) async {
        fase = .leyendo
        var junta = NotaLeida()
        for img in imagenes {
            guard let cg = img.cgImage else { continue }
            if let t = try? await LectorNota.leerTexto(cg, orientacion: CGImagePropertyOrientation(img.imageOrientation)) {
                junta.agregar(LectorNota.interpretar(t))
            }
        }
        nota = junta
        filas = junta.renglones.map { r in
            var f = FilaPedido(renglon: r)
            if let s = inv.sugerencia(r) { f.producto = s.producto; f.factor = s.factor; f.aprendido = s.aprendido }
            return f
        }
        if let folio = junta.folio { yaRegistrada = await inv.yaRegistrada(folio: folio) }
        if filas.isEmpty {
            error = "No se encontraron productos en la foto. Intenta con otra foto más derecha y con buena luz, o agrega los productos a mano."
        }
        fase = .revisar
    }

    // MARK: Revisar

    private var revisar: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(nota.proveedor ?? "Nota del proveedor").font(.headline)
                    Text([nota.folio.map { "Nota #\($0)" }, nota.fecha.map { $0.formatted(.dateTime.day().month(.wide).year()) }]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if yaRegistrada {
                    Label("Esta nota ya se registró antes. Si la registras otra vez, el stock se suma dos veces.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline).foregroundStyle(.red)
                }
                if !nota.renglones.isEmpty {
                    if nota.cuadra {
                        Label("Se leyeron \(nota.renglones.count) productos y la suma cuadra con el total de \(Dinero.texto(nota.total ?? nota.suma)).",
                              systemImage: "checkmark.seal")
                            .font(.subheadline).foregroundStyle(Color.marino)
                    } else {
                        Label("La suma de lo leído (\(Dinero.texto(nota.suma))) no cuadra con el total\(nota.total.map { " (\(Dinero.texto($0)))" } ?? ""). Revisa que no falte nada.",
                              systemImage: "exclamationmark.circle")
                            .font(.subheadline).foregroundStyle(.orange)
                    }
                }
            }

            Section {
                ForEach(filas) { f in
                    Button { editando = f.id } label: { FilaPedidoView(fila: f) }
                        .buttonStyle(.plain)
                }
                .onDelete { filas.remove(atOffsets: $0) }
                Button("Agregar producto que no se leyó", systemImage: "plus") {
                    let f = FilaPedido(renglon: RenglonNota(nombre: "", cantidad: 1, precioUnitario: 0))
                    filas.append(f)
                    editando = f.id
                }
            } header: {
                Text("Productos")
            } footer: {
                if filas.contains(where: { $0.producto == nil }) {
                    Text("Para registrar, liga cada producto o deslízalo a la izquierda para no registrarlo.")
                } else {
                    Text("Toca un producto para corregirlo. Al registrar, la app recuerda a cuál corresponde cada uno para la próxima nota.")
                }
            }
        }
    }

    private func registrar() {
        let entradas = filas.compactMap { f -> InventarioStore.EntradaPedido? in
            guard let p = f.producto else { return nil }
            return .init(clave: f.renglon.nombre.isEmpty ? "" : f.renglon.clave, producto: p, factor: f.factor,
                         cantidadNota: f.renglon.cantidad, precioNota: f.renglon.precioUnitario > 0 ? f.renglon.precioUnitario : nil)
        }
        guardando = true
        Task {
            let n = await inv.recibirPedido(entradas, clinicaId: clinicaId, folio: nota.folio, proveedor: nota.proveedor)
            guardando = false
            if n == entradas.count { dismiss() }
            else {
                filas.removeFirst(n)
                error = (inv.error ?? "No se pudo registrar todo.") + " Se registraron \(n) de \(entradas.count); quedan en la lista los que faltan."
                inv.error = nil
            }
        }
    }
}

/// Un renglón de la nota mientras se revisa.
struct FilaPedido: Identifiable, Hashable {
    var id = UUID()
    var renglon: RenglonNota
    var producto: Producto?
    var factor: Decimal = 1
    /// Se ligó en un pedido anterior (no es solo una sugerencia).
    var aprendido = false
    /// Alguien lo eligió o confirmó en esta pantalla.
    var confirmado = false
    var cantidad: Decimal { renglon.cantidad * factor }
}

struct FilaPedidoView: View {
    let fila: FilaPedido
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fila.renglon.nombre.isEmpty ? "Producto agregado a mano" : fila.renglon.nombre)
                        .font(.subheadline.weight(.semibold))
                    if let d = fila.renglon.detalle { Text(d).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                if fila.renglon.precioUnitario > 0 {
                    Text("\(fila.renglon.cantidad.formatted()) × \(Dinero.texto(fila.renglon.precioUnitario))")
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            }
            if let p = fila.producto {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.turn.down.right").font(.caption).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.nombre).font(.subheadline)
                        if fila.aprendido {
                            Text("Ligado en un pedido anterior").font(.caption2).foregroundStyle(.secondary)
                        } else if !fila.confirmado {
                            Text("Sugerido: tócalo para confirmar").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                    Spacer()
                    Text("+\(Unidad.texto(fila.cantidad, p.unidad))").font(.subheadline.weight(.semibold)).foregroundStyle(Color.marino)
                }
            } else {
                Label("Elegir a qué producto corresponde", systemImage: "link").font(.subheadline).foregroundStyle(Color.marino)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

// MARK: - Ligar un renglón con un producto del inventario

struct LigarProductoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(InventarioStore.self) private var inv
    @State var fila: FilaPedido
    let clinicaId: UUID
    let proveedor: String?
    var onListo: (FilaPedido) -> Void
    @State private var busqueda = ""
    @State private var cantidad = ""
    @State private var factor = ""
    @State private var creando: Producto?

    private var lista: [Producto] {
        let q = busqueda.trimmingCharacters(in: .whitespaces)
        return inv.activos.filter { q.isEmpty || $0.nombre.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if fila.renglon.nombre.isEmpty {
                        TextField("Nombre como viene en la nota (opcional)", text: $fila.renglon.nombre)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fila.renglon.nombre).font(.subheadline.weight(.semibold))
                            if let d = fila.renglon.detalle { Text(d).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    LabeledContent("Cantidad en la nota") {
                        TextField("1", text: $cantidad).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    if let p = fila.producto {
                        LabeledContent("Cada una trae") {
                            HStack(spacing: 4) {
                                TextField("1", text: $factor).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 70)
                                Text(Unidad.plural(CerrarCajaView.numero(factor) ?? 1, p.unidad)).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("En la nota")
                } footer: {
                    if let p = fila.producto {
                        let c = (CerrarCajaView.numero(cantidad) ?? 0) * (CerrarCajaView.numero(factor) ?? 1)
                        Text("Entran \(Unidad.texto(c, p.unidad)) de \(p.nombre). Si la nota dice \"Caja 50 pza\" y en el inventario lo cuentas por pieza, pon 50.")
                    }
                }

                Section {
                    Button("Crear producto nuevo", systemImage: "plus.circle") {
                        let nuevo = Producto(clinicaId: clinicaId, nombre: sugerirNombre(), costoUnitario: fila.renglon.precioUnitario > 0 ? fila.renglon.precioUnitario : nil,
                                           proveedor: proveedor)
                        ultimoCreado = nuevo.id
                        creando = nuevo
                    }
                    ForEach(lista) { p in
                        Button {
                            fila.producto = p
                            fila.aprendido = false
                            if inv.equivalencias[fila.renglon.clave]?.productoId != p.id { factor = "1" }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.nombre).foregroundStyle(Color.primary)
                                    Text("Hay \(Unidad.texto(p.stock, p.unidad))").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if fila.producto?.id == p.id { Image(systemName: "checkmark").foregroundStyle(Color.marino) }
                            }
                        }
                    }
                } header: {
                    Text("Corresponde a")
                }
            }
            .searchable(text: $busqueda, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar en el inventario")
            .navigationTitle("Ligar producto")
            .navigationBarTitleDisplayMode(.inline)
            .tint(.marino)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo", systemImage: "checkmark") {
                        fila.renglon.cantidad = CerrarCajaView.numero(cantidad) ?? fila.renglon.cantidad
                        fila.factor = max(CerrarCajaView.numero(factor) ?? 1, 0.01)
                        fila.confirmado = true
                        onListo(fila)
                        dismiss()
                    }
                    .disabled(fila.producto == nil || (CerrarCajaView.numero(cantidad) ?? 0) <= 0)
                }
            }
            .onAppear {
                cantidad = fila.renglon.cantidad.formatted()
                factor = fila.factor.formatted()
            }
            .sheet(item: $creando, onDismiss: {
                // Si se guardó, queda ligado al producto nuevo.
                if let id = ultimoCreado, let p = inv.producto(id) { fila.producto = p; fila.aprendido = false; factor = "1" }
            }) { p in
                ProductoFormView(producto: p, desdePedido: true)
            }
        }
    }

    @State private var ultimoCreado: UUID?

    /// "GUANTE NITRILO AMBIDERM" + "MEDIANO / NEGRO" → "Guante nitrilo ambiderm mediano / negro".
    private func sugerirNombre() -> String {
        let t = [fila.renglon.nombre, fila.renglon.detalle].compactMap { $0 }.joined(separator: " ").lowercased()
        return t.prefix(1).uppercased() + t.dropFirst()
    }
}

// MARK: - Escáner de documentos del iPhone

struct EscanerNota: UIViewControllerRepresentable {
    var alTerminar: ([UIImage]) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let c = VNDocumentCameraViewController()
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinador { Coordinador(alTerminar) }

    final class Coordinador: NSObject, VNDocumentCameraViewControllerDelegate {
        let alTerminar: ([UIImage]) -> Void
        init(_ f: @escaping ([UIImage]) -> Void) { alTerminar = f }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            alTerminar((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { alTerminar([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { alTerminar([]) }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
