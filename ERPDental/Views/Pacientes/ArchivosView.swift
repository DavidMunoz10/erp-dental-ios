import SwiftUI
import PhotosUI
import PDFKit
import UniformTypeIdentifiers

/// Secciones de archivos (radiografías, fotos, documentos) dentro de la List del expediente.
struct ArchivosSecciones: View {
    let store: ExpedienteStore
    @State private var abierto: ArchivoPaciente?

    var body: some View {
        if store.archivos.isEmpty && !store.cargando {
            Section {
                ContentUnavailableView {
                    Label("Sin archivos", systemImage: "photo.on.rectangle")
                } description: {
                    Text("Sube radiografías, fotos o documentos con el botón +.")
                }
            }
        }
        ForEach(TipoArchivo.allCases) { tipo in
            let lista = store.archivos.filter { $0.tipo == tipo }
            if !lista.isEmpty {
                Section(tipo.plural) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(lista) { a in
                            Button { abierto = a } label: { MiniaturaArchivo(store: store, archivo: a) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .fullScreenCover(item: $abierto) { a in VisorArchivo(store: store, archivo: a) }
    }
}

struct MiniaturaArchivo: View {
    let store: ExpedienteStore
    let archivo: ArchivoPaciente
    @State private var imagen: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Color(.tertiarySystemFill)
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let imagen {
                        Image(uiImage: imagen).resizable().scaledToFill()
                    } else {
                        Image(systemName: archivo.esImagen ? archivo.tipo.icono : "doc.richtext")
                            .font(.title2).foregroundStyle(.secondary)
                    }
                }
                .clipShape(.rect(cornerRadius: 8))
            Text(archivo.nombre ?? archivo.tipo.nombre).font(.caption).lineLimit(1)
            Text(archivo.fechaLegible).font(.caption2).foregroundStyle(.secondary)
        }
        .task(id: archivo.id) {
            guard archivo.esImagen, imagen == nil, let d = await store.datos(de: archivo) else { return }
            imagen = await Task.detached { UIImage(data: d)?.preparingThumbnail(of: CGSize(width: 300, height: 300)) }.value
        }
    }
}

/// Pantalla completa: imagen con zoom o PDF, compartir y quitar.
struct VisorArchivo: View {
    @Environment(\.dismiss) private var dismiss
    let store: ExpedienteStore
    let archivo: ArchivoPaciente
    @State private var datos: Data?
    @State private var cargando = true
    @State private var confirmarQuitar = false
    @State private var zoom: CGFloat = 1
    @State private var zoomBase: CGFloat = 1

    var body: some View {
        NavigationStack {
            Group {
                if let datos, archivo.esImagen, let img = UIImage(data: datos) {
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: img).resizable().scaledToFit()
                            .frame(width: UIScreen.main.bounds.width * zoom)
                    }
                    .gesture(MagnifyGesture()
                        .onChanged { zoom = min(max(zoomBase * $0.magnification, 1), 5) }
                        .onEnded { _ in zoomBase = zoom })
                    .onTapGesture(count: 2) { withAnimation { zoom = zoom > 1 ? 1 : 2.5; zoomBase = zoom } }
                } else if let datos, !archivo.esImagen {
                    VistaPDF(datos: datos)
                } else if cargando {
                    ProgressView()
                } else {
                    ContentUnavailableView("No se pudo abrir", systemImage: "exclamationmark.triangle")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let n = archivo.nota, !n.isEmpty {
                    Text(n).font(.footnote).padding().frame(maxWidth: .infinity, alignment: .leading).background(.bar)
                }
            }
            .navigationTitle(archivo.nombre ?? archivo.tipo.nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(archivo.nombre ?? archivo.tipo.nombre).font(.headline).lineLimit(1)
                        Text("\(archivo.tipo.nombre) · \(archivo.fechaLegible)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu("Opciones", systemImage: "ellipsis") {
                        if let url = archivoTemporal {
                            ShareLink(item: url) { Label("Compartir", systemImage: "square.and.arrow.up") }
                        }
                        Button("Quitar del expediente", systemImage: "trash", role: .destructive) { confirmarQuitar = true }
                    }
                }
            }
            .confirmationDialog("¿Quitar este archivo del expediente?", isPresented: $confirmarQuitar, titleVisibility: .visible) {
                Button("Quitar", role: .destructive) {
                    Task { await store.quitar(archivo); dismiss() }
                }
            } message: {
                Text("Usa esto si se subió por error. Queda guardado quién lo quitó y cuándo.")
            }
        }
        .task {
            datos = await store.datos(de: archivo)
            cargando = false
        }
    }

    /// Copia temporal para compartir (por ejemplo, mandar la radiografía al especialista).
    private var archivoTemporal: URL? {
        guard let datos else { return nil }
        let ext = archivo.ruta.split(separator: ".").last.map(String.init) ?? "jpg"
        let nombre = (archivo.nombre ?? archivo.tipo.nombre).replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(nombre).\(ext)")
        try? datos.write(to: url)
        return url
    }
}

