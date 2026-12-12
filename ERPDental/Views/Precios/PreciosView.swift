import SwiftUI

/// Lista de precios de un doctor. El doctor ve y edita la suya; administración elige de qué doctor.
struct PreciosView: View {
    @Environment(SesionStore.self) private var sesion
    @Environment(AgendaStore.self) private var agenda
    @Environment(PreciosStore.self) private var store
    @State private var doctorElegido: UUID?
    @State private var eligiendo = false
    @State private var editando: Precio?

    private var esAdmin: Bool { sesion.rol == .admin }
    private var doctor: UUID? { esAdmin ? (doctorElegido ?? agenda.doctores.first?.id) : sesion.perfil?.doctorId }
    private var clinica: UUID? { sesion.perfil?.clinicaId }

    var body: some View {
        Group {
            if let doctor, let clinica { lista(doctor: doctor, clinica: clinica) }
            else if esAdmin { ContentUnavailableView("Sin doctores", systemImage: "person.slash", description: Text("Da de alta un doctor en Administración.")) }
            else {
                ContentUnavailableView("Tu usuario no tiene doctor", systemImage: "person.slash",
                                       description: Text("Pide a administración que ligue tu usuario con tu nombre de doctor."))
            }
        }
        .navigationTitle(esAdmin ? "Precios" : "Mis precios")
        .toolbar {
            if esAdmin, agenda.doctores.count > 1 {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Doctor", selection: Binding(get: { doctor }, set: { doctorElegido = $0 })) {
                            ForEach(agenda.doctores) { Text($0.nombre).tag(Optional($0.id)) }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(agenda.doctores.first { $0.id == doctor }?.nombre ?? "Doctor")
                            Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 6)
                    }
                }
            }
            if doctor != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Agregar procedimientos", systemImage: "plus") { eligiendo = true }
                }
            }
        }
        .task { if !store.cargado { await store.cargar() } }
        .refreshable { await store.cargar() }
        .sheet(isPresented: $eligiendo) {
            if let doctor, let clinica { ElegirProcedimientosView(doctor: doctor, clinica: clinica) }
        }
        .sheet(item: $editando) { p in EditarPrecioView(precio: p, margenMinimo: store.margen(p.doctorId)) }
        .alert("Error", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(store.error ?? "") }
    }

    @ViewBuilder private func lista(doctor: UUID, clinica: UUID) -> some View {
        let mios = store.de(doctor)
        let sinPrecio = mios.filter { $0.precio == nil }
        let minimo = store.margen(doctor)
        List {
            if mios.isEmpty && store.cargado {
                Section {
                    VStack(spacing: 14) {
                        Image(systemName: "tag").font(.largeTitle).foregroundStyle(.tint)
                        Text("Elige los procedimientos que haces").font(.headline)
                        Text("Te damos una lista por especialidad. Marca los tuyos y luego ponle precio a cada uno.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        Button("Elegir procedimientos") { eligiendo = true }
                            .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
            } else if !mios.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("\(mios.count - sinPrecio.count) de \(mios.count) con precio").font(.subheadline.weight(.semibold))
                            Spacer()
                            if sinPrecio.isEmpty { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                        }
                        ProgressView(value: Double(mios.count - sinPrecio.count), total: Double(mios.count))
                            .tint(sinPrecio.isEmpty ? .green : .orange)
                    }
                    .padding(.vertical, 4)
                    Stepper(value: Binding(get: { minimo }, set: { v in Task { await store.guardarMargen(v, doctor: doctor, clinica: clinica) } }),
                            in: 0...90, step: 5) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Margen mínimo: \(minimo)%")
                            Text("Si el material sube y te deja menos, te sugerimos un precio nuevo.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !sinPrecio.isEmpty {
                Section {
                    ForEach(sinPrecio) { fila($0, minimo: minimo) }
                } header: {
                    Label("Falta ponerles precio", systemImage: "exclamationmark.circle").foregroundStyle(.orange)
                }
            }

            let conPrecio = mios.filter { $0.precio != nil }
            ForEach(CatalogoProcedimientos.especialidades + Array(Set(conPrecio.map(\.especialidad)).subtracting(CatalogoProcedimientos.especialidades)).sorted(),
                    id: \.self) { esp in
                let deEsta = conPrecio.filter { $0.especialidad == esp }
                if !deEsta.isEmpty {
                    Section(esp) { ForEach(deEsta) { fila($0, minimo: minimo) } }
                }
            }
        }
        .overlay { if !store.cargado { ProgressView() } }
    }

    private func fila(_ p: Precio, minimo: Int) -> some View {
        Button { editando = p } label: {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.nombre).foregroundStyle(.primary)
                    if let m = p.margen {
                        if p.debajoDelMargen(minimo), let costo = p.costoMaterial {
                            Text("Margen \(m)% · sugerido \(Dinero.texto(Dinero.sugerido(costo: costo, margen: minimo)))")
                                .font(.caption).foregroundStyle(.orange)
                        } else {
                            Text("Margen \(m)%").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                Text(Dinero.texto(p.precio))
                    .monospacedDigit()
                    .foregroundStyle(p.precio == nil ? .orange : .primary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}

/// Precio y costo de material de un procedimiento, con margen y sugerencia.
struct EditarPrecioView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PreciosStore.self) private var store
    let precio: Precio
    let margenMinimo: Int
    @State private var valor: Decimal?
    @State private var costo: Decimal?
    @State private var guardando = false
    @State private var confirmarQuitar = false
    @FocusState private var enfocado: Bool

    init(precio: Precio, margenMinimo: Int) {
        self.precio = precio; self.margenMinimo = margenMinimo
        _valor = State(initialValue: precio.precio)
        _costo = State(initialValue: precio.costoMaterial)
    }

    private var borrador: Precio { var p = precio; p.precio = valor; p.costoMaterial = costo; return p }
    private var sugerido: Decimal? {
        guard let costo, costo > 0 else { return nil }
        let s = Dinero.sugerido(costo: costo, margen: margenMinimo)
        return (valor ?? 0) < s ? s : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Precio al paciente") {
                        TextField("$0", value: $valor, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($enfocado)
                    }
                    LabeledContent("Costo de material") {
                        TextField("Opcional", value: $costo, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text(precio.especialidad)
                } footer: {
                    Text("El costo de material es lo que te cuesta lo que usas en el procedimiento (resina, fresas, guantes, laboratorio). Sirve para calcular tu margen.")
                }

                if let m = borrador.margen {
                    Section("Margen") {
                        LabeledContent("Te queda", value: "\(Dinero.texto((valor ?? 0) - (costo ?? 0))) · \(m)%")
                            .foregroundStyle(m < margenMinimo ? .orange : .primary)
                    }
                }
                if let sugerido {
                    Section {
                        Button {
                            valor = sugerido
                        } label: {
                            Label("Usar \(Dinero.texto(sugerido))", systemImage: "arrow.up.circle")
                        }
                    } footer: {
                        Text("Con este precio el material es como máximo el \(100 - margenMinimo)% y te queda tu margen mínimo de \(margenMinimo)%.")
                    }
                }

                if let h = store.historial[precio.id], !h.isEmpty {
                    Section("Cambios anteriores") {
                        ForEach(h) { c in
                            LabeledContent(c.cambiadoEn.formatted(.dateTime.day().month(.abbreviated).year())) {
                                Text("\(Dinero.texto(c.precio))\(c.costoMaterial.map { " · material \(Dinero.texto($0))" } ?? "")")
                            }
                            .font(.subheadline)
                        }
                    }
                }

                Section {
                    Button("Quitar de mi lista", role: .destructive) { confirmarQuitar = true }
                } footer: {
                    Text("Si ya no haces este procedimiento. Puedes volver a agregarlo después.")
                }
            }
            .navigationTitle(precio.nombre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if guardando { ProgressView() } else {
                        Button("Guardar", systemImage: "checkmark") {
                            guardando = true
                            Task {
                                if await store.guardar(precio, precio: valor, costo: costo) { dismiss() }
                                guardando = false
                            }
                        }
                    }
                }
            }
            .confirmationDialog("¿Quitar \(precio.nombre) de tu lista?", isPresented: $confirmarQuitar, titleVisibility: .visible) {
                Button("Quitar", role: .destructive) { Task { await store.quitar(precio); dismiss() } }
            }
            .task {
                if precio.precio == nil { enfocado = true }
                await store.cargarHistorial(precio)
            }
        }
    }
}

/// Catálogo por especialidad con buscador. Si lo que busca no existe, se puede crear.
struct ElegirProcedimientosView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PreciosStore.self) private var store
    let doctor: UUID
    let clinica: UUID
    @State private var marcados: Set<String> = []
    @State private var busqueda = ""
    @State private var creando: String?
    @State private var guardando = false

    private var activos: Set<String> { Set(store.de(doctor).compactMap(\.clave)) }
    private var propios: [Precio] { store.de(doctor).filter { $0.clave == nil } }
    private var texto: String { busqueda.trimmingCharacters(in: .whitespaces) }

    private func coincide(_ nombre: String) -> Bool {
        texto.isEmpty || PreciosStore.normalizar(nombre).contains(PreciosStore.normalizar(texto))
    }
    /// Se puede crear si nadie (catálogo o propios del doctor) se llama exactamente así.
    private var puedeCrear: Bool {
        guard texto.count >= 3 else { return false }
        let n = PreciosStore.normalizar(texto)
        let enCatalogo = CatalogoProcedimientos.items.contains { PreciosStore.normalizar($0.nombre) == n }
        let activo = store.existente(nombre: texto, doctor: doctor)?.activo == true
        return !enCatalogo && !activo
    }

    var body: some View {
        NavigationStack {
            List {
                if puedeCrear {
                    Section {
                        Button { creando = texto } label: {
                            Label("Crear «\(texto)»", systemImage: "plus.circle.fill").font(.body.weight(.semibold))
                        }
                    } footer: {
                        Text("No está en la lista. Créalo y elige a qué especialidad pertenece.")
                    }
                }
                let mios = propios.filter { coincide($0.nombre) }
                if !mios.isEmpty {
                    Section("Creados por ti") {
                        ForEach(mios) { p in
                            HStack {
                                Text(p.nombre).foregroundStyle(.secondary)
                                Spacer()
                                Text(p.especialidad).font(.caption).foregroundStyle(.secondary)
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary).font(.title3)
                            }
                        }
                    }
                }
                ForEach(CatalogoProcedimientos.especialidades, id: \.self) { esp in
                    let items = CatalogoProcedimientos.items.filter { $0.especialidad == esp && coincide($0.nombre) }
                    if !items.isEmpty {
                        Section {
                            ForEach(items) { it in fila(it) }
                        } header: {
                            HStack {
                                Text(esp)
                                Spacer()
                                let libres = items.map(\.clave).filter { !activos.contains($0) }
                                if !libres.isEmpty && texto.isEmpty {
                                    Button(libres.allSatisfy(marcados.contains) ? "Quitar todos" : "Marcar todos") {
                                        if libres.allSatisfy(marcados.contains) { marcados.subtract(libres) } else { marcados.formUnion(libres) }
                                    }
                                    .font(.caption).textCase(nil)
                                }
                            }
                        }
                    }
                }
                if !texto.isEmpty && !puedeCrear && CatalogoProcedimientos.items.allSatisfy({ !coincide($0.nombre) }) && propios.allSatisfy({ !coincide($0.nombre) }) {
                    Text("Escribe al menos 3 letras para crearlo.").foregroundStyle(.secondary)
                }
            }
            .searchable(text: $busqueda, placement: .navigationBarDrawer(displayMode: .always), prompt: "Buscar o crear procedimiento")
            .navigationTitle("Mis procedimientos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if !marcados.isEmpty {
                    Button {
                        guardando = true
                        Task {
                            await store.activar(CatalogoProcedimientos.items.filter { marcados.contains($0.clave) }, doctor: doctor, clinica: clinica)
                            guardando = false
                            if store.error == nil { dismiss() }
                        }
                    } label: {
                        Group {
                            if guardando { ProgressView() }
                            else { Text(marcados.count == 1 ? "Agregar 1 procedimiento" : "Agregar \(marcados.count) procedimientos") }
                        }
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .padding(.horizontal).padding(.bottom, 8)
                    .disabled(guardando)
                }
            }
            .sheet(item: Binding(get: { creando.map(Creando.init) }, set: { creando = $0?.nombre })) { c in
                CrearProcedimientoView(nombre: c.nombre, doctor: doctor, clinica: clinica) { busqueda = "" }
                    .presentationDetents([.medium])
            }
        }
    }

    private struct Creando: Identifiable { let nombre: String; var id: String { nombre } }

    private func fila(_ it: CatalogoProcedimientos.Item) -> some View {
        let ya = activos.contains(it.clave)
        let marcado = marcados.contains(it.clave)
        return Button {
            if marcado { marcados.remove(it.clave) } else { marcados.insert(it.clave) }
        } label: {
            HStack {
                Text(it.nombre).foregroundStyle(ya ? .secondary : .primary)
                Spacer()
                if ya { Text("Ya lo tienes").font(.caption).foregroundStyle(.secondary) }
                Image(systemName: ya || marcado ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(ya ? Color.secondary : (marcado ? Color.accentColor : Color.secondary))
                    .font(.title3)
            }
        }
        .disabled(ya)
    }
}

