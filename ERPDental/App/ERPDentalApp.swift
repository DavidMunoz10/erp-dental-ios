import SwiftUI

@main
struct ERPDentalApp: App {
    @State private var sesion = SesionStore()

    var body: some Scene {
        WindowGroup {
            RaizView()
                .environment(sesion)
                .environment(\.locale, Locale(identifier: "es_MX"))
                .task { await sesion.iniciar() }
        }
    }
}

struct RaizView: View {
    @Environment(SesionStore.self) private var sesion
    var body: some View {
        switch sesion.estado {
        case .cargando: ProgressView("Cargando…")
        case .requiereConfiguracion: ConfiguracionInicialView()
        case .sinSesion: LoginView()
        case .conSesion: MainShellView()
        }
    }
}
