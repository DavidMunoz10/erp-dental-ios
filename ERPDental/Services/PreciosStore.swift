import Foundation
import Observation
import Supabase

/// Precios de cada doctor. La base solo los entrega a doctores y admin; cada doctor edita solo los suyos.
@MainActor
@Observable
final class PreciosStore {
    var precios: [Precio] = []
    var margenes: [UUID: Int] = [:]
    var historial: [UUID: [CambioPrecio]] = [:]
    var cargado = false
    var error: String?

    static let margenPorDefecto = 60

    func de(_ doctor: UUID) -> [Precio] {
        precios.filter { $0.doctorId == doctor && $0.activo }
            .sorted { (CatalogoProcedimientos.orden($0.clave), $0.nombre) < (CatalogoProcedimientos.orden($1.clave), $1.nombre) }
    }
    func margen(_ doctor: UUID) -> Int { margenes[doctor] ?? Self.margenPorDefecto }

    /// Para el aviso del menú: procedimientos sin precio (o 1 si el doctor aún no eligió ninguno).
    func pendientes(doctor: UUID?) -> Int {
        let activos = precios.filter { $0.activo && (doctor == nil || $0.doctorId == doctor) }
        if doctor != nil, activos.isEmpty, cargado { return 1 }
        return activos.filter { $0.precio == nil }.count
    }

    private var cargandoAhora = false

    func cargar() async {
        guard !cargandoAhora else { return }
        cargandoAhora = true
        defer { cargandoAhora = false }
        #if DEBUG
        if ModoDemo.activo { if !cargado { precios = ModoDemo.precios(); cargado = true }; return }
        #endif
        do {
            async let p: [Precio] = supabase.from("precios").select().execute().value
            struct Ajuste: Decodable { let doctor_id: UUID; let margen_minimo: Int }
            async let a: [Ajuste] = supabase.from("ajustes_precios").select("doctor_id, margen_minimo").execute().value
            let (ps, ajs) = try await (p, a)
            precios = ps
            margenes = Dictionary(uniqueKeysWithValues: ajs.map { ($0.doctor_id, $0.margen_minimo) })
            cargado = true
        } catch is CancellationError {
        } catch let e as URLError where e.code == .cancelled {
        } catch {
            self.error = "No se pudieron cargar los precios: \(error.localizedDescription)"
        }
    }

    /// Agrega procedimientos del catálogo a la lista del doctor (o los regresa si los había quitado).
    func activar(_ items: [CatalogoProcedimientos.Item], doctor: UUID, clinica: UUID) async {
        let existentes = Dictionary(precios.filter { $0.doctorId == doctor }.compactMap { p in p.clave.map { ($0, p) } },
                                    uniquingKeysWith: { a, _ in a })
        let regresar = items.compactMap { existentes[$0.clave] }.filter { !$0.activo }
        let nuevos = items.filter { existentes[$0.clave] == nil }
            .map { Precio(clinicaId: clinica, doctorId: doctor, clave: $0.clave, especialidad: $0.especialidad, nombre: $0.nombre) }
        for p in regresar { await cambiar(p, activo: true) }
        await insertar(nuevos)
    }

