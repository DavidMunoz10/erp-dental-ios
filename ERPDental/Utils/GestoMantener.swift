import SwiftUI
import UIKit

/// "Mantener presionado y arrastrar" con UIKit, para que conviva con el scroll
/// (los gestos de arrastre de SwiftUI bloquean el desplazamiento dentro de un ScrollView).
struct GestoMantener: UIGestureRecognizerRepresentable {
    enum Fase { case empezo, cambio, termino, cancelado }
    var duracion: Double = 0.3
    /// true para medir en pantalla (útil cuando la vista se mueve mientras se arrastra).
    var global = false
    /// fase, punto inicial, punto actual (en coordenadas de la vista que tiene el gesto)
    var accion: (Fase, CGPoint, CGPoint) -> Void

    final class Coordinador { var inicio: CGPoint = .zero }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinador { Coordinador() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = duracion
        g.allowableMovement = 10
        return g
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let p = global ? context.converter.location(in: .global) : context.converter.localLocation
        switch recognizer.state {
        case .began:
            context.coordinator.inicio = p
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            accion(.empezo, p, p)
        case .changed:
            accion(.cambio, context.coordinator.inicio, p)
        case .ended:
            accion(.termino, context.coordinator.inicio, p)
        case .cancelled, .failed:
            accion(.cancelado, context.coordinator.inicio, p)
        default:
            break
        }
    }
}
