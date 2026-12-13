import XCTest
@testable import TCMuckensturm

/**
 * Die Leser der jsonb-Antworten gegen echte Antworten des lokalen Stacks
 * (packages/core/src/beispiele, wie readers.test.ts und LeserTest.kt in
 * apps/android) und gegen kaputte Eingaben: ein Leser wirft nie.
 */
final class LeserTests: XCTestCase {
    private func beispiel(_ name: String) throws -> JSONWert {
        Leser.parse(try Beispiel.beispiel(name))
    }

    /// Was ein Leser alles bekommen kann, wenn die Antwort nicht stimmt.
    private let kaputt: [JSONWert?] = [
        nil, .null, .zahl(3), .text("text"), .liste([.zahl(1)]),
        .objekt(["schritte": .text("kein Array"), "personen": .zahl(5), "mandat": .text("x"), "posten": .wahr(true)]),
        .liste([.objekt(["id": .zahl(1), "betrag_cent": .text("viel"), "posten": .text("nichts")])]),
    ]

    func testIch() throws {
        let eltern = IchLogik.ichLesen(try beispiel("ich-eltern"))
        XCTAssertTrue(eltern.zugang)
        XCTAssertEqual(eltern.person?.vorname, "Eva")
        XCTAssertEqual(eltern.personen.map(\.art), ["selbst", "vertretung", "vertretung"])
        XCTAssertTrue(IchLogik.zeigtUmschalter(eltern))

        let theke = IchLogik.ichLesen(try beispiel("ich-theke"))
        XCTAssertTrue(theke.theke)
        XCTAssertNil(theke.person)
        XCTAssertFalse(IchLogik.zeigtUmschalter(theke))

        let gesperrt = IchLogik.ichLesen(try beispiel("ich-gesperrt"))
        XCTAssertFalse(gesperrt.zugang)
        XCTAssertEqual(gesperrt.grund, "gesperrt")

        let vorstand = IchLogik.ichLesen(try beispiel("ich-vorstand"))
        XCTAssertTrue(vorstand.volleRechte)
        XCTAssertTrue(vorstand.platzRechte)

        let zahler = IchLogik.ichLesen(try beispiel("ich-zahler"))
        XCTAssertTrue(zahler.personen.contains { $0.art == "zahler" })
        // Fuer wen man nur zahlt, der steht nicht im Umschalter zum Handeln, aber in der Abrechnung.
        XCTAssertFalse(IchLogik.handelbarePersonen(zahler).contains { $0.art == "zahler" })
        XCTAssertTrue(IchLogik.abrechnungsPersonen(zahler).contains { $0.art == "zahler" })
    }

    func testOnboardingUndMandatVorschau() throws {
        for name in ["mein_onboarding", "mein_onboarding-offen", "mein_onboarding-eltern", "mein_onboarding-kind"] {
            let o = Onboarding.meinOnboardingLesen(try beispiel(name))
            XCTAssertFalse(o.personId.isEmpty, name)
            XCTAssertEqual(o.schritte.first?.schluessel, "passwort", name)
            XCTAssertTrue(o.schritte.allSatisfy { $0.titel != $0.schluessel }, name)
        }
        // Teil 24, Y-d: das Onboarding eines Kindes (Kai, ueber Eva) kennt keinen Schritt mandat.
        let kind = Onboarding.meinOnboardingLesen(try beispiel("mein_onboarding-kind"))
        XCTAssertEqual(kind.personId, "00000000-0000-4000-a000-000000000008")
        XCTAssertTrue(kind.minderjaehrig)
        XCTAssertEqual(
            kind.schritte.map(\.schluessel),
            ["passwort", "stammdaten", "rechtliches", "notfallkontakt", "einwilligungen", "tennis", "einstellungen"]
        )
        XCTAssertEqual(kind.personen.map(\.vorname), ["Eva", "Ida", "Kai", "Lina"])
        let v = Onboarding.mandatVorschauLesen(try beispiel("mandat_vorschau"))
        XCTAssertTrue(v.moeglich)
        XCTAssertEqual(v.inhaber, "Clara Cross")
        XCTAssertTrue(v.mandatstext?.hasPrefix("SEPA-Lastschriftmandat") == true)
    }

