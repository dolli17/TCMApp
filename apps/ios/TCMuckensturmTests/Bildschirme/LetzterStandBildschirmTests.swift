import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Der Start mit dem letzten Stand, wie man ihn sieht: was sofort dasteht und was erst die frische Antwort zeigt.
final class LetzterStandBildschirmTests: BildschirmTestfall {
    private let a = Attrappe()
    private lazy var ablage = testAblage()
    /// Bis dahin haengt, worum es im Test geht.
    private let tor = DispatchGroup()
    private let home = ["meine_buchungen", "plaetze_aktiv", "tagesplan", "buchungsregeln", "belegungsarten_aktiv", "offene_spiele", "veranstaltungen_fuer_mich"]

    override func setUp() async throws {
        try await super.setUp()
        ablage.schreiben(try testStand(ich: testIch()))
    }

    private func start(_ anmeldung: Attrappe.Anmeldung = .gueltig) -> Sitzung {
        let s = a.sitzung(anmeldung, standAblage: ablage)
        s.starten()
        buehne.zeige(StartAnsicht().environment(s))
        return s
    }

    private func erwarte(_ texte: String..., line: UInt = #line) async {
        let fehlt = await buehne.warteAuf(texte, hoechstens: 20)
        XCTAssertEqual(fehlt, [], "\(buehne.texte())", line: line)
    }

    /// "Jetzt frei" hat geantwortet. Abends ist in den Beispielen kein Platz mehr frei.
    private func erwarteFrei(line: UInt = #line) async {
        let da = await buehne.warte { self.buehne.enthaelt("frei bis") || self.buehne.enthaelt("Gerade ist kein Platz frei.") }
        XCTAssertTrue(da, "\(buehne.texte())", line: line)
    }

    private func lage(_ text: String) -> CGRect? { buehne.knoten().first { $0.label.contains(text) }?.objekt.accessibilityFrame }
    private var liste: UIScrollView? { rolle(buehne.fenster) }

    /// Nichts antwortet: Der Stand steht da, "Jetzt frei" wartet, und fuer die Verwaltung fehlt die Bestaetigung.
    func testStehtDaWaehrendAllesHaengt() async {
        a.allesHaengt()
        _ = start()
        await erwarte("Hallo, Lucas", "Dein Termin: Morgen", "Jetzt frei", "Wird geladen", "Platz 2 · Julia Stein")
        for text in ["frei bis", "Gerade ist kein Platz frei.", "Verwaltung"] { XCTAssertFalse(buehne.enthaelt(text), text) }
        haengeAn(buehne.bild(), name: "stand-laedt")
    }

    /// Die Aufrufe der Startseite warten nicht auf ich(), und ich() geht genau einmal hinaus.
    func testAlleFragenZugleich() async {
        tor.enter()
        a.setze("ich", .sobald(tor, Beispiel.text("ich")!))
        _ = start()
        let alle = await buehne.warte { Set(self.home).isSubset(of: self.a.rpcs) }
        XCTAssertTrue(alle, "\(a.rpcs)")
        XCTAssertEqual(a.aufrufe("ich").count, 1)
        tor.leave()
        await erwarte("Hallo, Noah")
        for rpc in home + ["ich"] { XCTAssertEqual(a.aufrufe(rpc).count, 1, rpc) }
    }

    /// Die frischen Antworten kommen, waehrend jemand liest: Es steht alles an seiner Stelle.
    func testBeimNachladenSpringtNichts() async throws {
        tor.enter()
        for rpc in home + ["ich"] { a.setze(rpc, .sobald(tor, Beispiel.text(rpc)!)) }
        a.setze("tagesplan", .sobald(tor, "[]"))
        _ = start()
        await erwarte("Hallo, Lucas", "Offene Spiele")
        let rolle = try XCTUnwrap(liste)
        rolle.setContentOffset(CGPoint(x: 0, y: rolle.contentOffset.y + 120), animated: false)
        await buehne.atme()
        let texte = ["Dein Termin: Morgen", "Jetzt frei", "Offene Spiele", "Platz 2 · Julia Stein"]
        let vorher = texte.map(lage)
        let versatz = rolle.contentOffset
        XCTAssertFalse(vorher.contains(nil), "\(buehne.texte())")
        let element = buehne.knoten().first { $0.label.contains("Platz 2 · Julia Stein") }?.objekt
        tor.leave()
        await erwarte("Hallo, Noah")
        await erwarteFrei()
        XCTAssertEqual(liste?.contentOffset, versatz)
        XCTAssertTrue(liste === rolle)
        XCTAssertEqual(texte.map(lage), vorher)
        // VoiceOver haelt sich am Element fest: Es muss dasselbe bleiben.
        XCTAssertTrue(element === buehne.knoten().first { $0.label.contains("Platz 2 · Julia Stein") }?.objekt)
    }

