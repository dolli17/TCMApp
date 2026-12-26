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

    private func warte(_ dauer: Duration) async {
        let bis = jetzt + dauer
        await withUnsafeContinuation { wartende.append((bis, $0)) }
    }

    /// Angestossene Aufgaben bis zu ihrem naechsten Warten laufen lassen.
    private func zurRuhe() async {
        for _ in 0..<50 { await Task.yield() }
    }
}
