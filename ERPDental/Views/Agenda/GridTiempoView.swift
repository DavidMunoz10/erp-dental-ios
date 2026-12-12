import SwiftUI

/// Medidas compartidas de la cuadrícula de horas.
enum MedidasGrid {
    static let altoHora: CGFloat = 64
    static let anchoGutter: CGFloat = 52
    static let pasoMinutos = 15
    static var altoDia: CGFloat { altoHora * 24 }
}

// MARK: - Etiquetas de horas (columna izquierda)

struct EtiquetasHoras: View {
    /// Prefijo para los ids de cada hora (para poder hacer scroll a una hora concreta).
    let prefijo: String
    var etiquetaDia: Date? = nil
    private let cal = Calendar.clinica

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                ZStack(alignment: .topTrailing) {
                    if h > 0 {
                        Text(etiqueta(h))
                            .font(.caption2).foregroundStyle(.secondary)
                            .padding(.trailing, 8)
                            .offset(y: -7)
                    } else if let d = etiquetaDia {
                        // Al cruzar la medianoche se ve el día nuevo, como en Google Calendar.
                        VStack(spacing: 0) {
                            Text(String(Formatos.diaSemanaCorto.string(from: d).prefix(3)).uppercased()
                                .replacingOccurrences(of: ".", with: ""))
                                .font(.system(size: 9, weight: .semibold))
                            Text("\(cal.component(.day, from: d))").font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(cal.isDateInToday(d) ? Color.gcalAzul : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4)
                    }
                }
                .frame(width: MedidasGrid.anchoGutter, height: MedidasGrid.altoHora, alignment: .topTrailing)
                .id("\(prefijo)-\(h)")
            }
        }
    }

    private func etiqueta(_ h: Int) -> String {
        Formatos.horaCorta.string(from: cal.date(bySettingHour: h, minute: 0, second: 0, of: Date())!)
    }
}

// MARK: - Encabezado de días (letra + número)

struct EncabezadoDias: View {
    let dias: [Date]
    let anchoCol: CGFloat
    var onElegirDia: (Date) -> Void
    private let cal = Calendar.clinica

    var body: some View {
        HStack(spacing: 0) {
            ForEach(dias, id: \.self) { dia in
                let esHoy = cal.isDateInToday(dia)
                Button { onElegirDia(dia) } label: {
                    VStack(spacing: 2) {
                        Text(String(Formatos.diaSemanaCorto.string(from: dia).prefix(1)).uppercased())
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(esHoy ? Color.gcalAzul : .secondary)
                        Text("\(cal.component(.day, from: dia))")
                            .font(.title3)
                            .foregroundStyle(esHoy ? .white : .secondary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(esHoy ? Color.gcalAzul : .clear))
                    }
                    .frame(width: anchoCol)
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Vista paginada (3 días / semana): se desliza de lado como Google Calendar

struct PaginasDiasView: View {
    let ancla: Date
    let diasPorPagina: Int
    let store: AgendaStore
    let sesion: SesionStore
    var onCrear: (Date, Date) -> Void
    var onAbrir: (Cita) -> Void
    var onElegirDia: (Date) -> Void
    var onCambioFecha: (Date) -> Void

    private static let paginas = -260...260
    private let cal = Calendar.clinica
    @State private var pagina: Int? = 0
    @State private var posEncabezado = ScrollPosition(idType: Int.self)
    @State private var ancho: CGFloat = 0

    private var inicioBase: Date {
        let d = ancla.inicioDelDia()
        return diasPorPagina == 7 ? cal.dateInterval(of: .weekOfYear, for: d)!.start : d
    }

    private func dias(_ p: Int) -> [Date] {
        let inicio = inicioBase.sumando(.day, p * diasPorPagina)
        return (0..<diasPorPagina).map { inicio.sumando(.day, $0) }
    }

    var body: some View {
        let anchoPagina = max(1, ancho - MedidasGrid.anchoGutter)
        let anchoCol = anchoPagina / CGFloat(diasPorPagina)
        ZStack(alignment: .top) {
            Color.clear
            if ancho > 0 { contenido(anchoPagina: anchoPagina, anchoCol: anchoCol) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ancho = $0 }
        .onChange(of: pagina) { _, p in
            if let p {
                posEncabezado.scrollTo(id: p)
                onCambioFecha(dias(p)[0])
            }
        }
    }

    private func contenido(anchoPagina: CGFloat, anchoCol: CGFloat) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Color.clear.frame(width: MedidasGrid.anchoGutter, height: 1)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(Self.paginas, id: \.self) { p in
                            EncabezadoDias(dias: dias(p), anchoCol: anchoCol, onElegirDia: onElegirDia)
                                .frame(width: anchoPagina)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition($posEncabezado)
                .scrollDisabled(true)
                .frame(width: anchoPagina)
                .onAppear { posEncabezado.scrollTo(id: pagina ?? 0) }
                .frame(height: 62)
            }
            Rectangle().fill(Color(.separator).opacity(0.5)).frame(height: 0.5)

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        EtiquetasHoras(prefijo: "hora")
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 0) {
                                ForEach(Self.paginas, id: \.self) { p in
                                    CuadriculaDias(dias: dias(p), ancho: anchoPagina, store: store, sesion: sesion,
                                                   onCrear: onCrear, onAbrir: onAbrir)
                                        .frame(width: anchoPagina)
                                }
                            }
                            .scrollTargetLayout()
                        }
                        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                        .scrollPosition(id: $pagina)
                        .frame(width: anchoPagina)
                        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                            posEncabezado.scrollTo(x: x)
                        }
                    }
                    .frame(height: MedidasGrid.altoDia)
                    .padding(.top, 8)
                }
                .onAppear { proxy.scrollTo("hora-8", anchor: .top) }
            }
        }
    }
}

