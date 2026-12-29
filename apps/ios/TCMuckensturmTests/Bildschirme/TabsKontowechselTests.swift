import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Zwei Personen nacheinander auf demselben iPhone, erst Noah, dann Clara: Was Noah in den Tabs noch laufen hatte, trifft
 * Claras Konto nicht, und sie sieht nichts von ihm. Fuers Onboarding steht das in OnboardingKontowechselTests.
 */
final class TabsKontowechselTests: BildschirmTestfall {
    private var a: Attrappe!
    private var s: Sitzung!

    private nonisolated static let noah = "Bearer \(Beispiel.sitzung().accessToken)"
    private nonisolated static let clara = "Bearer clara"
    /// Was Claras Startseite liest, dazu Noahs Seiten: Beim Abbau erscheinen sie kurz noch einmal und laden dann neu.
    private static let liest: Set = [
        "ich", "meine_buchungen", "plaetze_aktiv", "tagesplan", "buchungsregeln", "belegungsarten_aktiv", "offene_spiele",
        "veranstaltungen_fuer_mich", "meine_ungelesenen", "meine_benachrichtigungen", "getraenkekarte", "meine_entnahmen",
    ]

    override func setUp() async throws {
        try await super.setUp()
        a = Attrappe()
    }

    override func tearDown() async throws {
        PushZentrale.shared.offenesZiel = nil
        try await super.tearDown()
    }

    /// Noah ist angemeldet und steht in den Tabs, wo `ziel` hinfuehrt.
    private func noah(_ ziel: PushZiel, sieht text: String, umgebung: Umgebung = Attrappe.umgebung, line: UInt = #line) async {
        a.setze("ich") { anfrage in
            .json(Beispiel.objekt("ich") {
                if anfrage.kopf["Authorization"] == Self.clara { $0["person"] = ["id": UUID().uuidString, "vorname": "Clara", "nachname": "Stein"] }
            })
        }
        a.setze("/auth/v1/token", json: Beispiel.anmeldung("clara"))
        a.setze("meine_buchungen") { .json($0.kopf["Authorization"] == Self.clara ? "[]" : Beispiel.text("meine_buchungen")!) }
        s = Sitzung(umgebung: umgebung, client: a.client(), ablage: a.speicher)
        s.starten()
        PushZentrale.shared.offenesZiel = ziel
        buehne.zeige(StartAnsicht().environment(s))
        await erreicht(text, line: line) { self.buehne.enthaelt(text) }
    }

    /// Wie `buehne.warte`, und der Test scheitert, wenn es nicht so weit kommt.
    private func erreicht(_ was: String, line: UInt = #line, _ bedingung: () -> Bool) async {
        let da = await buehne.warte(bis: bedingung)
        XCTAssertTrue(da, "\(was) fehlt in \(buehne.texte())", line: line)
    }

    private func aufrufe(_ zugang: String, _ rpc: String) -> Int { a.aufrufe(rpc).count { $0.kopf["Authorization"] == zugang } }

    /// Noah tippt, und die Antwort auf `rpc` bleibt aus, bis der Test die Gruppe verlaesst. Clara bekommt ihre sofort.
    private func tippe(_ knopf: String, dialog: String? = nil, haelt rpc: String, _ json: String, line: UInt = #line) async -> DispatchGroup {
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze(rpc) { $0.kopf["Authorization"] == Self.noah ? .sobald(antwort, json) : .json(json) }
        let vorher = aufrufe(Self.noah, rpc)
        XCTAssertTrue(buehne.tippe(knopf, genau: false), knopf, line: line)
        if let dialog { await erreicht("Rückfrage", line: line) { self.buehne.tippeImDialog(dialog) } }
        await erreicht("\(rpc) unterwegs", line: line) { self.aufrufe(Self.noah, rpc) == vorher + 1 }
        return antwort
    }

    /// Clara meldet sich gleich nach Noah an, dessen Seite blendet dann erst noch aus.
    private func claraKommt(line: UInt = #line) async {
        await s.abmelden(uebergang: false)
        let absage = await s.anmelden(email: "clara@example.com", passwort: "geheim123")
        XCTAssertNil(absage, line: line)
        await erreicht("Clara ist da", line: line) { self.s.ziel == .tabs && self.s.ich?.name?.vorname == "Clara" }
    }

