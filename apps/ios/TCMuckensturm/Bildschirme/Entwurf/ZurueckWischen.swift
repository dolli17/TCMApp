import SwiftUI
import UIKit

/**
 * Wischen vom linken Rand blaettert zurueck - ueberall, wo es einen
 * Zurueckknopf gibt. Die App ersetzt den Standardknopf durch einen eigenen
 * runden (`navigationBarBackButtonHidden`, ausgeblendete Leiste); UIKit
 * schaltet das Wischen dann ab. Jeder eigene NavigationStack schaltet es mit
 * `zurueckWischen()` an seinem Navigationscontroller wieder ein. Ansichten von
 * iOS (Kalender, Teilen …) bleiben unberuehrt.
 *
 * Seiten mit ungesicherten Aenderungen sperren es (`zurueckWischenSperren`),
 * damit die Rueckfrage "Änderungen verwerfen?" nicht umgangen wird.
 */
@MainActor enum ZurueckWischen {
    /// Anzahl der sichtbaren Seiten, die das Wischen gerade sperren.
    static var sperren = 0
    static let delegat = WischDelegat()

    static func einschalten(_ nav: UINavigationController) {
        nav.interactivePopGestureRecognizer?.isEnabled = true
        nav.interactivePopGestureRecognizer?.delegate = delegat
    }
}

/// Erlaubt die Geste, wenn es eine Seite zurueck gibt und nichts sperrt.
@MainActor final class WischDelegat: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ erkenner: UIGestureRecognizer) -> Bool {
        // Die Ansicht der Geste ist die des Navigationscontrollers; er ist ihr naechster Responder.
        guard let nav = erkenner.view?.next as? UINavigationController else { return false }
        return nav.viewControllers.count > 1 && ZurueckWischen.sperren == 0
    }
}

extension View {
    /// Auf den Inhalt eines eigenen NavigationStack: schaltet dort das Wischen zurueck ein.
    func zurueckWischen() -> some View {
        background(WischEinschalter().frame(width: 0, height: 0).accessibilityHidden(true))
    }

    /// Sperrt das Wischen zurueck, solange `an` gilt und die Seite sichtbar ist.
    func zurueckWischenSperren(_ an: Bool) -> some View {
        modifier(WischSperre(an: an))
    }

    /**
     * Fuer Schritte ohne NavigationStack (Onboarding): Wischen vom linken Rand
     * nach rechts ruft dieselbe Aktion wie der runde Zurueckknopf. Die Geste
     * laeuft neben denen des Inhalts, Tipps am Rand kommen weiter an.
     */
    func randWischen(_ aktion: (() -> Void)?) -> some View {
        simultaneousGesture(
            DragGesture(minimumDistance: 12).onEnded { w in
                guard let aktion, w.startLocation.x < 24 else { return }
                if w.translation.width > 80, abs(w.translation.height) < 80 { aktion() }
            },
            including: aktion == nil ? .subviews : .all
        )
    }
}

/// Unsichtbarer Controller im Stack: findet beim Erscheinen seinen Navigationscontroller.
private struct WischEinschalter: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Einschalter { Einschalter() }
    func updateUIViewController(_ controller: Einschalter, context: Context) {}

    final class Einschalter: UIViewController {
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            if let nav = navigationController { ZurueckWischen.einschalten(nav) }
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if let nav = navigationController { ZurueckWischen.einschalten(nav) }
        }
    }
}

private struct WischSperre: ViewModifier {
    let an: Bool
    @State private var aktiv = false

    func body(content: Content) -> some View {
        content
            .onAppear { setze(an) }
            .onChange(of: an) { _, neu in setze(neu) }
            .onDisappear { setze(false) }
    }

    private func setze(_ neu: Bool) {
        guard neu != aktiv else { return }
        ZurueckWischen.sperren += neu ? 1 : -1
        aktiv = neu
    }
}
