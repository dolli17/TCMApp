import SwiftUI
import XCTest
@testable import TCMuckensturm

/// Ideen & Fehler (TCM-102): Liste, Herz, Blatt und die Gruppe „App“ im Konto.
final class IdeenBildschirmTests: BildschirmTestfall {
    override var tempo: Float { 100 }

    private func ideen(_ a: Attrappe) -> some View {
        NavigationStack { IdeenBildschirm() }.environment(a.sitzung())
    }

    /// Wie Entwurf B: Kopf, „Beliebt | Neu“, Karten mit Herz, unten „Idee vorschlagen“.
    func testIdeen() async {
        let a = Attrappe()
        await pruefe("ideen", erwartet: [
            "Ideen", "Was soll die App noch können?", "Beliebt", "Neu",
            "Warteliste für ausgebuchte Plätze", "Code scannen, statt das Getränk in der App zu suchen.",
            "Deine Idee", "Dafür gestimmt, 24 Herzen", "Dafür stimmen, 18 Herzen", "Idee vorschlagen",
        ]) { ideen(a) }
        XCTAssertEqual(a.letzte("ideen")?["p_sortierung"] as? String, "beliebt")
        XCTAssertEqual(Set(a.rpcs), ["ideen"])
    }

    func testIdeenLeer() async {
        let a = Attrappe()
        a.setze("ideen", json: "[]")
        await pruefe("ideen-leer", erwartet: [IdeenLogik.leer, IdeenLogik.vorschlagen]) { ideen(a) }
    }

    func testIdeenFehler() async {
        let a = Attrappe()
        a.setze("ideen", .fehler("P0001", "Die Ideen sind gerade nicht erreichbar."))
        await pruefe("ideen-fehler", erwartet: ["Die Ideen sind gerade nicht erreichbar.", "Noch einmal"], nicht: ["Warteliste"]) { ideen(a) }
    }

    func testIdeenLaedt() async {
        let a = Attrappe()
        a.allesHaengt()
        await pruefe("ideen-laedt", schemata: [.hell], erwartet: ["Was soll die App noch können?"], nicht: ["Warteliste", IdeenLogik.leer]) {
            ideen(a)
        }
    }

    /// Wechselt die Sortierung, solange das erste Laden noch laeuft, bleibt der Ladekreis,
    /// bis die neue Liste da ist: Das abgebrochene Laden raeumt nicht fuer das neue auf (PR #278, Durchsicht).
    func testLadekreisBeimWechselDerSortierung() async {
        let a = Attrappe()
        let liste = Beispiel.text("ideen") ?? "[]"
        a.setze("ideen") { $0.text("p_sortierung") == "neu" ? .spaeter(liste, nach: 2.5) : .haengt }
        buehne.zeige(ideen(a))
        var da = await buehne.warte { a.aufrufe("ideen").count == 1 && self.dreht(self.buehne) }
        XCTAssertTrue(da, "Beim ersten Laden dreht der Ladekreis.")
        XCTAssertTrue(buehne.tippe("Neu"))
        da = await buehne.warte { a.aufrufe("ideen").count == 2 }
        XCTAssertTrue(da)
        await buehne.atme(0.6)
        XCTAssertFalse(buehne.enthaelt("Warteliste"), "Die neue Liste ist noch unterwegs.")
        XCTAssertTrue(dreht(buehne), "Solange die neue Liste laedt, dreht der Ladekreis: \(buehne.texte())")
        let fehlt = await buehne.warteAuf(["Warteliste für ausgebuchte Plätze"])
        XCTAssertEqual(fehlt, [])
        XCTAssertFalse(dreht(buehne))
    }

