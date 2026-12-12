import SwiftUI

/// Teléfonos con código de país. Se guardan como "+52 (477) 260 83 12".
/// Los números viejos sin código se toman como de México.
struct Lada: Identifiable, Hashable {
    let id: String          // código ISO del país, en minúsculas
    let codigo: String      // "52", sin el +

    var prefijo: String { "+" + codigo }
    var bandera: String {
        String(String.UnicodeScalarView(id.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }))
    }
    var nombre: String { Locale(identifier: "es_MX").localizedString(forRegionCode: id.uppercased()) ?? id.uppercased() }

    /// Cómo se agrupa el número nacional. Los países sin formato conocido usan grupos de 3–4.
    var grupos: [Int]? { Lada.formatos[id] }
    /// Dígitos máximos del número nacional (E.164 permite 15 en total).
    var maximo: Int { grupos?.reduce(0, +) ?? (15 - codigo.count) }
    /// Mínimo para considerarlo completo.
    var minimo: Int { grupos?.reduce(0, +) ?? 6 }

    static let mexico = Lada(id: "mx", codigo: "52")

    private static let formatos: [String: [Int]] = [
        "mx": [3, 3, 2, 2], "us": [3, 3, 4], "ca": [3, 3, 4], "gt": [4, 4], "co": [3, 3, 4],
        "ar": [2, 4, 4], "es": [3, 3, 3], "cl": [1, 4, 4], "pe": [3, 3, 3],
    ]

    /// Los que más se usan: aparecen primero.
    static let frecuentes = ["mx", "us", "ca", "gt", "co", "ar", "es", "cl", "pe"].compactMap { iso in todas.first { $0.id == iso } }

    /// Todos los países con su código de llamada (ITU-T E.164).
    static let todas: [Lada] = Lada.datos.split(separator: " ").map { par in
        let p = par.split(separator: ":")
        return Lada(id: String(p[0]), codigo: String(p[1]))
    }

    /// Cuando un código lo comparten varios países, el que se elige al escribirlo.
    private static let principal = ["1": "us", "7": "ru", "44": "gb", "39": "it", "47": "no", "61": "au",
                                    "212": "ma", "262": "re", "290": "sh", "358": "fi", "590": "gp", "599": "cw"]

    /// Los códigos de país no son prefijo unos de otros: el primero que coincide es el correcto.
    static func detectar(_ digitos: String) -> (Lada, resto: String)? {
        for n in 1...3 where digitos.count >= n {
            let c = String(digitos.prefix(n))
            let coinciden = todas.filter { $0.codigo == c }
            guard !coinciden.isEmpty else { continue }
            let l = coinciden.first { $0.id == principal[c] } ?? coinciden[0]
            return (l, String(digitos.dropFirst(n)))
        }
        return nil
    }

    private static let datos = """
    mx:52 us:1 ca:1 gt:502 co:57 ar:54 es:34 cl:56 pe:51 \
    af:93 al:355 de:49 ad:376 ao:244 ai:1 ag:1 sa:966 dz:213 am:374 aw:297 au:61 at:43 az:994 bs:1 bd:880 bb:1 bh:973 \
    be:32 bz:501 bj:229 bm:1 by:375 bo:591 ba:387 bw:267 br:55 bn:673 bg:359 bf:226 bi:257 bt:975 cv:238 kh:855 \
    cm:237 qa:974 td:235 cn:86 cy:357 va:39 km:269 cg:242 cd:243 kp:850 kr:82 ci:225 cr:506 hr:385 cu:53 cw:599 \
    dk:45 dm:1 ec:593 eg:20 sv:503 ae:971 er:291 sk:421 si:386 ee:372 sz:268 et:251 ph:63 fi:358 fj:679 fr:33 \
    ga:241 gm:220 ge:995 gh:233 gi:350 gd:1 gr:30 gl:299 gp:590 gu:1 gg:44 gn:224 gq:240 gw:245 gy:592 gf:594 \
    ht:509 hn:504 hk:852 hu:36 in:91 id:62 iq:964 ir:98 ie:353 im:44 is:354 ky:1 ck:682 fo:298 fk:500 mp:1 mh:692 \
    sb:677 tc:1 vg:1 vi:1 il:972 it:39 jm:1 jp:81 je:44 jo:962 kz:7 ke:254 kg:996 ki:686 xk:383 kw:965 la:856 \
    ls:266 lv:371 lb:961 lr:231 ly:218 li:423 lt:370 lu:352 mo:853 mk:389 mg:261 my:60 mw:265 mv:960 ml:223 \
    mt:356 ma:212 mq:596 mu:230 mr:222 yt:262 fm:691 md:373 mc:377 mn:976 me:382 ms:1 mz:258 mm:95 na:264 \
    nr:674 np:977 ni:505 ne:227 ng:234 nu:683 no:47 nc:687 nz:64 om:968 nl:31 pk:92 pw:680 ps:970 pa:507 pg:675 \
    py:595 pf:689 pl:48 pt:351 pr:1 gb:44 cf:236 cz:420 do:1 re:262 rw:250 ro:40 ru:7 ws:685 as:1 bl:590 kn:1 \
    sm:378 mf:590 sx:1 pm:508 vc:1 sh:290 lc:1 st:239 sn:221 rs:381 sc:248 sl:232 sg:65 sy:963 so:252 lk:94 \
    za:27 sd:249 ss:211 se:46 ch:41 sr:597 th:66 tw:886 tz:255 tj:992 tl:670 tg:228 to:676 tt:1 tn:216 tm:993 \
    tr:90 tv:688 ua:380 ug:256 uy:598 uz:998 vu:678 ve:58 vn:84 wf:681 ye:967 dj:253 zm:260 zw:263 bq:599
    """
}

