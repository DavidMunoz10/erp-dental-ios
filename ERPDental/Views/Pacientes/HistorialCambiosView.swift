import SwiftUI

struct CambioRegistro: Decodable, Identifiable {
    let id: UUID
    let tabla: String
    let accion: String
    let detalle: [String: JSONValor]
    let por: UUID?
    let en: Date
}

/// Valor JSON genérico para mostrar el antes y el después de un campo.
enum JSONValor: Decodable, Hashable {
    case texto(String), numero(Double), bool(Bool), lista([JSONValor]), objeto([String: JSONValor]), nulo

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .nulo }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .numero(n) }
        else if let t = try? c.decode(String.self) { self = .texto(t) }
        else if let l = try? c.decode([JSONValor].self) { self = .lista(l) }
        else { self = .objeto(try c.decode([String: JSONValor].self)) }
    }

    var legible: String {
        switch self {
        case .nulo: "(vacío)"
        case .bool(let b): b ? "Sí" : "No"
        case .numero(let n): n.formatted()
        case .texto(let t):
            if t.isEmpty { "(vacío)" }
            else if let d = Presupuesto.formato.date(from: t) { d.formatted(date: .abbreviated, time: .omitted) }
            else if let d = try? Date(t, strategy: .iso8601) { d.formatted(date: .abbreviated, time: .shortened) }
            else { t }
        case .lista(let l): l.map(\.legible).joined(separator: ", ")
        case .objeto: "…"
        }
    }
}

/// Bitácora del paciente: cambios a su ficha y correcciones de odontograma y presupuestos.
struct HistorialCambiosView: View {
    let paciente: Paciente
    @State private var cambios: [CambioRegistro] = []
    @State private var nombres: [UUID: String] = [:]
    @State private var cargando = true

    private static let campos: [String: String] = [
        "nombre": "Nombre", "apellidos": "Apellidos", "telefono": "Teléfono", "correo": "Correo",
        "fecha_nacimiento": "Fecha de nacimiento", "sexo": "Sexo", "notas": "Notas", "rfc": "RFC",
        "contacto_emergencia_nombre": "Contacto de emergencia", "contacto_emergencia_telefono": "Teléfono de emergencia",
        "doctor_cabecera_id": "Doctor de cabecera", "como_nos_conocio": "Cómo nos conoció", "razon_social": "Razón social",
        "codigo_postal_fiscal": "C.P. fiscal", "regimen_fiscal": "Régimen fiscal", "alerta_medica": "Alerta médica",
        "aviso_privacidad_aceptado_en": "Aviso de privacidad", "activo": "Activo",
    ]

    var body: some View {
        List {
            if cambios.isEmpty && !cargando {
                ContentUnavailableView("Sin cambios", systemImage: "clock.arrow.circlepath",
                                       description: Text("Aquí aparece cada corrección a la ficha, al odontograma o a un presupuesto, con quién la hizo."))
            }
            ForEach(cambios) { c in
                Section {
                    switch c.accion {
                    case "editar":
                        ForEach(c.detalle.keys.sorted(), id: \.self) { k in
                            if case .lista(let par) = c.detalle[k], par.count == 2 {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Self.campos[k] ?? k).font(.subheadline.weight(.medium))
                                    Text("\(valor(k, par[0])) → \(valor(k, par[1]))").font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    default:
                        if let m = c.detalle["motivo"] { Text("Motivo: \(m.legible)").font(.subheadline) }
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(titulo(c))
                        Text([nombres[c.por ?? UUID()], c.en.formatted(.dateTime.day().month(.abbreviated).year().hour().minute())]
                            .compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).textCase(nil)
                    }
                }
            }
        }
        .navigationTitle("Historial de cambios")
        .navigationBarTitleDisplayMode(.inline)
        .overlay { if cargando { ProgressView() } }
        .task { await cargar() }
        .refreshable { await cargar() }
    }

    private func titulo(_ c: CambioRegistro) -> String {
        switch (c.tabla, c.accion) {
        case ("pacientes", _): "Ficha del paciente"
        case ("odontograma", _): "Odontograma: realizado regresado a pendiente"
        case ("presupuestos", _): "Presupuesto regresado a pendiente para corregir"
        default: c.accion
        }
    }

    private func valor(_ campo: String, _ v: JSONValor) -> String {
        if campo == "doctor_cabecera_id", case .texto(let t) = v, let id = UUID(uuidString: t) { return nombres[id] ?? "Otro doctor" }
        return v.legible
    }

    private func cargar() async {
        defer { cargando = false }
        #if DEBUG
        if ModoDemo.activo { return }
        #endif
        struct Nombre: Decodable { let id: UUID; let nombre: String }
        do {
            async let c: [CambioRegistro] = supabase.from("cambios").select("id, tabla, accion, detalle, por, en")
                .eq("paciente_id", value: paciente.id).order("en", ascending: false).limit(200).execute().value
            async let p: [Nombre] = supabase.from("perfiles").select("id, nombre").execute().value
            async let d: [Nombre] = supabase.from("doctores").select("id, nombre").execute().value
            let (cs, ps, ds) = try await (c, p, d)
            cambios = cs
            nombres = Dictionary(ds.map { ($0.id, $0.nombre) } + ps.map { ($0.id, $0.nombre) }, uniquingKeysWith: { a, _ in a })
        } catch {}
    }
}
