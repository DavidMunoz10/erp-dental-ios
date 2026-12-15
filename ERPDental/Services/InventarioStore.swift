import Foundation
import Observation
import Supabase

@MainActor
@Observable
final class InventarioStore {
    var productos: [Producto] = []
    var movimientos: [UUID: [MovimientoInventario]] = [:]
    /// Clave de la nota del proveedor → producto. Se aprende al recibir pedidos.
    var equivalencias: [String: EquivalenciaInventario] = [:]
    var cargado = false
    var error: String?

    func producto(_ id: UUID) -> Producto? { productos.first { $0.id == id } }
    var activos: [Producto] { productos.filter(\.activo) }
    /// Lo que hay que pedir: agotados primero, luego los más lejos de su mínimo.
    var stockBajo: [Producto] {
        activos.filter(\.bajo).sorted { ($0.agotado ? 0 : 1, $0.stock / max($0.minimo, 1)) < ($1.agotado ? 0 : 1, $1.stock / max($1.minimo, 1)) }
    }

    func cargar() async {
        #if DEBUG
        if ModoDemo.activo {
            if !cargado { (productos, movimientos) = ModoDemo.inventario(); equivalencias = ModoDemo.equivalencias(productos); cargado = true }
            return
        }
        #endif
        do {
            productos = try await supabase.from("productos").select().order("nombre").execute().value
            let eq: [EquivalenciaInventario] = (try? await supabase.from("equivalencias_inventario").select().execute().value) ?? []
            equivalencias = Dictionary(eq.map { ($0.clave, $0) }, uniquingKeysWith: { a, _ in a })
            cargado = true
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = "No se pudo cargar el inventario: \(error.localizedDescription)"
        }
    }

    // MARK: Tiempo real: cuando alguien registra un uso o una entrada, se actualiza en todos.
    @ObservationIgnored private var canal: RealtimeChannelV2?

    func escucharCambios() async {
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        guard canal == nil else { return }
        let ch = supabase.channel("inventario-productos")
        canal = ch
        let cambios = ch.postgresChange(AnyAction.self, schema: "public", table: "productos")
        try? await ch.subscribeWithError()
        for await _ in cambios { await cargar() }
    }

    func cargarMovimientos(_ producto: UUID) async {
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        do {
            movimientos[producto] = try await supabase.from("movimientos_inventario").select().eq("producto_id", value: producto)
                .order("creado_en", ascending: false).limit(200).execute().value
        } catch is CancellationError {
        } catch {
            self.error = "No se pudieron cargar los movimientos: \(error.localizedDescription)"
        }
    }

    func guardar(_ p: Producto) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            if let i = productos.firstIndex(where: { $0.id == p.id }) { productos[i] = p } else { productos.append(p) }
            productos.sort { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
            return true
        }
        #endif
        struct Fila: Encodable {
            let nombre: String, categoria: CategoriaProducto, unidad: String, minimo: Decimal, costo_unitario: Decimal?
            let proveedor: String?, codigo: String?, ubicacion: String?, notas: String?, activo: Bool
        }
        struct Nueva: Encodable { let id: UUID, clinica_id: UUID; let fila: Fila
            func encode(to e: Encoder) throws {
                try fila.encode(to: e)
                enum K: String, CodingKey { case id, clinica_id }
                var c = e.container(keyedBy: K.self); try c.encode(id, forKey: .id); try c.encode(clinica_id, forKey: .clinica_id)
            }
        }
        let fila = Fila(nombre: p.nombre.trimmingCharacters(in: .whitespaces), categoria: p.categoria, unidad: p.unidad, minimo: p.minimo,
                        costo_unitario: p.costoUnitario, proveedor: p.proveedor.vacioANil, codigo: p.codigo.vacioANil,
                        ubicacion: p.ubicacion.vacioANil, notas: p.notas.vacioANil, activo: p.activo)
        do {
            let r: Producto
            if productos.contains(where: { $0.id == p.id }) {
                r = try await supabase.from("productos").update(fila).eq("id", value: p.id).select().single().execute().value
            } else {
                r = try await supabase.from("productos").insert(Nueva(id: p.id, clinica_id: p.clinicaId, fila: fila)).select().single().execute().value
            }
            if let i = productos.firstIndex(where: { $0.id == r.id }) { productos[i] = r } else { productos.append(r) }
            productos.sort { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
            return true
        } catch {
            self.error = "No se pudo guardar: \(error.localizedDescription)"
            return false
        }
    }

