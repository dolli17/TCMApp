import Foundation
@testable import TCMuckensturm

/// Die Zeit eines Vorgangs von Hand: Nichts geschieht, bis der Test die Uhr vorstellt.
@MainActor
final class Stelluhr {
    private(set) var jetzt = ContinuousClock.now
    /// "Bewegung reduzieren"
    var ruhig = false
    private var wartende: [(bis: ContinuousClock.Instant, weiter: UnsafeContinuation<Void, Never>)] = []

    var uhr: Vorgang.Uhr {
        Vorgang.Uhr(
            jetzt: { MainActor.assumeIsolated { self.jetzt } },
            warte: { dauer in await self.warte(dauer) },
            ruhig: { self.ruhig }
        )
    }

    func vor(_ ms: Int) async {
        await zurRuhe()
        jetzt += .milliseconds(ms)
        let faellig = wartende.filter { $0.bis <= jetzt }
        wartende.removeAll { $0.bis <= jetzt }
        faellig.forEach { $0.weiter.resume() }
        await zurRuhe()
    }

    /// Wartet, bis jemand genau so lange warten will, etwa den roten Kreis: Dann ist die Antwort verarbeitet.
    /// Gibt nach einer Weile auf, damit der Test sagt, was fehlt.
    func bis(_ ms: Int) async {
        let ende = ContinuousClock.now + .seconds(10)
        while !wartende.contains(where: { $0.bis == jetzt + .milliseconds(ms) }), ContinuousClock.now < ende {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Laesst das ablaufen. Nur vorzustellen genuegt auf der Seite nicht: Kommt die Antwort danach, stuende ihr
    /// Ergebnis bei stehender Uhr nie da.
    func ablauf(_ ms: Int) async {
        await bis(ms)
        await vor(ms)
    }

    private func warte(_ dauer: Duration) async {
        let bis = jetzt + dauer
        await withUnsafeContinuation { wartende.append((bis, $0)) }
    }

    /// Angestossene Aufgaben bis zu ihrem naechsten Warten laufen lassen.
    private func zurRuhe() async {
        for _ in 0..<50 { await Task.yield() }
    }
}
