import SwiftUI

/// Secciones del odontograma dentro de la List del expediente.
struct OdontogramaSecciones: View {
    @Environment(SesionStore.self) private var sesion
    let store: ExpedienteStore
    @Binding var temporal: Bool
    @State private var dienteAbierto: Diente?

    var body: some View {
        Section {
            Picker("Dentición", selection: $temporal) {
                Text("Permanente").tag(false)
                Text("Temporal").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        Section {
            OdontogramaGrafico(store: store, temporal: temporal) { dienteAbierto = $0 }
                .padding(.vertical, 8)
        } footer: {
            Text("Toca un diente para ver o registrar lo que tiene. Rojo: hay algo por hacer. Azul: ya lo tenía o ya se hizo. Borde punteado: ausente.")
        }

        Section("Plan de tratamiento") {
            if store.planTratamiento.isEmpty {
                Text("Nada pendiente").foregroundStyle(.secondary)
            }
            ForEach(store.planTratamiento) { r in
                Button { dienteAbierto = Diente(numero: r.diente) } label: {
                    FilaRegistroDental(registro: r, conDiente: true)
                }
                .tint(.primary)
                .swipeActions {
                    if sesion.puedeEditarExpediente {
                        Button("Realizado", systemImage: "checkmark") { Task { await store.marcarRealizado(r) } }
                            .tint(.blue)
                    }
                }
            }
        }
        .sheet(item: $dienteAbierto) { d in DienteView(store: store, diente: d) }

        PresupuestosSeccion(store: store)
    }
}

/// Las dos arcadas dibujadas como se ven en la boca: superior arriba (incisivos arriba),
/// inferior abajo. La derecha del paciente queda a la izquierda de la pantalla, como al verlo de frente.
struct OdontogramaGrafico: View {
    let store: ExpedienteStore
    let temporal: Bool
    var alTocar: (Diente) -> Void

    var body: some View {
        VStack(spacing: 6) {
            ArcadaDental(store: store, superior: true, temporal: temporal, alTocar: alTocar)
            HStack {
                Text("Derecha del paciente")
                Spacer()
                Text("Izquierda del paciente")
            }
            .font(.caption2).foregroundStyle(.secondary)
            .overlay { Rectangle().fill(.separator).frame(height: 1).padding(.horizontal, 120) }
            ArcadaDental(store: store, superior: false, temporal: temporal, alTocar: alTocar)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
    }
}

/// Una arcada en forma de herradura, con cada diente del tamaño que le toca (los molares más grandes).
struct ArcadaDental: View {
    let store: ExpedienteStore
    let superior: Bool
    let temporal: Bool
    var alTocar: (Diente) -> Void

    private struct Colocado { let diente: Diente; let centro: CGPoint; let tam: CGFloat }

    var body: some View {
        GeometryReader { geo in
            let colocados = posiciones(en: geo.size)
            ZStack {
                VStack(spacing: 2) {
                    Text(superior ? "Arriba" : "Abajo").font(.subheadline.weight(.semibold))
                    Text(superior ? "Maxilar superior" : "Maxilar inferior").font(.caption2).foregroundStyle(.secondary)
                }
                .position(x: geo.size.width / 2, y: geo.size.height * (superior ? 0.6 : 0.4))
                ForEach(colocados, id: \.diente.numero) { c in
                    BotonDiente(diente: c.diente, registros: store.registros(de: c.diente.numero), tam: c.tam) {
                        alTocar(c.diente)
                    }
                    .position(c.centro)
                }
            }
        }
        .aspectRatio(temporal ? 1.4 : 1.12, contentMode: .fit)
    }

    /// Ancho relativo de cada diente, del central (1) al último molar.
    private var anchos: [CGFloat] {
        temporal ? [0.85, 0.8, 0.9, 1.05, 1.15] : [0.85, 0.78, 0.88, 0.88, 0.88, 1.12, 1.08, 1.0]
    }

    private func posiciones(en size: CGSize) -> [Colocado] {
        let (izq, der) = Diente.arcada(superior: superior, temporal: temporal)
        let dientes = izq + der                       // de la derecha del paciente a su izquierda
        let pesos = izq.map { anchos[$0.posicion - 1] } + der.map { anchos[$0.posicion - 1] }
        let margen: CGFloat = min(size.width, size.height) * 0.075
        let cx = size.width / 2
        let a = size.width / 2 - margen
        let b = size.height - margen * 2
        let cy = superior ? size.height - margen : margen
        // Puntos de la media elipse y su longitud acumulada, para repartir los dientes por tamaño.
        let n = 240
        var puntos: [CGPoint] = []
        var acumulado: [CGFloat] = [0]
        for k in 0...n {
            let t = CGFloat.pi * CGFloat(k) / CGFloat(n)
            let p = CGPoint(x: cx - a * cos(t), y: cy + (superior ? -1 : 1) * b * sin(t))
            if let u = puntos.last { acumulado.append(acumulado.last! + hypot(p.x - u.x, p.y - u.y)) }
            puntos.append(p)
        }
        let total = acumulado.last!
        let espacioLineaMedia: CGFloat = 0.15
        let unidades = pesos.reduce(0, +) + espacioLineaMedia
        let escala = total / unidades
        var recorrido: CGFloat = 0
        var res: [Colocado] = []
        for (i, d) in dientes.enumerated() {
            if i == izq.count { recorrido += espacioLineaMedia * escala }
            let centro = recorrido + pesos[i] * escala / 2
            recorrido += pesos[i] * escala
            let k = acumulado.firstIndex { $0 >= centro } ?? n
            res.append(Colocado(diente: d, centro: puntos[k], tam: min(pesos[i] * escala * 0.9, 56)))
        }
        return res
    }
}

/// Un diente tocable: número grande y color según lo que tiene.
struct BotonDiente: View {
    let diente: Diente
    let registros: [RegistroDental]
    let tam: CGFloat
    var accion: () -> Void

    private var pendiente: Bool { registros.contains { $0.estado == .porHacer } }
    private var ausente: Bool { registros.contains { $0.condicion == .ausente && $0.estado != .porHacer } }
    private var color: Color? { registros.isEmpty ? nil : (pendiente ? .red : .blue) }

    var body: some View {
        Button(action: accion) {
            let forma = RoundedRectangle(cornerRadius: tam * (diente.anterior ? 0.45 : 0.3))
            ZStack {
                forma.fill(color.map { AnyShapeStyle($0.opacity(0.15)) } ?? AnyShapeStyle(Color(.secondarySystemFill)))
                forma.strokeBorder(color ?? Color(.separator),
                                   style: StrokeStyle(lineWidth: color == nil ? 1 : 2, dash: ausente ? [3, 3] : []))
                Text("\(diente.numero)")
                    .font(.system(size: tam * 0.36, weight: registros.isEmpty ? .regular : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(ausente ? .secondary : .primary)
                if pendiente {
                    Circle().fill(.red).frame(width: tam * 0.22, height: tam * 0.22)
                        .offset(x: tam * 0.36, y: -tam * 0.36)
                }
            }
            .frame(width: tam, height: tam)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Diente \(diente.numero), \(diente.nombre)")
        .accessibilityValue(registros.isEmpty ? "Sin registros" : registros.map(\.descripcion).joined(separator: "; "))
    }
}

/// Un diente: cuadro con 5 caras + símbolos de lo que aplica a todo el diente.
struct DienteFigura: View {
    let diente: Diente
    let registros: [RegistroDental]
    var grosor: CGFloat = 1

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height)
            let r = CGRect(x: (size.width - s) / 2, y: (size.height - s) / 2, width: s, height: s)
            let i = r.insetBy(dx: s * 0.3, dy: s * 0.3)
            // Cara de arriba en la figura: vestibular en superiores, lingual en inferiores.
            // Mesial hacia la línea media: a la derecha de la figura en los dientes del lado derecho del paciente.
            let arriba: CaraDental = diente.superior ? .v : .l
            let abajo: CaraDental = diente.superior ? .l : .v
            let derecha: CaraDental = diente.derecho ? .m : .d
            let izquierda: CaraDental = diente.derecho ? .d : .m
            let poligonos: [(CaraDental, Path)] = [
                (arriba, path([r.minXminY, r.maxXminY, i.maxXminY, i.minXminY])),
                (abajo, path([r.minXmaxY, r.maxXmaxY, i.maxXmaxY, i.minXmaxY])),
                (izquierda, path([r.minXminY, i.minXminY, i.minXmaxY, r.minXmaxY])),
                (derecha, path([r.maxXminY, i.maxXminY, i.maxXmaxY, r.maxXmaxY])),
                (.o, Path(i)),
            ]
            let ausente = registros.contains { $0.condicion == .ausente || $0.condicion == .implante }
            for (cara, p) in poligonos {
                if let reg = registros.last(where: { $0.caras.contains(cara) }) {
                    ctx.fill(p, with: .color(reg.estado.color.opacity(reg.condicion == .caries ? 0.85 : 0.55)))
                }
                ctx.stroke(p, with: .color(.secondary.opacity(ausente ? 0.25 : 0.6)), lineWidth: 0.6 * grosor)
            }
            for reg in registros where !reg.condicion.porCara {
                let c = GraphicsContext.Shading.color(reg.estado.color)
                let w = max(1.5, s * 0.08) * grosor
                switch reg.condicion {
                case .ausente, .extraccion:
                    var x = Path()
                    x.move(to: r.minXminY); x.addLine(to: r.maxXmaxY)
                    x.move(to: r.maxXminY); x.addLine(to: r.minXmaxY)
                    ctx.stroke(x, with: c, lineWidth: w)
                case .corona:
                    ctx.stroke(Path(ellipseIn: r.insetBy(dx: -s * 0.06, dy: -s * 0.06)), with: c, lineWidth: w)
                case .endodoncia:
                    var l = Path()
                    l.move(to: CGPoint(x: r.midX, y: r.minY - s * 0.1)); l.addLine(to: CGPoint(x: r.midX, y: r.maxY + s * 0.1))
                    ctx.stroke(l, with: c, lineWidth: w)
                case .implante:
                    var l = Path()
                    for k in 0..<3 {
                        let y = r.minY + s * (0.3 + 0.2 * CGFloat(k))
                        l.move(to: CGPoint(x: r.minX + s * 0.2, y: y)); l.addLine(to: CGPoint(x: r.maxX - s * 0.2, y: y))
                    }
                    ctx.stroke(l, with: c, lineWidth: w)
                case .fractura:
                    var z = Path()
                    z.move(to: CGPoint(x: r.minX, y: r.midY - s * 0.2))
                    z.addLine(to: CGPoint(x: r.midX - s * 0.1, y: r.midY + s * 0.15))
                    z.addLine(to: CGPoint(x: r.midX + s * 0.1, y: r.midY - s * 0.15))
                    z.addLine(to: CGPoint(x: r.maxX, y: r.midY + s * 0.2))
                    ctx.stroke(z, with: c, lineWidth: w)
                case .protesis:
                    var l = Path()
                    let y = diente.superior ? r.maxY + s * 0.12 : r.minY - s * 0.12
                    l.move(to: CGPoint(x: r.minX - 2, y: y)); l.addLine(to: CGPoint(x: r.maxX + 2, y: y))
                    ctx.stroke(l, with: c, lineWidth: w)
                default: break
                }
            }
        }
    }

    private func path(_ puntos: [CGPoint]) -> Path {
        var p = Path()
        p.addLines(puntos)
        p.closeSubpath()
        return p
    }
}

private extension CGRect {
    var minXminY: CGPoint { CGPoint(x: minX, y: minY) }
    var maxXminY: CGPoint { CGPoint(x: maxX, y: minY) }
    var minXmaxY: CGPoint { CGPoint(x: minX, y: maxY) }
    var maxXmaxY: CGPoint { CGPoint(x: maxX, y: maxY) }
}

struct FilaRegistroDental: View {
    let registro: RegistroDental
    var conDiente = false

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(registro.estado.color).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text((conDiente ? "\(registro.diente) · " : "") + registro.descripcion)
                let detalle = [registro.estado.nombre,
                               registro.realizadoEn.map { "el \($0.formatted(.dateTime.day().month(.abbreviated).year()))" },
                               registro.nota].compactMap { $0 }.filter { !$0.isEmpty }
                Text(detalle.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Detalle de un diente: lo que tiene y agregar algo nuevo.
struct DienteView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SesionStore.self) private var sesion
    @State private var porRegresar: RegistroDental?
    @State private var motivo = ""
    let store: ExpedienteStore
    let diente: Diente

    @State private var condicion: CondicionDental?
    @State private var caras: Set<CaraDental> = []
    @State private var estado: EstadoDental = .existente
    @State private var nota = ""
    @State private var guardando = false
    @State private var porQuitar: RegistroDental?

    private var registros: [RegistroDental] { store.registros(de: diente.numero) }
    private var listo: Bool { condicion != nil && (condicion?.porCara == false || !caras.isEmpty) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 16) {
                        DienteFigura(diente: diente, registros: registros + vistaPrevia, grosor: 1.6)
                            .frame(width: 84, height: 84)
                            .padding(10)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Diente \(diente.numero)").font(.title3.weight(.semibold))
                            Text(diente.nombre).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }

                if !registros.isEmpty {
                    Section("Registrado") {
                        ForEach(registros) { r in
                            FilaRegistroDental(registro: r)
                                .swipeActions {
                                    if sesion.puedeEditarExpediente {
                                        Button("Quitar", systemImage: "trash") { porQuitar = r }.tint(.red)
                                        if r.estado == .porHacer {
                                            Button("Realizado", systemImage: "checkmark") { Task { await store.marcarRealizado(r) } }
                                                .tint(.blue)
                                        }
                                        if r.estado == .realizado && (r.realizadoPor == sesion.perfil?.id || sesion.rol == .admin) {
                                            Button("Regresar", systemImage: "arrow.uturn.backward") { porRegresar = r }.tint(.orange)
                                        }
                                    }
                                }
                        }
                    }
                }

                if sesion.puedeEditarExpediente { Section("Agregar") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                        ForEach(CondicionDental.allCases) { c in
                            Button {
                                condicion = c
                                estado = c.estadoSugerido
                                if !c.porCara { caras = [] }
                            } label: {
                                Text(c.nombre).font(.subheadline)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(condicion == c ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                                                in: .rect(cornerRadius: 8))
                                    .foregroundStyle(condicion == c ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)

                    if condicion?.porCara == true {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Caras").font(.subheadline).foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                ForEach(CaraDental.allCases) { c in
                                    let sel = caras.contains(c)
                                    Button {
                                        if sel { caras.remove(c) } else { caras.insert(c) }
                                    } label: {
                                        Text(c.nombre(anterior: diente.anterior, superior: diente.superior))
                                            .font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                                            .background(sel ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary),
                                                        in: .rect(cornerRadius: 8))
                                            .foregroundStyle(sel ? .white : .primary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    if condicion != nil {
                        Picker("Estado", selection: $estado) {
                            Text(EstadoDental.existente.nombre).tag(EstadoDental.existente)
                            Text(EstadoDental.porHacer.nombre).tag(EstadoDental.porHacer)
                        }
                        .pickerStyle(.segmented)
                        TextField("Nota (opcional)", text: $nota, axis: .vertical)
                    }
                } }
            }
            .navigationTitle("Diente \(diente.numero)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                if sesion.puedeEditarExpediente {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Agregar", systemImage: "checkmark") { Task { await agregar() } }
                            .disabled(!listo || guardando)
                    }
                }
            }
            .confirmationDialog("¿Quitar del odontograma?", isPresented: Binding(get: { porQuitar != nil }, set: { if !$0 { porQuitar = nil } }),
                                titleVisibility: .visible, presenting: porQuitar) { r in
                Button("Quitar \(r.descripcion)", role: .destructive) { Task { await store.quitar(r) } }
            } message: { _ in
                Text("Usa esto si se registró por error. Queda guardado quién lo quitó y cuándo.")
            }
            .alert("¿Regresar a \"por hacer\"?", isPresented: Binding(get: { porRegresar != nil }, set: { if !$0 { porRegresar = nil } }),
                   presenting: porRegresar) { r in
                TextField("Motivo (ej. se marcó en otro diente)", text: $motivo)
                Button("Regresar") {
                    let m = motivo.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !m.isEmpty else { return }
                    Task { await store.regresarAPendiente(r, motivo: m); motivo = "" }
                }
                Button("Cancelar", role: .cancel) {}
            } message: { r in
                Text("\(r.descripcion) se marcó como realizado por error. Queda registrado quién lo corrigió y por qué.")
            }
        }
        .presentationDetents([.large])
    }

    /// Muestra en la figura lo que se está por agregar.
    private var vistaPrevia: [RegistroDental] {
        guard let c = condicion, listo else { return [] }
        return [RegistroDental(clinicaId: store.paciente.clinicaId, pacienteId: store.paciente.id, diente: diente.numero,
                               caras: Array(caras), condicion: c, estado: estado)]
    }

    private func agregar() async {
        guard let c = condicion else { return }
        guardando = true
        defer { guardando = false }
        let n = nota.trimmingCharacters(in: .whitespacesAndNewlines)
        let r = RegistroDental(clinicaId: store.paciente.clinicaId, pacienteId: store.paciente.id, diente: diente.numero,
                               caras: CaraDental.allCases.filter(caras.contains), condicion: c, estado: estado,
                               nota: n.isEmpty ? nil : n)
        if await store.agregar(r) {
            condicion = nil; caras = []; nota = ""
        }
    }
}
