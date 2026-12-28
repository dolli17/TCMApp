import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Was die Widgets vorlesen (die Bilder macht WidgetBilderTests).
final class WidgetBildschirmTests: BildschirmTestfall {
    /// Termine frisch, Plan eine Stunde alt: Oben steht die Uhrzeit des Plans.
    func testAlterPlanNenntSeinenStand() async {
        let jetzt = Zeit.datum("2026-09-28T12:00:00Z")!
        let spaeter = jetzt.addingTimeInterval(3600)
        let s = WidgetSchnappschuss.beispiel(jetzt: jetzt)
        let gemischt = WidgetSchnappschuss(stand: spaeter, termine: s.termine, plan: nil, veranstaltungen: s.veranstaltungen).ueber(s)
        await pruefe("widget-alter-plan", erwartet: ["Stand 14:00"]) {
            PlaetzeWidgetAnsicht(zustand: .daten(gemischt), jetzt: spaeter, familie: .systemMedium)
                .frame(width: 364, height: 170)
                .environment(\.widgetVorschau, true)
        }
    }
}
