import SwiftUI

/// Caras de un diente. o = oclusal/incisal, m = mesial, d = distal, v = vestibular, l = lingual/palatino.
enum CaraDental: String, CaseIterable, Codable, Identifiable {
    case o, m, d, v, l
    var id: String { rawValue }
    func nombre(anterior: Bool, superior: Bool) -> String {
        switch self {
        case .o: anterior ? "Incisal" : "Oclusal"
        case .m: "Mesial"
        case .d: "Distal"
        case .v: "Vestibular"
        case .l: superior ? "Palatina" : "Lingual"
        }
    }
}

enum CondicionDental: String, CaseIterable, Codable, Identifiable {
    case caries, resina, amalgama, sellador, fractura, endodoncia, corona, implante, ausente, extraccion, protesis
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .caries: "Caries"
        case .resina: "Resina"
        case .amalgama: "Amalgama"
        case .sellador: "Sellador"
        case .fractura: "Fractura"
        case .endodoncia: "Endodoncia"
        case .corona: "Corona"
        case .implante: "Implante"
        case .ausente: "Ausente"
        case .extraccion: "Extracción"
        case .protesis: "Prótesis"
        }
    }

    /// Se marca en caras específicas (las demás aplican a todo el diente).
    var porCara: Bool { [.caries, .resina, .amalgama, .sellador].contains(self) }

    /// Estado con el que se propone al elegirla: la caries y la extracción casi siempre son pendientes.
    var estadoSugerido: EstadoDental { [.caries, .extraccion, .fractura].contains(self) ? .porHacer : .existente }
}

enum EstadoDental: String, CaseIterable, Codable, Identifiable {
    case existente, porHacer = "por_hacer", realizado
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .existente: "Ya lo tenía"
        case .porHacer: "Por hacer"
        case .realizado: "Realizado"
        }
    }
    /// Convención del odontograma: rojo = pendiente, azul = hecho.
    var color: Color { self == .porHacer ? .red : .blue }
}

struct RegistroDental: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var pacienteId: UUID
    var diente: Int
    var caras: [CaraDental] = []
    var condicion: CondicionDental
    var estado: EstadoDental
    var nota: String?
    var registradoPor: UUID?
    var registradoEn: Date?
    var realizadoEn: Date?
    var realizadoPor: UUID?

    enum CodingKeys: String, CodingKey {
        case id, diente, caras, condicion, estado, nota
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case registradoPor = "registrado_por"
        case registradoEn = "registrado_en"
        case realizadoEn = "realizado_en"
        case realizadoPor = "realizado_por"
    }

    /// Lo que se manda al crear (la base pone autor y fechas).
    struct Nuevo: Encodable {
        let id: UUID, clinica_id: UUID, paciente_id: UUID, diente: Int
        let caras: [CaraDental], condicion: CondicionDental, estado: EstadoDental, nota: String?
        init(_ r: RegistroDental) {
            (id, clinica_id, paciente_id, diente, caras, condicion, estado, nota) =
                (r.id, r.clinicaId, r.pacienteId, r.diente, r.caras, r.condicion, r.estado, r.nota)
        }
    }

    var descripcion: String {
        guard !caras.isEmpty else { return condicion.nombre }
        let d = Diente(numero: diente)
        return condicion.nombre + " · " + caras.map { $0.nombre(anterior: d.anterior, superior: d.superior) }.joined(separator: ", ")
    }
}

/// Numeración FDI: cuadrante (1–4 permanentes, 5–8 temporales) + posición desde la línea media.
struct Diente: Hashable, Identifiable {
    let numero: Int
    var id: Int { numero }
    var cuadrante: Int { numero / 10 }
    var posicion: Int { numero % 10 }
    var temporal: Bool { cuadrante >= 5 }
    var superior: Bool { [1, 2, 5, 6].contains(cuadrante) }
    /// Lado derecho del paciente (izquierda en la pantalla).
    var derecho: Bool { [1, 4, 5, 8].contains(cuadrante) }
    var anterior: Bool { posicion <= 3 }

    var nombre: String {
        let tipo: String
        if temporal {
            tipo = ["", "Incisivo central", "Incisivo lateral", "Canino", "Primer molar", "Segundo molar"][posicion]
        } else {
            tipo = ["", "Incisivo central", "Incisivo lateral", "Canino", "Primer premolar", "Segundo premolar",
                    "Primer molar", "Segundo molar", "Tercer molar"][posicion]
        }
        return "\(tipo) \(superior ? "superior" : "inferior") \(derecho ? "derecho" : "izquierdo")"
            + (temporal ? " (temporal)" : "")
    }

    /// Filas tal como se ven de frente al paciente: su derecha a la izquierda de la pantalla.
    static func arcada(superior: Bool, temporal: Bool) -> (izquierda: [Diente], derecha: [Diente]) {
        let n = temporal ? 5 : 8
        let (cIzq, cDer) = superior ? (temporal ? (5, 6) : (1, 2)) : (temporal ? (8, 7) : (4, 3))
        return ((1...n).reversed().map { Diente(numero: cIzq * 10 + $0) }, (1...n).map { Diente(numero: cDer * 10 + $0) })
    }
}

struct ArchivoPaciente: Codable, Identifiable, Hashable {
    var id: UUID
    var clinicaId: UUID
    var pacienteId: UUID
    var ruta: String
    var tipo: TipoArchivo
    var nombre: String?
    var mime: String
    var tamano: Int
    var nota: String?
    var fecha: String          // yyyy-MM-dd
    var subidoEn: Date?

    enum CodingKeys: String, CodingKey {
        case id, ruta, tipo, nombre, mime, tamano, nota, fecha
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case subidoEn = "subido_en"
    }

    var esImagen: Bool { mime.hasPrefix("image/") }
    var fechaLegible: String {
        guard let d = try? Date(fecha, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) else { return fecha }
        return d.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

enum TipoArchivo: String, CaseIterable, Codable, Identifiable {
    case antes, despues, radiografia, foto, documento
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .antes: "Antes"
        case .despues: "Después"
        case .radiografia: "Radiografía"
        case .foto: "Otra foto"
        case .documento: "Documento"
        }
    }
    var plural: String {
        switch self {
        case .antes: "Antes"
        case .despues: "Después"
        case .radiografia: "Radiografías"
        case .foto: "Otras fotos"
        case .documento: "Documentos"
        }
    }
    var icono: String {
        switch self {
        case .antes: "arrow.uturn.backward.circle"
        case .despues: "sparkles"
        case .radiografia: "rays"
        case .foto: "camera"
        case .documento: "doc.text"
        }
    }
    /// Tipos que se guardan en secciones propias (antes y después van juntos arriba).
    static let otros: [TipoArchivo] = [.radiografia, .foto, .documento]
}
