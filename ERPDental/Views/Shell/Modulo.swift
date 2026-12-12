import Foundation

/// Módulos del ERP. `roles` define quién los ve en el menú.
enum Modulo: String, CaseIterable, Identifiable, Hashable {
    case dashboard, agenda, pacientes, casosClinicos, presupuestos, precios, laboratorio, tesoreria,
         inventario, recordatorios, crm, reportes, administracion, configuracion

    var id: String { rawValue }

    var titulo: String {
        switch self {
        case .dashboard: "Dashboard"
        case .agenda: "Agenda"
        case .pacientes: "Pacientes"
        case .casosClinicos: "Casos clínicos"
        case .presupuestos: "Presupuestos"
        case .precios: "Precios"
        case .laboratorio: "Laboratorio"
        case .tesoreria: "Tesorería"
        case .inventario: "Inventario"
        case .recordatorios: "Recordatorios"
        case .crm: "CRM"
        case .reportes: "Indicadores"
        case .administracion: "Administración"
        case .configuracion: "Configuración"
        }
    }

    var icono: String {
        switch self {
        case .dashboard: "square.grid.2x2"
        case .agenda: "calendar"
        case .pacientes: "person.2"
        case .casosClinicos: "cross.case"
        case .presupuestos: "doc.text"
        case .precios: "tag"
        case .laboratorio: "flask"
        case .tesoreria: "banknote"
        case .inventario: "shippingbox"
        case .recordatorios: "bell"
        case .crm: "bubble.left.and.bubble.right"
        case .reportes: "chart.line.uptrend.xyaxis"
        case .administracion: "person.badge.key"
        case .configuracion: "gearshape"
        }
    }

    var roles: Set<Rol> {
        switch self {
        case .dashboard, .agenda, .configuracion: Set(Rol.allCases)
        case .pacientes: [.admin, .recepcion, .doctor]
        case .recordatorios: []   // Los recordatorios viven en el Dashboard.
        case .casosClinicos, .precios: [.admin, .doctor]
        case .laboratorio: [.admin, .doctor, .recepcion]
        case .presupuestos, .crm: [.admin, .recepcion, .doctor]
        case .tesoreria, .reportes: [.admin, .doctor]
        case .administracion: [.admin]
        case .inventario: [.admin, .asistente, .recepcion]
        }
    }

    /// Agrupación del menú lateral.
    static let secciones: [(String, [Modulo])] = [
        ("Operación", [.dashboard, .agenda, .pacientes, .casosClinicos, .presupuestos, .laboratorio]),
        ("Negocio", [.precios, .tesoreria, .inventario, .recordatorios, .crm, .reportes]),
        ("Sistema", [.administracion, .configuracion]),
    ]
}