// MARK: - Día continuo: al bajar de medianoche pasa al día siguiente.
// Al deslizar de lado, el día se va hacia un lado y entra el otro, como en Google Calendar.

struct DiaContinuoView: View {
    let ancla: Date
    let store: AgendaStore
    let sesion: SesionStore
    var onCrear: (Date, Date) -> Void
    var onAbrir: (Cita) -> Void
    var onCambioFecha: (Date) -> Void

    private static let rango = -400...400
    @State private var diaScroll: Int? = 0
    @State private var posicion = ScrollPosition()
    private var diaVisible: Int { diaScroll ?? 0 }
    @State private var ancho: CGFloat = 0
    @State private var offsetY: CGFloat = 0
    @State private var alto: CGFloat = 0
    /// Desplazamiento horizontal mientras se arrastra o se cambia de día.
    @State private var dx: CGFloat = 0
    @State private var cambiando = false
    private let cal = Calendar.clinica

    private func dia(_ i: Int) -> Date { ancla.inicioDelDia().sumando(.day, i) }

    var body: some View {
        let anchoCol = max(1, ancho - MedidasGrid.anchoGutter)
        ZStack(alignment: .top) {
            Color.clear
            if ancho > 0 { contenido(anchoCol: anchoCol) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { ancho = $0 }
        .onChange(of: diaScroll) { _, i in if let i { onCambioFecha(dia(i)) } }
    }

    private func contenido(anchoCol: CGFloat) -> some View {
        VStack(spacing: 0) {
            encabezado
                .offset(x: dx)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 62)
                .clipped()
            Rectangle().fill(Color(.separator).opacity(0.5)).frame(height: 0.5)

            ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(Self.rango, id: \.self) { i in
                        HStack(alignment: .top, spacing: 0) {
                            EtiquetasHoras(prefijo: "d\(i)", etiquetaDia: dia(i))
                            CuadriculaDias(dias: [dia(i)], ancho: anchoCol, store: store, sesion: sesion,
                                           onCrear: onCrear, onAbrir: onAbrir)
                                .offset(x: dx)
                                .frame(width: anchoCol)
                                .mask(Rectangle().padding(.leading, -8))
                        }
                        .frame(height: MedidasGrid.altoDia)
                        .overlay(alignment: .top) {
                            // Línea más marcada en la medianoche
                            Rectangle().fill(Color(.separator)).frame(height: 1)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition($posicion)
            .onScrollGeometryChange(for: CGRect.self, of: { $0.visibleRect }) { _, r in
                offsetY = r.minY
                alto = r.height
                let i = Int(floor(r.midY / MedidasGrid.altoDia)) + Self.rango.lowerBound
                if r.height > 0, i != diaScroll { diaScroll = i }
            }
            .onAppear {
                posicion.scrollTo(y: CGFloat(-Self.rango.lowerBound) * MedidasGrid.altoDia + 8 * MedidasGrid.altoHora)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 20)
                    .onChanged { v in
                        guard !cambiando, abs(v.translation.width) > abs(v.translation.height) * 1.5 else { return }
                        dx = v.translation.width
                    }
                    .onEnded { v in
                        guard !cambiando else { return }
                        let w = v.translation.width, h = v.translation.height
                        let proyectado = v.predictedEndTranslation.width
                        if abs(w) > abs(h) * 1.5, abs(proyectado) > anchoCol * 0.35 || abs(w) > anchoCol * 0.5 {
                            cambiarDia(w < 0 ? 1 : -1)
                        } else {
                            withAnimation(.snappy) { dx = 0 }
                        }
                    }
            )
            }
        }
    }

    /// Encabezado a la izquierda, sobre la columna de horas, como Google Calendar.
    private var encabezado: some View {
        let d = dia(diaVisible)
        let esHoy = cal.isDateInToday(d)
        return VStack(spacing: 2) {
            Text(String(Formatos.diaSemanaCorto.string(from: d).prefix(1)).uppercased())
                .font(.caption2.weight(.medium))
                .foregroundStyle(esHoy ? Color.gcalAzul : .secondary)
            Text("\(cal.component(.day, from: d))")
                .font(.title3)
                .foregroundStyle(esHoy ? .white : .primary)
                .frame(width: 34, height: 34)
                .background(Circle().fill(esHoy ? Color.gcalAzul : .clear))
        }
        .frame(width: MedidasGrid.anchoGutter + 12)
    }

    /// Saca el día actual hacia un lado, salta a la misma hora del otro día y lo mete por el lado contrario.
    private func cambiarDia(_ paso: Int) {
        cambiando = true
        let salida = CGFloat(-paso) * ancho
        Task { @MainActor in
            withAnimation(.easeIn(duration: 0.14)) { dx = salida }
            try? await Task.sleep(for: .milliseconds(150))
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                // Misma hora, en el otro día.
                posicion.scrollTo(y: offsetY + CGFloat(paso) * MedidasGrid.altoDia)
                dx = -salida
            }
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(.easeOut(duration: 0.2)) { dx = 0 }
            try? await Task.sleep(for: .milliseconds(200))
            cambiando = false
        }
    }
}