struct VistaPDF: UIViewRepresentable {
    let datos: Data
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.document = PDFDocument(data: datos)
        return v
    }
    func updateUIView(_ v: PDFView, context: Context) {}
}

/// Elegir de la fototeca o de Archivos, y luego tipo, nombre, fecha y nota.
struct SubirArchivoView: View {
    @Environment(\.dismiss) private var dismiss
    let store: ExpedienteStore
    let datos: Data
    let mime: String
    let ext: String

    @State private var tipo: TipoArchivo
    @State private var nombre = ""
    @State private var fecha = Date()
    @State private var nota = ""
    @State private var subiendo = false

    init(store: ExpedienteStore, datos: Data, mime: String, ext: String) {
        self.store = store; self.datos = datos; self.mime = mime; self.ext = ext
        _tipo = State(initialValue: mime == "application/pdf" ? .documento : .radiografia)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let img = UIImage(data: datos) {
                        Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 220)
                            .frame(maxWidth: .infinity)
                    } else {
                        Label("PDF · \(ByteCountFormatter.string(fromByteCount: Int64(datos.count), countStyle: .file))",
                              systemImage: "doc.richtext")
                    }
                }
                Section {
                    Picker("Tipo", selection: $tipo) {
                        ForEach(TipoArchivo.allCases) { Text($0.nombre).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    TextField("Nombre (ej. Panorámica)", text: $nombre)
                    DatePicker("Fecha", selection: $fecha, in: ...Date(), displayedComponents: .date)
                    TextField("Nota (opcional)", text: $nota, axis: .vertical)
                }
            }
            .navigationTitle("Subir archivo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if subiendo { ProgressView() } else {
                        Button("Subir", systemImage: "checkmark") {
                            subiendo = true
                            Task {
                                let n = nombre.trimmingCharacters(in: .whitespaces)
                                let t = nota.trimmingCharacters(in: .whitespacesAndNewlines)
                                if await store.subirArchivo(datos: datos, mime: mime, extension: ext, tipo: tipo,
                                                            nombre: n.isEmpty ? nil : n, fecha: fecha, nota: t.isEmpty ? nil : t) {
                                    dismiss()
                                }
                                subiendo = false
                            }
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(subiendo)
    }
}

/// Botón + de la pestaña Archivos: fototeca o documento.
struct BotonAgregarArchivo: View {
    let store: ExpedienteStore
    @State private var fotos: PhotosPickerItem?
    @State private var eligiendoFoto = false
    @State private var eligiendoArchivo = false
    @State private var pendiente: Pendiente?
    @State private var error: String?

    struct Pendiente: Identifiable { let id = UUID(); let datos: Data; let mime: String; let ext: String }

    var body: some View {
        Menu("Agregar archivo", systemImage: "plus") {
            Button("Foto o radiografía", systemImage: "photo") { eligiendoFoto = true }
            Button("Documento PDF", systemImage: "doc") { eligiendoArchivo = true }
        }
        .photosPicker(isPresented: $eligiendoFoto, selection: $fotos, matching: .images)
        .fileImporter(isPresented: $eligiendoArchivo, allowedContentTypes: [.pdf, .jpeg, .png]) { r in
            guard case .success(let url) = r else { return }
            let acceso = url.startAccessingSecurityScopedResource()
            defer { if acceso { url.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: url) else { error = "No se pudo leer el archivo."; return }
            preparar(d, esPDF: url.pathExtension.lowercased() == "pdf")
        }
        .onChange(of: fotos) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self) { preparar(d, esPDF: false) }
                fotos = nil
            }
        }
        .sheet(item: $pendiente) { p in SubirArchivoView(store: store, datos: p.datos, mime: p.mime, ext: p.ext) }
        .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    /// Las imágenes se guardan como JPEG de hasta 3000 px: suficiente para diagnóstico y ligero de subir.
    private func preparar(_ d: Data, esPDF: Bool) {
        let limite = 20 * 1024 * 1024
        if esPDF {
            guard d.count <= limite else { error = "El PDF pesa más de 20 MB."; return }
            pendiente = Pendiente(datos: d, mime: "application/pdf", ext: "pdf")
            return
        }
        guard let img = UIImage(data: d) else { error = "No se pudo leer la imagen."; return }
        let lado = max(img.size.width, img.size.height)
        let escala = lado > 3000 ? 3000 / lado : 1
        let final = escala < 1
            ? UIGraphicsImageRenderer(size: CGSize(width: img.size.width * escala, height: img.size.height * escala),
                                      format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
                .image { _ in img.draw(in: CGRect(origin: .zero, size: CGSize(width: img.size.width * escala, height: img.size.height * escala))) }
            : img
        guard let jpg = final.jpegData(compressionQuality: 0.85), jpg.count <= limite else {
            error = "La imagen es demasiado grande."; return
        }
        pendiente = Pendiente(datos: jpg, mime: "image/jpeg", ext: "jpg")
    }
}
