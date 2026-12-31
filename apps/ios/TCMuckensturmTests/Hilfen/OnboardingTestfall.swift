import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Basis der Tests, die im Assistenten tippen und warten.
class OnboardingTestfall: BildschirmTestfall {
    override var tempo: Float { 100 }

    nonisolated static let html = "<html><body>Wartung</body></html>"
    nonisolated static let abgeschlossen = #""2026-12-28T10:00:00+00:00""#

    let a = Attrappe()
    private(set) lazy var s = a.sitzung()

    override func setUp() async throws {
        try await super.setUp()
        hoereMit()
        a.setze("onboarding_abschliessen", json: Self.abgeschlossen)
    }

    func frei(_ knopf: String) -> Bool {
        buehne.knoten().last { $0.label == knopf }.map { !$0.merkmale.contains(.notEnabled) } ?? false
    }

    @nonobjc func erreicht(_ was: String, line: UInt = #line, _ bedingung: () -> Bool) async {
        let da = await buehne.warte(bis: bedingung)
        XCTAssertTrue(da, "\(was): \(buehne.texte())", line: line)
    }

    /// Gleich nach einem Schrittwechsel liegen auf iOS 18 noch kurz die Felder des alten Schritts da.
    func trageEin(_ text: String, _ feld: String, line: UInt = #line) async {
        var da = false
        for _ in 1...20 where !da {
            da = await buehne.tippeText(text, feld: feld)
            if !da { await buehne.ruhe() }
        }
        XCTAssertTrue(da, feld, line: line)
    }

    /// Bis der Grund ganz dasteht und gelesen ist.
    func bisZumGrund(_ uhr: Stelluhr) async {
        await uhr.ablauf(220)
        await uhr.vor(320)
        await uhr.vor(400)
        await buehne.ruhe(0.5)
    }

    /// Mit der Weiche der App, um zu sehen, wohin es danach geht.
    func inDerApp() {
        a.setze("ich", json: Beispiel.objekt("ich") { $0["onboarding_offen"] = true })
        s.starten()
        buehne.zeige(StartAnsicht().environment(s))
    }
}