// MARK: - Cuadrícula de 24 h para uno o varios días (sin encabezado ni horas)
/// - Tocar un hueco: nueva cita de 1 hora.
/// - Mantener presionado y arrastrar en un hueco: nueva cita con la duración marcada.
/// - Mantener presionada una cita y arrastrar: moverla (hora y día).
/// - Arrastrar el borde inferior de una cita: cambiar su duración.
struct CuadriculaDias: View {
    let dias: [Date]
    /// Ancho total que le da el padre (no se mide aquí para evitar ciclos de layout).
    let ancho: CGFloat
    let store: AgendaStore
    let sesion: SesionStore
    var onCrear: (Date, Date) -> Void
    var onAbrir: (Cita) -> Void

    private let altoHora = MedidasGrid.altoHora
    private let pasoMinutos = MedidasGrid.pasoMinutos
    private let cal = Calendar.clinica

    struct Fantasma: Equatable { var dia: Int; var inicio: Date; var fin: Date }
    struct Arrastre: Equatable { var id: UUID; var dx: CGFloat; var dy: CGFloat; var redimensionar: Bool }

    @State private var fantasma: Fantasma?
    @State private var arrastre: Arrastre?

    var body: some View {
        let anchoCol = max(1, ancho / CGFloat(max(dias.count, 1)))
        ZStack(alignment: .topLeading) {
            fondo(anchoCol: anchoCol)
            ForEach(Array(dias.enumerated()), id: \.element) { i, dia in
                columna(dia: dia, indice: i, anchoCol: anchoCol)
                    .frame(width: anchoCol, height: MedidasGrid.altoDia, alignment: .topLeading)
                    .offset(x: CGFloat(i) * anchoCol)
            }
            lineaAhora(anchoCol: anchoCol)
        }
        .frame(width: ancho, height: MedidasGrid.altoDia, alignment: .topLeading)
    }

