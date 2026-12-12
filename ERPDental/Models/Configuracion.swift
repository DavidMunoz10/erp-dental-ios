import Foundation

struct HorarioDia: Codable, Hashable {
    var abre: String = "09:00"     // HH:mm
    var cierra: String = "19:00"
    static func horas(_ s: String) -> Double {
        let p = s.split(separator: ":").compactMap { Double($0) }
        return (p.first ?? 0) + (p.count > 1 ? p[1] / 60 : 0)
    }
    var desde: Double { Self.horas(abre) }
    var hasta: Double { Self.horas(cierra) }
}

struct ConfigClinica: Codable, Hashable {
    var clinicaId: UUID
    /// Clave: día de la semana "1" (domingo) a "7" (sábado). Sin clave = cerrado.
    var horario: [String: HorarioDia] = ConfigClinica.horarioInicial
    /// Clave: TipoCita.rawValue, valor en minutos.
    var duraciones: [String: Int] = [:]
    /// Clave: Plantilla.rawValue. Sin clave = texto por omisión.
    var mensajes: [String: String] = [:]
    var soporteTelefono: String?

    enum CodingKeys: String, CodingKey {
        case horario, duraciones, mensajes
        case clinicaId = "clinica_id"
        case soporteTelefono = "soporte_telefono"
    }

    init(clinicaId: UUID) { self.clinicaId = clinicaId }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        clinicaId = try c.decode(UUID.self, forKey: .clinicaId)
        let h = try c.decodeIfPresent([String: HorarioDia].self, forKey: .horario) ?? [:]
        horario = h.isEmpty ? Self.horarioInicial : h
        duraciones = try c.decodeIfPresent([String: Int].self, forKey: .duraciones) ?? [:]
        mensajes = try c.decodeIfPresent([String: String].self, forKey: .mensajes) ?? [:]
        soporteTelefono = try c.decodeIfPresent(String.self, forKey: .soporteTelefono)
    }

    /// Lunes a viernes 9 a 19, sábado 9 a 14.
    static let horarioInicial: [String: HorarioDia] = {
        var h: [String: HorarioDia] = [:]
        for d in 2...6 { h["\(d)"] = HorarioDia() }
        h["7"] = HorarioDia(abre: "09:00", cierra: "14:00")
        return h
    }()

    func horario(de fecha: Date) -> HorarioDia? { horario["\(Calendar.clinica.component(.weekday, from: fecha))"] }

    /// Horas del día (0 a 24) en que la clínica está cerrada.
    func cerrado(_ fecha: Date) -> [(Double, Double)] {
        guard let h = horario(de: fecha) else { return [(0, 24)] }
        return [(0, h.desde), (h.hasta, 24)].filter { $0.1 > $0.0 }
    }

    /// true si la cita cae fuera del horario de atención.
    func fueraDeHorario(inicio: Date, fin: Date) -> Bool {
        guard let h = horario(de: inicio) else { return true }
        let cal = Calendar.clinica
        let a = Double(cal.component(.hour, from: inicio)) + Double(cal.component(.minute, from: inicio)) / 60
        let b = cal.isDate(fin, inSameDayAs: inicio) ? Double(cal.component(.hour, from: fin)) + Double(cal.component(.minute, from: fin)) / 60 : 24
        return a < h.desde || b > h.hasta
    }
}

/// La configuración vigente, para el código que no tiene acceso al entorno de SwiftUI.
enum ConfigActual {
    nonisolated(unsafe) static var valor: ConfigClinica?
}