    func testMeinProfil() throws {
        let p = Profil.meinProfilLesen(try beispiel("mein_profil"))
        XCTAssertEqual(p.vorname, "Anna")
        XCTAssertEqual(p.nachname, "Aufschlag")
        XCTAssertEqual(p.geschlecht, "weiblich")
        XCTAssertEqual(p.plz, "77777")
        XCTAssertTrue(p.mitglied)
        XCTAssertEqual(p.mitgliedschaft?.beginn, "2015-04-01")
        XCTAssertEqual(Kuendigung.stand(p.mitgliedschaft, heute: "2026-12-10")?.stand, .laeuft)
        _ = Profil.meinProfilLesen(try beispiel("mein_profil-ohne"))
    }

    func testAbrechnung() throws {
        let m = Abrechnung.meinMandatLesen(try beispiel("mein_mandat"))
        XCTAssertEqual(m.mandat?.stand, "aktiv")
        XCTAssertEqual(m.mandat?.ibanEnde, "0007")
        XCTAssertEqual(m.zahltFuer.map(\.vorname), ["Kai", "Lina"])
        XCTAssertTrue(m.brauchtMandat)
        XCTAssertNil(Abrechnung.meinMandatLesen(try beispiel("mein_mandat-ohne")).mandat)

        let b = Abrechnung.meinBeitragLesen(try beispiel("mein_beitrag"))
        XCTAssertEqual(b.beitragsart?.name, "Erwachsener Paare")
        XCTAssertEqual(b.beitragsart?.betragCent, 15000)
        XCTAssertEqual(b.beitragsart?.anteilProzent, 100)
        XCTAssertEqual(b.partner, "Clara Cross")
        XCTAssertNil(Abrechnung.meinBeitragLesen(try beispiel("mein_beitrag-ohne")).beitragsart)

        let f = Abrechnung.meineForderungenLesen(try beispiel("meine_forderungen-bernd"))
        XCTAssertFalse(f.isEmpty)
        XCTAssertEqual(f.first?.betragCent, 350)
        XCTAssertEqual(f.first?.einzugstag, "2026-12-23")
        guard case let .stand(posten, _, _) = Abrechnung.abrechnungKurz(fehler: false, forderungen: f, getraenkeLaufendCents: 0) else {
            return XCTFail("Stand erwartet")
        }
        XCTAssertEqual(posten, f.filter { Abrechnung.istOffeneForderung($0.stand) }.count)
        let alle = Abrechnung.meineForderungenLesen(try beispiel("meine_forderungen"))
        XCTAssertEqual(Abrechnung.forderungenNachPerson(alle).reduce(0) { $0 + $1.forderungen.count }, alle.count)

        let l = Abrechnung.meineLastschriftenLesen(try beispiel("meine_lastschriften"))
        XCTAssertEqual(l.first?.betragCent, 2850)
        XCTAssertEqual(l.first?.posten.count, 2)
        XCTAssertFalse(Abrechnung.meineLastschriftenLesen(try beispiel("meine_lastschriften-eltern")).isEmpty)
    }

    /// N-c: mein_beitrag.zahler (Teil 21, S7), fuer sich, fuer ein Kind und ohne Zahler.
    func testBeitragMitZahler() throws {
        let selbst = Abrechnung.meinBeitragLesen(try beispiel("mein_beitrag")).zahler
        XCTAssertEqual(selbst, BeitragsZahler(
            personId: "00000000-0000-4000-a000-000000000004", vorname: "Anna", nachname: "Aufschlag", selbst: true, hatMandat: true
        ))
        let kind = Abrechnung.meinBeitragLesen(try beispiel("mein_beitrag-kind"))
        XCTAssertEqual(kind.personId, "00000000-0000-4000-a000-000000000008")
        XCTAssertEqual(kind.zahler?.vorname, "Eva")
        XCTAssertEqual(kind.zahler?.nachname, "Elternteil")
        XCTAssertEqual(kind.zahler?.personId, "00000000-0000-4000-a000-000000000007")
        XCTAssertEqual(kind.zahler?.selbst, false)
        XCTAssertEqual(kind.zahler?.hatMandat, true)
        XCTAssertEqual(kind.beitragsart?.name, "Kinder und Jugendliche")
        XCTAssertEqual(Abrechnung.meinBeitragLesen(try beispiel("mein_beitrag-ohne")).zahler?.selbst, true)
        // Ohne Zahler (etwa ein Kind ohne Zahler) und mit kaputtem Zahler: nil bzw. Vorgaben, nie ein Absturz.
        XCTAssertNil(Abrechnung.meinBeitragLesen(.objekt(["person_id": .text("x"), "zahler": .null])).zahler)
        XCTAssertNil(Abrechnung.meinBeitragLesen(.objekt(["zahler": .text("Eva")])).zahler)
        let halb = Abrechnung.meinBeitragLesen(.objekt(["zahler": .objekt(["vorname": .zahl(3), "hat_mandat": .text("ja")])])).zahler
        XCTAssertEqual(halb, BeitragsZahler(personId: "", vorname: "", nachname: "", selbst: false, hatMandat: false))
    }

