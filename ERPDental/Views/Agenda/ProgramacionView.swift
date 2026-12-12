import SwiftUI

/// Vista "Programación" de Google Calendar: lista de citas día por día.
struct ProgramacionView: View {
    let ancla: Date
    let store: AgendaStore
    var onAbrir: (Cita) -> Void
    var onCambioFecha: (Date) -> Void
    @State private var visible: Date?
    private let cal = Calendar.clinica

    private var dias: [(Date, [Cita])] {
        (-60..<120).compactMap { i in
            let d = ancla.sumando(.day, i)
            let citas = store.citasVisibles(en: d..<d.sumando(.day, 1))
            return (citas.isEmpty && !cal.isDate(d, inSameDayAs: ancla)) ? nil : (d, citas)
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(dias, id: \.0) { dia, citas in
                    if cal.component(.weekday, from: dia) == cal.firstWeekday {
                        Text(rangoSemana(dia).uppercased())
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                            .padding(.leading, 68).padding(.top, 6)
                    }
                    HStack(alignment: .top, spacing: 12) {
                        etiquetaDia(dia).frame(width: 44)
                            .onAppear { visible = dia }
                        VStack(spacing: 8) {
                            if citas.isEmpty {
                                Text("Sin citas").font(.subheadline).foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                            ForEach(citas) { c in tarjeta(c) }
                        }
                    }
                    .id(dia)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .padding(.bottom, 90)
        }
        .onAppear { proxy.scrollTo(ancla, anchor: .top) }
        .onChange(of: visible) { _, d in if let d { onCambioFecha(d) } }
        }
    }

    private func etiquetaDia(_ dia: Date) -> some View {
        let hoy = cal.isDateInToday(dia)
        return VStack(spacing: 2) {
            Text(Formatos.diaSemanaCorto.string(from: dia).uppercased().replacingOccurrences(of: ".", with: ""))
                .font(.caption2.weight(.medium))
                .foregroundStyle(hoy ? Color.gcalAzul : .secondary)
            Text("\(cal.component(.day, from: dia))")
                .font(.title3)
                .foregroundStyle(hoy ? .white : .primary)
                .frame(width: 36, height: 36)
                .background(Circle().fill(hoy ? Color.gcalAzul : .clear))
        }
    }

    private func tarjeta(_ c: Cita) -> some View {
        let color = store.doctor(c.doctorId)?.colorUI ?? .gray
        let cancelada = c.estado == .cancelada || c.estado == .noAsistio
        return Button { onAbrir(c) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if store.alerta(de: c) != nil { MarcaAlerta(tam: 13) }
                    Text(store.titulo(de: c)).font(.subheadline.weight(.medium)).strikethrough(cancelada)
                }
                Text("\(Formatos.hora.string(from: c.inicio)) – \(Formatos.hora.string(from: c.fin))")
                    .font(.footnote)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(cancelada ? 0.5 : 1)))
        }
        .buttonStyle(.plain)
    }

    private func rangoSemana(_ d: Date) -> String {
        let s = cal.dateInterval(of: .weekOfYear, for: d)!
        let fin = s.end.sumando(.day, -1)
        let f = DateFormatter(); f.locale = Locale(identifier: "es_MX"); f.dateFormat = "d"
        let fm = DateFormatter(); fm.locale = Locale(identifier: "es_MX"); fm.dateFormat = "d 'de' MMMM"
        return "\(f.string(from: s.start))–\(fm.string(from: fin))"
    }
}