    private func fondo(anchoCol: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            // Horas fuera del horario de la clínica, sombreadas.
            if let config = ConfigActual.valor {
                ForEach(Array(dias.enumerated()), id: \.element) { i, dia in
                    ForEach(Array(config.cerrado(dia).enumerated()), id: \.offset) { _, r in
                        Rectangle().fill(Color(.secondarySystemFill).opacity(0.45))
                            .frame(width: anchoCol, height: CGFloat(r.1 - r.0) * MedidasGrid.altoHora)
                            .offset(x: CGFloat(i) * anchoCol, y: CGFloat(r.0) * MedidasGrid.altoHora)
                    }
                }
            }
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { _ in
                    Rectangle().fill(Color(.separator).opacity(0.5)).frame(height: 0.5)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            HStack(spacing: 0) {
                ForEach(dias.indices, id: \.self) { _ in
                    Rectangle().fill(Color(.separator).opacity(0.35)).frame(width: 0.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(height: MedidasGrid.altoDia)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func lineaAhora(anchoCol: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { ctx in
            if let i = dias.firstIndex(where: { cal.isDate($0, inSameDayAs: ctx.date) }) {
                let y = posicionY(ctx.date)
                HStack(spacing: 0) {
                    Circle().fill(.red).frame(width: 10, height: 10).offset(x: -5)
                    Rectangle().fill(.red).frame(height: 2)
                }
                .frame(width: anchoCol + 5)
                .offset(x: CGFloat(i) * anchoCol, y: y - 5)
                .allowsHitTesting(false)
            }
        }
    }

    // MARK: Columna de un día

    private func columna(dia: Date, indice: Int, anchoCol: CGFloat) -> some View {
        let inicioDia = dia.inicioDelDia()
        let citas = store.citasVisibles(en: inicioDia..<inicioDia.sumando(.day, 1))
        let layout = LayoutCitas.calcular(citas)

        return ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.clear)
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { p in
                    guard sesion.puedeCrearCitas else { return }
                    let inicio = fecha(y: p.y, dia: inicioDia, paso: 30)
                    onCrear(inicio, inicio.sumando(.minute, 60))
                }
                .gesture(GestoMantener { fase, a, b in
                    guard sesion.puedeCrearCitas else { return }
                    switch fase {
                    case .empezo, .cambio:
                        let fa = fecha(y: a.y, dia: inicioDia), fb = fecha(y: b.y, dia: inicioDia)
                        let inicio = min(fa, fb)
                        let fin = max(max(fa, fb), inicio.sumando(.minute, pasoMinutos))
                        fantasma = Fantasma(dia: indice, inicio: inicio, fin: fin)
                    case .termino:
                        if let f = fantasma { onCrear(f.inicio, f.fin) }
                        fantasma = nil
                    case .cancelado:
                        fantasma = nil
                    }
                })

            ForEach(citas) { cita in
                let pos = layout[cita.id] ?? (0, 1)
                bloque(cita, dia: inicioDia, columnaIdx: pos.0, columnas: pos.1, anchoCol: anchoCol)
            }

            if let f = fantasma, f.dia == indice {
                let y = posicionY(f.inicio)
                let alto = max(altoHora / 4, posicionY(f.fin) - y)
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.gcalAzul.opacity(0.15))
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.gcalAzul, lineWidth: 1))
                    .overlay(alignment: .topLeading) {
                        Text("\(Formatos.hora.string(from: f.inicio)) – \(Formatos.hora.string(from: f.fin))")
                            .font(.caption2.weight(.semibold)).padding(4)
                    }
                    .frame(width: anchoCol - 4, height: alto)
                    .offset(x: 2, y: y)
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: Bloque de cita

    private func tituloBloque(_ cita: Cita) -> Text {
        let titulo = Text(store.titulo(de: cita))
        guard store.alerta(de: cita) != nil else { return titulo }
        // Triángulo blanco al inicio: legible sobre cualquier color de doctor.
        return Text("\(Image(systemName: "exclamationmark.triangle.fill")) \(titulo)")
    }

    @ViewBuilder
    private func bloque(_ cita: Cita, dia: Date, columnaIdx: Int, columnas: Int, anchoCol: CGFloat) -> some View {
        let editable = sesion.puedeEditar(cita)
        let color = store.doctor(cita.doctorId)?.colorUI ?? .gray
        let inicioVisible = max(cita.inicio, dia)
        let finVisible = min(cita.fin, dia.sumando(.day, 1))
        let anchoBloque = (anchoCol - 4) / CGFloat(columnas)
        let a = arrastre?.id == cita.id ? arrastre : nil
        let (vistaInicio, vistaFin) = vistaPrevia(cita, arrastre: a, anchoCol: anchoCol)
        let y = posicionY(a == nil ? inicioVisible : vistaInicio)
        let alto = max(18, posicionY(a == nil ? finVisible : vistaFin) - y)
        let cancelada = cita.estado == .cancelada || cita.estado == .noAsistio

        VStack(alignment: .leading, spacing: 1) {
            tituloBloque(cita)
                .font(.system(size: 12, weight: .medium))
                .strikethrough(cancelada)
                .lineLimit(max(1, Int(alto / 15) - (alto > 32 ? 1 : 0)))
            if alto > 32 {
                Text("\(Formatos.hora.string(from: vistaInicio)) – \(Formatos.hora.string(from: vistaFin))")
                    .font(.caption2)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 4).padding(.vertical, 2)
        .frame(width: max(8, anchoBloque - 1), height: alto, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 4).fill(cancelada ? color.opacity(0.45) : color))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color(.systemBackground), lineWidth: 1))
        .overlay(alignment: .bottom) {
            if editable && alto > 24 {
                // Zona invisible para cambiar la duración
                Color.clear
                    .frame(maxWidth: .infinity, minHeight: 12, maxHeight: 12)
                    .contentShape(Rectangle())
                    .gesture(GestoMantener(duracion: 0.15, global: true) { fase, a, b in
                        switch fase {
                        case .empezo, .cambio:
                            arrastre = Arrastre(id: cita.id, dx: 0, dy: b.y - a.y, redimensionar: true)
                        case .termino: terminarArrastre(cita, anchoCol: anchoCol)
                        case .cancelado: arrastre = nil
                        }
                    })
            }
        }
        .shadow(color: a != nil ? .black.opacity(0.3) : .clear, radius: 6, y: 3)
        .scaleEffect(a != nil && a?.redimensionar == false ? 1.03 : 1)
        .offset(x: 2 + CGFloat(columnaIdx) * anchoBloque + (a?.redimensionar == false ? a!.dx : 0), y: y)
        .zIndex(a != nil ? 10 : 0)
        .onTapGesture { onAbrir(cita) }
        .gesture(GestoMantener(global: true) { fase, a, b in
            guard editable else { return }
            switch fase {
            case .empezo, .cambio:
                arrastre = Arrastre(id: cita.id, dx: b.x - a.x, dy: b.y - a.y, redimensionar: false)
            case .termino: terminarArrastre(cita, anchoCol: anchoCol)
            case .cancelado: arrastre = nil
            }
        })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    /// Calcula inicio/fin propuestos durante un arrastre (ajustado a 15 min y a columnas de día).
    private func vistaPrevia(_ cita: Cita, arrastre a: Arrastre?, anchoCol: CGFloat) -> (Date, Date) {
        guard let a else { return (cita.inicio, cita.fin) }
        let minutos = Int((a.dy / altoHora * 60 / CGFloat(pasoMinutos)).rounded()) * pasoMinutos
        if a.redimensionar {
            let fin = max(cita.inicio.sumando(.minute, pasoMinutos), cita.fin.sumando(.minute, minutos))
            return (cita.inicio, fin)
        }
        let diasDelta = Int((a.dx / anchoCol).rounded())
        let inicio = cita.inicio.sumando(.minute, minutos).sumando(.day, diasDelta)
        return (inicio, inicio.addingTimeInterval(cita.duracion))
    }

    private func terminarArrastre(_ cita: Cita, anchoCol: CGFloat) {
        guard let a = arrastre, a.id == cita.id else { arrastre = nil; return }
        let (inicio, fin) = vistaPrevia(cita, arrastre: a, anchoCol: anchoCol)
        arrastre = nil
        guard inicio != cita.inicio || fin != cita.fin else { return }
        Task { await store.mover(cita, inicio: inicio, fin: fin) }
    }

    // MARK: Conversión posición ↔ hora

    private func posicionY(_ fecha: Date) -> CGFloat {
        let c = cal.dateComponents([.hour, .minute], from: fecha)
        return CGFloat((c.hour ?? 0) * 60 + (c.minute ?? 0)) / 60 * altoHora
    }

    private func fecha(y: CGFloat, dia: Date, paso: Int? = nil) -> Date {
        let p = paso ?? pasoMinutos
        let minutos = Int((y / altoHora * 60)) / p * p
        return dia.sumando(.minute, min(max(0, minutos), 24 * 60 - p))
    }
}

/// Reparte citas encimadas en columnas, como Google Calendar.
enum LayoutCitas {
    static func calcular(_ citas: [Cita]) -> [UUID: (Int, Int)] {
        var resultado: [UUID: (Int, Int)] = [:]
        var grupo: [(UUID, Int)] = []
        var finesColumnas: [Date] = []
        var finGrupo = Date.distantPast

        func cerrarGrupo() {
            let total = max(1, finesColumnas.count)
            for (id, col) in grupo { resultado[id] = (col, total) }
            grupo.removeAll(); finesColumnas.removeAll()
        }

        for c in citas.sorted(by: { ($0.inicio, $0.fin) < ($1.inicio, $1.fin) }) {
            if c.inicio >= finGrupo { cerrarGrupo() }
            if let i = finesColumnas.firstIndex(where: { $0 <= c.inicio }) {
                finesColumnas[i] = c.fin
                grupo.append((c.id, i))
            } else {
                finesColumnas.append(c.fin)
                grupo.append((c.id, finesColumnas.count - 1))
            }
            finGrupo = max(finGrupo, c.fin)
        }
        cerrarGrupo()
        return resultado
    }
}