/// Textos de WhatsApp editables. Los campos van entre llaves: {nombre}.
enum Plantilla: String, CaseIterable, Identifiable {
    case recordatorioCita = "recordatorio_cita"
    case cobroPrevio = "cobro_previo", cobroHoy = "cobro_hoy", cobroAtrasado = "cobro_atrasado"
    case crmRecuperar = "crm_recuperar", crmPresupuesto = "crm_presupuesto", crmCumpleanos = "crm_cumpleanos"
    case labPregunta = "lab_pregunta"
    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .recordatorioCita: "Recordatorio de cita"
        case .cobroPrevio: "Pago próximo"
        case .cobroHoy: "Pago de hoy"
        case .cobroAtrasado: "Pago atrasado"
        case .crmRecuperar: "Recuperar paciente"
        case .crmPresupuesto: "Seguimiento de presupuesto"
        case .crmCumpleanos: "Cumpleaños"
        case .labPregunta: "Preguntar al laboratorio"
        }
    }
    var grupo: String {
        switch self {
        case .recordatorioCita: "Citas"
        case .cobroPrevio, .cobroHoy, .cobroAtrasado: "Cobros"
        case .crmRecuperar, .crmPresupuesto, .crmCumpleanos: "CRM"
        case .labPregunta: "Laboratorio"
        }
    }
    /// Campos que se pueden usar, con su explicación.
    var campos: [(String, String)] {
        switch self {
        case .recordatorioCita: [("nombre", "Nombre"), ("clinica", "Clínica"), ("cuando", "Hoy, mañana…"),
                                 ("hora", "Hora"), ("doctor", "con Dr(a). …"), ("direccion", "Dirección y mapa")]
        case .cobroPrevio, .cobroHoy, .cobroAtrasado: [("nombre", "Nombre"), ("clinica", "Clínica"), ("fecha", "Fecha del pago"),
                                                      ("monto", "Monto"), ("saldo", "Saldo total")]
        case .crmRecuperar, .crmPresupuesto, .crmCumpleanos: [("nombre", "Nombre"), ("clinica", "Clínica")]
        case .labPregunta: [("contacto", "Contacto del lab"), ("folio", "Folio"), ("paciente", "Paciente"), ("trabajo", "Trabajo")]
        }
    }

    var porDefecto: String {
        switch self {
        case .recordatorioCita:
            "Hola {nombre}, te saludamos de {clinica} 😊. Te recordamos tu cita {cuando} a las {hora} {doctor}.{direccion}\n\n¿Nos confirmas tu asistencia? Responde *SÍ* para confirmar, o escríbenos si necesitas cambiar el horario."
        case .cobroPrevio:
            "Hola {nombre}, te saludamos de {clinica} 😊. Te recordamos que el {fecha} toca tu pago de {monto} de tu tratamiento (saldo total: {saldo}). Puedes pagar en tu próxima visita o por transferencia. ¡Gracias!"
        case .cobroHoy:
            "Hola {nombre}, te saludamos de {clinica} 😊. Te recordamos que hoy toca tu pago de {monto} de tu tratamiento (saldo total: {saldo}). Puedes pagar en la clínica o por transferencia. ¡Gracias!"
        case .cobroAtrasado:
            "Hola {nombre}, te saludamos de {clinica}. Notamos que tu pago de {monto} del {fecha} sigue pendiente. ¿Nos ayudas a ponerte al corriente? Puedes pagar en tu próxima visita o por transferencia. Si tienes cualquier duda o necesitas ajustar las fechas, con gusto te ayudamos."
        case .crmRecuperar:
            "Hola {nombre}, te saludamos de {clinica}. Ya pasó un tiempo desde tu última visita y te recomendamos una revisión y limpieza. ¿Te agendamos una cita esta semana?"
        case .crmPresupuesto:
            "Hola {nombre}, te escribimos de {clinica} sobre tu plan de tratamiento. ¿Tienes alguna duda? Con gusto te ayudamos a agendar o a ver opciones de pago."
        case .crmCumpleanos:
            "¡Feliz cumpleaños, {nombre}! Todo el equipo de {clinica} te desea un gran día."
        case .labPregunta:
            "Hola {contacto}, ¿cómo va la orden #{folio} de {paciente} ({trabajo})?"
        }
    }

    var texto: String { ConfigActual.valor?.mensajes[rawValue] ?? porDefecto }

    func llenar(_ valores: [String: String], texto: String? = nil) -> String {
        var t = texto ?? self.texto
        for (k, v) in valores { t = t.replacingOccurrences(of: "{\(k)}", with: v) }
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        return t.replacingOccurrences(of: " .", with: ".").replacingOccurrences(of: " ,", with: ",")
    }

    /// Valores de ejemplo para la vista previa.
    var ejemplo: [String: String] {
        ["nombre": "Ana", "clinica": "Diseño Dental", "cuando": "mañana lunes 15 de diciembre", "hora": "10:00 a. m.",
         "doctor": "con Dr(a). Melany", "direccion": "\n📍 Av. Ejemplo 123", "fecha": "15 de diciembre", "monto": "$1,500",
         "saldo": "$6,000", "contacto": "Jorge", "folio": "12", "paciente": "Ana López", "trabajo": "corona de zirconia"]
    }
}