enum Telefono {
    /// Separa un teléfono guardado en país y dígitos nacionales.
    static func partir(_ guardado: String?) -> (lada: Lada, nacional: String) {
        let texto = (guardado ?? "").trimmingCharacters(in: .whitespaces)
        let digitos = texto.filter(\.isNumber)
        if texto.hasPrefix("+"), let (l, resto) = Lada.detectar(digitos) { return (l, resto) }
        if digitos.count == 12 && digitos.hasPrefix("52") { return (.mexico, String(digitos.dropFirst(2))) }
        return (.mexico, digitos)
    }

    /// (477) 260 83 12 para México; (212) 555-1234 para EE. UU./Canadá; grupos de 3–4 para el resto.
    static func formatear(_ nacional: String, lada: Lada) -> String {
        let d = String(nacional.filter(\.isNumber).prefix(lada.maximo))
        let grupos = lada.grupos ?? gruposGenericos(d.count)
        var partes: [String] = []
        var i = d.startIndex
        for n in grupos where i < d.endIndex {
            let fin = d.index(i, offsetBy: n, limitedBy: d.endIndex) ?? d.endIndex
            partes.append(String(d[i..<fin]))
            i = fin
        }
        if ["mx", "us", "ca"].contains(lada.id), partes.count > 1 {
            let resto = partes.dropFirst().joined(separator: lada.id == "mx" ? " " : "-")
            return "(\(partes[0])) \(resto)"
        }
        return partes.joined(separator: " ")
    }

    /// 8 → 4 4; 9 → 3 3 3; 10 → 3 3 4; 11 → 3 4 4 …
    private static func gruposGenericos(_ n: Int) -> [Int] {
        if n <= 4 { return [n] }
        if n == 8 { return [4, 4] }
        var g: [Int] = []
        var resto = n
        while resto > 4 { g.append(3); resto -= 3 }
        if resto == 1 { g[g.count - 1] = 4 }
        else if resto == 2 && g.count >= 2 { g.removeLast(2); g += [4, 4] }
        else if resto > 0 { g.append(resto) }
        return g
    }

    /// Lo que se guarda en la base, o nil si está vacío.
    static func componer(_ nacional: String, lada: Lada) -> String? {
        let f = formatear(nacional, lada: lada)
        return f.isEmpty ? nil : "\(lada.prefijo) \(f)"
    }

