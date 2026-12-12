import SwiftUI

/// Elegir cómo va a pagar el paciente. Se usa al aceptar el presupuesto y para ajustar el plan después.
struct PlanPagosView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AgendaStore.self) private var agenda
    let presupuesto: Presupuesto
    let titulo: String
    let boton: String
    var lineasIniciales: [PlanPagos.Linea] = []
    var alConfirmar: ([PlanPagos.Linea]) async -> Bool

    @State private var modalidad: PlanPagos.Modalidad = .parcialidades
    @State private var anticipoPorcentaje = 30
    @State private var pagos = 3
    @State private var frecuencia: PlanPagos.Frecuencia = .quincenal
    @State private var primerPago = Calendar.current.date(byAdding: .day, value: 15, to: Date())!
    @State private var lineas: [PlanPagos.Linea] = []
    @State private var editadoAMano = false
    @State private var guardando = false

    private var total: Decimal { presupuesto.total }
    private var suma: Decimal { lineas.reduce(0) { $0 + $1.monto } }
    private var diferencia: Decimal { total - suma }
    private var citasFuturas: [Cita] {
        agenda.citas(dePaciente: presupuesto.pacienteId)
            .filter { $0.inicio > Date() && $0.estado != .cancelada }
            .sorted { $0.inicio < $1.inicio }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Total del tratamiento") {
                        Text(Dinero.texto(total)).font(.title3.weight(.bold)).foregroundStyle(.primary)
                    }
                    Picker("Cómo va a pagar", selection: $modalidad) {
                        ForEach(PlanPagos.Modalidad.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                }

                switch modalidad {
                case .contado:
                    Section {
                        Text("Paga todo hoy. Si no lo paga hoy, aparece como atrasado desde mañana.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                case .parcialidades:
                    Section {
                        Stepper("Anticipo hoy: \(anticipoPorcentaje)% (\(Dinero.texto(anticipo)))", value: $anticipoPorcentaje, in: 0...90, step: 10)
                        Stepper("\(pagos) \(pagos == 1 ? "pago" : "pagos") de \(Dinero.texto(PlanPagos.dividir(total - anticipo, en: pagos).first ?? 0))",
                                value: $pagos, in: 1...24)
                        Picker("Frecuencia", selection: $frecuencia) {
                            ForEach(PlanPagos.Frecuencia.allCases) { Text($0.rawValue).tag($0) }
                        }
                        DatePicker("Primer pago", selection: $primerPago, in: Date()..., displayedComponents: .date)
                    }
                case .porCita:
                    Section {
                        if citasFuturas.isEmpty {
                            Text("No tiene citas próximas en la agenda. Agéndalas primero o elige \"En pagos\".")
                                .font(.subheadline).foregroundStyle(.orange)
                        } else {
                            Text("Se divide entre sus \(citasFuturas.count) próximas citas: \(Dinero.texto(PlanPagos.dividir(total, en: citasFuturas.count).first ?? 0)) en cada una.")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }

                if !lineas.isEmpty {
                    Section {
                        ForEach($lineas) { $l in
                            HStack {
                                DatePicker("", selection: $l.fecha, displayedComponents: .date).labelsHidden()
                                Spacer()
                                Text("$").foregroundStyle(.secondary)
                                TextField("0", value: $l.monto, format: .number.precision(.fractionLength(0...2)))
                                    .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 100)
                            }
                            .onChange(of: l) { editadoAMano = true }
                        }
                        .onDelete { lineas.remove(atOffsets: $0); editadoAMano = true }
                        Button("Agregar pago", systemImage: "plus") {
                            lineas.append(PlanPagos.Linea(fecha: frecuencia.sumar(1, a: lineas.last?.fecha ?? Date()), monto: max(diferencia, 0)))
                            editadoAMano = true
                        }
                    } header: {
                        Text("Fechas y montos")
                    } footer: {
                        if diferencia != 0 {
                            Text(diferencia > 0 ? "Faltan \(Dinero.texto(diferencia)) para completar el total." : "Te pasaste por \(Dinero.texto(-diferencia)).")
                                .foregroundStyle(.red)
                        } else {
                            Text("Puedes cambiar cualquier fecha o monto. Desliza para quitar un pago.")
                        }
                    }
                }
            }
            .navigationTitle(titulo)
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .keyboard) {
                    HStack { Spacer(); Button("Listo") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task {
                        guardando = true
                        if await alConfirmar(lineas) { dismiss() }
                        guardando = false
                    }
                } label: {
                    Group { if guardando { ProgressView() } else { Text(boton) } }
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .disabled(lineas.isEmpty || diferencia != 0 || guardando)
                .padding()
            }
            .onAppear {
                if lineasIniciales.isEmpty { recalcular() } else { lineas = lineasIniciales; editadoAMano = true; modalidad = lineasIniciales.count == 1 ? .contado : .parcialidades }
            }
            .onChange(of: modalidad) { recalcular() }
            .onChange(of: anticipoPorcentaje) { recalcular() }
            .onChange(of: pagos) { recalcular() }
            .onChange(of: frecuencia) { recalcular() }
            .onChange(of: primerPago) { recalcular() }
        }
    }

    private var anticipo: Decimal { (total * Decimal(anticipoPorcentaje) / 100).rounded() }

    private func recalcular() {
        lineas = switch modalidad {
        case .contado: [PlanPagos.Linea(fecha: Date(), monto: total)]
        case .parcialidades: PlanPagos.parcialidades(total: total, anticipo: anticipo, pagos: pagos, frecuencia: frecuencia, primerPago: primerPago)
        case .porCita: PlanPagos.porCita(total: total, citas: citasFuturas)
        }
        editadoAMano = false
    }
}

