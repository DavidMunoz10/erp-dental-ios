import SwiftUI
import PhotosUI
import PDFKit
import UniformTypeIdentifiers

/// Pestaña Archivos: botones grandes para tomar foto o subir, Antes y Después lado a lado,
/// y abajo radiografías, otras fotos y documentos.
struct ArchivosSecciones: View {
    @Environment(SesionStore.self) private var sesion
    let store: ExpedienteStore
    @State private var abierto: ArchivoPaciente?
    @State private var agregar = AgregarArchivo()

    private func de(_ t: TipoArchivo) -> [ArchivoPaciente] {
        store.archivos.filter { $0.tipo == t }.sorted { ($0.fecha, $0.subidoEn ?? .distantPast) < ($1.fecha, $1.subidoEn ?? .distantPast) }
    }

    var body: some View {
        Section {
            Group { if sesion.puedeEditarExpediente { HStack(spacing: 12) {
                BotonGrande(titulo: "Tomar foto", icono: "camera.fill") { agregar.camara(tipo: nil, store: store) }
                Menu {
                    Button("De la galería de fotos", systemImage: "photo.on.rectangle") { agregar.galeria(tipo: nil) }
                    Button("De Archivos (PDF, fotos por AirDrop o USB)", systemImage: "folder") { agregar.archivo(tipo: nil) }
                } label: {
                    EtiquetaBotonGrande(titulo: "Subir archivo", icono: "square.and.arrow.up")
                }
            } } else { Text("Solo doctores y administración suben archivos.").font(.footnote).foregroundStyle(.secondary).padding(.horizontal) } }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            // Van en esta sección porque siempre existe (un ForEach vacío no presentaría nada).
            .fullScreenCover(item: $abierto) { a in VisorArchivo(store: store, archivo: a) }
            .modifier(PresentadorArchivos(store: store, agregar: $agregar))
        }

        Section {
            let antes = de(.antes), despues = de(.despues)
            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    encabezado(.antes, hay: !antes.isEmpty)
                    encabezado(.despues, hay: !despues.isEmpty)
                }
                ForEach(0..<max(antes.count, despues.count, 1), id: \.self) { i in
                    HStack(alignment: .top, spacing: 12) {
                        celda(i < antes.count ? antes[i] : nil, tipo: .antes).frame(maxWidth: .infinity)
                        celda(i < despues.count ? despues[i] : nil, tipo: .despues).frame(maxWidth: .infinity)
                    }
                }
            }
            .padding(.vertical, 6)
        } header: {
            Text("Antes y después")
        } footer: {
            Text("Adjunta aquí las fotos profesionales del inicio y del final del tratamiento. Pásalas al iPhone por AirDrop o guárdalas en Archivos, y toca el recuadro para adjuntarlas.")
        }

        ForEach(TipoArchivo.otros) { tipo in
            let lista = de(tipo).reversed()
            if !lista.isEmpty {
                Section(tipo.plural) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                        ForEach(Array(lista)) { a in
                            Button { abierto = a } label: { MiniaturaArchivo(store: store, archivo: a) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    @ViewBuilder private func opcionesAdjuntar(_ tipo: TipoArchivo) -> some View {
        Button("De la galería de fotos", systemImage: "photo.on.rectangle") { agregar.galeria(tipo: tipo) }
        Button("De Archivos (AirDrop, USB, iCloud)", systemImage: "folder") { agregar.archivo(tipo: tipo) }
        Button("Tomar foto con el iPhone", systemImage: "camera") { agregar.camara(tipo: tipo, store: store) }
    }

    /// "Antes" con un + para adjuntar más fotos de la misma sesión.
    private func encabezado(_ tipo: TipoArchivo, hay: Bool) -> some View {
        HStack(spacing: 6) {
            Text(tipo.nombre).font(.subheadline.weight(.semibold))
            if hay && sesion.puedeEditarExpediente {
                Menu { opcionesAdjuntar(tipo) } label: {
                    Image(systemName: "plus.circle.fill").font(.title3)
                }
                .accessibilityLabel("Adjuntar otra foto de \(tipo.nombre.lowercased())")
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func celda(_ a: ArchivoPaciente?, tipo: TipoArchivo) -> some View {
        if let a {
            Button { abierto = a } label: { MiniaturaArchivo(store: store, archivo: a) }.buttonStyle(.plain)
        } else if !sesion.puedeEditarExpediente {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { Text("Sin foto").font(.caption).foregroundStyle(.tertiary) }
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.quaternary) }
        } else {
            Menu { opcionesAdjuntar(tipo) } label: {
                Color.clear
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "paperclip").font(.title2)
                            Text("Adjuntar foto de \(tipo.nombre.lowercased())").font(.caption).multilineTextAlignment(.center)
                        }
                        .foregroundStyle(.secondary)
                        .padding(8)
                    }
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

struct BotonGrande: View {
    let titulo: String
    let icono: String
    var accion: () -> Void
    var body: some View {
        Button(action: accion) { EtiquetaBotonGrande(titulo: titulo, icono: icono) }.buttonStyle(.plain)
    }
}

struct EtiquetaBotonGrande: View {
    let titulo: String
    let icono: String
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icono).font(.title2).frame(height: 30)
            Text(titulo).font(.subheadline.weight(.medium))
        }
        .foregroundStyle(.tint)
        .frame(maxWidth: .infinity, minHeight: 84)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 22))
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
    @Environment(SesionStore.self) private var sesion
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
                        if sesion.puedeEditarExpediente {
                            Button("Quitar del expediente", systemImage: "trash", role: .destructive) { confirmarQuitar = true }
                        }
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

    init(store: ExpedienteStore, datos: Data, mime: String, ext: String, tipo: TipoArchivo? = nil) {
        self.store = store; self.datos = datos; self.mime = mime; self.ext = ext
        _tipo = State(initialValue: tipo ?? (mime == "application/pdf" ? .documento : .foto))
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
                Section("¿Qué es?") {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(TipoArchivo.allCases) { t in
                            Button { tipo = t } label: {
                                Label(t.nombre, systemImage: t.icono)
                                    .font(.subheadline)
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .foregroundStyle(tipo == t ? Color.white : Color.primary)
                                    .background(tipo == t ? Color.accentColor : Color(.tertiarySystemFill), in: .rect(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                }
                Section {
                    TextField(tipo == .radiografia ? "Nombre (ej. Panorámica)" : "Nombre (opcional)", text: $nombre)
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

/// Qué se va a agregar y desde dónde.
@MainActor struct AgregarArchivo {
    var tipo: TipoArchivo?
    var usandoCamara = false
    var eligiendoFoto = false
    var eligiendoArchivo = false

    /// En el simulador (o un iPad sin cámara) se abre la galería.
    mutating func camara(tipo: TipoArchivo?, store: ExpedienteStore) {
        self.tipo = tipo ?? Self.sugerido(store)
        if UIImagePickerController.isSourceTypeAvailable(.camera) { usandoCamara = true } else { eligiendoFoto = true }
    }
    mutating func galeria(tipo: TipoArchivo?) { self.tipo = tipo; eligiendoFoto = true }
    mutating func archivo(tipo: TipoArchivo?) { self.tipo = tipo; eligiendoArchivo = true }

    /// Si hay una foto de antes sin su después, lo más probable es que sea la de después; si no, la de antes.
    /// Se puede cambiar antes de subir.
    static func sugerido(_ store: ExpedienteStore) -> TipoArchivo {
        let antes = store.archivos.filter { $0.tipo == .antes }.count
        let despues = store.archivos.filter { $0.tipo == .despues }.count
        return despues < antes ? .despues : .antes
    }
}

/// Cámara, galería, PDF y la hoja para confirmar antes de subir.
struct PresentadorArchivos: ViewModifier {
    let store: ExpedienteStore
    @Binding var agregar: AgregarArchivo
    @State private var fotos: PhotosPickerItem?
    @State private var pendiente: Pendiente?
    @State private var error: String?

    struct Pendiente: Identifiable { let id = UUID(); let datos: Data; let mime: String; let ext: String; let tipo: TipoArchivo? }

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $agregar.usandoCamara) {
                Camara { img in
                    agregar.usandoCamara = false
                    if let img, let d = img.jpegData(compressionQuality: 1) { preparar(d, esPDF: false) }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $agregar.eligiendoFoto, selection: $fotos, matching: .images)
            .fileImporter(isPresented: $agregar.eligiendoArchivo, allowedContentTypes: [.pdf, .jpeg, .png, .heic]) { r in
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
            .sheet(item: $pendiente) { p in SubirArchivoView(store: store, datos: p.datos, mime: p.mime, ext: p.ext, tipo: p.tipo) }
            .alert("Error", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
    }

    /// Las imágenes se guardan como JPEG de hasta 4000 px y calidad alta: conserva el detalle de las
    /// fotos profesionales sin pasar del límite de 20 MB.
    private func preparar(_ d: Data, esPDF: Bool) {
        let limite = 20 * 1024 * 1024
        if esPDF {
            guard d.count <= limite else { error = "El PDF pesa más de 20 MB."; return }
            pendiente = Pendiente(datos: d, mime: "application/pdf", ext: "pdf", tipo: agregar.tipo ?? .documento)
            return
        }
        guard let img = UIImage(data: d) else { error = "No se pudo leer la imagen."; return }
        let lado = max(img.size.width, img.size.height)
        let escala = lado > 4000 ? 4000 / lado : 1
        let tam = CGSize(width: img.size.width * escala, height: img.size.height * escala)
        let formato = UIGraphicsImageRendererFormat(); formato.scale = 1
        let final = UIGraphicsImageRenderer(size: tam, format: formato).image { _ in img.draw(in: CGRect(origin: .zero, size: tam)) }
        guard let jpg = final.jpegData(compressionQuality: 0.9), jpg.count <= limite else {
            error = "La imagen es demasiado grande."; return
        }
        pendiente = Pendiente(datos: jpg, mime: "image/jpeg", ext: "jpg", tipo: agregar.tipo)
    }
}

/// Cámara del sistema.
struct Camara: UIViewControllerRepresentable {
    var alTerminar: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinador { Coordinador(alTerminar: alTerminar) }

    final class Coordinador: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let alTerminar: (UIImage?) -> Void
        init(alTerminar: @escaping (UIImage?) -> Void) { self.alTerminar = alTerminar }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            alTerminar(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { alTerminar(nil) }
    }
}