    /// Para mostrar: números viejos sin código se muestran con el formato nuevo.
    static func mostrar(_ guardado: String?) -> String? {
        guard let g = guardado, !g.filter(\.isNumber).isEmpty else { return nil }
        let (l, n) = partir(g)
        return componer(n, lada: l)
    }

    /// Solo dígitos con código de país, para WhatsApp y llamadas (524772608312).
    static func internacional(_ guardado: String?) -> String? {
        guard let g = guardado else { return nil }
        let (l, n) = partir(g)
        guard !n.isEmpty else { return nil }
        return l.codigo + n
    }

    static func completo(_ guardado: String?) -> Bool {
        let (l, n) = partir(guardado)
        return n.count >= l.minimo && n.count <= l.maximo
    }
}

/// Campo de teléfono con selector de país (México por defecto) y formato al escribir.
/// Si se escribe o pega un número que empieza con +, el país se detecta solo.
struct CampoTelefono: View {
    let titulo: String
    @Binding var valor: String?
    @State private var lada: Lada = .mexico
    @State private var nacional = ""
    @State private var eligiendo = false

    init(_ titulo: String, valor: Binding<String?>) {
        self.titulo = titulo
        _valor = valor
        let (l, n) = Telefono.partir(valor.wrappedValue)
        _lada = State(initialValue: l)
        _nacional = State(initialValue: Telefono.formatear(n, lada: l))
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { eligiendo = true } label: {
                Text("\(lada.bandera) \(lada.prefijo)")
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.quaternary, in: .rect(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("País: \(lada.nombre), \(lada.prefijo)")
            TextField(titulo, text: $nacional, prompt: Text(lada.id == "mx" ? "(477) 123 45 67" : titulo))
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
        }
        .onChange(of: nacional) { _, nuevo in actualizar(nuevo) }
        .onChange(of: lada) { _, _ in actualizar(nacional) }
        .sheet(isPresented: $eligiendo) { SelectorLada(seleccion: $lada) }
    }

    private func actualizar(_ texto: String) {
        var texto = texto
        if texto.trimmingCharacters(in: .whitespaces).hasPrefix("+") {
            // Escribieron o pegaron el código de país: lo detectamos y dejamos solo el número.
            guard let (l, resto) = Lada.detectar(texto.filter(\.isNumber)) else { return }
            if l.codigo != lada.codigo { lada = l }
            texto = resto
        }
        let f = Telefono.formatear(texto, lada: lada)
        if f != nacional { nacional = f }
        valor = Telefono.componer(f, lada: lada)
    }
}

/// Lista de países con buscador (por nombre o por código).
struct SelectorLada: View {
    @Binding var seleccion: Lada
    @Environment(\.dismiss) private var dismiss
    @State private var busqueda = ""

    private var todas: [Lada] {
        Lada.todas.sorted { $0.nombre.localizedCompare($1.nombre) == .orderedAscending }
    }
    private var resultado: [Lada] {
        let q = busqueda.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        guard !q.isEmpty else { return todas }
        let digitos = q.filter(\.isNumber)
        return todas.filter {
            $0.nombre.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).contains(q)
            || (!digitos.isEmpty && $0.codigo.hasPrefix(digitos))
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if busqueda.isEmpty {
                    Section("Frecuentes") { ForEach(Lada.frecuentes) { fila($0) } }
                    Section("Todos") { ForEach(todas) { fila($0) } }
                } else {
                    ForEach(resultado) { fila($0) }
                }
            }
            .searchable(text: $busqueda, placement: .navigationBarDrawer(displayMode: .always), prompt: "País o código")
            .navigationTitle("País")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar", systemImage: "xmark") { dismiss() } }
            }
            .overlay { if resultado.isEmpty { ContentUnavailableView.search(text: busqueda) } }
        }
    }

    private func fila(_ l: Lada) -> some View {
        Button {
            seleccion = l
            dismiss()
        } label: {
            HStack {
                Text(l.bandera)
                Text(l.nombre).foregroundStyle(.primary)
                Spacer()
                Text(l.prefijo).foregroundStyle(.secondary).monospacedDigit()
                if l == seleccion { Image(systemName: "checkmark").foregroundStyle(.tint) }
            }
        }
    }
}
