import SwiftUI

/// Login minimalista: usuario + PIN de 4 dígitos (entra solo al teclear el cuarto).
struct LoginView: View {
    @Environment(SesionStore.self) private var sesion
    @State private var usuario = ""
    @State private var pin = ""
    @State private var enviando = false
    @State private var sacudir = 0
    @FocusState private var foco: Campo?
    enum Campo { case usuario, pin }

    var body: some View {
        VStack(spacing: 48) {
            Spacer()
            VStack(spacing: 6) {
                Text("Diseño Dental")
                    .font(.system(size: 30, weight: .light))
                    .tracking(1)
                Text("Inicia sesión").font(.subheadline).foregroundStyle(.secondary)
            }

            VStack(spacing: 36) {
                CampoLinea(titulo: "Usuario") {
                    TextField("", text: $usuario, prompt: Text("usuario"))
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($foco, equals: .usuario)
                        .submitLabel(.next)
                        .onSubmit { foco = .pin }
                }

                VStack(spacing: 14) {
                    Text("PIN").font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    PuntosPin(pin: pin, foco: foco == .pin)
                        .modifier(Sacudida(veces: CGFloat(sacudir)))
                        .contentShape(Rectangle())
                        .onTapGesture { foco = .pin }
                        .overlay {
                            // Campo invisible que recibe el teclado numérico
                            TextField("", text: $pin)
                                .keyboardType(.numberPad)
                                .textContentType(.oneTimeCode)
                                .focused($foco, equals: .pin)
                                .opacity(0.02)
                                .onChange(of: pin) { _, v in
                                    let limpio = String(v.filter(\.isNumber).prefix(4))
                                    if limpio != v { pin = limpio }
                                    if limpio.count == 4 { entrar() }
                                }
                        }
                }

                Group {
                    if enviando {
                        ProgressView()
                    } else if let e = sesion.error {
                        Text(e).font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text(" ").font(.footnote)
                    }
                }
                .frame(height: 20)
            }
            .frame(maxWidth: 320)

            Spacer()
            Spacer()
        }
        .padding(.horizontal, 32)
        .onAppear { foco = .usuario }
    }

    private func entrar() {
        guard !usuario.isEmpty, SesionStore.pinValido(pin), !enviando else { return }
        enviando = true
        Task {
            await sesion.entrar(usuario: usuario, pin: pin)
            enviando = false
            if sesion.error != nil {
                withAnimation(.default) { sacudir += 1 }
                pin = ""
            }
        }
    }
}

/// Cuatro puntos que se rellenan al teclear el PIN.
struct PuntosPin: View {
    let pin: String
    var foco: Bool = false
    var body: some View {
        HStack(spacing: 22) {
            ForEach(0..<4, id: \.self) { i in
                Circle()
                    .strokeBorder(Color.primary.opacity(i < pin.count ? 0 : (foco ? 0.5 : 0.25)), lineWidth: 1)
                    .background(Circle().fill(Color.primary.opacity(i < pin.count ? 1 : 0)))
                    .frame(width: 14, height: 14)
                    .animation(.snappy(duration: 0.15), value: pin.count)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }
}

/// Campo con título pequeño y una sola línea inferior.
struct CampoLinea<Contenido: View>: View {
    let titulo: String
    @ViewBuilder var contenido: Contenido
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            contenido.font(.body)
            Rectangle().fill(Color.primary.opacity(0.15)).frame(height: 1)
        }
    }
}

struct Sacudida: GeometryEffect {
    var veces: CGFloat
    var animatableData: CGFloat {
        get { veces }
        set { veces = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 8 * sin(veces * .pi * 4), y: 0))
    }
}

/// Primera vez que se abre la app: se crea el administrador.
struct ConfiguracionInicialView: View {
    @Environment(SesionStore.self) private var sesion
    @State private var nombre = ""
    @State private var usuario = ""
    @State private var pin = ""
    @State private var pin2 = ""
    @State private var enviando = false

    private var valido: Bool {
        !nombre.trimmingCharacters(in: .whitespaces).isEmpty
        && usuario.range(of: "^[a-z0-9._-]{3,30}$", options: .regularExpression) != nil
        && SesionStore.pinValido(pin) && pin == pin2
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Bienvenido").font(.system(size: 30, weight: .light))
                    Text("Crea la cuenta del administrador. Con ella darás de alta a los doctores y al resto del equipo.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                CampoLinea(titulo: "Nombre") { TextField("", text: $nombre, prompt: Text("Nombre completo")) }
                CampoLinea(titulo: "Usuario") {
                    TextField("", text: $usuario, prompt: Text("ej. daniel"))
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: usuario) { _, v in usuario = v.lowercased() }
                }
                CampoLinea(titulo: "PIN de 4 dígitos") {
                    SecureField("", text: $pin, prompt: Text("••••")).keyboardType(.numberPad)
                        .onChange(of: pin) { _, v in pin = String(v.filter(\.isNumber).prefix(4)) }
                }
                CampoLinea(titulo: "Repite el PIN") {
                    SecureField("", text: $pin2, prompt: Text("••••")).keyboardType(.numberPad)
                        .onChange(of: pin2) { _, v in pin2 = String(v.filter(\.isNumber).prefix(4)) }
                }
                if pin2.count == 4 && pin != pin2 {
                    Text("Los PIN no coinciden.").font(.footnote).foregroundStyle(.secondary)
                }
                if let e = sesion.error { Text(e).font(.footnote).foregroundStyle(.red) }

                Button {
                    enviando = true
                    Task {
                        await sesion.configurarInicial(nombre: nombre, usuario: usuario, pin: pin)
                        enviando = false
                    }
                } label: {
                    Group { if enviando { ProgressView() } else { Text("Crear y entrar") } }
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.glassProminent)
                .disabled(!valido || enviando)
            }
            .frame(maxWidth: 420)
            .padding(32)
            .frame(maxWidth: .infinity)
        }
    }
}
