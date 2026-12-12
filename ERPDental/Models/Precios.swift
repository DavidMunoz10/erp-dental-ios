import Foundation

/// Un procedimiento con el precio que maneja un doctor.
struct Precio: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var clinicaId: UUID
    var doctorId: UUID
    var clave: String?
    var especialidad: String
    var nombre: String
    var precio: Decimal?
    var costoMaterial: Decimal?
    var activo: Bool = true
    var actualizadoEn: Date?

    enum CodingKeys: String, CodingKey {
        case id, clave, especialidad, nombre, precio, activo
        case clinicaId = "clinica_id"
        case doctorId = "doctor_id"
        case costoMaterial = "costo_material"
        case actualizadoEn = "actualizado_en"
    }

    /// Porcentaje del precio que queda después del material.
    var margen: Int? {
        guard let precio, let costoMaterial, precio > 0 else { return nil }
        // intValue de NSDecimalNumber falla con muchos decimales; se pasa por Double.
        return Int(NSDecimalNumber(decimal: (precio - costoMaterial) / precio * 100).doubleValue.rounded(.down))
    }

    func debajoDelMargen(_ minimo: Int) -> Bool { (margen ?? 100) < minimo }
}

struct CambioPrecio: Codable, Identifiable, Hashable {
    let id: UUID
    let precio: Decimal?
    let costoMaterial: Decimal?
    let cambiadoEn: Date

    enum CodingKeys: String, CodingKey {
        case id, precio
        case costoMaterial = "costo_material"
        case cambiadoEn = "cambiado_en"
    }
}

enum Dinero {
    static func texto(_ d: Decimal?) -> String {
        guard let d else { return "Sin precio" }
        return d.formatted(.currency(code: "MXN").precision(.fractionLength(d == d.rounded() ? 0 : 2)).locale(Locale(identifier: "es_MX")))
    }

    /// Precio para que el material no pase de (100 - margen)% del precio, redondeado hacia arriba a 50.
    static func sugerido(costo: Decimal, margen: Int) -> Decimal {
        let base = costo / (1 - Decimal(margen) / 100)
        let pasos = NSDecimalNumber(decimal: base / 50).doubleValue.rounded(.up)
        return Decimal(pasos * 50)
    }
}

extension Decimal {
    func rounded() -> Decimal {
        var a = self, r = Decimal()
        NSDecimalRound(&r, &a, 0, .plain)
        return r
    }
}

/// Lista inicial de procedimientos comunes en México. Cada doctor elige los que hace y pone su precio.
enum CatalogoProcedimientos {
    struct Item: Identifiable, Hashable { let clave: String; let especialidad: String; let nombre: String; var id: String { clave } }

    static let especialidades = ["General", "Endodoncia", "Periodoncia", "Cirugía", "Implantes", "Prótesis",
                                 "Ortodoncia", "Odontopediatría", "Estética", "Otros"]

    /// Posición en el catálogo, para ordenar como en la lista (los propios van al final).
    static func orden(_ clave: String?) -> Int { clave.flatMap { c in items.firstIndex { $0.clave == c } } ?? Int.max }

    static let items: [Item] = {
        let datos: [(String, [(String, String)])] = [
            ("General", [
                ("consulta", "Consulta de valoración"), ("limpieza", "Limpieza dental (profilaxis)"),
                ("resina_1", "Resina de una cara"), ("resina_2", "Resina de dos o más caras"),
                ("amalgama", "Amalgama"), ("sellador", "Sellador de fosetas y fisuras"),
                ("fluor", "Aplicación de flúor"), ("ionomero", "Curación con ionómero de vidrio"),
                ("radiografia_periapical", "Radiografía periapical"), ("urgencia", "Atención de urgencia"),
            ]),
            ("Endodoncia", [
                ("endo_anterior", "Endodoncia anterior (1 conducto)"), ("endo_premolar", "Endodoncia premolar"),
                ("endo_molar", "Endodoncia molar"), ("retratamiento", "Retratamiento de conductos"),
                ("poste", "Poste de fibra de vidrio"),
            ]),
            ("Periodoncia", [
                ("raspado", "Raspado y alisado radicular (por cuadrante)"), ("curetaje", "Curetaje"),
                ("gingivectomia", "Gingivectomía"), ("injerto_encia", "Injerto de encía"),
                ("mantenimiento_perio", "Mantenimiento periodontal"),
            ]),
            ("Cirugía", [
                ("extraccion_simple", "Extracción simple"), ("extraccion_quirurgica", "Extracción quirúrgica"),
                ("tercer_molar", "Extracción de tercer molar (muela del juicio)"), ("frenectomia", "Frenectomía"),
                ("biopsia", "Biopsia"),
            ]),
            ("Implantes", [
                ("implante", "Implante dental"), ("corona_implante", "Corona sobre implante"),
                ("injerto_oseo", "Injerto óseo"), ("elevacion_seno", "Elevación de seno maxilar"),
            ]),
            ("Prótesis", [
                ("corona_zirconia", "Corona de zirconia"), ("corona_metal_porcelana", "Corona metal-porcelana"),
                ("corona_emax", "Corona de disilicato (e.max)"), ("incrustacion", "Incrustación (inlay/onlay)"),
                ("puente", "Puente fijo (por unidad)"), ("protesis_total", "Prótesis total (dentadura)"),
                ("protesis_removible", "Prótesis parcial removible"), ("provisional", "Corona provisional"),
            ]),
            ("Ortodoncia", [
                ("orto_estudio", "Estudio de ortodoncia"), ("brackets_metalicos", "Brackets metálicos (colocación)"),
                ("brackets_esteticos", "Brackets estéticos (colocación)"), ("alineadores", "Alineadores transparentes"),
                ("orto_mensualidad", "Ajuste mensual de ortodoncia"), ("retenedor", "Retenedor"),
            ]),
            ("Odontopediatría", [
                ("pulpotomia", "Pulpotomía"), ("corona_acero", "Corona de acero-cromo"),
                ("mantenedor", "Mantenedor de espacio"), ("extraccion_temporal", "Extracción de diente temporal"),
            ]),
            ("Estética", [
                ("blanqueamiento", "Blanqueamiento en consultorio"), ("blanqueamiento_casa", "Blanqueamiento en casa (guardas)"),
                ("carilla_resina", "Carilla de resina"), ("carilla_porcelana", "Carilla de porcelana"),
                ("diseno_sonrisa", "Diseño de sonrisa"),
            ]),
            ("Otros", [
                ("guarda", "Guarda oclusal"), ("fotos_profesionales", "Sesión de fotos clínicas profesionales"),
                ("radiografia_panoramica", "Radiografía panorámica"),
            ]),
        ]
        return datos.flatMap { esp, lista in lista.map { Item(clave: $0.0, especialidad: esp, nombre: $0.1) } }
    }()
}
