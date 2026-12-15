import Foundation
import Vision
import CoreGraphics

/// Un texto leído en la foto, con su posición (0 a 1, origen abajo a la izquierda, como Vision).
struct TextoLeido: Hashable {
    var texto: String
    var minX: Double
    var midY: Double
    var maxX: Double
}

/// Un renglón de la nota: lo que se compró, cuántos y a cuánto.
struct RenglonNota: Identifiable, Hashable {
    var id = UUID()
    /// Primera línea (el producto como lo escribe el proveedor).
    var nombre: String
    /// Líneas de abajo: color, tamaño, presentación…
    var detalle: String?
    var cantidad: Decimal
    var precioUnitario: Decimal
    var importe: Decimal { cantidad * precioUnitario }
    /// Texto con el que se recuerda a qué producto corresponde.
    var clave: String { LectorNota.normalizar([nombre, detalle].compactMap { $0 }.joined(separator: " ")) }
}

/// Lo que se pudo leer de una nota de venta del proveedor.
struct NotaLeida: Hashable {
    var renglones: [RenglonNota] = []
    var fecha: Date?
    var folio: String?
    var proveedor: String?
    var subtotal: Decimal?
    var total: Decimal?
    var suma: Decimal { renglones.reduce(0) { $0 + $1.importe } }

    /// Junta varias páginas (o varias fotos) de la misma nota.
    mutating func agregar(_ otra: NotaLeida) {
        renglones += otra.renglones
        fecha = fecha ?? otra.fecha
        folio = folio ?? otra.folio
        proveedor = proveedor ?? otra.proveedor
        subtotal = otra.subtotal ?? subtotal
        total = otra.total ?? total
    }
    /// La suma de los renglones coincide con el total impreso: se leyó todo.
    var cuadra: Bool {
        guard let t = total ?? subtotal, !renglones.isEmpty else { return false }
        return abs(NSDecimalNumber(decimal: t - suma).doubleValue) < 0.5
    }
}

/// Lee notas de venta impresas (formato de Depósito Dental Monterrey y parecidos):
/// cada producto termina en una línea "2 x 450,00 $".
enum LectorNota {

    /// Reconocimiento de texto en el teléfono (sin internet).
    static func leerTexto(_ imagen: CGImage, orientacion: CGImagePropertyOrientation = .up) async throws -> [TextoLeido] {
        try await Task.detached(priority: .userInitiated) {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.recognitionLanguages = ["es-MX", "es"]
            req.usesLanguageCorrection = false
            try VNImageRequestHandler(cgImage: imagen, orientation: orientacion).perform([req])
            return (req.results ?? []).compactMap { o in
                guard let t = o.topCandidates(1).first?.string else { return nil }
                let b = o.boundingBox
                return TextoLeido(texto: t, minX: b.minX, midY: b.midY, maxX: b.maxX)
            }
        }.value
    }

    // MARK: Interpretación

