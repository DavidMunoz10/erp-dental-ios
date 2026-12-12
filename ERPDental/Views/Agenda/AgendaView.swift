import SwiftUI

enum ModoAgenda: String, CaseIterable, Identifiable {
    case programacion, dia, tresDias, semana, mes
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .programacion: "Programación"
        case .dia: "Día"
        case .tresDias: "3 días"
        case .semana: "Semana"
        case .mes: "Mes"
        }
    }
    var icono: String {
        switch self {
        case .programacion: "list.bullet.rectangle"
        case .dia: "rectangle"
        case .tresDias: "rectangle.split.3x1"
        case .semana: "rectangle.split.3x3"
        case .mes: "calendar"
        }
    }
}

/// Borrador para abrir el formulario de cita (nueva o existente).
struct BorradorCita: Identifiable {
    let id = UUID()
    var cita: Cita
    var nueva: Bool
}

struct AgendaView: View {
    @Environment(SesionStore.self) private var sesion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AgendaStore.self) private var store
    @State private var modo: ModoAgenda?
    /// Fecha desde la que se construyen las vistas (cambia con "Hoy" o al elegir un día).
    @State private var ancla = Date()
    /// Fecha que se está viendo ahora (cambia al deslizar).
    @State private var fecha = Date()
    @State private var reinicio = UUID()
    @State private var borrador: BorradorCita?
    @State private var menuNueva = false
    private let cal = Calendar.clinica

    /// Cada usuario conserva la vista que prefiere (como en Google Calendar).
    private var llaveVista: String { "vistaAgenda.\(sesion.perfil?.usuario ?? "")" }

    private var modoActual: ModoAgenda {
        if let modo { return modo }
        if let guardado = UserDefaults.standard.string(forKey: llaveVista), let m = ModoAgenda(rawValue: guardado) { return m }
        return sizeClass == .compact ? .tresDias : .semana
    }

    private func cambiar(a m: ModoAgenda) {
        modo = m
        UserDefaults.standard.set(m.rawValue, forKey: llaveVista)
    }

    /// Rango de citas a cargar alrededor de lo que se ve.
    private var rangoVisible: Range<Date> {
        let d = fecha.inicioDelDia()
        switch modoActual {
        case .mes:
            let mes = cal.dateInterval(of: .month, for: fecha)!
            return mes.start.sumando(.day, -7)..<mes.end.sumando(.day, 7)
        case .programacion:
            return d.sumando(.day, -60)..<d.sumando(.day, 120)
        default:
            return d.sumando(.day, -7)..<d.sumando(.day, 14)
        }
    }

    private func irA(_ d: Date) {
        ancla = d
        fecha = d
        reinicio = UUID()
    }

    var body: some View {
        contenido
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .overlay { if menuNueva { fondoMenu } }
            .overlay(alignment: .bottomTrailing) { botonNueva }
            .toolbar { barra }
            .toolbarTitleDisplayMode(.inline)
            .navigationTitle("")
            .sheet(item: $borrador) { b in CitaFormView(borrador: b, store: store) }
            .alert("Error", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(store.error ?? "") }
            .task {
                await store.cargarCatalogos()
                await store.cargarCitas(rangoVisible)
            }
            .task { await store.escucharCambios() }
            .onChange(of: rangoVisible) { _, r in Task { await store.cargarCitas(r) } }
            .onChange(of: modoActual) { _, _ in irA(fecha) }
    }

    @ViewBuilder
    private var contenido: some View {
        Group {
            switch modoActual {
            case .mes:
                MesView(fecha: fecha, store: store,
                        onElegirDia: { dia in irA(dia); cambiar(a: .dia) },
                        onSwipe: navegar)
            case .programacion:
                ProgramacionView(ancla: ancla.inicioDelDia(), store: store,
                                 onAbrir: { c in borrador = BorradorCita(cita: c, nueva: false) },
                                 onCambioFecha: { fecha = $0 })
            case .dia:
                DiaContinuoView(ancla: ancla, store: store, sesion: sesion,
                                onCrear: { i, f in nuevaCita(inicio: i, fin: f) },
                                onAbrir: { c in borrador = BorradorCita(cita: c, nueva: false) },
                                onCambioFecha: { fecha = $0 })
            case .tresDias, .semana:
                PaginasDiasView(ancla: ancla, diasPorPagina: modoActual == .semana ? 7 : 3,
                                store: store, sesion: sesion,
                                onCrear: { i, f in nuevaCita(inicio: i, fin: f) },
                                onAbrir: { c in borrador = BorradorCita(cita: c, nueva: false) },
                                onElegirDia: { d in irA(d); cambiar(a: .dia) },
                                onCambioFecha: { fecha = $0 })
            }
        }
        .id(reinicio)
    }

    // MARK: Barra superior (como Google Calendar: menú, mes, hoy)

    @ToolbarContentBuilder
    private var barra: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Section("Vista") {
                    ForEach(ModoAgenda.allCases) { m in
                        Button { cambiar(a: m) } label: {
                            Label(m.nombre, systemImage: modoActual == m ? "checkmark" : m.icono)
                        }
                    }
                }
                Section("Doctores") {
                    ForEach(store.doctores.filter(\.activo)) { d in
                        Button {
                            if store.doctoresOcultos.contains(d.id) { store.doctoresOcultos.remove(d.id) }
                            else { store.doctoresOcultos.insert(d.id) }
                        } label: {
                            Label {
                                Text(d.nombre)
                            } icon: {
                                Image(systemName: store.doctoresOcultos.contains(d.id) ? "square" : "checkmark.square.fill")
                                    .foregroundStyle(d.colorUI)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "line.3.horizontal")
            }
        }
        ToolbarItem(placement: .topBarLeading) {
            Button { cambiar(a: modoActual == .mes ? .tresDias : .mes) } label: {
                HStack(spacing: 4) {
                    Text(tituloMes).font(.title3.weight(.regular))
                    Image(systemName: "arrowtriangle.down.fill").font(.system(size: 8))
                }
                .foregroundStyle(.primary)
                .fixedSize()
            }
            .buttonStyle(.plain)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .topBarTrailing) {
            Button { irA(Date()) } label: {
                Text("\(cal.component(.day, from: Date()))")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 20, height: 20)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(.primary, lineWidth: 1.5))
            }
            .accessibilityLabel("Hoy")
        }
    }

    private var tituloMes: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_MX")
        f.dateFormat = cal.isDate(fecha, equalTo: Date(), toGranularity: .year) ? "LLLL" : "LLLL yyyy"
        return f.string(from: fecha)
    }

    // MARK: Botón + con menú de tipos (como "Cumpleaños, Tarea, Evento" en Google Calendar)

    private var fondoMenu: some View {
        Rectangle().fill(.background.opacity(0.85))
            .ignoresSafeArea()
            .onTapGesture { withAnimation(.snappy) { menuNueva = false } }
    }

    @ViewBuilder
    private var botonNueva: some View {
        if sesion.puedeCrearCitas {
            VStack(alignment: .trailing, spacing: 14) {
                if menuNueva {
                    ForEach(TipoCita.allCases) { tipo in
                        Button {
                            withAnimation(.snappy) { menuNueva = false }
                            nuevaCitaRapida(tipo)
                        } label: {
                            HStack(spacing: 14) {
                                Text(tipo.nombre).font(.body.weight(.medium))
                                Image(systemName: tipo.icono)
                                    .font(.system(size: 17))
                                    .frame(width: 44, height: 44)
                                    .glassEffect(.regular.interactive(), in: .circle)
                            }
                            .padding(.trailing, 6)
                        }
                        .buttonStyle(.plain)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                Button {
                    withAnimation(.snappy) { menuNueva.toggle() }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 24, weight: .regular))
                        .rotationEffect(.degrees(menuNueva ? 45 : 0))
                        .frame(width: 56, height: 56)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.roundedRectangle(radius: 18))
                .accessibilityLabel(menuNueva ? "Cerrar" : "Nueva cita")
            }
            .padding(20)
        }
    }

    private func nuevaCitaRapida(_ tipo: TipoCita) {
        let base = cal.isDateInToday(fecha) || modoActual == .programacion
            ? Date().sumando(.hour, 1)
            : fecha.inicioDelDia().sumando(.hour, 9)
        let inicio = base.redondeado(a: 60)
        nuevaCita(inicio: inicio, fin: inicio.sumando(.minute, tipo.duracion), tipo: tipo)
    }

    private func navegar(_ paso: Int) {
        withAnimation(.snappy) { irA(fecha.sumando(.month, paso)) }
    }

    private func nuevaCita(inicio: Date, fin: Date, tipo: TipoCita? = nil) {
        guard sesion.puedeCrearCitas, let perfil = sesion.perfil else { return }
        guard !store.doctores.isEmpty else {
            store.error = sesion.rol == .admin
                ? "Primero agrega doctores en Administración."
                : "Aún no hay doctores dados de alta."
            return
        }
        let doctorId: UUID? = sesion.rol == .doctor
            ? perfil.doctorId
            : (store.doctoresVisibles.first ?? store.doctores.first(where: \.activo))?.id
        guard let doctorId else { return }
        var cita = Cita(clinicaId: perfil.clinicaId, doctorId: doctorId, inicio: inicio, fin: fin, creadoPor: perfil.id)
        cita.tipo = tipo
        borrador = BorradorCita(cita: cita, nueva: true)
    }
}
