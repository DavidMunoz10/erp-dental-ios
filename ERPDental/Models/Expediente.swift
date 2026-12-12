import Foundation

enum Padecimiento: String, Codable, CaseIterable, Identifiable {
    // El orden es el de la lista que ve el doctor. Las claves se guardan tal cual en la base.
    case diabetes, hipertension, hipotension, cardiopatia, fiebreReumatica = "fiebre_reumatica"
    case coagulacion, moretones, transfusiones, anemia, leucemia, cancer
    case epilepsia, desmayos, asma, hepatitis, vih, renal, tiroides, gastritis, artritis, nervios
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .diabetes: "Diabetes"
        case .hipertension: "Presión alta"
        case .hipotension: "Presión baja"
        case .cardiopatia: "Cardiopatía"
        case .fiebreReumatica: "Fiebre reumática"
        case .coagulacion: "Sangrado anormal / anticoagulantes"
        case .moretones: "Moretones con facilidad"
        case .transfusiones: "Transfusiones"
        case .anemia: "Anemia"
        case .leucemia: "Leucemia"
        case .cancer: "Cáncer"
        case .epilepsia: "Epilepsia"
        case .desmayos: "Mareos, desmayos o convulsiones"
        case .asma: "Asma"
        case .hepatitis: "Hepatitis"
        case .vih: "VIH"
        case .renal: "Enfermedad renal"
        case .tiroides: "Tiroides"
        case .gastritis: "Gastritis o úlceras"
        case .artritis: "Artritis o reumatismo"
        case .nervios: "Condición nerviosa"
        }
    }
    /// Los que conviene tener a la vista como alerta médica.
    var esDeRiesgo: Bool {
        switch self {
        case .diabetes, .hipertension, .cardiopatia, .fiebreReumatica, .coagulacion, .moretones,
             .leucemia, .epilepsia, .desmayos, .asma, .hepatitis, .vih: true
        default: false
        }
    }
}

struct HistoriaClinica: Codable, Hashable {
    var pacienteId: UUID
    var clinicaId: UUID
    var motivoConsulta: String?
    var antecedentesHeredofamiliares: String?
    var padecimientos: [String] = []
    var otrosPadecimientos: String?
    var alergias: String?
    var medicamentos: String?
    var cirugiasHospitalizaciones: String?
    var embarazada: Bool?
    var lactancia: Bool?
    var tabaquismo: Bool?
    var alcoholismo: Bool?
    var bruxismo: Bool?
    var otrosHabitos: String?
    var observaciones: String?
    var actualizadoPor: UUID?
    var actualizadoEn: Date?

    var padecimientosConocidos: [Padecimiento] { padecimientos.compactMap(Padecimiento.init(rawValue:)) }

    enum CodingKeys: String, CodingKey {
        case padecimientos, alergias, medicamentos, embarazada, lactancia, tabaquismo, alcoholismo, bruxismo, observaciones
        case pacienteId = "paciente_id"
        case clinicaId = "clinica_id"
        case motivoConsulta = "motivo_consulta"
        case antecedentesHeredofamiliares = "antecedentes_heredofamiliares"
        case otrosPadecimientos = "otros_padecimientos"
        case cirugiasHospitalizaciones = "cirugias_hospitalizaciones"
        case otrosHabitos = "otros_habitos"
        case actualizadoPor = "actualizado_por"
        case actualizadoEn = "actualizado_en"
    }

    /// Lo que se manda al guardar (sin las columnas que llena la base).
    struct Cambios: Encodable {
        let h: HistoriaClinica
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(h.pacienteId, forKey: .pacienteId)
            try c.encode(h.clinicaId, forKey: .clinicaId)
            try c.encode(h.motivoConsulta, forKey: .motivoConsulta)
            try c.encode(h.antecedentesHeredofamiliares, forKey: .antecedentesHeredofamiliares)
            try c.encode(h.padecimientos, forKey: .padecimientos)
            try c.encode(h.otrosPadecimientos, forKey: .otrosPadecimientos)
            try c.encode(h.alergias, forKey: .alergias)
            try c.encode(h.medicamentos, forKey: .medicamentos)
            try c.encode(h.cirugiasHospitalizaciones, forKey: .cirugiasHospitalizaciones)
            try c.encode(h.embarazada, forKey: .embarazada)
            try c.encode(h.lactancia, forKey: .lactancia)
            try c.encode(h.tabaquismo, forKey: .tabaquismo)
            try c.encode(h.alcoholismo, forKey: .alcoholismo)
            try c.encode(h.bruxismo, forKey: .bruxismo)
            try c.encode(h.otrosHabitos, forKey: .otrosHabitos)
            try c.encode(h.observaciones, forKey: .observaciones)
        }
    }
}

