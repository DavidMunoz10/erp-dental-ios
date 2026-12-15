import Foundation

enum CategoriaProducto: String, Codable, CaseIterable, Identifiable {
    case consumible, anestesia, resinas, endodoncia, protesis, ortodoncia, instrumental, limpieza, oficina, otro
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .consumible: "Consumibles"
        case .anestesia: "Anestesia"
        case .resinas: "Resinas y adhesivos"
        case .endodoncia: "Endodoncia"
        case .protesis: "Prótesis e impresión"
        case .ortodoncia: "Ortodoncia"
        case .instrumental: "Instrumental"
        case .limpieza: "Limpieza y esterilización"
        case .oficina: "Oficina"
        case .otro: "Otros"
        }
    }
    var icono: String {
        switch self {
        case .consumible: "bandage"
        case .anestesia: "syringe"
        case .resinas: "drop"
        case .endodoncia: "line.3.horizontal.decrease"
        case .protesis: "mouth"
        case .ortodoncia: "link"
        case .instrumental: "wrench.and.screwdriver"
        case .limpieza: "sparkles"
        case .oficina: "paperclip"
        case .otro: "shippingbox"
        }
    }
}

struct Producto: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var nombre: String = ""
    var categoria: CategoriaProducto = .consumible
    var unidad: String = "pieza"
    var stock: Decimal = 0
    var minimo: Decimal = 0
    var costoUnitario: Decimal?
    var proveedor: String?
    var codigo: String?
    var ubicacion: String?
    var notas: String?
    var activo: Bool = true
    var actualizadoEn: Date?

    enum CodingKeys: String, CodingKey {
        case id, nombre, categoria, unidad, stock, minimo, proveedor, codigo, ubicacion, notas, activo
        case clinicaId = "clinica_id"
        case costoUnitario = "costo_unitario"
        case actualizadoEn = "actualizado_en"
    }

    var agotado: Bool { stock <= 0 }
    /// Stock en o debajo del mínimo (solo si tiene mínimo).
    var bajo: Bool { minimo > 0 && stock <= minimo }
    /// Cuánto pedir para quedar al doble del mínimo.
    var sugeridoPedir: Decimal { max(minimo * 2 - stock, 0) }
    var valor: Decimal { stock * (costoUnitario ?? 0) }
}

enum TipoMovimiento: String, Codable, CaseIterable, Identifiable {
    case entrada, salida, ajuste
    var id: String { rawValue }
    var nombre: String {
        switch self { case .entrada: "Entrada"; case .salida: "Uso"; case .ajuste: "Ajuste de conteo" }
    }
    var icono: String {
        switch self { case .entrada: "arrow.down.circle"; case .salida: "arrow.up.circle"; case .ajuste: "slider.horizontal.3" }
    }
}

struct MovimientoInventario: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var productoId: UUID
    var tipo: TipoMovimiento
    var cantidad: Decimal
    var costoUnitario: Decimal?
    var nota: String?
    var pacienteId: UUID?
    var stockResultante: Decimal?
    var registradoPor: UUID?
    var creadoEn: Date?
    /// Folio de la nota del proveedor, en entradas registradas con "Recibir pedido".
    var referencia: String?

    enum CodingKeys: String, CodingKey {
        case id, tipo, cantidad, nota, referencia
        case clinicaId = "clinica_id"
        case productoId = "producto_id"
        case costoUnitario = "costo_unitario"
        case pacienteId = "paciente_id"
        case stockResultante = "stock_resultante"
        case registradoPor = "registrado_por"
        case creadoEn = "creado_en"
    }
}

/// Cómo se llama un producto en la nota del proveedor y a cuál del inventario corresponde.
struct EquivalenciaInventario: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    /// Texto normalizado de la nota (nombre + detalle).
    var clave: String
    var productoId: UUID
    /// Cuántas unidades del inventario trae cada una de la nota (ej. caja de 50 → 50 piezas).
    var factor: Decimal = 1

    enum CodingKeys: String, CodingKey {
        case id, clave, factor
        case clinicaId = "clinica_id"
        case productoId = "producto_id"
    }
}
