import SwiftUI

struct MainShellView: View {
    @Environment(SesionStore.self) private var sesion
    @State private var seleccion: Modulo? = .agenda
    @State private var columnas: NavigationSplitViewVisibility = .automatic
    @State private var store = AgendaStore()
    @State private var precios = PreciosStore()
    @State private var cobros = CobrosStore()
    @State private var laboratorio = LaboratorioStore()
    @State private var inventario = InventarioStore()
    @State private var casos = CasosStore()
    @State private var crm = CRMStore()
    @State private var config = ConfigStore()
    @State private var arranco = false
    @Environment(\.scenePhase) private var fase

    var body: some View {
        NavigationSplitView(columnVisibility: $columnas) {
            List(selection: $seleccion) {
                ForEach(Modulo.secciones, id: \.0) { titulo, modulos in
                    let visibles = modulos.filter(sesion.puedeVer)
                    if !visibles.isEmpty {
                        Section(titulo) {
                            ForEach(visibles) { m in
                                Label(m.titulo, systemImage: m.icono)
                                    .badge(insignia(m))
                                    .tag(m)
                            }
                        }
                    }
                }
            }
            .navigationTitle(sesion.clinica?.nombre ?? "Diseño Dental")
            .safeAreaInset(edge: .bottom) { tarjetaUsuario }
        } detail: {
            NavigationStack {
                detalle(seleccion ?? .agenda)
            }
        }
        .navigationSplitViewStyle(.balanced)
        .onAppear {
            // Asistentes y admin arrancan en el Dashboard; doctores en su Agenda.
            if !arranco { arranco = true; if sesion.rol != .doctor { seleccion = .dashboard } }
        }
        .environment(store)
        .environment(precios)
        .environment(cobros)
        .environment(laboratorio)
        .environment(inventario)
        .environment(casos)
        .environment(crm)
        .environment(config)
        .task { await config.cargar(clinica: sesion.clinica?.id) }
        .task { if sesion.puedeVer(.precios) { await precios.cargar() } }
        .task { if sesion.puedeVer(.presupuestos) { await cobros.cargar() } }
        .task { if sesion.puedeVer(.laboratorio) { await laboratorio.cargar() } }
        .task { if sesion.puedeVer(.casosClinicos) { await casos.cargar() } }
        .task { if sesion.puedeVer(.crm) { await crm.cargar() } }
        .task { if sesion.puedeVer(.inventario) { await inventario.cargar(); await inventario.escucharCambios() } }
        .task {
            // Revisa cada 2 minutos si llegaron historias clínicas nuevas.
            while !Task.isCancelled {
                await store.cargarPorRevisar()
                try? await Task.sleep(for: .seconds(120))
            }
        }
        .onChange(of: fase) { _, f in if f == .active { Task { await store.cargarPorRevisar() } } }
    }

    @ViewBuilder
    private func detalle(_ m: Modulo) -> some View {
        switch m {
        case .agenda: AgendaView()
        case .pacientes: PacientesView()
        case .administracion: AdministracionView()
        case .precios: PreciosView()
        case .presupuestos: PresupuestosView()
        case .dashboard: DashboardView()
        case .tesoreria: TesoreriaView()
        case .laboratorio: LaboratorioView()
        case .reportes: IndicadoresView()
        case .inventario: InventarioView()
        case .casosClinicos: CasosView()
        case .crm: CRMView()
        case .configuracion: ConfiguracionView()
        default: ModuloPendienteView(modulo: m)
        }
    }

    /// Número junto al módulo: historias por revisar, o procedimientos sin precio del doctor.
    private func insignia(_ m: Modulo) -> Int {
        switch m {
        case .pacientes: store.porRevisar.count
        case .presupuestos: cobros.pacientesPorCobrarHoy
        case .dashboard: store.sinRecordarManana
        case .laboratorio: laboratorio.porRevisar.count
        case .inventario: inventario.stockBajo.count
        case .casosClinicos: casos.sinCita.count
        case .crm: crm.paraHoy.count
        case .precios: precios.pendientes(doctor: sesion.rol == .doctor ? sesion.perfil?.doctorId : nil)
        default: 0
        }
    }

    private var tarjetaUsuario: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.fill").font(.title)
                .foregroundStyle(.tint)
            VStack(alignment: .leading) {
                Text(sesion.perfil?.nombre ?? "").font(.subheadline.weight(.semibold))
                Text("@\(sesion.perfil?.usuario ?? "") · \(sesion.rol.nombre)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Salir", systemImage: "rectangle.portrait.and.arrow.right") {
                Task { await sesion.salir() }
            }
            .labelStyle(.iconOnly)
        }
        .padding()
        .background(.bar)
    }
}

struct ModuloPendienteView: View {
    let modulo: Modulo
    var body: some View {
        ContentUnavailableView {
            Label(modulo.titulo, systemImage: modulo.icono)
        } description: {
            Text("Este módulo llegará en una próxima fase.")
        }
        .navigationTitle(modulo.titulo)
    }
}