    /// Mismo criterio que el índice único de la base: sin mayúsculas, acentos ni espacios extra.
    static func normalizar(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .init(identifier: "es_MX"))
    }

    /// Procedimiento del doctor con ese nombre, aunque lo haya quitado de su lista.
    func existente(nombre: String, doctor: UUID) -> Precio? {
        let n = Self.normalizar(nombre)
        return precios.first { $0.doctorId == doctor && Self.normalizar($0.nombre) == n }
    }

    /// Crea un procedimiento propio. Si ya existía (quitado), lo regresa en vez de duplicarlo.
    func agregarPropio(nombre: String, especialidad: String, doctor: UUID, clinica: UUID) async -> Bool {
        let limpio = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
        if let ya = existente(nombre: limpio, doctor: doctor) {
            if ya.activo { error = "Ya tienes «\(ya.nombre)» en tu lista."; return false }
            await cambiar(ya, activo: true)
            return error == nil
        }
        await insertar([Precio(clinicaId: clinica, doctorId: doctor, especialidad: especialidad, nombre: limpio)])
        return error == nil
    }

    private func insertar(_ nuevos: [Precio]) async {
        guard !nuevos.isEmpty else { return }
        #if DEBUG
        if ModoDemo.activo { precios += nuevos; return }
        #endif
        struct Nuevo: Encodable {
            let clinica_id: UUID, doctor_id: UUID, clave: String?, especialidad: String, nombre: String
        }
        do {
            let r: [Precio] = try await supabase.from("precios")
                .insert(nuevos.map { Nuevo(clinica_id: $0.clinicaId, doctor_id: $0.doctorId, clave: $0.clave,
                                           especialidad: $0.especialidad, nombre: $0.nombre) })
                .select().execute().value
            precios += r
        } catch let e as PostgrestError where e.code == "23505" {
            self.error = "Ya existe un procedimiento con ese nombre."
        } catch {
            self.error = "No se pudieron agregar: \(error.localizedDescription)"
        }
    }

    func guardar(_ p: Precio, precio: Decimal?, costo: Decimal?) async -> Bool {
        #if DEBUG
        if ModoDemo.activo {
            if let i = precios.firstIndex(where: { $0.id == p.id }) {
                if precios[i].precio != precio || precios[i].costoMaterial != costo {
                    historial[p.id, default: []].insert(CambioPrecio(id: UUID(), precio: precio, costoMaterial: costo, cambiadoEn: Date()), at: 0)
                }
                precios[i].precio = precio; precios[i].costoMaterial = costo; precios[i].actualizadoEn = Date()
            }
            return true
        }
        #endif
        struct Cambio: Encodable {
            let precio: Decimal?, costo_material: Decimal?
            func encode(to e: Encoder) throws {
                var c = e.container(keyedBy: CodingKeys.self)
                try c.encode(precio, forKey: .precio)          // null explícito para poder borrar
                try c.encode(costo_material, forKey: .costo_material)
            }
            enum CodingKeys: CodingKey { case precio, costo_material }
        }
        do {
            let r: Precio = try await supabase.from("precios").update(Cambio(precio: precio, costo_material: costo))
                .eq("id", value: p.id).select().single().execute().value
            if let i = precios.firstIndex(where: { $0.id == p.id }) { precios[i] = r }
            historial[p.id] = nil
            return true
        } catch {
            self.error = "No se pudo guardar el precio: \(error.localizedDescription)"
            return false
        }
    }

    func quitar(_ p: Precio) async { await cambiar(p, activo: false) }

    private func cambiar(_ p: Precio, activo: Bool) async {
        #if DEBUG
        if ModoDemo.activo { if let i = precios.firstIndex(where: { $0.id == p.id }) { precios[i].activo = activo }; return }
        #endif
        struct Cambio: Encodable { let activo: Bool }
        do {
            let r: Precio = try await supabase.from("precios").update(Cambio(activo: activo))
                .eq("id", value: p.id).select().single().execute().value
            if let i = precios.firstIndex(where: { $0.id == p.id }) { precios[i] = r }
        } catch {
            self.error = "No se pudo actualizar: \(error.localizedDescription)"
        }
    }

    func guardarMargen(_ valor: Int, doctor: UUID, clinica: UUID) async {
        margenes[doctor] = valor
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        struct Ajuste: Encodable { let doctor_id: UUID, clinica_id: UUID, margen_minimo: Int }
        do {
            try await supabase.from("ajustes_precios")
                .upsert(Ajuste(doctor_id: doctor, clinica_id: clinica, margen_minimo: valor), onConflict: "doctor_id")
                .execute()
        } catch {
            self.error = "No se pudo guardar el margen: \(error.localizedDescription)"
        }
    }

    func cargarHistorial(_ p: Precio) async {
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        if let h: [CambioPrecio] = try? await supabase.from("precios_historial")
            .select("id, precio, costo_material, cambiado_en")
            .eq("precio_id", value: p.id).order("cambiado_en", ascending: false).limit(20).execute().value {
            historial[p.id] = h
        }
    }
}
