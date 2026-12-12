import SwiftUI

struct PacientesView: View {
    @Environment(AgendaStore.self) private var store
    @Environment(SesionStore.self) private var sesion
    @State private var busqueda = ""
    @State private var verArchivados = false
    @State private var creando = false
    @State private var ruta: [UUID] = []

    private var lista: [Paciente] {
        let base = store.pacientes.filter { $0.estaActivo != verArchivados }
        let q = busqueda.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard !q.isEmpty else { return base }
        let digitos = q.filter(\.isNumber)
        return base.filter { p in
            p.nombreCompleto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(q)
            || (!digitos.isEmpty && (p.telefono ?? "").filter(\.isNumber).contains(digitos))
        }
    }

    /// Cuestionarios enviados que falta revisar, con su paciente.
    private var pendientes: [(CuestionarioPendiente, Paciente)] {
        store.porRevisar.compactMap { c in store.pacientes.first { $0.id == c.pacienteId }.map { (c, $0) } }
    }

    /// Agrupa por la primera letra del nombre, como la app de Contactos.
    private var grupos: [(String, [Paciente])] {
        Dictionary(grouping: lista) { String($0.nombre.prefix(1)).uppercased().folding(options: .diacriticInsensitive, locale: nil) }
            .sorted { $0.key < $1.key }
            .map { ($0.key, $0.value.sorted { $0.nombreCompleto.localizedCompare($1.nombreCompleto) == .orderedAscending }) }
    }

    var body: some View {
        List {
            if busqueda.isEmpty, !verArchivados, !pendientes.isEmpty {
                Section {
                    ForEach(pendientes, id: \.0.id) { c, p in
                        NavigationLink(value: RevisarHistoria(pacienteId: p.id)) {
                            HStack(spacing: 12) {
                                AvatarPaciente(paciente: p, tam: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.nombreCompleto)
                                    Text("Envió su historia clínica \(c.enviadoEn.formatted(.relative(presentation: .named)))")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Label("Historias por revisar", systemImage: "tray.and.arrow.down.fill")
                        .foregroundStyle(.blue)
                }
            }
            ForEach(grupos, id: \.0) { letra, pacientes in
                Section(letra) {
                    ForEach(pacientes) { p in
                        NavigationLink(value: p.id) { FilaPaciente(paciente: p) }
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if lista.isEmpty {
                if busqueda.isEmpty {
                    ContentUnavailableView(verArchivados ? "Sin archivados" : "Sin pacientes",
                                           systemImage: "person.2",
                                           description: Text(verArchivados ? "" : "Agrega el primero con +."))
                } else {
                    ContentUnavailableView.search(text: busqueda)
                }
            }
        }
        .searchable(text: $busqueda, prompt: "Nombre o teléfono")
        .navigationTitle(verArchivados ? "Archivados" : "Pacientes")
        .navigationDestination(for: UUID.self) { id in FichaPacienteView(pacienteId: id) }
        .navigationDestination(for: RevisarHistoria.self) { r in
            if let p = store.pacientes.first(where: { $0.id == r.pacienteId }) { RevisionPendienteView(paciente: p) }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Opciones", systemImage: "ellipsis") {
                    Toggle("Ver archivados", systemImage: "archivebox", isOn: $verArchivados)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nuevo paciente", systemImage: "plus") { creando = true }
            }
        }
        .sheet(isPresented: $creando) {
            PacienteFormView(paciente: nil)
        }
        .refreshable { await store.cargarCatalogos() }
        .task { await store.cargarPorRevisar() }
        .task { if store.pacientes.isEmpty { await store.cargarCatalogos() } }
    }
}

struct FilaPaciente: View {
    let paciente: Paciente

    var body: some View {
        HStack(spacing: 12) {
            AvatarPaciente(paciente: paciente, tam: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(paciente.nombreCompleto).font(.body)
                let detalle = [Telefono.mostrar(paciente.telefono), paciente.edad.map { "\($0) años" }].compactMap { $0 }
                if !detalle.isEmpty {
                    Text(detalle.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if paciente.tieneAlerta {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityLabel("Alerta médica")
            }
        }
    }
}

struct AvatarPaciente: View {
    let paciente: Paciente
    var tam: CGFloat = 36

    var body: some View {
        Text(paciente.iniciales)
            .font(.system(size: tam * 0.38, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: tam, height: tam)
            .background(Circle().fill(Color(.tertiarySystemFill)))
    }
}

/// Franja delgada y roja: se nota sin romper el diseño.
struct AlertaMedicaBanner: View {
    let texto: String
    /// En una List va sin fondo propio: el fondo lo pone la fila (`.filaAlerta()`).
    var conFondo = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
            Text(texto).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.red)
        .padding(.horizontal, conFondo ? 12 : 0)
        .padding(.vertical, conFondo ? 10 : 0)
        .background { if conFondo { RoundedRectangle(cornerRadius: 10).fill(Color.red.opacity(0.10)) } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Alerta médica: \(texto)")
    }
}

extension View {
    /// Fila de List con fondo rojo suave para la alerta médica.
    func filaAlerta() -> some View { listRowBackground(Color.red.opacity(0.10)) }
}

struct RevisarHistoria: Hashable { let pacienteId: UUID }

/// Abre directo la revisión del cuestionario pendiente de un paciente.
struct RevisionPendienteView: View {
    @Environment(AgendaStore.self) private var agenda
    @State private var store: ExpedienteStore
    @State private var listo = false

    init(paciente: Paciente) { _store = State(initialValue: ExpedienteStore(paciente: paciente)) }

    var body: some View {
        Group {
            if let c = store.porRevisar.first {
                RevisionCuestionarioView(store: store, cuestionario: c, alertaActual: store.paciente.alertaMedica)
            } else if !listo {
                ProgressView()
            } else {
                ContentUnavailableView("Sin pendientes", systemImage: "checkmark.circle",
                                       description: Text(store.error ?? "Esta historia clínica ya se revisó."))
            }
        }
        .task {
            await store.cargar()
            listo = true
            if store.porRevisar.isEmpty { await agenda.cargarPorRevisar() }
        }
    }
}
