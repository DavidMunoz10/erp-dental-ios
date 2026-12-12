#if DEBUG
import Foundation

/// Datos de ejemplo locales para revisar el diseño sin tocar Supabase.
/// Se activa lanzando la app con el argumento `-demo`.
enum ModoDemo {
    static let activo = ProcessInfo.processInfo.arguments.contains("-demo")
    static let clinicaId = UUID()
    static let perfil = Perfil(id: UUID(), clinicaId: clinicaId, usuario: "demo", nombre: "Demo", rol: .admin, doctorId: nil, activo: true)

    static let doctores: [Doctor] = [
        Doctor(clinicaId: clinicaId, nombre: "Melany", color: "#E67C73"),
        Doctor(clinicaId: clinicaId, nombre: "Elena", color: "#7986CB"),
        Doctor(clinicaId: clinicaId, nombre: "Jaime", color: "#039BE5"),
        Doctor(clinicaId: clinicaId, nombre: "Martha", color: "#F6BF26"),
    ]

    static let pacientes: [Paciente] = ["Olivia Estrada", "Ceci Gómez", "Norma Revilla", "Carlos Anaya", "Xcaret Ruiz",
                                         "Romualdo Collazo", "Iván Colorado", "Nohemí Segovia", "Javier Guerrero", "Dani Ramos"]
        .map { n in
            let partes = n.split(separator: " ")
            var p = Paciente(clinicaId: clinicaId, nombre: String(partes[0]), apellidos: String(partes[1]))
            p.telefono = "55 1234 5678"
            if n == "Ceci Gómez" { p.alertaMedica = "Alérgica a la penicilina"; p.fechaNacimiento = "1988-04-12"; p.sexo = .femenino }
            return p
        }

    static func precios() -> [Precio] {
        let d = doctores[0].id
        let ejemplo: [(String, Decimal?, Decimal?)] = [
            ("consulta", 500, nil), ("limpieza", 800, 120), ("resina_1", 1_000, 180), ("resina_2", 1_400, 450),
            ("endo_molar", 4_500, 900), ("corona_zirconia", 6_500, 3_200), ("blanqueamiento", nil, nil),
            ("extraccion_simple", nil, nil), ("fotos_profesionales", nil, nil),
        ]
        return ejemplo.compactMap { c, p, m in
            guard let it = CatalogoProcedimientos.items.first(where: { $0.clave == c }) else { return nil }
            return Precio(clinicaId: clinicaId, doctorId: d, clave: c, especialidad: it.especialidad, nombre: it.nombre,
                          precio: p, costoMaterial: m)
        }
    }

    static func citas() -> [Cita] {
        let cal = Calendar.clinica
        let hoy = Date().inicioDelDia()
        let plan: [(Int, Int, Int, Int, Int, TipoCita)] = [
            // (día relativo, hora, minuto, duración min, doctor, tipo)
            (0, 9, 30, 60, 2, .limpieza), (0, 10, 30, 240, 2, .rehabilitacion), (0, 13, 0, 60, 0, .revision),
            (0, 10, 0, 60, 3, .primeraVez), (1, 9, 0, 90, 3, .revision), (1, 9, 30, 60, 2, .limpieza),
            (1, 11, 30, 30, 3, .revision), (1, 12, 0, 60, 2, .limpieza), (1, 13, 0, 60, 0, .otros),
            (-1, 10, 0, 60, 2, .revision), (-1, 11, 0, 90, 1, .rehabilitacion), (-1, 15, 0, 60, 3, .primeraVez),
            (2, 16, 0, 60, 1, .limpieza), (3, 10, 0, 120, 0, .rehabilitacion), (-2, 12, 0, 60, 3, .otros),
        ]
        return plan.enumerated().map { i, p in
            let inicio = cal.date(bySettingHour: p.1, minute: p.2, second: 0, of: hoy.sumando(.day, p.0))!
            var c = Cita(clinicaId: clinicaId, doctorId: doctores[p.4].id, pacienteId: pacientes[i % pacientes.count].id,
                         inicio: inicio, fin: inicio.sumando(.minute, p.3))
            c.tipo = p.5
            return c
        }
    }
}
#endif