/// Crear un procedimiento propio: la especialidad es obligatoria.
struct CrearProcedimientoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PreciosStore.self) private var store
    @State var nombre: String
    let doctor: UUID
    let clinica: UUID
    var alCrear: () -> Void
    @State private var especialidad: String?
    @State private var guardando = false
    @State private var aviso: String?

    private var limpio: String { nombre.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                Section("Nombre") { TextField("Nombre del procedimiento", text: $nombre) }
                Section {
                    Picker("Especialidad", selection: $especialidad) {
                        Text("Elige una").tag(String?.none)
                        ForEach(CatalogoProcedimientos.especialidades, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                } footer: {
                    if let aviso { Text(aviso).foregroundStyle(.red) }
                }
                Section {
                    Button {
                        guard let especialidad else { return }
                        guardando = true
                        Task {
                            if await store.agregarPropio(nombre: limpio, especialidad: especialidad, doctor: doctor, clinica: clinica) {
                                alCrear(); dismiss()
                            } else {
                                aviso = store.error; store.error = nil
                            }
                            guardando = false
                        }
                    } label: {
                        Group { if guardando { ProgressView() } else { Text("Crear procedimiento") } }
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 34)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(especialidad == nil || limpio.count < 3 || guardando)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .navigationTitle("Nuevo procedimiento")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
            }
        }
    }
}