    private func pruefeClara(_ fall: String, line: UInt = #line) async {
        // Noahs Seite blendet erst noch aus. Auch darauf erscheint nichts mehr.
        let gemeldet = await buehne.warte(hoechstens: 1) {
            ["nicht bestätigt", "Zurückgenommen", "Verbindung"].contains { self.buehne.enthaelt($0) }
        }
        XCTAssertFalse(gemeldet, "\(fall): \(buehne.texte())", line: line)
        await erreicht("\(fall): Claras Startseite", line: line) { self.buehne.enthaelt("Hallo, Clara") }
        XCTAssertFalse(buehne.enthaelt("Hallo, Noah"), "\(fall): \(buehne.texte())", line: line)
        let hinaus = Set(a.anfragen.filter { $0.kopf["Authorization"] == Self.clara }.compactMap(\.rpc))
        XCTAssertEqual(hinaus.subtracting(Self.liest), [], fall, line: line)
    }

    // MARK: - Getraenke

    private static let kennung = "\"e2e00000-0000-4000-8000-0000000000aa\""

    private func zweiGetraenke() async {
        await noah(.tab(.verein), sieht: "Wasser still: eins mehr")
        XCTAssertTrue(buehne.tippe("Wasser still: eins mehr"))
        XCTAssertTrue(buehne.tippe("Wasser spritzig: eins mehr"))
        await erreicht("Korb") { self.buehne.enthaelt("noch nicht eingetragen. Eintragen") }
    }

    /// Das zweite Getraenk ginge sonst auf Claras Rechnung.
    func testEintragen() async {
        await zweiGetraenke()
        let antwort = await tippe("noch nicht eingetragen. Eintragen", haelt: "entnahme_buchen", Self.kennung)
        await claraKommt()
        antwort.leave()
        await pruefeClara("Eintragen")
        XCTAssertEqual(aufrufe(Self.noah, "entnahme_buchen"), 1)
    }

    func testRueckgaengig() async {
        a.setze("entnahme_buchen", json: Self.kennung)
        await zweiGetraenke()
        XCTAssertTrue(buehne.tippe("noch nicht eingetragen. Eintragen", genau: false))
        await erreicht("Rueckgaengig") { self.buehne.enthaelt("Rückgängig") }
        let antwort = await tippe("Rückgängig", haelt: "entnahme_stornieren", "")
        await claraKommt()
        antwort.leave()
        await pruefeClara("Rueckgaengig")
    }

    func testZuruecknehmen() async {
        a.setze("meine_entnahmen", json: Beispiel.veraendert("meine_entnahmen") { zeilen in
            zeilen.map { $0.merging(["stornierbar_bis": Zeit.iso(Date() + 600)]) { $1 } }
        })
        await noah(.tab(.verein), sieht: "Summe diesen Monat")
        XCTAssertTrue(buehne.tippe("Summe diesen Monat", genau: false))
        await erreicht("Monat") { self.buehne.enthaelt("Apfelschorle zurücknehmen") }
        let antwort = await tippe("Apfelschorle zurücknehmen", haelt: "entnahme_stornieren", "")
        await claraKommt()
        antwort.leave()
        await pruefeClara("Zuruecknehmen")
    }

    // MARK: - Nachrichten

    private func neuigkeiten(_ erste: Attrappe.Antwort) async {
        a.setze("meine_benachrichtigungen", erste)
        await noah(.tab(.home), sieht: "Benachrichtigungen, 2 ungelesen")
    }

    /// Noahs Liste kommt erst, als Clara da ist.
    func testNachrichtenNochEinmal() async {
        await neuigkeiten(.fehler("P0001", "Nein."))
        XCTAssertTrue(buehne.tippe("Benachrichtigungen, 2 ungelesen"))
        await erreicht("Fehler") { self.buehne.enthaelt("Noch einmal") }
        let antwort = await tippe("Noch einmal", haelt: "meine_benachrichtigungen", Beispiel.text("meine_benachrichtigungen")!)
        await claraKommt()
        antwort.leave()
        await pruefeClara("Noch einmal")
    }