    /// Dasselbe, wenn gerade kein Platz frei ist.
    func testAuchOhneFreienPlatzSpringtNichts() async {
        tor.enter()
        for rpc in home + ["ich"] { a.setze(rpc, .sobald(tor, rpc == "plaetze_aktiv" ? "[]" : Beispiel.text(rpc)!)) }
        _ = start()
        await erwarte("Hallo, Lucas", "Offene Spiele")
        let vorher = lage("Offene Spiele")
        tor.leave()
        await erwarte("Hallo, Noah", "Gerade ist kein Platz frei.")
        XCTAssertEqual(lage("Offene Spiele"), vorher)
    }

    func testOhneNetzBleibtDerStandMitHinweis() async {
        a.netzAus()
        _ = start()
        await erwarte(DbFehler.verbindungsfehlerText, "Du siehst den Stand von heute", "Hallo, Lucas", "Dein Termin: Morgen", "Noch einmal")
        XCTAssertFalse(buehne.enthaelt("frei bis"))
        haengeAn(buehne.bild(), name: "stand-ohne-netz")
        a.setzeFuerAlle(nil)
        XCTAssertTrue(buehne.tippe("Noch einmal", genau: false))
        await erwarte("Hallo, Noah")
        await erwarteFrei()
        XCTAssertFalse(buehne.enthaelt("Du siehst den Stand"))
    }

    /// Das Token laesst sich nicht erneuern: Das ist ein Netzfehler, keine fehlende Berechtigung.
    func testOhneNetzMitAbgelaufenemToken() async {
        a.netzAus()
        _ = start(.abgelaufen)
        await erwarte(DbFehler.verbindungsfehlerText, "Du siehst den Stand von heute", "Dein Termin: Morgen")
        XCTAssertFalse(buehne.enthaelt("Berechtigung"))
        XCTAssertEqual(a.rpcs, [])
    }

    func testVerwaltungErstMitDerFrischenAntwort() async {
        tor.enter()
        a.setze("ich", .sobald(tor, Beispiel.text("ich-admin")!))
        _ = start()
        await erwarte("Hallo, Lucas")
        await buehne.atme()
        XCTAssertFalse(buehne.enthaelt("Verwaltung"))
        tor.leave()
        await erwarte("Verwaltung")
        XCTAssertEqual(a.aufrufe("ich").count, 1)
    }

    /// Kaltstart ueber eine Mitteilung an die Verwaltung: Solange die Rechte nicht feststehen, ist der Bildschirm nicht leer.
    func testMitteilungAnDieVerwaltung() async {
        tor.enter()
        a.setze("ich", .sobald(tor, Beispiel.text("ich-admin")!))
        PushZentrale.shared.offenesZiel = .tab(.verwaltung)
        addTeardownBlock { @MainActor in PushZentrale.shared.offenesZiel = nil }
        _ = start()
        await erwarte("Hallo, Lucas")
        tor.leave()
        await erwarte("Verwaltung")
        let offen = await buehne.warte { self.tableiste?.selectedIndex == 4 }
        XCTAssertTrue(offen, "\(buehne.texte())")
    }

    private var tableiste: UITabBarController? {
        func suche(_ c: UIViewController?) -> UITabBarController? { (c as? UITabBarController) ?? c?.children.lazy.compactMap(suche).first }
        return suche(buehne.fenster.rootViewController)
    }

    /// Was frisch geladen ist, liegt beim naechsten Start bereit - fuer dieses Konto.
    func testFrischesWirdGemerkt() async {
        _ = start()
        await erwarte("Hallo, Noah")
        await erwarteFrei()
        XCTAssertEqual(ablage.lesen()?.vorname, "Noah")
        XCTAssertEqual(ablage.lesen()?.nutzer, Beispiel.sitzung().user.id)
    }

    func testAusgetretenSiehtDenWegZumAntrag() async {
        tor.enter()
        a.setze("ich", .sobald(tor, Beispiel.objekt("ich") { $0["mitglied"] = false }))
        _ = start()
        await erwarte("Dein Termin: Morgen")
        tor.leave()
        await erwarte(NurMitglieder.home)
        XCTAssertFalse(buehne.enthaelt("Dein Termin"))
        XCTAssertEqual(ablage.lesen()?.mitglied, false)
        XCTAssertEqual(ablage.lesen()?.termine, [])
    }
}