/// Lista de cuotas de un presupuesto con su estado.
struct FilaCuota: View {
    let estado: EstadoCuota
    var body: some View {
        HStack {
            Image(systemName: estado.pagada ? "checkmark.circle.fill" : estado.vencida ? "exclamationmark.circle.fill" : "circle")
                .foregroundStyle(estado.pagada ? .green : estado.vencida ? .red : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(estado.cuota.dia.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                Text(detalle).font(.caption).foregroundStyle(estado.vencida ? .red : .secondary)
            }
            Spacer()
            Text(Dinero.texto(estado.cuota.monto)).monospacedDigit()
                .foregroundStyle(estado.pagada ? .secondary : .primary)
                .strikethrough(estado.pagada)
        }
    }

    private var detalle: String {
        if estado.pagada { return "Pagado" }
        var t = estado.vencida ? "Atrasado \(estado.atraso) \(estado.atraso == 1 ? "día" : "días")" : estado.esHoy ? "Toca hoy" : estado.etiqueta
        if estado.parcial { t += " · faltan \(Dinero.texto(estado.pendiente))" }
        return t
    }
}

/// Abre WhatsApp con el recordatorio ya escrito y anota que se mandó.
struct BotonRecordar: View {
    @Environment(CobrosStore.self) private var cobros
    @Environment(SesionStore.self) private var sesion
    @Environment(\.openURL) private var openURL
    let cobro: CobrosStore.Cobro
    let paciente: Paciente
    var compacto = false
    @State private var sinTelefono = false

    var body: some View {
        Button {
            let texto = cobros.mensaje(cobro, paciente: paciente, clinica: sesion.clinica?.nombre ?? "Diseño Dental")
            guard let tel = paciente.telefono, let url = CuestionarioEnlace.whatsApp(telefono: tel, mensaje: texto) else {
                sinTelefono = true; return
            }
            openURL(url)
            Task { await cobros.registrarRecordatorio(cobro) }
        } label: {
            if compacto {
                Image(systemName: "message").font(.body).padding(9)
                    .background(Color.marino.opacity(0.08), in: .circle).foregroundStyle(Color.marino)
            } else {
                Label(cobro.estado.vencida ? "Recordar pago atrasado por WhatsApp" : "Recordar pago por WhatsApp", systemImage: "message.fill")
            }
        }
        .buttonStyle(.borderless)
        .alert("Sin teléfono", isPresented: $sinTelefono) { Button("OK", role: .cancel) {} } message: {
            Text("\(paciente.nombre) no tiene un celular registrado. Agrégalo en su ficha.")
        }
    }
}