    /// Eine aeltere Antwort derselben Sortierung ersetzt die neuere Liste nicht.
    func testAeltereListeKommtSpaeter() async {
        let a = Attrappe()
        a.setze("ideen", .fehler("P0001", "Das geht nicht."))
        buehne.zeige(ideen(a))
        await buehne.erwarte(["Noch einmal"])
        let aeltere = DispatchGroup()
        aeltere.enter()
        a.setze("ideen", .sobald(aeltere, "[]"))
        XCTAssertTrue(buehne.tippe("Noch einmal"))
        var gefragt = await buehne.warte { a.aufrufe("ideen").count == 2 }
        XCTAssertTrue(gefragt)
        a.setze("ideen", json: Beispiel.text("ideen") ?? "[]")
        XCTAssertTrue(buehne.tippe("Neu"))
        await buehne.erwarte(["Warteliste für ausgebuchte Plätze"])
        XCTAssertTrue(buehne.tippe("Beliebt"))
        gefragt = await buehne.warte { a.aufrufe("ideen").count == 4 }
        XCTAssertTrue(gefragt)
        await buehne.atme(0.4)
        aeltere.leave()
        await buehne.atme(1)
        XCTAssertTrue(buehne.enthaelt("Warteliste für ausgebuchte Plätze"), "\(buehne.texte())")
    }

    /// Ob irgendwo ein Ladekreis (ProgressView) im Fenster steht.
    private func dreht(_ b: Buehne) -> Bool {
        func kreise(_ v: UIView) -> Int { (v is UIActivityIndicatorView ? 1 : 0) + v.subviews.map(kreise).reduce(0, +) }
        return kreise(b.fenster) > 0
    }

    /// „Neu“ laedt mit der anderen Sortierung.
    func testSortierungNeu() async {
        let a = Attrappe()
        await pruefe("ideen-neu", schemata: [.hell], erwartet: ["Warteliste für ausgebuchte Plätze"], danach: { b in
            XCTAssertTrue(b.tippe("Neu"))
            let neu = await b.warte { a.aufrufe("ideen").contains { $0.text("p_sortierung") == "neu" } }
            XCTAssertTrue(neu)
        }) { ideen(a) }
    }

    /// Das Herz wechselt sofort, noch bevor die Datenbank antwortet.
    func testStimmeOptimistisch() async {
        let a = Attrappe()
        a.setze("idee_stimme_setzen", .haengt)
        await pruefe("ideen-stimme", schemata: [.hell], erwartet: ["Dafür stimmen, 18 Herzen"], danach: { b in
            XCTAssertTrue(b.tippe("Dafür stimmen, 18 Herzen"))
            let fehlt = await b.warteAuf(["Dafür gestimmt, 19 Herzen"])
            XCTAssertEqual(fehlt, [])
            await b.ruhe(0.5)
        }) { ideen(a) }
        XCTAssertEqual(a.letzte("idee_stimme_setzen")?["p_dafuer"] as? Bool, true)
    }

    /// Die Zahl der Datenbank gilt nach der Antwort. Sie weicht hier mit Absicht von der
    /// optimistischen Zahl (23) ab: Stuende nach dem Tipp nur die geschaetzte da, fiele es auf.
    /// Die bestaetigte Zahl erscheint erst nach der Antwort, der Aufruf ist dann aufgezeichnet.
    func testStimmeBestaetigt() async {
        let a = Attrappe()
        a.setze("idee_stimme_setzen", json: "21")
        await pruefe("ideen-zuruecknehmen", schemata: [.hell], erwartet: ["Dafür gestimmt, 24 Herzen"], danach: { b in
            XCTAssertTrue(b.tippe("Dafür gestimmt, 24 Herzen"))
            let fehlt = await b.warteAuf(["Dafür stimmen, 21 Herzen"])
            XCTAssertEqual(fehlt, [])
            let gerufen = await b.warte { a.aufrufe("idee_stimme_setzen").count == 1 }
            XCTAssertTrue(gerufen)
        }) { ideen(a) }
        XCTAssertEqual(a.letzte("idee_stimme_setzen")?["p_dafuer"] as? Bool, false)
    }