struct VersionHistoria: Codable, Identifiable, Hashable {
    var id: Int
    var datos: HistoriaClinica
    var guardadaEn: Date
    enum CodingKeys: String, CodingKey {
        case id, datos
        case guardadaEn = "guardada_en"
    }
}

struct NotaEvolucion: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var clinicaId: UUID
    var pacienteId: UUID
    var citaId: UUID?
    var doctorId: UUID?
    var autorId: UUID?
    var fecha: Date = Date()
    var presionArterial: String?
    var frecuenciaCardiaca: Int?
    var temperatura: Double?
    var pesoKg: Double?
    var motivo: String?
    var exploracion: String?
    var diagnostico: String?
    var tratamiento: String?
    var indicaciones: String?
    var firmadaEn: Date?

    var firmada: Bool { firmadaEn != nil }
    var resumen: String {
        [diagnostico, tratamiento, motivo].compactMap { $0 }.first { !$0.isEmpty } ?? "Sin contenido"
    }

    enum CodingKeys: String, CodingKey {
        case id, fecha, temperatura, motivo, exploracion, diagnostico, tratamiento, indicaciones
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case citaId = "cita_id"
        case doctorId = "doctor_id"
        case autorId = "autor_id"
        case presionArterial = "presion_arterial"
        case frecuenciaCardiaca = "frecuencia_cardiaca"
        case pesoKg = "peso_kg"
        case firmadaEn = "firmada_en"
    }

    /// Manda los vacíos como null y deja que la base ponga el autor.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(clinicaId, forKey: .clinicaId)
        try c.encode(pacienteId, forKey: .pacienteId)
        try c.encode(citaId, forKey: .citaId)
        try c.encode(doctorId, forKey: .doctorId)
        try c.encode(fecha, forKey: .fecha)
        try c.encode(presionArterial, forKey: .presionArterial)
        try c.encode(frecuenciaCardiaca, forKey: .frecuenciaCardiaca)
        try c.encode(temperatura, forKey: .temperatura)
        try c.encode(pesoKg, forKey: .pesoKg)
        try c.encode(motivo, forKey: .motivo)
        try c.encode(exploracion, forKey: .exploracion)
        try c.encode(diagnostico, forKey: .diagnostico)
        try c.encode(tratamiento, forKey: .tratamiento)
        try c.encode(indicaciones, forKey: .indicaciones)
        try c.encode(firmadaEn, forKey: .firmadaEn)
    }
}

struct Aclaracion: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var notaId: UUID
    var clinicaId: UUID
    var autorId: UUID?
    var texto: String
    var creadoEn: Date = Date()

    enum CodingKeys: String, CodingKey {
        case id, texto
        case notaId = "nota_id"
        case clinicaId = "clinica_id"
        case autorId = "autor_id"
        case creadoEn = "creado_en"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(notaId, forKey: .notaId)
        try c.encode(clinicaId, forKey: .clinicaId)
        try c.encode(texto, forKey: .texto)
    }
}

// MARK: - Cuestionario que llena el paciente desde el link

struct RespuestasCuestionario: Codable, Hashable {
    var nombreCompleto: String?
    var fechaNacimiento: String?
    var sexo: Sexo?
    var correo: String?
    var comoNosConocio: ComoNosConocio?
    var contactoEmergenciaNombre: String?
    var contactoEmergenciaTelefono: String?
    var padecimientos: [String: Bool]?
    var otrosPadecimientos: String?
    var tratamientoMedico: Bool?
    var tratamientoCual: String?
    var alergias: Bool?
    var alergiasCual: String?
    var fuma: Bool?
    var embarazada: Bool?
    var lactancia: Bool?
    var estadoSalud: String?
    var familiares: [String]?
    var problemasDentales: String?
    var motivoConsulta: String?
    var factura: Bool?
    var rfc: String?
    var razonSocial: String?
    var codigoPostalFiscal: String?
    var regimenFiscal: String?
    var correoFactura: String?
    var firmante: String?

