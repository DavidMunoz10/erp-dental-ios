import SwiftUI

struct MainShellView: View {
    @Environment(SesionStore.self) private var sesion
    @State private var seleccion: Modulo? = .agenda
    @State private var columnas: NavigationSplitViewVisibility = .automatic
    @State private var store = AgendaStore()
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
                                    .badge(m == .pacientes ? store.porRevisar.count : 0)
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
        .environment(store)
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
        default: ModuloPendienteView(modulo: m)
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