    /// Lehnt die Datenbank ab: zurueck auf den alten Stand, ihr Satz erscheint.
    func testStimmeAbgelehnt() async {
        let a = Attrappe()
        a.setze("idee_stimme_setzen", .fehler("P0002", "Diese Idee gibt es nicht.", status: 500))
        await pruefe("ideen-stimme-fehler", schemata: [.hell], erwartet: ["Dafür stimmen, 18 Herzen"], danach: { b in
            XCTAssertTrue(b.tippe("Dafür stimmen, 18 Herzen"))
            let fehlt = await b.warteAuf(["Diese Idee gibt es nicht."])
            XCTAssertEqual(fehlt, [])
            let zurueck = await b.warteAuf(["Dafür stimmen, 18 Herzen"])
            XCTAssertEqual(zurueck, [])
            XCTAssertFalse(b.enthaelt("Dafür gestimmt, 19 Herzen"))
        }) { ideen(a) }
    }

    /// Wird neu geladen, solange die Stimme unterwegs ist, bringt die Liste noch den alten Stand mit.
    /// Die Antwort der Datenbank setzt dann Zahl und Herz, nicht nur die Zahl (PR #278, Durchsicht).
    func testStimmeNachDemNachladen() async {
        let a = Attrappe()
        a.setze("idee_stimme_setzen", .spaeter("19", nach: 3))
        await pruefe("ideen-stimme-nachladen", schemata: [.hell], erwartet: ["Dafür stimmen, 18 Herzen"], danach: { b in
            XCTAssertTrue(b.tippe("Dafür stimmen, 18 Herzen"))
            var fehlt = await b.warteAuf(["Dafür gestimmt, 19 Herzen"])
            XCTAssertEqual(fehlt, [])
            // „Neu“ laedt die Liste, die von der Stimme noch nichts weiss.
            XCTAssertTrue(b.tippe("Neu"))
            fehlt = await b.warteAuf(["Dafür stimmen, 18 Herzen"], hoechstens: 2.5)
            XCTAssertEqual(fehlt, [], "Die Liste kam nicht vor der Antwort auf die Stimme.")
            fehlt = await b.warteAuf(["Dafür gestimmt, 19 Herzen"])
            XCTAssertEqual(fehlt, [], "Nach der Antwort: \(b.texte().filter { $0.contains("Herz") })")
        }) { ideen(a) }
    }

    /// Große Schrift: die Texte der Karte wachsen mit (Textstile, docs/design/ios-stil.md), nicht nur „Deine Idee“.
    func testGrosseSchrift() async {
        let a = Attrappe()
        func hoehe(_ label: String, _ schrift: DynamicTypeSize) async -> CGFloat {
            buehne.zeige(ideen(a), schrift: schrift)
            let fehlt = await buehne.warteAuf([label])
            XCTAssertEqual(fehlt, [])
            await buehne.ruhe(0.3)
            let h = buehne.knoten().first { $0.label == label }?.objekt.accessibilityFrame.height ?? 0
            buehne.raeumeAb()
            return h
        }
        for label in ["Flutlicht-Plätze kennzeichnen", "Code scannen, statt das Getränk in der App zu suchen."] {
            let normal = await hoehe(label, .large)
            let gross = await hoehe(label, .accessibility2)
            XCTAssertGreaterThan(normal, 0, label)
            XCTAssertGreaterThan(gross, normal * 1.3, "\(label): \(normal) → \(gross)")
        }
        await pruefe("ideen-schrift-gross", schemata: [.hell], schrift: .accessibility2, erwartet: ["Flutlicht-Plätze kennzeichnen"]) { ideen(a) }
    }

    /// Das Blatt: Titel und Knopf folgen dem Segment.
    func testBlatt() async {
        let a = Attrappe()
        await pruefe("ideen-blatt", erwartet: ["Warteliste für ausgebuchte Plätze"], danach: { b in
            XCTAssertTrue(b.tippe(IdeenLogik.vorschlagen))
            var fehlt = await b.warteAuf(["Titel", "Beschreibung (freiwillig)", IdeenLogik.hinweis, "Idee senden", "Schließen"])
            XCTAssertEqual(fehlt, [])
            XCTAssertTrue(b.tippe("Fehler"))
            fehlt = await b.warteAuf([IdeenLogik.fehlerMelden, "Fehler senden"])
            XCTAssertEqual(fehlt, [])
            await b.ruhe(0.6)
        }) { ideen(a) }
    }