    func testNachrichtenBeimOeffnen() async {
        await neuigkeiten(.haengt)
        let antwort = await tippe("Benachrichtigungen, 2 ungelesen", haelt: "meine_benachrichtigungen", Beispiel.text("meine_benachrichtigungen")!)
        await claraKommt()
        antwort.leave()
        await pruefeClara("Oeffnen")
    }

    // MARK: - Plaetze

    /// Noahs Anfrage ist draussen, dann meldet sich Clara an: Die Antwort aendert, sagt und spuert bei ihr nichts mehr.
    private func bleibtBeiNoah(_ rpc: String, _ antwort: DispatchGroup, line: UInt = #line) async {
        await claraKommt(line: line)
        hoereMit()
        antwort.leave()
        await pruefeClara(rpc, line: line)
        XCTAssertEqual(aufrufe(Self.noah, rpc), 1, line: line)
        // "Wird geladen" gehoert noch zu Noahs Blatt, das gerade zugeht.
        XCTAssertEqual(angesagt.filter { $0 != "Wird geladen" }, [], line: line)
        XCTAssertEqual(haptik, [], line: line)
    }

    func testBuchen() async {
        let platz5 = "490cb577-0a76-47a6-b9b9-e18d320b8fbe"
        await noah(.plaetze(.plan(Platzwunsch(tag: Beispiel.tag(1), platzId: platz5, minute: 600))), sieht: "Platz 5 buchen")
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.tippe("Gast hinzufügen", genau: false))
        await buehne.atme(0.3)
        await bleibtBeiNoah("buchung_anlegen", await tippe("Platz 5 buchen", haelt: "buchung_anlegen", Self.kennung))
    }

    func testMitspielen() async {
        await noah(.plaetze(.plan(Platzwunsch(tag: Beispiel.tag(1)))), sieht: "Doppel sucht noch 2 Mitspieler")
        XCTAssertTrue(buehne.tippe("Doppel sucht noch 2 Mitspieler", genau: false))
        await erreicht("Mitspielen") { self.buehne.enthaelt("Mitspielen") }
        await buehne.atme(0.6)
        await bleibtBeiNoah("buchung_mitspielen", await tippe("Mitspielen", haelt: "buchung_mitspielen", ""))
    }

    func testMitspielenInDerListe() async {
        await noah(.plaetze(.spiele(offeneZuerst: true)), sieht: "Mitspielen: ")
        await bleibtBeiNoah("buchung_mitspielen", await tippe("Mitspielen: ", haelt: "buchung_mitspielen", ""))
    }

    /// Nach den Mitspielern ginge die Suche sonst mit Claras Zugang hinaus.
    func testMitspielerUndSucheSpeichern() async {
        a.setze("tagesplan", PlaetzeTestfall.doppel())
        await noah(.plaetze(.plan(Platzwunsch(tag: Beispiel.tag(1)))), sieht: "Platz 5, 10:00")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Platz 5, 10:00", genau: false))
        await erreicht("Karte") { self.buehne.enthaelt("Bearbeiten") }
        await buehne.atme(0.6)
        for knopf in ["Bearbeiten", "Gast · 10,00", "Mitspieler gesucht"] {
            XCTAssertTrue(buehne.tippe(knopf, genau: false), "\(knopf) fehlt in \(buehne.texte())")
            await buehne.atme(0.6)
        }
        await bleibtBeiNoah("buchung_mitspieler_setzen", await tippe("Fertig", haelt: "buchung_mitspieler_setzen", ""))
    }

    func testStornieren() async {
        a.setze("tagesplan", PlaetzeTestfall.plan())
        await noah(.plaetze(.plan(Platzwunsch(tag: Beispiel.tag(1)))), sieht: "Platz 1, 10:00")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Platz 1, 10:00", genau: false))
        await erreicht("Karte") { self.buehne.enthaelt("Dein Spiel") }
        await buehne.atme(0.6)
        await rolleZu("Buchung stornieren")
        await bleibtBeiNoah(
            "buchung_stornieren", await tippe("Buchung stornieren", dialog: "Buchung stornieren", haelt: "buchung_stornieren", "")
        )
    }

    // MARK: - Was sonst stehen bleibt

    /// Tab, Korb und Seiten in den Tabs beginnen bei Clara von vorn.
    func testTabsBeginnenVonVorn() async {
        await zweiGetraenke()
        await claraKommt()
        await pruefeClara("Tabs")
        PushZentrale.shared.offenesZiel = .tab(.verein)
        await erreicht("Verein") { self.buehne.enthaelt("Wasser still: eins mehr") }
        XCTAssertFalse(buehne.enthaelt("noch nicht eingetragen"), "\(buehne.texte())")
    }

    /// Noahs Sitzung endet ohne "Abmelden", und Claras erstes ich() faellt aus.
    func testNameNachEndeOhneAbmelden() async throws {
        await noah(.tab(.home), sieht: "Hallo, Noah")
        try await s.client.auth.signOut()
        await erreicht("abgemeldet") { self.s.ziel == .anmelden }
        await buehne.atme(1)
        a.setze("ich", .netzfehler(.timedOut))
        let absage = await s.anmelden(email: "clara@example.com", passwort: "geheim123")
        XCTAssertNil(absage)
        await erreicht("Tabs") { self.s.ziel == .tabs }
        await buehne.atme(1)
        XCTAssertFalse(buehne.enthaelt("Hallo, Noah"), "\(buehne.texte())")
    }

    /// Noahs Startseite laedt noch, als er sich abmeldet: Seine Termine kommen nicht zurueck ins Widget.
    func testWidgetNachDemAbmelden() async throws {
        let gruppe = try XCTUnwrap(Umgebung.ausBundle(Bundle(for: Sitzung.self)).appGroup)
        let widget = try XCTUnwrap(WidgetAblage(appGroup: gruppe))
        let umgebung = try Umgebung(info: [
            Umgebung.schluesselURL: "http://127.0.0.1:9", Umgebung.schluesselKey: "attrappe", Umgebung.schluesselAppGroup: gruppe,
        ])
        await noah(.tab(.home), sieht: "Hallo, Noah", umgebung: umgebung)
        await erreicht("Widget") { widget.lesen()?.termine?.isEmpty == false }
        PushZentrale.shared.offenesZiel = .tab(.verein)
        await erreicht("Verein") { self.buehne.enthaelt("Wasser still: eins mehr") }
        let antwort = DispatchGroup()
        antwort.enter()
        let vorher = aufrufe(Self.noah, "meine_buchungen")
        a.setze("meine_buchungen", .sobald(antwort, Beispiel.text("meine_buchungen")!))
        PushZentrale.shared.offenesZiel = .tab(.home)
        await erreicht("Startseite laedt") { self.aufrufe(Self.noah, "meine_buchungen") > vorher }
        await s.abmelden(uebergang: false)
        await erreicht("abgemeldet") { self.s.ziel == .anmelden }
        XCTAssertNil(widget.lesen())
        antwort.leave()
        await buehne.atme(1)
        XCTAssertNil(widget.lesen())
    }

    // MARK: - Beim selben Konto

    /// Tab gewechselt und die Rueckfrage zu einem Link wieder geschlossen: Beide Getraenke gehen hinaus, jedes einmal.
    func testEintragenLaeuftWeiter() async {
        await zweiGetraenke()
        let antwort = await tippe("noch nicht eingetragen. Eintragen", haelt: "entnahme_buchen", Self.kennung)
        PushZentrale.shared.offenesZiel = .tab(.home)
        await erreicht("Start") { self.buehne.enthaelt("Hallo, Noah") }
        s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=abc123&type=invite")!)
        guard case .rueckfrage = s.passwort else { return XCTFail("Zustand: \(String(describing: s.passwort))") }
        await erreicht("Rueckfrage liegt darueber") { !self.buehne.enthaelt("Hallo, Noah") }
        s.passwortSchliessen()
        antwort.leave()
        await erreicht("Beide sind eingetragen") { self.aufrufe(Self.noah, "entnahme_buchen") == 2 }
        await buehne.atme(0.5)
        XCTAssertEqual(aufrufe(Self.noah, "entnahme_buchen"), 2)
        XCTAssertEqual(Set(a.aufrufe("entnahme_buchen").compactMap { $0.text("p_getraenk") }).count, 2)
    }
}
