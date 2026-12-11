import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Umschalter "Für wen?" oben im Tab Konto in beiden Zustaenden, das Blatt
 * mit "Nur Abrechnung" und die Startseite mit den Terminen der Kinder
 * (Entscheidungen von Lucas, 10.12.2026). Die Bilder gehen in den PR.
 */
final class UmschalterBildschirmTests: BildschirmTestfall {
    private let kai = "00000000-0000-4000-a000-000000000008"

    /// Eva (ich-eltern) mit Kai und Lina; optional schon fuer ein Kind gewaehlt.
    @MainActor
    private func sitzung(_ a: Attrappe, fuer: String? = nil) async throws -> Sitzung {
        a.setze("ich", json: try Beispiel.beispiel("ich-eltern"))
        // Die Attrappe kennt den Kopf nicht: das Profil passt zur gewaehlten Person.
        let vorname = fuer == nil ? "Eva" : "Kai"
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["vorname"] = vorname; $0["nachname"] = "Elternteil" })
        let s = a.sitzung()
        await s.ladeIch()
        if let fuer { s.handeln.waehlen(fuer) }
        return s
    }

    @MainActor
    private func konto(_ s: Sitzung) -> some View {
        KontoBildschirm().environment(KontoZustand()).environment(s)
    }

    func testKontoFuerMich() async throws {
        let a = Attrappe()
        let s = try await sitzung(a)
        await pruefe("umschalter-konto-ich", erwartet: ["Für wen? Ich (Eva)", "Meine Daten", "Abmelden"], nicht: ["Du handelst für"]) { konto(s) }
    }

    func testKontoFuerKai() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, fuer: kai)
        await pruefe("umschalter-konto-kai", erwartet: ["Für wen? Kai", "Du handelst für Kai", "Zurück zu mir", "Meine Daten"]) { konto(s) }
        // Die Abrechnung und das Profil laufen mit Kais Kopf.
        let koepfe = a.aufrufe("mein_profil").map { $0.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value }
        XCTAssertEqual(koepfe.last, kai, "Koepfe: \(koepfe)")
    }

    @MainActor
    func testBlattMitNurAbrechnung() async throws {
        let zahler = IchLogik.ichLesen(Leser.parse(try Beispiel.beispiel("ich-zahler")))
        let e = UmschalterLogik.eintraege(zahler)
        await pruefe("umschalter-blatt", erwartet: [UmschalterLogik.titel, UmschalterLogik.nurAbrechnung.uppercased(), "Pia"]) {
            UmschalterListe(eintraege: e, gewaehlt: e.first?.id) { _ in }
        }
    }

    /**
     * Die Startseite nennt die Termine der Kinder mit Namen; nur die eigenen Getraenke und Nachrichten.
     * Kai und Lina sind in der Attrappe ueberall gemeinsam angemeldet: seit Teil 23 (Z-k) steht auch
     * jede Veranstaltung einmal da, mit beiden Namen und dem Stand je Kind (Z-l).
     */
    func testStartseiteMitKindern() async throws {
        let a = Attrappe()
        let s = try await sitzung(a)
        await pruefe(
            "umschalter-start-kinder",
            erwartet: ["Hallo, Eva", "Für Kai, Lina: Morgen", "Für Kai, Lina: ", "Für Kai (Warteliste), Lina (Warteliste): "],
            nicht: ["Für Lina", "Für Kai: "]
        ) {
            HomeBildschirm().environment(s)
        }
    }
}
