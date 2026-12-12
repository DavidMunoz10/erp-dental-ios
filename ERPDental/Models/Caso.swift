import Foundation

enum TipoCaso: String, Codable, CaseIterable, Identifiable {
    case ortodoncia, implantes, rehabilitacion, endodoncia, estetica, periodoncia, otro
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .ortodoncia: "Ortodoncia"
        case .implantes: "Implantes"
        case .rehabilitacion: "Rehabilitación"
        case .endodoncia: "Endodoncia"
        case .estetica: "Estética"
        case .periodoncia: "Periodoncia"
        case .otro: "Otro"
        }
    }
    var icono: String {
        switch self {
        case .ortodoncia: "link"
        case .implantes: "screwdriver"
        case .rehabilitacion: "mouth"
        case .endodoncia: "waveform.path"
        case .estetica: "sparkles"
        case .periodoncia: "drop"
        case .otro: "cross.case"
        }
    }
    /// Fases sugeridas al crear el caso; se pueden cambiar.
    var plantilla: [String] {
        switch self {
        case .ortodoncia: ["Estudios y diagnóstico", "Colocación de aparatos", "Controles mensuales", "Retiro de aparatos", "Retenedores"]
        case .implantes: ["Valoración y tomografía", "Cirugía de implante", "Oseointegración (3 a 6 meses)", "Toma de impresión", "Colocación de corona"]
        case .rehabilitacion: ["Diagnóstico y encerado", "Preparación de dientes", "Provisionales", "Prueba del trabajo", "Cementado final"]
        case .endodoncia: ["Apertura y conductos", "Obturación", "Reconstrucción", "Corona"]
        case .estetica: ["Diagnóstico y fotos", "Blanqueamiento", "Carillas o resinas", "Revisión final"]
        case .periodoncia: ["Diagnóstico periodontal", "Raspado y alisado", "Revaloración", "Mantenimiento"]
        case .otro: ["Diagnóstico", "Tratamiento", "Revisión final"]
        }
    }
}

enum EstadoCaso: String, Codable, CaseIterable, Identifiable {
    case activo, pausado, terminado, abandonado
    var id: String { rawValue }
    var nombre: String {
        switch self { case .activo: "Activo"; case .pausado: "En pausa"; case .terminado: "Terminado"; case .abandonado: "Abandonado" }
    }
    var cerrado: Bool { self == .terminado || self == .abandonado }
}

struct FaseCaso: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var casoId: UUID
    var orden: Int
    var nombre: String
    var hechaEn: Date?
    var hechaPor: UUID?
    var nota: String?

    enum CodingKeys: String, CodingKey {
        case id, orden, nombre, nota
        case clinicaId = "clinica_id"
        case casoId = "caso_id"
        case hechaEn = "hecha_en"
        case hechaPor = "hecha_por"
    }
    var hecha: Bool { hechaEn != nil }
}

struct CasoClinico: Codable, Identifiable, Hashable {
    var id = UUID()
    var clinicaId: UUID
    var pacienteId: UUID
    var doctorId: UUID
    var presupuestoId: UUID?
    var tipo: TipoCaso = .otro
    var titulo: String = ""
    var estado: EstadoCaso = .activo
    var inicio: String = Presupuesto.formato.string(from: Date())
    var finEstimado: String?
    var siguientePaso: String?
    var notas: String?
    var motivoCierre: String?
    var cerradoEn: Date?
    var creadoEn: Date?
    var actualizadoEn: Date?
    var fases: [FaseCaso] = []

    enum CodingKeys: String, CodingKey {
        case id, tipo, titulo, estado, inicio, notas, fases
        case clinicaId = "clinica_id"
        case pacienteId = "paciente_id"
        case doctorId = "doctor_id"
        case presupuestoId = "presupuesto_id"
        case finEstimado = "fin_estimado"
        case siguientePaso = "siguiente_paso"
        case motivoCierre = "motivo_cierre"
        case cerradoEn = "cerrado_en"
        case creadoEn = "creado_en"
        case actualizadoEn = "actualizado_en"
    }

    init(clinicaId: UUID, pacienteId: UUID, doctorId: UUID) {
        self.clinicaId = clinicaId; self.pacienteId = pacienteId; self.doctorId = doctorId
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        clinicaId = try c.decode(UUID.self, forKey: .clinicaId)
        pacienteId = try c.decode(UUID.self, forKey: .pacienteId)
        doctorId = try c.decode(UUID.self, forKey: .doctorId)
        presupuestoId = try c.decodeIfPresent(UUID.self, forKey: .presupuestoId)
        tipo = try c.decode(TipoCaso.self, forKey: .tipo)
        titulo = try c.decode(String.self, forKey: .titulo)
        estado = try c.decode(EstadoCaso.self, forKey: .estado)
        inicio = try c.decode(String.self, forKey: .inicio)
        finEstimado = try c.decodeIfPresent(String.self, forKey: .finEstimado)
        siguientePaso = try c.decodeIfPresent(String.self, forKey: .siguientePaso)
        notas = try c.decodeIfPresent(String.self, forKey: .notas)
        motivoCierre = try c.decodeIfPresent(String.self, forKey: .motivoCierre)
        cerradoEn = try c.decodeIfPresent(Date.self, forKey: .cerradoEn)
        creadoEn = try c.decodeIfPresent(Date.self, forKey: .creadoEn)
        actualizadoEn = try c.decodeIfPresent(Date.self, forKey: .actualizadoEn)
        fases = (try c.decodeIfPresent([FaseCaso].self, forKey: .fases) ?? []).sorted { $0.orden < $1.orden }
    }

    var hechas: Int { fases.filter(\.hecha).count }
    var avance: Double { fases.isEmpty ? 0 : Double(hechas) / Double(fases.count) }
    /// La primera fase sin hacer.
    var faseActual: FaseCaso? { fases.first { !$0.hecha } }
    var inicioFecha: Date { Presupuesto.formato.date(from: inicio) ?? Date() }
    var finFecha: Date? { finEstimado.flatMap { Presupuesto.formato.date(from: $0) } }
    /// Días sin ningún cambio (ni una fase marcada).
    var diasSinMovimiento: Int {
        Calendar.clinica.dateComponents([.day], from: actualizadoEn ?? creadoEn ?? Date(), to: Date()).day ?? 0
    }
    var retrasado: Bool { !estado.cerrado && (finFecha.map { $0 < Date().inicioDelDia() } ?? false) }
}
