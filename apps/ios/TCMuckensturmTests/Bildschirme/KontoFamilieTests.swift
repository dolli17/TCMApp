import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Konto „Familie“ statt Umschalter (Entscheidung 13.12.2026): Eva sieht Kai
 * und Lina unter „Familie“, Kais Seite laedt mit seinem Kopf; Paul zahlt nur
 * fuer Pia und sieht unter „Familie“ „Nur Abrechnung“, ihre Seite nur die
 * Abrechnung. Wie konto-familie-*.png in apps/android und familie.spec.ts im Web.
 */
final class KontoFamilieTests: BildschirmTestfall {
    private let kai = "00000000-0000-4000-a000-000000000008"

    @MainActor
    private func sitzung(_ a: Attrappe, _ beispiel: String) async throws -> Sitzung {
        a.setze("ich", json: try Beispiel.beispiel(beispiel))
        let s = a.sitzung()
        await s.ladeIch()
        return s
    }

    private func kopf(_ anfrage: Attrappe.Anfrage?) -> String? {
        anfrage?.kopf.first { $0.key.lowercased() == IchLogik.handelnKopfName }?.value
    }

    /// Das eigene Konto: „Familie“ mit Kai und Lina, ohne Kopf, mit „Abmelden“.
    func testEigenesKontoMitFamilie() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, "ich-eltern")
        await pruefe("konto-familie", erwartet: ["Familie", "Kai Elternteil", "Lina Elternteil"], danach: { b in
            await b.rolle()
            let fehlt = await b.warteAuf(["Abmelden"])
            XCTAssertEqual(fehlt, [])
        }) { KontoBildschirm().environment(KontoZustand()).environment(s) }
        XCTAssertTrue(a.aufrufe("mein_profil").allSatisfy { kopf($0) == nil }, "Das eigene Konto handelt ohne Kopf")
    }

    /// Kais Seite: „‹ Mein Konto“, kein „Abmelden“, kein „Familie“, keine Gruppe „App“, alles mit seinem Kopf.
    func testSeiteVonKai() async throws {
        let a = Attrappe()
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") { $0["vorname"] = "Kai"; $0["nachname"] = "Elternteil" })
        let s = try await sitzung(a, "ich-eltern")
        let e = try XCTUnwrap(FamilienLogik.eintraege(s.handeln.ich).first { $0.id == kai })
        await pruefe("konto-familie-kai", erwartet: ["‹ Mein Konto", "Kai Elternteil", "Meine Daten"], nicht: ["Familie", IdeenLogik.fehlerMelden], danach: { b in
            await b.rolle()
            XCTAssertFalse(b.texte().contains("Abmelden"), "Abmelden nur auf dem eigenen Konto")
        }) { KontoBildschirm(familie: e).environment(KontoZustand()).environment(s) }
        XCTAssertEqual(kopf(a.aufrufe("mein_profil").last), kai)
        XCTAssertEqual(kopf(a.aufrufe("meine_forderungen").last), kai)
    }

    /// Paul zahlt nur fuer Pia: unter „Familie“ mit „Nur Abrechnung“.
    func testZahlerSiehtNurAbrechnung() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, "ich-zahler")
        await pruefe("konto-familie-zahler", schemata: [.hell], erwartet: ["Familie", "Nur Abrechnung"]) {
            KontoBildschirm().environment(KontoZustand()).environment(s)
        }
    }

    /// Pias Seite: nur „Abrechnung von Pia“, ihre Forderungen mit ihrem Kopf, keine Daten.
    func testSeiteVonPia() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, "ich-zahler")
        let pia = try XCTUnwrap(FamilienLogik.eintraege(s.handeln.ich).first { $0.nurAbrechnung })
        await pruefe("konto-familie-pia", erwartet: ["‹ Mein Konto", "Abrechnung von \(pia.vorname)"], nicht: ["Meine Daten", "Abmelden"], danach: { _ in
            // Der Titel steht sofort da; erst die Forderungen laden.
            for _ in 0..<50 where a.aufrufe("meine_forderungen").isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
        }) {
            KontoBildschirm(familie: pia).environment(KontoZustand()).environment(s)
        }
        XCTAssertEqual(kopf(a.aufrufe("meine_forderungen").last), pia.id)
    }

    /// Eine Person, die nicht (mehr) unter „Familie“ steht: kein Aufruf, nie still das eigene Konto.
    func testFremdePersonLaedtNichts() async throws {
        let a = Attrappe()
        let s = try await sitzung(a, "ich-eltern")
        let fremd = FamilienEintrag(id: "00000000-0000-4000-a000-0000000000ff", vorname: "Fremd", name: "Fremd", nurAbrechnung: false)
        await pruefe("konto-familie-fremd", schemata: [.hell], erwartet: ["‹ Mein Konto"], nicht: ["Meine Daten", "Eva"]) {
            KontoBildschirm(familie: fremd).environment(KontoZustand()).environment(s)
        }
        XCTAssertTrue(a.aufrufe("mein_profil").isEmpty)
        XCTAssertTrue(a.aufrufe("meine_forderungen").isEmpty)
    }
}
