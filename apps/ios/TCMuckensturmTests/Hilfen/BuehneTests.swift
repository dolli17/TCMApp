import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Die Buehne selbst: Ein langsamer Rechner darf einen Test nicht rot machen.
final class BuehneTests: BildschirmTestfall {
    /// Der Hauptthread steht laenger als die Frist, wie auf der CI beim ersten Zeichnen.
    private func blockiere(_ sekunden: TimeInterval) {
        Thread.sleep(forTimeInterval: sekunden)
    }

    /// Was erst nach dem Haenger geschieht, sieht `warte` noch.
    func testWarteSiehtNachEinemHaengerNochHin() async {
        var da = false
        Task {
            blockiere(1)
            try? await Task.sleep(for: .milliseconds(200))
            da = true
        }
        let gesehen = await buehne.warte(hoechstens: 0.5) { da }
        XCTAssertTrue(gesehen)
    }

    /// Kommt danach nichts mehr, wird es trotzdem bald rot.
    func testWarteGibtNachEinemHaengerAuf() async {
        let beginn = Date()
        Task { blockiere(1) }
        let gesehen = await buehne.warte(hoechstens: 0.5) { false }
        XCTAssertFalse(gesehen)
        XCTAssertLessThan(Date().timeIntervalSince(beginn), 10)
    }

    // MARK: Ruhe

    private func dauer(_ sekunden: Double) async -> Double {
        let beginn = Date()
        await buehne.ruhe(sekunden)
        return Date().timeIntervalSince(beginn)
    }

    /// Ein Ladekreis dreht sich ewig: Auf ihn wartet niemand.
    func testRuheEndetWennNichtsMehrGeschieht() async {
        buehne.zeige(VStack { Text("Steht"); ProgressView() })
        await buehne.erwarte(["Steht"])
        await buehne.ruhe(5)
        let gewartet = await dauer(20)
        XCTAssertLessThan(gewartet, 5)
    }

    /// Eine Bewegung und eine Antwort, die noch kommt, laufen erst zu Ende - aber nie ueber die Frist hinaus.
    func testRuheWartetAufBewegungUndAntwort() async throws {
        buehne.zeige(Text("Steht"))
        await buehne.ruhe(5)
        let ansicht = try XCTUnwrap(buehne.fenster.rootViewController?.view)
        var fertig = false
        UIView.animate(withDuration: 1, animations: { ansicht.alpha = 0.5 }, completion: { _ in fertig = true })
        await buehne.ruhe(20)
        XCTAssertTrue(fertig, "Die Bewegung lief noch.")

        UIView.animate(withDuration: 20) { ansicht.alpha = 1 }
        let gewartet = await dauer(0.5)
        XCTAssertGreaterThanOrEqual(gewartet, 0.5)
        XCTAssertLessThan(gewartet, 10)
        ansicht.layer.removeAllAnimations()

        let a = Attrappe()
        a.setze("ich", .spaeter(Beispiel.text("ich")!, nach: 1))
        var da = false
        let daten = Startdaten(client: a.client())
        Task { _ = try? await daten.ich(); da = true }
        await buehne.warte { a.aufrufe("ich").count == 1 }
        await buehne.ruhe(20)
        XCTAssertTrue(da, "Die Antwort war noch unterwegs.")
    }
}
