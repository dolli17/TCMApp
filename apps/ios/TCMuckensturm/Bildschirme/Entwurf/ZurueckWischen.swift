import SwiftUI
import UIKit

/**
 * Wischen vom linken Rand blaettert zurueck - ueberall, wo es einen
 * Zurueckknopf gibt. Die App ersetzt den Standardknopf durch einen eigenen
 * runden (`navigationBarBackButtonHidden`, ausgeblendete Leiste); UIKit
 * schaltet das Wischen dann ab. Hier wird es fuer jeden NavigationStack
 * wieder eingeschaltet, sobald es eine Seite zurueck gibt.
 *
 * Seiten mit ungesicherten Aenderungen sperren es (`zurueckWischenSperren`),
 * damit die Rueckfrage "Änderungen verwerfen?" nicht umgangen wird.
 */
@MainActor enum ZurueckWischen {
    /// Anzahl der sichtbaren Seiten, die das Wischen gerade sperren.
    static var sperren = 0
}

extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ erkenner: UIGestureRecognizer) -> Bool {
        guard erkenner === interactivePopGestureRecognizer else { return true }
        return viewControllers.count > 1 && ZurueckWischen.sperren == 0
    }
}

extension View {
    /// Sperrt das Wischen zurueck, solange `an` gilt und die Seite sichtbar ist.
    func zurueckWischenSperren(_ an: Bool) -> some View {
        modifier(WischSperre(an: an))
    }

    /**
     * Fuer Schritte ohne NavigationStack (Onboarding): Wischen vom linken Rand
     * nach rechts ruft dieselbe Aktion wie der runde Zurueckknopf.
     */
    func randWischen(_ aktion: (() -> Void)?) -> some View {
        overlay(alignment: .leading) {
            if let aktion {
                Color.clear
                    .frame(width: 24)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 12).onEnded { w in
                            if w.translation.width > 80, abs(w.translation.height) < 80 { aktion() }
                        }
                    )
                    .accessibilityHidden(true)
            }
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
