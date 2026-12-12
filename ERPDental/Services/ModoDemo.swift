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

    /// Olivia tiene un tratamiento aceptado con un anticipo; Norma, uno pendiente de respuesta.
    static func cobros() -> ([Presupuesto], [Pago], [Cuota]) {
        let olivia = pacientes[0].id, norma = pacientes[2].id, d = doctores[0].id
        func presupuesto(_ paciente: UUID, folio: Int, estado: EstadoPresupuesto, dias: Int, _ items: [(Int?, String, Decimal)]) -> Presupuesto {
            var p = Presupuesto(clinicaId: clinicaId, pacienteId: paciente, doctorId: d)
            p.folio = folio; p.estado = estado
            p.creadoEn = Calendar.current.date(byAdding: .day, value: -dias, to: Date())
            p.partidas = items.enumerated().map { i, it in
                Partida(clinicaId: clinicaId, presupuestoId: p.id, descripcion: it.1, diente: it.0, precioUnitario: it.2, orden: i)
            }
            return p
        }
        let a = presupuesto(olivia, folio: 1, estado: .aceptado, dias: 12,
                            [(36, "Endodoncia de molar", 4_500), (36, "Corona de zirconia", 6_500), (nil, "Limpieza dental (profilaxis)", 800)])
        let b = presupuesto(norma, folio: 2, estado: .pendiente, dias: 3, [(nil, "Blanqueamiento", 3_500)])
        let hace10 = Presupuesto.formato.string(from: Calendar.current.date(byAdding: .day, value: -10, to: Date())!)
        let pago = Pago(folio: 1, clinicaId: clinicaId, pacienteId: olivia, presupuestoId: a.id, monto: 4_000, forma: .transferencia,
                        referencia: "BBVA 4821", fecha: hace10, registradoPor: perfil.id, registradoEn: Date())
        // Plan de Olivia: anticipo de $4,000 hace 10 días y 3 pagos de $2,600 cada 15 días (el primero ya venció).
        let cal = Calendar.current
        let plan: [(Int, Decimal)] = [(-10, 4_000), (-3, 2_600), (11, 2_600), (25, 2_600)]
        let cuotas = plan.enumerated().map { i, c in
            Cuota(clinicaId: clinicaId, presupuestoId: a.id, pacienteId: olivia, numero: i + 1,
                  fecha: Presupuesto.formato.string(from: cal.date(byAdding: .day, value: c.0, to: Date())!), monto: c.1)
        }
        let hoy = Presupuesto.formato.string(from: Date())
        let deHoy = [
            Pago(folio: 2, clinicaId: clinicaId, pacienteId: pacientes[1].id, monto: 800, forma: .efectivo, notas: "Consulta de valoración",
                 fecha: hoy, registradoPor: perfil.id, registradoEn: Date().addingTimeInterval(-7200)),
            Pago(folio: 3, clinicaId: clinicaId, pacienteId: pacientes[3].id, monto: 1_500, forma: .tarjetaDebito, referencia: "4417",
                 notas: "Limpieza", fecha: hoy, registradoPor: perfil.id, registradoEn: Date().addingTimeInterval(-3600)),
        ]
        return ([b, a], [pago] + deHoy, cuotas)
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
