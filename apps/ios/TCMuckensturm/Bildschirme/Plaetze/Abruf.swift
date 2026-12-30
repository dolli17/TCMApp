/**
 * Eine Frage an den Server und ob ihre letzte Antwort noch gilt (Abruf.kt in apps/android)
 *
 * Die Antwort selbst haelt, wer fragt. Gleiche Fragen gehen nicht doppelt
 * hinaus, und eine aeltere Antwort, die spaeter kommt, ersetzt keine neuere.
 * Jede laeuft in `Sitzung.imKonto`: Ein Tageswechsel bricht nichts ab, mit dem
 * Konto endet alles.
 */

import Foundation

@MainActor
final class Abruf {
    private let sitzung: Sitzung
    private let uhr: () -> Date
    /// Holt die Antwort und sagt, wie sie zu uebernehmen ist.
    private let frage: () async throws -> () -> Void
    /// Nach jeder Antwort, auch einem Fehler.
    private let fertig: () -> Void
    /// Beim Abbau startet SwiftUI das Laden einer Seite noch einmal. Dann fragte sie schon fuer das naechste Konto.
    private let runde: Int

    /// Woran die letzte Frage scheiterte. Was aeltere Fragen ergeben, aendert daran nichts.
    private(set) var fehler: String?
    /// Die Nummer der Frage, deren Antwort gerade gehalten wird.
    private(set) var beantwortet = 0
    /// Die Nummer der letzten Frage.
    private(set) var gefragt = 0
    /// Antworten auf Fragen davor reichen nicht mehr.
    private var gueltigAb = 1
    private var gefragtUm: Date?
    private var unterwegs: Task<Void, Never>?

    init(
        _ sitzung: Sitzung, runde: Int, uhr: @escaping () -> Date, frage: @escaping () async throws -> () -> Void, fertig: @escaping () -> Void
    ) {
        (self.sitzung, self.runde, self.uhr, self.frage, self.fertig) = (sitzung, runde, uhr, frage, fertig)
    }

    /// Es gibt eine Antwort, vielleicht eine alte.
    var da: Bool { beantwortet > 0 }
    var gilt: Bool { beantwortet >= gueltigAb }
    var laeuft: Bool { unterwegs != nil }

    /// Seither kann sich etwas geaendert haben: Auch was gerade unterwegs ist, reicht nicht.
    func veraltet() { gueltigAb = gefragt + 1 }

    /// Gilt laengstens so viele Sekunden. Eine Antwort, die noch unterwegs ist, reicht.
    func altern(_ hoechstens: TimeInterval) {
        guard !laeuft, let gefragtUm else { return }
        if !(0...hoechstens).contains(uhr().timeIntervalSince(gefragtUm)) { veraltet() }
    }

    /// Ein Fehler von vorhin steht dem nicht im Weg.
    func neuerVersuch() { fehler = nil }

    /// Gilt und wurde zuletzt nicht frueher gefragt als `anderer`.
    func soFrischWie(_ anderer: Abruf) -> Bool {
        guard gilt, let gefragtUm else { return false }
        return anderer.gefragtUm.map { gefragtUm >= $0 } ?? true
    }

    /// Fragt, wenn nichts Gueltiges da oder unterwegs ist. nil: Es gibt nichts zu tun.
    @discardableResult
    func holen() -> Task<Void, Never>? {
        guard !gilt, !Task.isCancelled, runde == sitzung.kontoRunde else { return nil }
        if let unterwegs, gefragt >= gueltigAb { return unterwegs }
        gefragt += 1
        let nr = gefragt
        gefragtUm = uhr()
        let aufgabe = sitzung.imKonto { [self] in
            // Auch nach einem Abbruch: Sonst wartete jemand auf etwas, das nie mehr kommt.
            defer { if nr == gefragt { unterwegs = nil } }
            var grund: String?
            do {
                let uebernimm = try await frage()
                if Task.isCancelled { return }
                if nr > beantwortet {
                    beantwortet = nr
                    uebernimm()
                }
            } catch {
                grund = Meldung.aus(error).text
            }
            if Task.isCancelled { return }
            if nr == gefragt { fehler = grund }
            fertig()
        }
        unterwegs = aufgabe
        return aufgabe
    }

    func abwarten() async { await unterwegs?.value }
}