    /// Registra entrada, uso o ajuste. La base recalcula el stock y no deja que quede negativo.
    func registrar(_ m: MovimientoInventario) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            guard let i = productos.firstIndex(where: { $0.id == m.productoId }) else { return false }
            let delta = m.tipo == .salida ? -m.cantidad : m.cantidad
            guard productos[i].stock + delta >= 0 else { error = "Solo hay \(productos[i].stock) \(productos[i].unidad)."; return false }
            productos[i].stock += delta
            if m.tipo == .entrada, let c = m.costoUnitario { productos[i].costoUnitario = c }
            var n = m; n.stockResultante = productos[i].stock; n.creadoEn = Date(); n.registradoPor = ModoDemo.perfil.id
            movimientos[m.productoId, default: []].insert(n, at: 0)
            return true
        }
        #endif
        struct Fila: Encodable {
            let id: UUID, clinica_id: UUID, producto_id: UUID, tipo: TipoMovimiento, cantidad: Decimal
            let costo_unitario: Decimal?, nota: String?, paciente_id: UUID?, referencia: String?
        }
        do {
            let r: MovimientoInventario = try await supabase.from("movimientos_inventario")
                .insert(Fila(id: m.id, clinica_id: m.clinicaId, producto_id: m.productoId, tipo: m.tipo, cantidad: m.cantidad,
                             costo_unitario: m.costoUnitario, nota: m.nota.vacioANil, paciente_id: m.pacienteId,
                             referencia: m.referencia))
                .select().single().execute().value
            movimientos[m.productoId, default: []].insert(r, at: 0)
            let p: Producto = try await supabase.from("productos").select().eq("id", value: m.productoId).single().execute().value
            if let i = productos.firstIndex(where: { $0.id == p.id }) { productos[i] = p }
            return true
        } catch {
            let texto = "\(error)"
            if let rango = texto.range(of: "Solo hay [^\"]*", options: .regularExpression) { self.error = String(texto[rango]) }
            else { self.error = "No se pudo registrar: \(error.localizedDescription)" }
            return false
        }
    }
}

// MARK: - Recibir pedido (nota del proveedor)

extension InventarioStore {
    /// Producto que corresponde a un renglón de la nota: el que se ligó antes, o el que más se le parece.
    func sugerencia(_ r: RenglonNota) -> (producto: Producto, factor: Decimal, aprendido: Bool)? {
        if let e = equivalencias[r.clave], let p = producto(e.productoId), p.activo { return (p, e.factor, true) }
        // Cuánto del nombre del producto aparece en la nota (por trozos de 3 letras).
        func trozos(_ t: String) -> Set<String> {
            let c = Array(t.replacingOccurrences(of: " ", with: ""))
            guard c.count >= 3 else { return [String(c)] }
            return Set((0...(c.count - 3)).map { String(c[$0..<$0 + 3]) })
        }
        let enNota = trozos(r.clave)
        let mejor = activos.map { p -> (Producto, Double) in
            let t = trozos(LectorNota.normalizar(p.nombre))
            return (p, t.isEmpty ? 0 : Double(t.intersection(enNota).count) / Double(t.count))
        }.max { $0.1 < $1.1 }
        guard let m = mejor, m.1 >= 0.6 else { return nil }
        return (m.0, 1, false)
    }

    /// true si ya hay entradas con ese folio de nota.
    func yaRegistrada(folio: String) async -> Bool {
        #if DEBUG
        if ModoDemo.activo { return movimientos.values.joined().contains { $0.referencia == folio } }
        #endif
        struct F: Decodable { let id: UUID }
        let r: [F] = (try? await supabase.from("movimientos_inventario").select("id").eq("referencia", value: folio).limit(1).execute().value) ?? []
        return !r.isEmpty
    }

    struct EntradaPedido {
        var clave: String
        var producto: Producto
        var factor: Decimal
        var cantidadNota: Decimal
        var precioNota: Decimal?
        var cantidad: Decimal { cantidadNota * factor }
        var costoUnitario: Decimal? { precioNota.map { $0 / factor } }
    }

    /// Registra todas las entradas de la nota y recuerda cada equivalencia para la próxima vez.
    /// Devuelve cuántas se registraron.
    func recibirPedido(_ entradas: [EntradaPedido], clinicaId: UUID, folio: String?, proveedor: String?) async -> Int {
        var hechas = 0
        let nota = ["Pedido", folio.map { "nota #\($0)" }, proveedor].compactMap { $0 }.joined(separator: " · ")
        for e in entradas {
            var m = MovimientoInventario(clinicaId: clinicaId, productoId: e.producto.id, tipo: .entrada, cantidad: e.cantidad,
                                         costoUnitario: e.costoUnitario, nota: nota)
            m.referencia = folio
            guard await registrar(m) else { break }
            hechas += 1
            if !e.clave.isEmpty { await recordar(clave: e.clave, producto: e.producto.id, factor: e.factor, clinicaId: clinicaId) }
        }
        return hechas
    }

    private func recordar(clave: String, producto: UUID, factor: Decimal, clinicaId: UUID) async {
        let eq = EquivalenciaInventario(id: equivalencias[clave]?.id ?? UUID(), clinicaId: clinicaId, clave: clave, productoId: producto, factor: factor)
        #if DEBUG
        if ModoDemo.activo { equivalencias[clave] = eq; return }
        #endif
        struct Fila: Encodable { let clinica_id: UUID, clave: String, producto_id: UUID, factor: Decimal }
        do {
            try await supabase.from("equivalencias_inventario")
                .upsert(Fila(clinica_id: clinicaId, clave: clave, producto_id: producto, factor: factor), onConflict: "clinica_id,clave")
                .execute()
            equivalencias[clave] = eq
        } catch {
            // No es grave: la entrada ya quedó; solo no se recordará el nombre.
        }
    }
}

private extension Optional where Wrapped == String {
    var vacioANil: String? {
        guard let s = self?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
