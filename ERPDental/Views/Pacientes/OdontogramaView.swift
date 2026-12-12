import SwiftUI

/// Secciones del odontograma dentro de la List del expediente.
struct OdontogramaSecciones: View {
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
            Text("Toca un diente para registrar o ver lo que tiene. Rojo: por hacer. Azul: ya lo tenía o ya se hizo.")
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
                    Button("Realizado", systemImage: "checkmark") { Task { await store.marcarRealizado(r) } }
                        .tint(.blue)
                }
            }
        }
        .sheet(item: $dienteAbierto) { d in DienteView(store: store, diente: d) }
    }
}

/// Las dos arcadas con sus 5 caras por diente.
struct OdontogramaGrafico: View {
    let store: ExpedienteStore
    let temporal: Bool
    var alTocar: (Diente) -> Void

    var body: some View {
        VStack(spacing: 14) {
            arcada(superior: true)
            Divider()
            arcada(superior: false)
        }
    }

    private func arcada(superior: Bool) -> some View {
        let (izq, der) = Diente.arcada(superior: superior, temporal: temporal)
        return HStack(spacing: 0) {
            fila(izq, superior: superior)
            Rectangle().fill(.separator).frame(width: 1).padding(.horizontal, 3)
            fila(der, superior: superior)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func fila(_ dientes: [Diente], superior: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(dientes) { d in
                Button { alTocar(d) } label: {
                    VStack(spacing: 3) {
                        if superior { numero(d) }
                        DienteFigura(diente: d, registros: store.registros(de: d.numero))
                            .aspectRatio(1, contentMode: .fit)
                        if !superior { numero(d) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Diente \(d.numero), \(d.nombre)")
                .accessibilityValue(store.registros(de: d.numero).map(\.descripcion).joined(separator: "; "))
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func numero(_ d: Diente) -> some View {
        Text("\(d.numero)").font(.system(size: 10, weight: .medium)).monospacedDigit()
            .foregroundStyle(store.registros(de: d.numero).isEmpty ? .secondary : .primary)
            .minimumScaleFactor(0.6).lineLimit(1)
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
                                    Button("Quitar", systemImage: "trash") { porQuitar = r }.tint(.red)
                                    if r.estado == .porHacer {
                                        Button("Realizado", systemImage: "checkmark") { Task { await store.marcarRealizado(r) } }
                                            .tint(.blue)
                                    }
                                }
                        }
                    }
                }

                Section("Agregar") {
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
                }
            }
            .navigationTitle("Diente \(diente.numero)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Agregar", systemImage: "checkmark") { Task { await agregar() } }
                        .disabled(!listo || guardando)
                }
            }
            .confirmationDialog("¿Quitar del odontograma?", isPresented: Binding(get: { porQuitar != nil }, set: { if !$0 { porQuitar = nil } }),
                                titleVisibility: .visible, presenting: porQuitar) { r in
                Button("Quitar \(r.descripcion)", role: .destructive) { Task { await store.quitar(r) } }
            } message: { _ in
                Text("Usa esto si se registró por error. Queda guardado quién lo quitó y cuándo.")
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
