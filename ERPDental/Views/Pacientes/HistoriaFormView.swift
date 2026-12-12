import SwiftUI

struct HistoriaFormView: View {
    @Environment(\.dismiss) private var dismiss
    let store: ExpedienteStore
    @State private var h: HistoriaClinica
    @State private var guardando = false

    init(store: ExpedienteStore) {
        self.store = store
        _h = State(initialValue: store.historia
                   ?? HistoriaClinica(pacienteId: store.paciente.id, clinicaId: store.paciente.clinicaId))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Motivo de la primera consulta") { campo("Motivo", \.motivoConsulta) }

                Section("Padecimientos") {
                    ForEach(Padecimiento.allCases) { p in
                        Toggle(p.nombre, isOn: Binding(
                            get: { h.padecimientos.contains(p.rawValue) },
                            set: { on in
                                h.padecimientos.removeAll { $0 == p.rawValue }
                                if on { h.padecimientos.append(p.rawValue) }
                            }))
                    }
                    campo("Otros padecimientos", \.otrosPadecimientos)
                }

                Section {
                    campo("Alergias (medicamentos, látex, anestesia…)", \.alergias).foregroundStyle(.red)
                    campo("Medicamentos actuales", \.medicamentos)
                    campo("Cirugías u hospitalizaciones", \.cirugiasHospitalizaciones)
                    campo("Antecedentes familiares", \.antecedentesHeredofamiliares)
                }

                Section("Hábitos y condiciones") {
                    si("Embarazada", \.embarazada)
                    si("Lactancia", \.lactancia)
                    si("Tabaquismo", \.tabaquismo)
                    si("Alcohol", \.alcoholismo)
                    si("Bruxismo", \.bruxismo)
                    campo("Otros hábitos", \.otrosHabitos)
                }

                Section("Observaciones") { campo("Observaciones", \.observaciones) }

                if store.historia != nil {
                    Section {} footer: { Text("Al guardar, la versión actual queda en el historial de cambios.") }
                }
            }
            .navigationTitle("Historia clínica")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar", systemImage: "checkmark") {
                        guardando = true
                        Task {
                            if await store.guardarHistoria(h) { dismiss() }
                            guardando = false
                        }
                    }
                    .disabled(guardando)
                }
            }
            .interactiveDismissDisabled(guardando)
        }
    }

    private func campo(_ titulo: String, _ k: WritableKeyPath<HistoriaClinica, String?>) -> some View {
        TextField(titulo, text: Binding(get: { h[keyPath: k] ?? "" }, set: { h[keyPath: k] = $0.isEmpty ? nil : $0 }),
                  axis: .vertical)
    }

    private func si(_ titulo: String, _ k: WritableKeyPath<HistoriaClinica, Bool?>) -> some View {
        Toggle(titulo, isOn: Binding(get: { h[keyPath: k] ?? false }, set: { h[keyPath: k] = $0 }))
    }
}
