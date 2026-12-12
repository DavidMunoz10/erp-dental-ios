import SwiftUI

struct MesView: View {
    let fecha: Date
    let store: AgendaStore
    var onElegirDia: (Date) -> Void
    var onSwipe: (Int) -> Void
    private let cal = Calendar.clinica

    private var semanas: [[Date]] {
        let mes = cal.dateInterval(of: .month, for: fecha)!
        let inicio = cal.dateInterval(of: .weekOfYear, for: mes.start)!.start
        let finMes = mes.end.sumando(.day, -1)
        let fin = cal.dateInterval(of: .weekOfYear, for: finMes)!.end
        var dias: [Date] = []
        var d = inicio
        while d < fin { dias.append(d); d = d.sumando(.day, 1) }
        return stride(from: 0, to: dias.count, by: 7).map { Array(dias[$0..<min($0 + 7, dias.count)]) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(semanas.first ?? [], id: \.self) { d in
                    Text(String(Formatos.diaSemanaCorto.string(from: d).prefix(1)).uppercased())
                        .font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 6)
            Divider()
            VStack(spacing: 0) {
                ForEach(semanas, id: \.self) { semana in
                    HStack(spacing: 0) {
                        ForEach(semana, id: \.self) { dia in celda(dia) }
                    }
                    .frame(maxHeight: .infinity)
                    Divider()
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { v in
                let dx = v.translation.width, dy = v.translation.height
                if abs(dy) > abs(dx), abs(dy) > 60 { onSwipe(dy < 0 ? 1 : -1) }
                else if abs(dx) > 60 { onSwipe(dx < 0 ? 1 : -1) }
            }
        )
    }

    private func celda(_ dia: Date) -> some View {
        let esHoy = cal.isDateInToday(dia)
        let delMes = cal.isDate(dia, equalTo: fecha, toGranularity: .month)
        let citas = store.citasVisibles(en: dia..<dia.sumando(.day, 1))
        let max = 3
        return VStack(alignment: .leading, spacing: 2) {
            Text("\(cal.component(.day, from: dia))")
                .font(.caption.weight(esHoy ? .bold : .regular))
                .foregroundStyle(esHoy ? .white : (delMes ? .primary : .secondary))
                .frame(width: 22, height: 22)
                .background(Circle().fill(esHoy ? Color.gcalAzul : .clear))
                .frame(maxWidth: .infinity)
            ForEach(citas.prefix(max)) { c in
                let color = store.doctor(c.doctorId)?.colorUI ?? .gray
                Text(store.titulo(de: c))
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 3).fill(color))
            }
            if citas.count > max {
                Text("\(citas.count - max) más").font(.system(size: 10)).foregroundStyle(.secondary)
                    .padding(.leading, 3)
            }
            Spacer(minLength: 0)
        }
        .padding(2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(delMes ? 1 : 0.55)
        .contentShape(Rectangle())
        .onTapGesture { onElegirDia(dia) }
        .overlay(alignment: .trailing) { Rectangle().fill(Color(.separator).opacity(0.35)).frame(width: 0.5) }
    }
}
