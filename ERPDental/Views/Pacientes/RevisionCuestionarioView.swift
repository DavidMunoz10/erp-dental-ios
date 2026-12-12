import SwiftUI
import UIKit

/// El doctor revisa lo que el paciente contestó en el link y lo pasa a la historia clínica.
struct RevisionCuestionarioView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AgendaStore.self) private var agenda
    @Environment(SesionStore.self) private var sesion
    let store: ExpedienteStore
    let cuestionario: Cuestionario

    @State private var actualizarFicha = true
    @State private var alerta: String
    @State private var guardando = false
    @State private var confirmarDescartar = false

    init(store: ExpedienteStore, cuestionario: Cuestionario, alertaActual: String?) {
        self.store = store
        self.cuestionario = cuestionario
        let actual = (alertaActual ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        _alerta = State(initialValue: actual.isEmpty ? (cuestionario.respuestas?.alertaSugerida ?? "") : actual)
    }

    private var r: RespuestasCuestionario { cuestionario.respuestas ?? RespuestasCuestionario() }
    private var paciente: Paciente { agenda.pacientes.first { $0.id == store.paciente.id } ?? store.paciente }
    private var revisado: Bool { cuestionario.revisadoEn != nil }

    var body: some View {
        List {
            Section {
                if let e = cuestionario.enviadoEn {
                    LabeledContent("Enviado", value: e.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                }
                if let f = r.firmante { LabeledContent("Firmó", value: f) }
                if let img = imagenFirma {
                    Image(uiImage: img).resizable().scaledToFit().frame(maxHeight: 90)
                        .frame(maxWidth: .infinity)
                }
                if let rev = cuestionario.revisadoEn {
                    LabeledContent("Revisado", value: rev.formatted(.dateTime.day().month(.abbreviated).year()))
                }
            }

            Section("Padecimientos") {
                let si = r.padecimientosSi
                if si.isEmpty { Text("Ninguno").foregroundStyle(.secondary) }
                ForEach(si) { p in
                    Text(p.nombre).foregroundStyle(p.esDeRiesgo ? .red : .primary)
                }
                if let o = r.otrosPadecimientos { Text(o) }
            }

            Section("Salud") {
                sino("Tratamiento o medicamentos", r.tratamientoMedico, detalle: r.tratamientoCual)
                sino("Alergias", r.alergias, detalle: r.alergiasCual, rojo: true)
                sino("Fuma", r.fuma)
                if r.sexo == .femenino {
                    sino("Embarazo", r.embarazada, rojo: true)
                    sino("Lactancia", r.lactancia)
                }
                if let e = r.estadoSalud { LabeledContent("Estado de salud", value: e.capitalized) }
                let fam = (r.familiares ?? []).compactMap { RespuestasCuestionario.nombresFamiliares[$0] }
                if !fam.isEmpty { LabeledContent("Familiares", value: fam.joined(separator: ", ")) }
                if let p = r.problemasDentales { LabeledContent("Tratamientos dentales previos") { Text(p) } }
            }

            if let m = r.motivoConsulta {
                Section("Motivo de consulta") { Text(m) }
            }

            Section {
                TextField("Sin alerta", text: $alerta, axis: .vertical).lineLimit(1...4)
                    .foregroundStyle(.red)
                    .disabled(revisado)
                if !revisado, let s = r.alertaSugerida, s != alerta {
                    Button("Usar sugerida: \(s)") { alerta = s }.font(.footnote)
                }
            } header: {
                Text("Alerta médica")
            } footer: {
                Text("Es lo único del expediente que ve recepción.")
            }

            Section {
                fila("Nombre completo", r.nombreCompleto)
                fila("Nacimiento", r.fechaNacimiento.flatMap(Paciente.formatoFecha.date(from:))?
                    .formatted(.dateTime.day().month(.wide).year()))
                fila("Sexo", r.sexo?.nombre)
                fila("Correo", r.correo)
                fila("Cómo nos conoció", r.comoNosConocio?.nombre)
                fila("Emergencia", [r.contactoEmergenciaNombre, r.contactoEmergenciaTelefono]
                    .compactMap { $0 }.joined(separator: " · "))
                if r.factura == true {
                    fila("RFC", r.rfc)
                    fila("Razón social", r.razonSocial)
                    fila("C.P. fiscal", r.codigoPostalFiscal)
                    fila("Régimen", RegimenFiscal.nombre(r.regimenFiscal))
                    fila("Correo factura", r.correoFactura)
                }
                if !revisado { Toggle("Actualizar la ficha con estos datos", isOn: $actualizarFicha) }
            } header: {
                Text("Datos personales")
            } footer: {
                if !revisado { Text("Solo se llenan o reemplazan los datos que el paciente contestó. El nombre no se cambia.") }
            }
        }
        .navigationTitle("Cuestionario")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !revisado && sesion.puedeEditarExpediente {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Descartar sin pasar a la historia", systemImage: "trash", role: .destructive) {
                            confirmarDescartar = true
                        }
                    } label: { Image(systemName: "ellipsis") }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !revisado && sesion.puedeEditarExpediente {
                Button {
                    Task { await aplicar() }
                } label: {
                    Group {
                        if guardando { ProgressView() } else { Text("Pasar a la historia clínica").fontWeight(.semibold) }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent)
                .disabled(guardando)
                .padding(.horizontal).padding(.bottom, 8)
            }
        }
        .confirmationDialog("¿Descartar este cuestionario?", isPresented: $confirmarDescartar, titleVisibility: .visible) {
            Button("Descartar", role: .destructive) {
                Task { if await store.marcarRevisado(cuestionario) { agenda.quitarPorRevisar(cuestionario); dismiss() } }
            }
        } message: {
            Text("Las respuestas se quedan guardadas, pero no se pasan a la historia clínica.")
        }
    }

    private var imagenFirma: UIImage? {
        guard let f = cuestionario.firma, let coma = f.firstIndex(of: ","),
              let datos = Data(base64Encoded: String(f[f.index(after: coma)...])) else { return nil }
        return UIImage(data: datos)
    }

    @ViewBuilder
    private func fila(_ t: String, _ v: String?) -> some View {
        if let v, !v.isEmpty { LabeledContent(t, value: v) }
    }

    @ViewBuilder
    private func sino(_ t: String, _ v: Bool?, detalle: String? = nil, rojo: Bool = false) -> some View {
        if let v {
            LabeledContent(t) {
                Text(v ? (detalle ?? "Sí") : "No").foregroundStyle(v && rojo ? .red : .secondary)
            }
        }
    }

    private func aplicar() async {
        guardando = true
        defer { guardando = false }
        let base = store.historia ?? HistoriaClinica(pacienteId: paciente.id, clinicaId: paciente.clinicaId)
        guard await store.guardarHistoria(r.aplicar(a: base)) else { return }

        var p = paciente
        let a = alerta.trimmingCharacters(in: .whitespacesAndNewlines)
        p.alertaMedica = a.isEmpty ? nil : a
        if p.avisoPrivacidadAceptadoEn == nil { p.avisoPrivacidadAceptadoEn = cuestionario.enviadoEn }
        if actualizarFicha {
            if let v = r.fechaNacimiento { p.fechaNacimiento = v }
            if let v = r.sexo { p.sexo = v }
            if let v = r.correo { p.correo = v }
            if let v = r.comoNosConocio { p.comoNosConocio = v }
            if let v = r.contactoEmergenciaNombre { p.contactoEmergenciaNombre = v }
            if let v = r.contactoEmergenciaTelefono { p.contactoEmergenciaTelefono = v }
            if r.factura == true {
                if let v = r.rfc?.uppercased() { p.rfc = v }
                if let v = r.razonSocial { p.razonSocial = v }
                if let v = r.codigoPostalFiscal { p.codigoPostalFiscal = v }
                if let v = r.regimenFiscal { p.regimenFiscal = v }
            }
        }
        guard await agenda.actualizarPaciente(p) else { store.error = agenda.error; return }
        if await store.marcarRevisado(cuestionario) { agenda.quitarPorRevisar(cuestionario); dismiss() }
    }
}
