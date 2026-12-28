import XCTest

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
}
