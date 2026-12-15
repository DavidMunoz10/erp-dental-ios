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
            if n == "Romualdo Collazo" { p.fechaNacimiento = Presupuesto.formato.string(from: Date().sumando(.day, 2).sumando(.year, -47)) }
            if n == "Xcaret Ruiz" { p.comoNosConocio = .google } else if n.hasPrefix("C") || n.hasPrefix("N") { p.comoNosConocio = .recomendacion }
            else if n.hasPrefix("I") || n.hasPrefix("J") { p.comoNosConocio = .redesSociales }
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

    static func laboratorio() -> ([Laboratorio], [OrdenLab], [UUID: [EventoLab]]) {
        let labs = [
            Laboratorio(clinicaId: clinicaId, nombre: "Lab Dental Ortiz", contacto: "Jorge Ortiz", ciudad: "Guadalajara",
                        telefono: "3312345678", especialidades: "Zirconia, e.max, coronas", diasEntrega: 7),
            Laboratorio(clinicaId: clinicaId, nombre: "Prótesis Monterrey", contacto: "Ana Treviño", ciudad: "Monterrey",
                        telefono: "8187654321", especialidades: "Prótesis removibles, guardas", diasEntrega: 10),
            Laboratorio(clinicaId: clinicaId, nombre: "Alinea Lab", contacto: "Luis Pérez", ciudad: "CDMX",
                        telefono: "5511223344", especialidades: "Alineadores, retenedores", diasEntrega: 15),
            Laboratorio(clinicaId: clinicaId, nombre: "Técnico: Dr. Jaime", contacto: "Jaime", ciudad: "En la clínica",
                        especialidades: "Provisionales, guardas", diasEntrega: 3, doctorId: doctores[2].id),
        ]
        let cal = Calendar.current
        func dia(_ d: Int) -> String { Presupuesto.formato.string(from: cal.date(byAdding: .day, value: d, to: Date())!) }
        func hace(_ h: Double) -> Date { Date().addingTimeInterval(-h * 3600) }
        let manana = cal.date(bySettingHour: 10, minute: 0, second: 0, of: cal.date(byAdding: .day, value: 1, to: Date())!)!
        var o1 = OrdenLab(clinicaId: clinicaId, laboratorioId: labs[0].id, pacienteId: pacientes[0].id, doctorId: doctores[0].id,
                          trabajo: "Corona de zirconia", piezas: "36", material: "Zirconia", color: "A2", estado: .enCamino,
                          fechaEnvio: dia(-8), fechaEntrega: dia(0), costo: 1_800, paqueteria: "Estafeta", guia: "3015874512")
        o1.folio = 12; o1.cita = .init(inicio: manana); o1.actualizadoEn = hace(5)
        var o2 = OrdenLab(clinicaId: clinicaId, laboratorioId: labs[1].id, pacienteId: pacientes[2].id, doctorId: doctores[1].id,
                          trabajo: "Guarda oclusal", piezas: "Superior", estado: .enProceso, fechaEnvio: dia(-12), fechaEntrega: dia(-2), costo: 950)
        o2.folio = 11; o2.actualizadoEn = hace(30)
        var o3 = OrdenLab(clinicaId: clinicaId, laboratorioId: labs[0].id, pacienteId: pacientes[3].id, doctorId: doctores[0].id,
                          trabajo: "Puente 3 unidades", piezas: "14-16", material: "e.max", color: "A3", estado: .porEnviar,
                          fechaEntrega: dia(9), costo: 4_200)
        o3.folio = 13; o3.actualizadoEn = hace(1)
        var o4 = OrdenLab(clinicaId: clinicaId, laboratorioId: labs[2].id, pacienteId: pacientes[1].id, doctorId: doctores[2].id,
                          trabajo: "Alineadores fase 1", estado: .colocada, fechaEnvio: dia(-40), fechaEntrega: dia(-20), costo: 12_000)
        o4.folio = 8; o4.actualizadoEn = hace(400)
        let yo = perfil.id
        func ev(_ o: OrdenLab, _ t: TipoEventoLab, _ e: EstadoLab? = nil, _ txt: String? = nil, lab: Bool = false,
                paq: String? = nil, guia: String? = nil, fuente: FuenteEventoLab = .app, _ h: Double) -> EventoLab {
            EventoLab(clinicaId: clinicaId, ordenId: o.id, tipo: t, estado: e, texto: txt, deLaboratorio: lab, paqueteria: paq, guia: guia,
                      fuente: fuente, ocurrioEn: hace(h), registradoPor: yo)
        }
        var eventos: [UUID: [EventoLab]] = [:]
        eventos[o1.id] = [
            ev(o1, .envio, .enCamino, "Ya salió, llega mañana temprano", lab: true, paq: "Estafeta", guia: "3015874512", fuente: .whatsapp, 5),
            ev(o1, .mensaje, nil, "Les mando foto del color, ¿les parece bien A2?", lab: true, fuente: .whatsapp, 50),
            ev(o1, .estado, .enProceso, nil, 120),
            ev(o1, .envio, .enviada, "Modelos y registro de mordida", paq: "DHL", guia: "7745120098", 190),
            ev(o1, .estado, .porEnviar, "Orden creada", 192),
        ]
        eventos[o2.id] = [
            ev(o2, .mensaje, nil, "Tuvimos retraso con el material, quedaría el viernes", lab: true, fuente: .whatsapp, 30),
            ev(o2, .estado, .enProceso, nil, 200),
            ev(o2, .estado, .enviada, nil, 280),
            ev(o2, .estado, .porEnviar, "Orden creada", 290),
        ]
        eventos[o3.id] = [ev(o3, .estado, .porEnviar, "Orden creada", 1)]
        eventos[o4.id] = [ev(o4, .estado, .colocada, nil, 400), ev(o4, .estado, .recibida, nil, 500), ev(o4, .estado, .porEnviar, "Orden creada", 960)]
        var o5 = OrdenLab(clinicaId: clinicaId, laboratorioId: labs[3].id, pacienteId: pacientes[5].id, doctorId: doctores[0].id,
                          trabajo: "Provisional", piezas: "11", material: "Bisacrílico", estado: .enProceso, fechaEntrega: dia(2))
        o5.folio = 14; o5.actualizadoEn = hace(3)
        eventos[o5.id] = [ev(o5, .estado, .enProceso, nil, 3), ev(o5, .estado, .porEnviar, "Orden creada", 4)]
        return (labs, [o5, o3, o1, o2, o4], eventos)
    }

    static func indicadores() -> ([IndicadoresStore.CitaResumen], [IndicadoresStore.GastoResumen], [IndicadoresStore.Alta], [Pago]) {
        var gen = SystemRandomNumberGenerator()
        let desde = IndicadoresStore.desde
        let hoy = Date()
        var citas: [IndicadoresStore.CitaResumen] = []
        var pagos: [Pago] = []
        var gastos: [IndicadoresStore.GastoResumen] = []
        var altas: [IndicadoresStore.Alta] = []
        var d = desde
        var folio = 100
        while d < hoy.sumando(.day, 30) {
            let finde = Calendar.clinica.component(.weekday, from: d) == 1
            if !finde {
                for _ in 0..<Int.random(in: 4...8, using: &gen) {
                    let pasado = d < hoy.inicioDelDia()
                    let r = Int.random(in: 0..<100, using: &gen)
                    let estado: EstadoCita = !pasado ? .programada : (r < 8 ? .noAsistio : (r < 15 ? .cancelada : .atendida))
                    let p = pacientes.randomElement(using: &gen)!
                    citas.append(.init(doctorId: doctores.randomElement(using: &gen)!.id, pacienteId: p.id, estado: estado,
                                       inicio: d.sumando(.hour, Int.random(in: 9...18, using: &gen))))
                    if pasado, estado == .atendida, r % 2 == 0 {
                        folio += 1
                        pagos.append(Pago(folio: folio, clinicaId: clinicaId, pacienteId: p.id, monto: Decimal(Int.random(in: 6...40, using: &gen) * 100),
                                          forma: [.efectivo, .tarjetaDebito, .transferencia].randomElement(using: &gen)!,
                                          fecha: Presupuesto.formato.string(from: d), registradoPor: perfil.id, registradoEn: d))
                    }
                }
                if Int.random(in: 0..<4, using: &gen) == 0, d < hoy {
                    gastos.append(.init(fecha: Presupuesto.formato.string(from: d), monto: Decimal(Int.random(in: 3...25, using: &gen) * 100),
                                        categoria: [.material, .laboratorio, .servicios, .mensajeria].randomElement(using: &gen)!, canceladoEn: nil))
                }
                if Int.random(in: 0..<3, using: &gen) == 0, d < hoy { altas.append(.init(creadoEn: d)) }
            }
            if Calendar.clinica.component(.day, from: d) == 1, d < hoy {
                gastos.append(.init(fecha: Presupuesto.formato.string(from: d), monto: 18_000, categoria: .renta, canceladoEn: nil))
                gastos.append(.init(fecha: Presupuesto.formato.string(from: d), monto: 24_000, categoria: .nomina, canceladoEn: nil))
            }
            d = d.sumando(.day, 1)
        }
        return (citas, gastos, altas, pagos)
    }

    static func inventario() -> ([Producto], [UUID: [MovimientoInventario]]) {
        let datos: [(String, CategoriaProducto, String, Decimal, Decimal, Decimal, String)] = [
            ("Anestesia lidocaína 2%", .anestesia, "cartucho", 12, 50, 9, "Dental Depot"),
            ("Agujas cortas 30G", .anestesia, "caja", 1, 3, 180, "Dental Depot"),
            ("Resina A2 Filtek", .resinas, "jeringa", 2, 4, 650, "3M"),
            ("Resina A3 Filtek", .resinas, "jeringa", 6, 4, 650, "3M"),
            ("Adhesivo Single Bond", .resinas, "frasco", 0, 1, 1_450, "3M"),
            ("Guantes nitrilo M", .consumible, "caja", 8, 5, 210, "Medline"),
            ("Cubrebocas", .consumible, "caja", 3, 4, 95, "Medline"),
            ("Eyectores de saliva", .consumible, "bolsa", 7, 3, 85, "Dental Depot"),
            ("Limas K #15", .endodoncia, "caja", 4, 2, 320, "Dentsply"),
            ("Alginato", .protesis, "bolsa", 2, 2, 260, "Zhermack"),
            ("Brackets metálicos", .ortodoncia, "kit", 5, 2, 900, "Ortho Mx"),
            ("Bolsas de esterilización", .limpieza, "caja", 9, 3, 240, "Medline"),
            ("Pastilla e.max HT A3", .protesis, "pastilla", 1, 2, 450, "Depósito Dental Monterrey"),
            ("Pastilla e.max HT C4", .protesis, "pastilla", 0, 1, 450, "Depósito Dental Monterrey"),
        ]
        var movs: [UUID: [MovimientoInventario]] = [:]
        let productos = datos.map { d in
            var p = Producto(clinicaId: clinicaId, nombre: d.0, categoria: d.1, unidad: d.2, stock: d.3, minimo: d.4, costoUnitario: d.5, proveedor: d.6)
            p.actualizadoEn = Date().sumando(.day, -Int.random(in: 0...6))
            movs[p.id] = [
                MovimientoInventario(clinicaId: clinicaId, productoId: p.id, tipo: .salida, cantidad: 1, nota: "Consulta",
                                     pacienteId: pacientes[0].id, stockResultante: d.3, registradoPor: perfil.id, creadoEn: Date().sumando(.hour, -5)),
                MovimientoInventario(clinicaId: clinicaId, productoId: p.id, tipo: .entrada, cantidad: d.3 + 1, costoUnitario: d.5,
                                     nota: "Pedido \(d.6)", stockResultante: d.3 + 1, registradoPor: perfil.id, creadoEn: Date().sumando(.day, -12)),
            ]
            return p
        }
        return (productos, movs)
    }

    /// Nombres que ya se ligaron en pedidos anteriores.
    static func equivalencias(_ productos: [Producto]) -> [String: EquivalenciaInventario] {
        var r: [String: EquivalenciaInventario] = [:]
        for (clave, nombre, factor) in [("pastilla ht emax ivoclar hta3", "Pastilla e.max HT A3", Decimal(1)),
                                        ("guante nitrilo ambiderm mediano negro", "Guantes nitrilo M", 1),
                                        ("cubrebocas ambiderm azul caja 50 pza", "Cubrebocas", 1)] {
            if let p = productos.first(where: { $0.nombre == nombre }) {
                r[clave] = EquivalenciaInventario(clinicaId: clinicaId, clave: clave, productoId: p.id, factor: factor)
            }
        }
        return r
    }

    static func casos() -> ([CasoClinico], [UUID: Date]) {
        func caso(_ p: Int, _ d: Int, _ tipo: TipoCaso, _ titulo: String, hechas: Int, inicio: Int, fin: Int?, toque: Int) -> CasoClinico {
            var c = CasoClinico(clinicaId: clinicaId, pacienteId: pacientes[p].id, doctorId: doctores[d].id)
            c.tipo = tipo; c.titulo = titulo
            c.inicio = Presupuesto.formato.string(from: Date().sumando(.day, -inicio))
            c.finEstimado = fin.map { Presupuesto.formato.string(from: Date().sumando(.day, $0)) }
            c.creadoEn = Date().sumando(.day, -inicio); c.actualizadoEn = Date().sumando(.day, -toque)
            c.fases = tipo.plantilla.enumerated().map { i, n in
                FaseCaso(clinicaId: clinicaId, casoId: c.id, orden: i, nombre: n,
                         hechaEn: i < hechas ? Date().sumando(.day, -inicio + i * 20) : nil, hechaPor: i < hechas ? perfil.id : nil)
            }
            return c
        }
        var a = caso(1, 2, .ortodoncia, "Brackets superiores e inferiores", hechas: 2, inicio: 150, fin: 400, toque: 12)
        a.siguientePaso = "Cambio de arco en el próximo control"
        let b = caso(3, 0, .implantes, "Implante pieza 36", hechas: 2, inicio: 120, fin: 20, toque: 45)
        let c = caso(0, 1, .rehabilitacion, "Coronas de zirconia 11 y 21", hechas: 3, inicio: 40, fin: 10, toque: 3)
        let d = caso(5, 0, .endodoncia, "Endodoncia 46", hechas: 1, inicio: 10, fin: 30, toque: 2)
        var e = caso(8, 3, .estetica, "Carillas de resina", hechas: 4, inicio: 90, fin: nil, toque: 30)
        e.estado = .terminado; e.cerradoEn = Date().sumando(.day, -30)
        let proximas: [UUID: Date] = [
            pacientes[1].id: Date().sumando(.day, 6), pacientes[0].id: Date().sumando(.day, 1), pacientes[5].id: Date().sumando(.day, 3),
        ]
        return ([c, d, a, b, e], proximas)
    }

    static func crm() -> ([UUID: VisitaPaciente], [ContactoCRM]) {
        func v(_ i: Int, dias: Int, visitas: Int, proxima: Int? = nil) -> (UUID, VisitaPaciente) {
            (pacientes[i].id, VisitaPaciente(pacienteId: pacientes[i].id, ultimaVisita: Date().sumando(.day, -dias),
                                              proximaCita: proxima.map { Date().sumando(.day, $0) }, visitas: visitas))
        }
        let visitas = Dictionary(uniqueKeysWithValues: [
            v(0, dias: 1, visitas: 6, proxima: 1), v(1, dias: 20, visitas: 9, proxima: 6), v(2, dias: 3, visitas: 4),
            v(3, dias: 30, visitas: 3), v(4, dias: 240, visitas: 5), v(5, dias: 2, visitas: 2, proxima: 3),
            v(6, dias: 45, visitas: 1), v(7, dias: 310, visitas: 2), v(8, dias: 90, visitas: 7), v(9, dias: 200, visitas: 3),
        ])
        let contactos = [
            ContactoCRM(clinicaId: clinicaId, pacienteId: pacientes[9].id, motivo: .recuperar, resultado: .loPensara,
                        nota: "Pidió que le escribiéramos la próxima semana",
                        recordarEn: Presupuesto.formato.string(from: Date().sumando(.day, -1)), registradoPor: perfil.id, creadoEn: Date().sumando(.day, -8)),
        ]
        return (visitas, contactos)
    }
}
#endif