    /// N-a: mein_profil.zugang_pausiert_am (Teil 21, S2).
    func testProfilZugangPausiert() throws {
        XCTAssertNil(Profil.meinProfilLesen(try beispiel("mein_profil")).zugangPausiertAm)
        XCTAssertNil(Profil.meinProfilLesen(try beispiel("mein_profil-ohne")).zugangPausiertAm)
        let pausiert = Beispiel.objekt("mein_profil") { $0["zugang_pausiert_am"] = "2026-12-10T09:00:00+00:00" }
        XCTAssertEqual(Profil.meinProfilLesen(Leser.parse(pausiert)).zugangPausiertAm, "2026-12-10T09:00:00+00:00")
        XCTAssertNil(Profil.meinProfilLesen(.objekt(["zugang_pausiert_am": .zahl(1)])).zugangPausiertAm, "Kaputt: nil")
    }

    func testKurzstand() {
        XCTAssertEqual(Abrechnung.abrechnungKurz(fehler: true, forderungen: [], getraenkeLaufendCents: 500), .fehler)
        XCTAssertEqual(Abrechnung.abrechnungKurz(fehler: false, forderungen: [], getraenkeLaufendCents: 500), .stand(posten: 1, summeCents: 500, zurueck: 0))
        XCTAssertNil(Abrechnung.ruecklastschriftText(0))
        XCTAssertTrue(Abrechnung.ruecklastschriftText(2)?.hasPrefix("2 Lastschriften kamen zurück") == true)
    }

    /// meine_benachrichtigungen und buchungsregeln sind Listen fester Zeilen (Decodable).
    func testBenachrichtigungenUndBuchungsregeln() throws {
        for name in ["meine_benachrichtigungen", "meine_benachrichtigungen-eltern"] {
            let liste = try JSONDecoder().decode([Benachrichtigung].self, from: Data(try Beispiel.beispiel(name).utf8))
            XCTAssertFalse(liste.isEmpty, name)
            XCTAssertTrue(liste.allSatisfy { !($0.art ?? "").isEmpty }, name)
        }
        let regeln = try JSONDecoder().decode([Buchungsregeln].self, from: Data(try Beispiel.beispiel("buchungsregeln").utf8))
        XCTAssertNotNil(regeln.first?.oeffnung)
    }

    func testKaputteEingabenWerfenNie() {
        for k in kaputt {
            _ = IchLogik.ichLesen(k)
            _ = Onboarding.meinOnboardingLesen(k)
            _ = Onboarding.mandatVorschauLesen(k)
            _ = Profil.meinProfilLesen(k)
            _ = Abrechnung.meinMandatLesen(k)
            _ = Abrechnung.meinBeitragLesen(k)
            _ = Abrechnung.meineForderungenLesen(k)
            _ = Abrechnung.meineLastschriftenLesen(k)
        }
        XCTAssertEqual(IchLogik.ichLesen(.text("x")), Ich())
        XCTAssertEqual(Onboarding.meinOnboardingLesen(nil), MeinOnboarding())
        XCTAssertEqual(Abrechnung.meineForderungenLesen(.zahl(1)), [])
        XCTAssertEqual(Leser.parse("{kaputt"), .null)
    }
}