    /// Solange gesendet wird, schliesst das ✕ nicht und fragt nicht nach dem Verwerfen:
    /// Sonst verwuerfe man eine Meldung, die trotzdem ankommt (PR #278, Durchsicht).
    func testSchliessenWaehrendDesSendens() async {
        let a = Attrappe()
        a.setze("rueckmeldung_anlegen", .haengt)
        await pruefe("ideen-blatt-sendet", schemata: [.hell], erwartet: ["Warteliste für ausgebuchte Plätze"], danach: { b in
            XCTAssertTrue(b.tippe(IdeenLogik.vorschlagen))
            let fehlt = await b.warteAuf(["Idee senden", "Schließen"])
            XCTAssertEqual(fehlt, [])
            await b.ruhe(0.6)
            XCTAssertTrue(self.schreibe("Flutlicht auf Platz 3", in: b))
            await b.ruhe(0.3)

            XCTAssertTrue(b.tippe("Idee senden"))
            let gesendet = await b.warte { a.aufrufe("rueckmeldung_anlegen").count == 1 }
            XCTAssertTrue(gesendet)
            b.tippe("Schließen")
            await b.atme(0.8)
            XCTAssertFalse(b.enthaelt("Änderungen verwerfen?"), "Waehrend des Sendens fragt das ✕ nicht.")
            XCTAssertTrue(b.enthaelt("Idee senden"), "Das Blatt bleibt offen.")
        }) { ideen(a) }
        XCTAssertEqual(a.letzte("rueckmeldung_anlegen")?["p_titel"] as? String, "Flutlicht auf Platz 3")
    }

    /// Schreibt in das erste Textfeld des obersten Blatts, wie die Tastatur es taete.
    private func schreibe(_ text: String, in b: Buehne) -> Bool {
        func felder(_ v: UIView) -> [UITextField] { ((v as? UITextField).map { [$0] } ?? []) + v.subviews.flatMap(felder) }
        var oben = b.fenster.rootViewController
        while let naechster = oben?.presentedViewController { oben = naechster }
        guard let feld = oben?.viewIfLoaded.map(felder)?.first else { return false }
        feld.insertText(text)
        return true
    }

    // MARK: - Konto

    /// Die Gruppe „App“ im eigenen Konto; „Fehler melden“ oeffnet das Blatt mit „Fehler“.
    func testKontoGruppeApp() async {
        let a = Attrappe()
        await pruefe("konto-app", erwartet: ["Noah Brandt"], danach: { b in
            await b.rolle()
            var fehlt = await b.warteAuf([IdeenLogik.titel, IdeenLogik.fehlerMelden])
            XCTAssertEqual(fehlt, [])
            XCTAssertTrue(b.tippe(IdeenLogik.fehlerMelden))
            fehlt = await b.warteAuf(["Fehler senden", IdeenLogik.hinweis])
            XCTAssertEqual(fehlt, [])
            await b.atme(0.6)
        }) {
            KontoBildschirm().environment(KontoZustand()).environment(a.sitzung())
        }
        // Die Liste laedt erst auf ihrer Seite.
        XCTAssertFalse(a.rpcs.contains("ideen"))
    }

    /// „Ideen“ im Konto fuehrt zur Liste.
    func testKontoZuDenIdeen() async {
        let a = Attrappe()
        let zustand = KontoZustand()
        zustand.pfad = [.ideen]
        await pruefe("konto-ideen", schemata: [.dunkel], erwartet: ["Was soll die App noch können?", "Warteliste für ausgebuchte Plätze"]) {
            KontoBildschirm().environment(zustand).environment(a.sitzung())
        }
    }
}