    enum CodingKeys: String, CodingKey {
        case sexo, correo, padecimientos, alergias, fuma, embarazada, lactancia, familiares, factura, rfc, firmante
        case nombreCompleto = "nombre_completo"
        case fechaNacimiento = "fecha_nacimiento"
        case comoNosConocio = "como_nos_conocio"
        case contactoEmergenciaNombre = "contacto_emergencia_nombre"
        case contactoEmergenciaTelefono = "contacto_emergencia_telefono"
        case otrosPadecimientos = "otros_padecimientos"
        case tratamientoMedico = "tratamiento_medico"
        case tratamientoCual = "tratamiento_cual"
        case alergiasCual = "alergias_cual"
        case estadoSalud = "estado_salud"
        case problemasDentales = "problemas_dentales"
        case motivoConsulta = "motivo_consulta"
        case razonSocial = "razon_social"
        case codigoPostalFiscal = "codigo_postal_fiscal"
        case regimenFiscal = "regimen_fiscal"
        case correoFactura = "correo_factura"
    }

    /// Padecimientos que el paciente marcó con "Sí".
    var padecimientosSi: [Padecimiento] {
        Padecimiento.allCases.filter { padecimientos?[$0.rawValue] == true }
    }

    static let nombresFamiliares = ["diabetes": "Diabetes", "hipertension": "Hipertensión",
                                    "corazon": "Enfermedad del corazón", "cancer": "Cáncer"]

    /// Texto sugerido para la alerta médica (alergias y padecimientos de riesgo).
    var alertaSugerida: String? {
        var partes: [String] = []
        if alergias == true { partes.append("Alergia: " + (alergiasCual ?? "sin especificar")) }
        partes += padecimientosSi.filter(\.esDeRiesgo).map(\.nombre)
        if embarazada == true { partes.append("Embarazo") }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    /// Combina las respuestas con la historia que ya existe (no borra lo que el doctor escribió).
    func aplicar(a h: HistoriaClinica) -> HistoriaClinica {
        var n = h
        func unir(_ actual: String?, _ nuevo: String?) -> String? {
            guard let nuevo, !nuevo.isEmpty else { return actual }
            guard let actual, !actual.isEmpty else { return nuevo }
            return actual.contains(nuevo) ? actual : actual + "\n" + nuevo
        }
        n.padecimientos = Array(Set(h.padecimientos).union(padecimientosSi.map(\.rawValue)))
            .sorted { (Padecimiento(rawValue: $0).flatMap { Padecimiento.allCases.firstIndex(of: $0) } ?? 99)
                    < (Padecimiento(rawValue: $1).flatMap { Padecimiento.allCases.firstIndex(of: $0) } ?? 99) }
        n.otrosPadecimientos = unir(h.otrosPadecimientos, otrosPadecimientos)
        n.motivoConsulta = unir(h.motivoConsulta, motivoConsulta)
        if alergias == true { n.alergias = unir(h.alergias, alergiasCual ?? "Sí (sin especificar)") }
        if tratamientoMedico == true { n.medicamentos = unir(h.medicamentos, tratamientoCual ?? "Sí (sin especificar)") }
        if let fuma { n.tabaquismo = fuma }
        if let embarazada { n.embarazada = embarazada }
        if let lactancia { n.lactancia = lactancia }
        let fam = (familiares ?? []).compactMap { Self.nombresFamiliares[$0] }
        if !fam.isEmpty { n.antecedentesHeredofamiliares = unir(h.antecedentesHeredofamiliares, fam.joined(separator: ", ")) }
        var obs: [String] = []
        if let e = estadoSalud { obs.append("Estado de salud referido: \(e)") }
        if let p = problemasDentales, !p.isEmpty { obs.append("Problemas con tratamientos dentales previos: \(p)") }
        if !obs.isEmpty { n.observaciones = unir(h.observaciones, obs.joined(separator: "\n")) }
        return n
    }
}

/// Resumen para la lista de pendientes (sin respuestas ni firma).
struct CuestionarioPendiente: Codable, Identifiable, Hashable {
    var id: UUID
    var pacienteId: UUID
    var enviadoEn: Date

    enum CodingKeys: String, CodingKey {
        case id
        case pacienteId = "paciente_id"
        case enviadoEn = "enviado_en"
    }
}

struct Cuestionario: Codable, Identifiable, Hashable {
    var id: UUID
    var pacienteId: UUID
    var citaId: UUID?
    var creadoEn: Date
    var expiraEn: Date
    var abiertoEn: Date?
    var enviadoEn: Date?
    var respuestas: RespuestasCuestionario?
    var firma: String?
    var revisadoEn: Date?

    var porRevisar: Bool { enviadoEn != nil && revisadoEn == nil }

    enum CodingKeys: String, CodingKey {
        case id, respuestas, firma
        case pacienteId = "paciente_id"
        case citaId = "cita_id"
        case creadoEn = "creado_en"
        case expiraEn = "expira_en"
        case abiertoEn = "abierto_en"
        case enviadoEn = "enviado_en"
        case revisadoEn = "revisado_en"
    }
}