    private static let reCantidad = try! NSRegularExpression(pattern: #"^(\d+(?:[.,]\d+)?)\s*[xX×*]\s*\$?\s*(\d[\d.,]*[.,]\d{2}\s*[$Ss]?|\d[\d.,]*\s*\$)$"#)
    private static let reDinero = try! NSRegularExpression(pattern: #"^\$?\s*[\d.,]+\s*[$Ss]?$"#)
    private static let reFecha = try! NSRegularExpression(
        pattern: #"(\d{1,2})\s+(ene|feb|mar|abr|may|jun|jul|ago|sep|oct|nov|dic)[a-z]*\.?\s+(\d{4})"#, options: .caseInsensitive)
    private static let reFolio = try! NSRegularExpression(pattern: #"recibo\s*:?\s*#?\s*([\w-]+)"#, options: .caseInsensitive)

    static func interpretar(_ textos: [TextoLeido]) -> NotaLeida {
        let lineas = textos
            .map { TextoLeido(texto: limpiar($0.texto), minX: $0.minX, midY: $0.midY, maxX: $0.maxX) }
            .filter { !$0.texto.isEmpty }
            .sorted { $0.midY > $1.midY }
        var nota = NotaLeida()

        let venta = lineas.first { normalizar($0.texto) == "venta" }
        let subtotal = lineas.first { normalizar($0.texto).hasPrefix("subtotal") }
        let arriba = venta?.midY ?? 1
        let abajo = subtotal?.midY ?? (lineas.first { normalizar($0.texto).contains("total del pedido") }?.midY ?? 0)
        let cuerpo = lineas.filter { $0.midY < arriba - 0.002 && $0.midY > abajo }

        // Columna de los productos: donde están las líneas "N x precio".
        let anclas = cuerpo.filter { coincide(reCantidad, $0.texto) }
        let columna = anclas.map(\.minX).sorted().dropFirst(anclas.count / 2).first ?? (venta?.minX ?? 0)
        var pendientes: [String] = []
        for l in cuerpo {
            if let m = partes(reCantidad, l.texto), let c = numero(m[0]), let p = numero(m[1]) {
                guard !pendientes.isEmpty else { continue }
                nota.renglones.append(RenglonNota(
                    nombre: pendientes[0],
                    detalle: pendientes.count > 1 ? pendientes.dropFirst().joined(separator: " ") : nil,
                    cantidad: c, precioUnitario: p))
                pendientes = []
            } else if !coincide(reDinero, l.texto), abs(l.minX - columna) < 0.1, l.texto.count > 1 {
                pendientes.append(l.texto)
            }
        }
        if let s = subtotal { nota.subtotal = dineroCercano(a: s.midY, en: lineas) }
        if let t = lineas.first(where: { normalizar($0.texto).contains("total del pedido") }) {
            nota.total = lineas.filter { $0.midY < t.midY && $0.midY > t.midY - 0.05 && coincide(reDinero, $0.texto) }
                .compactMap { numero($0.texto) }.first
        }
        let todo = lineas.map(\.texto).joined(separator: "\n")
        if let m = partes(reFecha, todo) { nota.fecha = fecha(dia: m[0], mes: m[1], anio: m[2]) }
        if let m = partes(reFolio, todo) { nota.folio = m[0] }
        if normalizar(todo).contains("deposito dental monterrey") { nota.proveedor = "Depósito Dental Monterrey" }
        return nota
    }

    // MARK: Ayudas

    /// Vision a veces confunde letras latinas con cirílicas (НТАЗ → HTA3).
    static func limpiar(_ s: String) -> String {
        let mapa: [Character: Character] = ["А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P",
                                            "С": "C", "Т": "T", "Х": "X", "З": "3", "а": "a", "е": "e", "о": "o", "р": "p",
                                            "с": "c", "х": "x", "у": "y"]
        return String(s.map { mapa[$0] ?? $0 }).trimmingCharacters(in: .whitespaces)
    }

    /// Minúsculas, sin acentos ni signos: para comparar textos.
    static func normalizar(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_MX"))
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// "1.550,00" → 1550; "450,00 $" → 450; "2" → 2.
    static func numero(_ s: String) -> Decimal? {
        // Vision a veces lee el "$" como "S": se queda solo con dígitos y separadores.
        let t = s.filter { $0.isNumber || $0 == "," || $0 == "." }
        // Si termina en separador + 2 dígitos, esos son los centavos; los demás separadores son de miles.
        var entero = t, centavos = ""
        if t.count > 3, let sep = t.index(t.endIndex, offsetBy: -3, limitedBy: t.startIndex), [",", "."].contains(t[sep]) {
            entero = String(t[..<sep]); centavos = String(t[t.index(after: sep)...])
        }
        entero = entero.filter(\.isNumber)
        guard !entero.isEmpty || !centavos.isEmpty else { return nil }
        return Decimal(string: (entero.isEmpty ? "0" : entero) + (centavos.isEmpty ? "" : "." + centavos),
                       locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func dineroCercano(a y: Double, en lineas: [TextoLeido]) -> Decimal? {
        lineas.filter { abs($0.midY - y) < 0.012 && coincide(reDinero, $0.texto) }
            .compactMap { numero($0.texto) }.first
    }

    private static func coincide(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func partes(_ re: NSRegularExpression, _ s: String) -> [String]? {
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).compactMap { Range(m.range(at: $0), in: s).map { String(s[$0]) } }
    }

    private static func fecha(dia: String, mes: String, anio: String) -> Date? {
        let meses = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]
        guard let d = Int(dia), let a = Int(anio), let i = meses.firstIndex(of: String(mes.lowercased().prefix(3))) else { return nil }
        var c = DateComponents(); c.year = a; c.month = i + 1; c.day = d; c.hour = 12
        return Calendar(identifier: .gregorian).date(from: c)
    }
}
