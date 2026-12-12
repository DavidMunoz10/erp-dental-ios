import SwiftUI

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

/// Los 11 colores de evento de Google Calendar.
enum PaletaDoctores {
    static let colores: [(nombre: String, hex: String)] = [
        ("Tomate", "#D50000"), ("Flamenco", "#E67C73"), ("Mandarina", "#F4511E"),
        ("Amarillo girasol", "#F6BF26"), ("Salvia", "#33B679"), ("Albahaca", "#0B8043"),
        ("Azul turquesa", "#039BE5"), ("Arándano", "#3F51B5"), ("Lavanda", "#7986CB"),
        ("Uva", "#8E24AA"), ("Grafito", "#616161"),
    ]
    static func nombre(de hex: String) -> String {
        colores.first { $0.hex.caseInsensitiveCompare(hex) == .orderedSame }?.nombre ?? hex
    }
}

/// Azul de Google Calendar para "hoy".
extension Color {
    static let gcalAzul = Color(hex: "#1A73E8")
    /// Azul oscuro del Dashboard (en modo oscuro se aclara para que se lea).
    static let marino = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.55, green: 0.68, blue: 0.95, alpha: 1)
        : UIColor(red: 0.08, green: 0.19, blue: 0.40, alpha: 1) })
}

extension Calendar {
    static var clinica: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "es_MX")
        c.firstWeekday = 1 // domingo, como Google Calendar en México
        c.timeZone = .current
        return c
    }
}

extension Date {
    func inicioDelDia(_ cal: Calendar = .clinica) -> Date { cal.startOfDay(for: self) }
    func sumando(_ comp: Calendar.Component, _ n: Int, _ cal: Calendar = .clinica) -> Date {
        cal.date(byAdding: comp, value: n, to: self)!
    }
    /// Redondea hacia abajo al múltiplo de `minutos`.
    func redondeado(a minutos: Int, _ cal: Calendar = .clinica) -> Date {
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute], from: self)
        var r = c
        r.minute = ((c.minute ?? 0) / minutos) * minutos
        return cal.date(from: r)!
    }
}

enum Formatos {
    static let hora: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_MX"); f.dateFormat = "h:mm a"; return f
    }()
    static let horaCorta: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_MX"); f.dateFormat = "h a"; return f
    }()
    static let diaLargo: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_MX"); f.dateFormat = "EEEE d 'de' MMMM"; return f
    }()
    static let mesAnio: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_MX"); f.dateFormat = "LLLL yyyy"; return f
    }()
    static let diaSemanaCorto: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "es_MX"); f.dateFormat = "EEE"; return f
    }()
}

import SwiftUI

/// Marca de alerta médica para bloques de color (círculo blanco con "!" rojo).
struct MarcaAlerta: View {
    var tam: CGFloat = 12
    var body: some View {
        Image(systemName: "exclamationmark.circle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.red, .white)
            .font(.system(size: tam, weight: .bold))
            .accessibilityLabel("Alerta médica")
    }
}
