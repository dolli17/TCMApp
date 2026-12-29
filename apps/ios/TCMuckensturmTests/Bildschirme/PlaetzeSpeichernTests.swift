import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * Umsetzen, Mitspieler speichern und die Suche: Der ✓ oben im Blatt sagt, was passiert ist, auch ohne Antwort
 * (docs/design/bewegung.md, Abschnitt 3 bis 5). Bedient ueber die echte Oberflaeche.
 */
final class PlaetzeSpeichernTests: PlaetzeTestfall {
    private nonisolated static let platz1 = "8b74ad2b-92e7-4273-b9e9-5c1ad7a4bd32"
    private nonisolated static let platz2 = "238cef6a-3249-4ad5-b0f6-800b266cb345"
    private nonisolated static let erika = "25c31169-2299-a28e-c06a-d4d6555fdcd6"
    private nonisolated static let uebermorgen = Beispiel.tag(2)

    private static func offen(_ vielleicht: String) -> String {
        "Keine Antwort erhalten. \(vielleicht) Schließe das Blatt, lade neu und sieh zuerst nach."
    }
    private static let umsetzenOffen = offen("Die Buchung ist vielleicht schon umgesetzt.")
    private static let speichernOffen = offen("Die Mitspieler sind vielleicht schon gespeichert.")
    private static let inzwischen = offen("Die Besetzung hat sich inzwischen geändert.")
    private static let keineVerbindung = "Keine Verbindung zum Server. Bitte prüfe die Internetverbindung und versuche es erneut."

    // MARK: - Hilfen

    /// Der Grund steht da und ist gelesen, der ✓ nimmt wieder etwas an.
    private func gelesen(_ knopf: String, line: UInt = #line) async {
        for _ in 0..<60 where !frei(knopf) {
            await uhr.vor(100)
            await buehne.atme(0.05)
        }
        XCTAssertTrue(frei(knopf), "\(knopf): \(buehne.texte())", line: line)
    }

    private var blattOffen: Bool { buehne.fenster.rootViewController?.presentedViewController != nil }

    private func blattZu(line: UInt = #line) async {
        await erreicht("Blatt zu", line: line) { !self.blattOffen }
    }

    /// Die Antwort kommt erst, wenn der Test die Gruppe verlaesst.
    private func warteschlange(_ rpc: String, _ antwort: Attrappe.Antwort = .leer) -> DispatchGroup {
        let gruppe = DispatchGroup()
        gruppe.enter()
        a.setze(rpc, .unterwegs(gruppe) { antwort })
        return gruppe
    }

    // MARK: - Umsetzen

    /// Der Plan mit der Buchung auf Platz 1 an einem anderen Ziel.
    private nonisolated static func verlegt(_ platz: String = platz2, tag: String = morgen, minute: Int = 600) -> Attrappe.Antwort {
        let beginn = Zeit.berlinTime(day: tag, minutes: minute)
        return plan(ohne: "0001", buchung("01", ["platz_id": platz, "beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600)]))
    }

    /// Die Umsetz-Ansicht der eigenen Buchung auf Platz 1. Vorgewaehlt ist Platz 2 zur selben Zeit.
    private func umsetzen(gross: Bool = false, line: UInt = #line) async {
        await karte("Platz 1, 10:00", platzrechte: true, knopf: "Umsetzen", gross: gross, line: line)
        XCTAssertTrue(buehne.tippe("Umsetzen"), line: line)
        await erreicht("Hierhin umsetzen", line: line) { self.frei("Hierhin umsetzen") }
        await buehne.atme(0.6)
    }

    func testUmsetzen() async {
        a.setze("tagesplan", Self.plan())
        await umsetzen()
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await blattZu()
        await sieht("Die Buchung ist umgesetzt.")
        XCTAssertEqual(a.letzte("buchung_umsetzen")?["p_platz"] as? String, Self.platz2)
        XCTAssertEqual(haptik, [.success])
        XCTAssertEqual(angesagt, [], "Die Leiste liest sich selbst vor.")
    }

    /// Zwei Tipps im selben Augenblick, bevor das Blatt neu gezeichnet ist.
    func testDoppeltippSetztEinmalUm() async {
        a.setze("buchung_umsetzen", .spaeter("", nach: 0.3))
        await umsetzen()
        buehne.tippe("Hierhin umsetzen")
        buehne.tippe("Hierhin umsetzen")
        await blattZu()
        XCTAssertEqual(a.aufrufe("buchung_umsetzen").count, 1)
    }

    /// Umgesetzt ist sie, nur die Antwort kam nicht.
    func testUmsetzenOhneAntwortSiehtImPlanNach() async {
        for (fall, antwort) in [("gekappt", Attrappe.Antwort.netzfehler(.networkConnectionLost)), ("HTML", Self.html)] {
            a.setze("tagesplan", Self.plan())
            a.setze("buchung_umsetzen") { [a] _ in
                a.setze("tagesplan", Self.verlegt())
                return antwort
            }
            await umsetzen()
            await sende("Hierhin umsetzen", "buchung_umsetzen")
            await blattZu()
            await sieht("Die Buchung ist umgesetzt.")
            XCTAssertFalse(buehne.enthaelt("Verbindung"), fall)
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .success])
    }

    /// Steht sie nicht am Ziel oder laedt der Plan nicht, bleibt es offen. Eine andere Buchung dort zaehlt nicht.
    func testUmsetzenOhneAntwortBleibtOffen() async {
        let faelle: [(String, Attrappe.Antwort)] = [
            ("noch dort", Self.plan()), ("anderer Platz", Self.verlegt(Self.platz5)), ("andere Zeit", Self.verlegt(minute: 660)),
            ("fremde Buchung", Self.plan(Self.buchung("ff", ["platz_id": Self.platz2]))), ("kein Plan", .netzfehler(.notConnectedToInternet)),
        ]
        for (i, (fall, danach)) in faelle.enumerated() {
            a.setze("tagesplan", Self.plan())
            a.setze("buchung_umsetzen") { [a] _ in
                a.setze("tagesplan", danach)
                return i.isMultiple(of: 2) ? .netzfehler(.timedOut) : Self.html
            }
            await umsetzen()
            await sende("Hierhin umsetzen", "buchung_umsetzen")
            await sieht(Self.umsetzenOffen)
            XCTAssertTrue(blattOffen, fall)
            XCTAssertFalse(buehne.enthaelt("Die Buchung ist umgesetzt."), fall)
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, Array(repeating: .error, count: faelle.count))
        XCTAssertEqual(angesagt.filter { $0 == Self.umsetzenOffen }.count, faelle.count)
    }

    /// Nach einem Versuch ohne Antwort heisst „liegt schon dort“: Der kam an.
    func testNeinBeimUmsetzen() async {
        a.setze("tagesplan", Self.plan())
        let antwort = warteschlange("buchung_umsetzen", .fehler("22023", "Die Buchung liegt schon dort."))
        await umsetzen()
        let grund = "Grund fürs Umsetzen, freiwillig"
        await rolleZu(grund)
        let geschrieben = await buehne.tippeText("Regen", feld: grund)
        XCTAssertTrue(geschrieben, "\(buehne.texte())")
        let feld = buehne.aktivesFeld
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        // Wie die Autokorrektur, wenn die Tastatur zugeht. Der Grund fuers Nein geht damit nicht verloren.
        feld?.insertText(" ")
        await buehne.atme()
        a.setze("tagesplan", Self.verlegt())
        antwort.leave()
        await sieht("Die Buchung liegt schon dort.")
        XCTAssertTrue(blattOffen, "Ohne verlorene Antwort davor bleibt ein Nein ein Nein.")
        XCTAssertEqual(haptik, [.error])
        XCTAssertEqual(angesagt, ["Die Buchung liegt schon dort."])
        buehne.raeumeAb()

        a.setze("tagesplan", Self.plan())
        a.setze("buchung_umsetzen") { [a] _ in
            a.setze("tagesplan", .netzfehler(.notConnectedToInternet))
            return .netzfehler(.networkConnectionLost)
        }
        await umsetzen()
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await sieht(Self.umsetzenOffen)
        await gelesen("Hierhin umsetzen")
        a.setze("tagesplan", Self.verlegt())
        a.setze("buchung_umsetzen", .fehler("22023", "Die Buchung liegt schon dort."))
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await blattZu()
        await sieht("Die Buchung ist umgesetzt.")
    }

    /// Ein bestaetigter Umzug beendet, was davor offen blieb: Das naechste Nein ist wieder ein Nein.
    func testBestaetigterUmzugBeendetDenVersuchDavor() async {
        a.setze("tagesplan", Self.plan())
        a.setze("buchung_umsetzen") { [a] _ in
            a.setze("tagesplan", .netzfehler(.notConnectedToInternet))
            return .netzfehler(.networkConnectionLost)
        }
        await umsetzen()
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await sieht(Self.umsetzenOffen)
        a.setze("tagesplan", Self.verlegt(Self.platz5))
        a.setze("buchung_umsetzen", .leer)
        await gelesen("Hierhin umsetzen")
        await rolleZu("Platz 5")
        XCTAssertTrue(buehne.tippe("Platz 5"))
        await sieht("Platz 5 · ")
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await blattZu()
        await sieht("Die Buchung ist umgesetzt.")

        await erreicht("Neuer Plan") { self.buehne.tippe("Platz 5, 10:00", genau: false) }
        await erreicht("Umsetzen") { self.frei("Umsetzen") }
        await buehne.atme(0.6)
        XCTAssertTrue(buehne.tippe("Umsetzen"))
        await erreicht("Hierhin umsetzen") { self.frei("Hierhin umsetzen") }
        await buehne.atme(0.6)
        await rolleZu("Platz 2")
        XCTAssertTrue(buehne.tippe("Platz 2"))
        await sieht("Platz 2 · ")
        a.setze("buchung_umsetzen") { [a] _ in
            a.setze("tagesplan", Self.verlegt())
            return .fehler("22023", "Die Buchung liegt schon dort.")
        }
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await sieht("Die Buchung liegt schon dort.")
        XCTAssertTrue(blattOffen)
        XCTAssertEqual(a.aufrufe("buchung_umsetzen").map { $0.werte["p_platz"] as? String }, [Self.platz2, Self.platz5, Self.platz2])
    }

    /// Nachgesehen wird am Zieltag, nicht am Tag der Buchung.
    func testUmsetzenAufEinenAnderenTag() async {
        a.setze("tagesplan") { $0.text("p_tag") == Self.uebermorgen ? .json("[]") : Self.plan() }
        a.setze("buchung_umsetzen") { [a] _ in
            a.setze("tagesplan") { $0.text("p_tag") == Self.uebermorgen ? Self.verlegt(tag: Self.uebermorgen) : Self.plan(ohne: "0001") }
            return .netzfehler(.networkConnectionLost)
        }
        await umsetzen()
        XCTAssertTrue(buehne.tippe(PlaetzeLogik.lesbar(Self.uebermorgen)), "\(buehne.texte())")
        await sieht("Platz 2 · \(PlaetzeLogik.tagText(Self.uebermorgen)), 10:00")
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await blattZu()
        await sieht("Die Buchung ist umgesetzt.")
        let beginn = a.letzte("buchung_umsetzen")?["p_beginn"] as? String
        XCTAssertEqual(beginn.flatMap(Zeit.datum), Zeit.berlinTime(day: Self.uebermorgen, minutes: 600))
    }

    /// Schnell durch die Tage getippt: Eine alte Antwort, die spaeter kommt, nimmt das Ziel aus dem neueren Plan nicht weg.
    func testAlterPlanKommtZuSpaet() async {
        let gruppe = DispatchGroup()
        gruppe.enter()
        a.setze("tagesplan") {
            guard $0.text("p_tag") == Self.uebermorgen else { return Self.plan() }
            let beginn = Zeit.berlinTime(day: Self.uebermorgen, minutes: 600)
            let vergeben = ["platz_id": Self.platz2, "beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600)]
            return .unterwegs(gruppe) { Self.plan(Self.buchung("ff", vergeben)) }
        }
        await umsetzen()
        XCTAssertTrue(buehne.tippe(PlaetzeLogik.lesbar(Self.uebermorgen)), "\(buehne.texte())")
        await erreicht("Anfrage") { self.a.aufrufe("tagesplan").contains { $0.text("p_tag") == Self.uebermorgen } }
        a.setze("tagesplan") { $0.text("p_tag") == Self.uebermorgen ? .json("[]") : Self.plan() }
        XCTAssertTrue(buehne.tippe(PlaetzeLogik.lesbar(Self.morgen)), "\(buehne.texte())")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe(PlaetzeLogik.lesbar(Self.uebermorgen)), "\(buehne.texte())")
        await sieht("Platz 2 · \(PlaetzeLogik.tagText(Self.uebermorgen)), 10:00")
        gruppe.leave()
        await buehne.atme(1)
        XCTAssertTrue(platzGewaehlt, "\(buehne.texte())")
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        XCTAssertEqual(a.letzte("buchung_umsetzen")?["p_platz"] as? String, Self.platz2)
        let beginn = a.letzte("buchung_umsetzen")?["p_beginn"] as? String
        XCTAssertEqual(beginn.flatMap(Zeit.datum), Zeit.berlinTime(day: Self.uebermorgen, minutes: 600))
    }

    /// Laedt ein schon bekannter Tag nicht neu, steht das neben der Liste, und waehlen laesst sich weiter. Fehlte auch dem
    /// Umsetzen die Antwort, steht das nur unten.
    func testLadefehlerNebenDemAltenPlan() async {
        func waehle(_ tag: String) async {
            XCTAssertTrue(buehne.tippe(PlaetzeLogik.lesbar(tag)), "\(buehne.texte())")
            await sieht("Platz 2 · \(PlaetzeLogik.tagText(tag)), 10:00")
        }
        func plan(_ antwort: Attrappe.Antwort) { a.setze("tagesplan") { $0.text("p_tag") == Self.uebermorgen ? antwort : Self.plan() } }
        // Jedes Mal neu: Die Liste hebt eine entfernte Zeile unsichtbar auf.
        for (antwort, grund, daneben) in [
            (nil, nil, 1), (.fehler("P0001", "Das geht nicht mehr."), "Das geht nicht mehr.", 1), (.netzfehler(.timedOut), Self.umsetzenOffen, 0),
        ] as [(Attrappe.Antwort?, String?, Int)] {
            plan(.json("[]"))
            await umsetzen()
            await waehle(Self.uebermorgen)
            plan(.netzfehler(.notConnectedToInternet))
            if let antwort, let grund {
                a.setze("buchung_umsetzen", antwort)
                await sende("Hierhin umsetzen", "buchung_umsetzen")
                await sieht(grund)
                await gelesen("Hierhin umsetzen")
            } else {
                await waehle(Self.morgen)
                await waehle(Self.uebermorgen)
                await sieht(Self.keineVerbindung)
            }
            await buehne.atme(0.5)
            XCTAssertEqual(buehne.knoten().filter { $0.label == Self.keineVerbindung }.count, daneben, "\(grund ?? "Tag"): \(buehne.texte())")
            XCTAssertTrue(buehne.tippe("Platz 3"))
            await sieht("Platz 3 · \(PlaetzeLogik.tagText(Self.uebermorgen)), 10:00")
            XCTAssertTrue(frei("Hierhin umsetzen"))
            buehne.raeumeAb()
        }
    }

    /// Gleich nach „keine Antwort“ ein neuer Tag, und auch dessen Plan laedt nicht: Dann steht das da, sonst bliebe es leer.
    func testLadefehlerOhneListe() async {
        a.setze("tagesplan") { $0.text("p_tag") == Self.uebermorgen ? .netzfehler(.notConnectedToInternet) : Self.plan() }
        a.setze("buchung_umsetzen", .netzfehler(.timedOut))
        await umsetzen()
        await sende("Hierhin umsetzen", "buchung_umsetzen")
        await sieht(Self.umsetzenOffen)
        XCTAssertTrue(buehne.tippe(PlaetzeLogik.lesbar(Self.uebermorgen)), "\(buehne.texte())")
        await sieht(Self.keineVerbindung)
        XCTAssertFalse(frei("Hierhin umsetzen"))
    }

    /// Hin und gleich wieder zurueck, bevor etwas gezeichnet ist: Ein Tipp auf einen Platz waehlt ihn trotzdem.
    func testPlatzNachSchnellemTagwechsel() async {
        a.setze("tagesplan") { $0.text("p_tag") == Self.uebermorgen ? .json("[]") : Self.plan() }
        await umsetzen()
        let tage = [Self.uebermorgen, Self.morgen].map { tag in buehne.knoten().last { $0.label == PlaetzeLogik.lesbar(tag) } }
        for tag in tage { XCTAssertEqual(tag?.objekt.accessibilityActivate(), true) }
        await buehne.atme(0.5)
        XCTAssertTrue(buehne.tippe("Platz 3"))
        await sieht("Platz 3 · ")
        XCTAssertTrue(frei("Hierhin umsetzen"))
    }

    /// Bei fremden Buchungen ist der Grund Pflicht. Ein Zeilenumbruch ist keiner: Er ginge gar nicht mit hinaus.
    func testZeilenumbruchIstKeinGrund() async {
        let fremd = Self.buchung("01", ["platz_id": Self.platz1, "ist_eigene": false, "bucher_name": "Erika Sommer"])
        a.setze("tagesplan", Self.plan(ohne: "0001", fremd))
        await karte("Platz 1, 10:00", platzrechte: true, knopf: "Umsetzen")
        XCTAssertTrue(buehne.tippe("Umsetzen"))
        await sieht("Platz 2 · ")
        await rolleZu("Grund fürs Umsetzen")
        for (text, geht) in [("\n", false), ("Regen", true)] {
            let da = await buehne.tippeText(text, feld: "Grund fürs Umsetzen")
            XCTAssertTrue(da)
            await buehne.atme(0.3)
            XCTAssertEqual(frei("Hierhin umsetzen"), geht, text)
        }
    }

    /// Nicht am Text „Neu“ zu erkennen: Die Liste hebt eine entfernte Zeile unsichtbar auf.
    private var platzGewaehlt: Bool { buehne.knoten().contains { $0.label.hasPrefix("Platz") && $0.merkmale.contains(.selected) } }

    /// Neu geladen und das Ziel vergeben: Dann ist nichts gewaehlt, auch wenn anderes frei ist. Wird es wieder frei, waehlt
    /// die App es nicht von selbst zurueck.
    func testZielWechseltNieVonSelbst() async throws {
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        a.setze("tagesplan", Self.plan(Self.buchung("ff", ["platz_id": Self.platz2])))
        let m = PlaetzeModell(a.sitzung())
        m.datum = Self.morgen
        await m.laden()
        let b = try XCTUnwrap(m.belegung.first { $0.belegungId.hasSuffix("0001") })
        buehne.zeige(Buchungsblatt(modell: m, fenster: .verwalten(belegung: b, platzName: "Platz 1", tag: Self.morgen)))
        await sieht("Umsetzen")
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.tippe("Umsetzen"))
        // Platz 2 hat um 10 Uhr nichts frei: Vorgewaehlt ist sein erster freier Beginn.
        let vorschlag = "Platz 2 · \(PlaetzeLogik.tagText(Self.morgen)), "
        await sieht(vorschlag)
        let gewaehlt = try XCTUnwrap(buehne.texte().first { $0.contains(vorschlag) })
        // Jetzt waere die eigene Zeit frei. Die Vorauswahl bleibt trotzdem.
        a.setze("tagesplan", Self.plan())
        await m.laden(still: true)
        await buehne.atme(0.3)
        XCTAssertTrue(buehne.enthaelt(gewaehlt), "\(buehne.texte())")

        XCTAssertTrue(buehne.tippe("Platz 5"))
        await sieht("Platz 5 · ")
        XCTAssertTrue(frei("Hierhin umsetzen"))
        let vergeben = Self.plan(Self.buchung("ff", ["beginn": Self.buchung()["beginn"]!]))
        for plan in [vergeben, Self.plan()] {
            a.setze("tagesplan", plan)
            await m.laden(still: true)
            await buehne.atme(0.3)
            XCTAssertFalse(frei("Hierhin umsetzen"), "\(buehne.texte())")
            XCTAssertFalse(platzGewaehlt, "\(buehne.texte())")
        }
        XCTAssertTrue(buehne.tippe("Platz 5"))
        await erreicht("neu gewählt") { self.frei("Hierhin umsetzen") }
        XCTAssertTrue(buehne.enthaelt("Platz 5 · "))
    }

    /// Nach einem Nein laedt der Plan neu, auch der eines anderen Tags. Der Grund bleibt dabei stehen.
    func testZielNachNeinVergeben() async {
        for tag in [Self.morgen, Self.uebermorgen] {
            a.setze("tagesplan") { .json($0.text("p_tag") == Self.uebermorgen ? "[]" : Self.text(Self.plan())) }
            a.setze("buchung_umsetzen") { [a] _ in
                a.setze("tagesplan") { anfrage in
                    let beginn = Zeit.berlinTime(day: tag, minutes: 600)
                    let dort = Self.buchung("ff", ["platz_id": Self.platz2, "beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600)])
                    return anfrage.text("p_tag") == tag ? Self.plan(dort) : Self.plan()
                }
                return .fehler("23P01", "Dieser Platz ist zu der Zeit bereits belegt.", status: 409)
            }
            await umsetzen()
            if tag != Self.morgen {
                XCTAssertTrue(buehne.tippe(PlaetzeLogik.lesbar(tag)))
                await sieht("Platz 2 · \(PlaetzeLogik.tagText(tag)), 10:00")
            }
            await sende("Hierhin umsetzen", "buchung_umsetzen")
            await sieht("Dieser Platz ist zu der Zeit bereits belegt.")
            await erreicht("\(tag): nichts gewählt") { !self.frei("Hierhin umsetzen") && !self.platzGewaehlt }
            XCTAssertTrue(buehne.enthaelt("Dieser Platz ist zu der Zeit bereits belegt."))
            buehne.raeumeAb()
        }
    }

    private nonisolated static func text(_ antwort: Attrappe.Antwort) -> String {
        if case let .json(text, _) = antwort { text } else { "" }
    }

    /// „Zurueck“ geht waehrend der Anfrage. Das Ergebnis kommt auf der Karte an: Der Grund steht dort, ein Erfolg schliesst sie.
    func testZurueckWaehrendDesUmsetzens() async {
        for (klappt, imGehen) in [(false, false), (false, true), (true, false)] {
            let antwort = warteschlange("buchung_umsetzen", klappt ? .leer : .fehler("P0001", "Das geht nicht mehr."))
            await umsetzen()
            await sende("Hierhin umsetzen", "buchung_umsetzen")
            await erreicht("Eingaben gesperrt") { !self.frei("Platz 5") }
            if imGehen {
                await zurueck(animiert: true) { antwort.leave() }
            } else {
                await zurueck()
                XCTAssertFalse(frei("Bearbeiten"), "Solange etwas läuft, geht nichts Zweites hinaus.")
                antwort.leave()
            }
            if klappt {
                await blattZu()
                await sieht("Die Buchung ist umgesetzt.")
            } else {
                await sieht("Das geht nicht mehr.")
                XCTAssertTrue(blattOffen)
                await erreicht("Karte wieder frei") { self.frei("Bearbeiten") }
            }
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.error, .error, .success])
        XCTAssertEqual(angesagt.filter { $0 != "Wird geladen" }, ["Das geht nicht mehr.", "Das geht nicht mehr."])
    }

    /// Zurueck auf die Karte, wie der Knopf „Zurueck“.
    private func zurueck(animiert: Bool = false, line: UInt = #line, dabei: () -> Void = {}) async {
        func alle(_ c: UIViewController) -> [UIViewController] { [c] + c.children.flatMap(alle) }
        let leiste = buehne.fenster.rootViewController?.presentedViewController.map(alle)?.lazy.compactMap { $0 as? UINavigationController }.first
        XCTAssertNotNil(leiste?.popViewController(animated: animiert), line: line)
        dabei()
        await sieht("Teilen", line: line)
        await buehne.atme(0.5)
    }

    // MARK: - Mitspieler

    /// Das Doppel zum Bearbeiten offen, mit einem Gast mehr.
    private func bearbeite(gast: Bool = true, gross: Bool = false, line: UInt = #line) async {
        await karte("Platz 5, 10:00", knopf: "Spielform", gross: gross, line: line)
        XCTAssertTrue(buehne.tippe("Bearbeiten"), line: line)
        await erreicht("Fertig", line: line) { self.frei("Fertig") }
        await buehne.atme(0.6)
        if gast { await mitGast(line: line) }
    }

    private func mitGast(line: UInt = #line) async {
        await rolleZu("Gast · 10,00", line: line)
        XCTAssertTrue(buehne.tippe("Gast · 10,00", genau: false), line: line)
        await buehne.atme(0.3)
    }

    private func gesendeteGaeste() -> [Int] {
        a.aufrufe("buchung_mitspieler_setzen").map { ($0.werte["p_gaeste"] as? [String])?.count ?? -1 }
    }

    func testMitspielerSpeichern() async {
        a.setze("tagesplan", Self.doppel())
        await bearbeite()
        await sende("Fertig", "buchung_mitspieler_setzen")
        await blattZu()
        await sieht("Mitspieler aktualisiert.")
        XCTAssertEqual(gesendeteGaeste(), [2])
        XCTAssertEqual(haptik, [.success])
        XCTAssertEqual(angesagt, [], "Die Leiste liest sich selbst vor.")
    }

    func testDoppeltippSpeichertEinmal() async {
        a.setze("tagesplan", Self.doppel())
        a.setze("buchung_mitspieler_setzen", .spaeter("", nach: 0.3))
        await bearbeite()
        buehne.tippe("Fertig")
        buehne.tippe("Fertig")
        await blattZu()
        XCTAssertEqual(gesendeteGaeste(), [2])
    }

    /// Was der neue Plan zeigt, entscheidet: das Gesendete, den Stand von vorher oder etwas Drittes.
    func testMitspielerOhneAntwort() async {
        let namenlos: [String: Any] = ["bucher_id": NSNull(), "bucher_name": NSNull(), "gaeste": [String](), "ist_eigene": false]
        let faelle: [(String, Attrappe.Antwort, String?)] = [
            ("gespeichert", Self.doppel(gaeste: 2), nil), ("Stand von vorher", Self.doppel(), Self.keineVerbindung),
            ("jemand dazu", Self.doppel(dazu: [Self.erika]), Self.inzwischen), ("jemand weg", Self.doppel(gaeste: 0), Self.inzwischen),
            ("kein Plan", .netzfehler(.notConnectedToInternet), Self.speichernOffen),
            ("Buchung fehlt", Self.plan(), Self.speichernOffen), ("Namen verborgen", Self.doppel(namenlos), Self.speichernOffen),
        ]
        for (fall, danach, grund) in faelle {
            a.setze("tagesplan", Self.doppel())
            a.setze("buchung_mitspieler_setzen") { [a] _ in
                a.setze("tagesplan", danach)
                return .netzfehler(.networkConnectionLost)
            }
            await bearbeite()
            await sende("Fertig", "buchung_mitspieler_setzen")
            if let grund {
                await sieht(grund)
                XCTAssertTrue(blattOffen, fall)
                XCTAssertFalse(buehne.enthaelt("Mitspieler aktualisiert."), fall)
            } else {
                await blattZu()
                await sieht("Mitspieler aktualisiert.")
            }
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success] + Array(repeating: .error, count: 6))
    }

    /// Eine Seite mit Status 200 ist kein Erfolg.
    func testHtmlIstKeinErfolg() async {
        a.setze("tagesplan", Self.doppel())
        a.setze("buchung_mitspieler_setzen", Self.html)
        await bearbeite()
        await sende("Fertig", "buchung_mitspieler_setzen")
        await sieht(DbFehler.allgemeinerFehlerText)
        XCTAssertTrue(blattOffen)
        XCTAssertFalse(buehne.enthaelt("Mitspieler aktualisiert."))
    }

    /// Fehlte eine Antwort, kommt vor dem naechsten Versuch der Plan. Hat sich dort jemand eingetragen oder laedt er nicht,
    /// geht nichts hinaus: Die Liste ersetzt die ganze Besetzung.
    func testZweiterVersuchSiehtErstNach() async {
        a.setze("tagesplan", Self.doppel())
        a.setze("buchung_mitspieler_setzen", .netzfehler(.timedOut))
        await bearbeite()
        await sende("Fertig", "buchung_mitspieler_setzen")
        await sieht(Self.keineVerbindung)
        for (plan, grund) in [(Self.doppel(dazu: [Self.erika]), Self.inzwischen), (.netzfehler(.timedOut), Self.speichernOffen)] {
            a.setze("tagesplan", plan)
            await gelesen("Fertig")
            XCTAssertTrue(buehne.tippe("Fertig"))
            await sieht(grund)
        }
        XCTAssertEqual(gesendeteGaeste(), [2], "Sonst wäre Erika wieder ausgetragen.")
        // Steht wieder der Stand von vorher im Plan, darf es hinaus.
        a.setze("tagesplan", Self.doppel())
        a.setze("buchung_mitspieler_setzen", .leer)
        await gelesen("Fertig")
        await sende("Fertig", "buchung_mitspieler_setzen")
        await blattZu()
        XCTAssertEqual(gesendeteGaeste(), [2, 2])
    }

    /// Dieselbe Buchung als Karte aus „Deine Termine“, also aus der anderen Ansicht des Tabs.
    private func oeffneAusTerminen(line: UInt = #line) async throws {
        a.setze("meine_buchungen", json: Beispiel.veraendert("meine_buchungen") { zeilen in
            [zeilen[0].merging(Self.buchung().filter { ["belegung_id", "beginn", "ende"].contains($0.key) }) { $1 }]
        })
        zustand.oeffne(.spiele(offeneZuerst: false))
        await sieht("Deine Termine", line: line)
        let termin = { self.buehne.knoten().first { $0.label.hasPrefix("Morgen, 10:00 – 11:00") }?.objekt.accessibilityFrame }
        await erreicht("Termin", line: line) { termin() != nil }
        await buehne.atme(0.5)
        let ort = try XCTUnwrap(termin(), line: line)
        try Finger(auf: CGPoint(x: ort.midX, y: ort.midY), in: buehne.fenster).hoch()
        await erreicht("Karte", line: line) { self.buehne.knoten().contains { $0.label == "Bearbeiten" } }
    }

    /// Die erste Karte wartet noch auf ihre Antwort, da oeffnet man die Buchung aus „Deine Termine“: Bearbeiten geht erst
    /// danach. Sonst schaltete die erste eine Suche wieder ein, die hier gerade ausging.
    func testZweiteKarteWartetAufDieErste() async throws {
        a.setze("tagesplan", Self.doppel(gaeste: 2, Self.sucht))
        let antwort = warteschlange("buchung_mitspieler_setzen", .netzfehler(.timedOut))
        await bearbeite(gast: false)
        await rolleZu("Gast entfernen")
        XCTAssertTrue(buehne.tippe("Gast entfernen"))
        await buehne.atme(0.3)
        await aendereSuche(Self.suchen[1])
        await sende("Fertig", "buchung_mitspieler_setzen")
        await erreicht("Schließen") { self.buehne.tippe("Schließen") }
        await blattZu()
        a.setze("tagesplan", Self.doppel(gaeste: 1, Self.sucht))
        try await oeffneAusTerminen()
        await buehne.atme(0.6)
        XCTAssertFalse(frei("Bearbeiten"), "Solange etwas läuft, geht nichts Zweites hinaus.")
        antwort.leave()
        await erreicht("Bearbeiten") { self.a.aufrufe("buchung_suche_setzen").count == 1 && self.frei("Bearbeiten") }
        XCTAssertTrue(buehne.tippe("Bearbeiten"))
        await erreicht("Fertig") { self.frei("Fertig") }
        await buehne.atme(0.6)
        await aendereSuche(Self.suchen[2])
        await sende("Fertig", "buchung_suche_setzen")
        await blattZu()
        XCTAssertEqual(a.aufrufe("buchung_suche_setzen").map { $0.werte["p_sucht"] as? Bool }, [true, false])
    }

    /// Dasselbe, wenn man das Blatt schliesst und die Buchung neu oeffnet, auch aus „Deine Termine“.
    func testNachDemWiederoeffnenSiehtErstNach() async throws {
        // Zuletzt kam der erste Versuch doch noch an, die Karte zeigt ihn aber nicht.
        for (ausTerminen, danach) in [(false, nil), (true, nil), (false, 2)] as [(Bool, Int?)] {
            a.setze("tagesplan", Self.doppel())
            a.setze("buchung_mitspieler_setzen", .netzfehler(.timedOut))
            let bisher = gesendeteGaeste().count
            await bearbeite()
            await sende("Fertig", "buchung_mitspieler_setzen")
            await sieht(Self.keineVerbindung)
            await verwerfen()
            if ausTerminen { try await oeffneAusTerminen() } else {
                await buehne.atme(0.5)
                XCTAssertTrue(buehne.tippe("Platz 5, 10:00", genau: false))
            }
            await erreicht("Karte") { self.frei("Bearbeiten") }
            await buehne.atme(0.6)
            // Erst nach dem Oeffnen traegt sich Erika ein.
            a.setze("tagesplan", danach.map { Self.doppel(gaeste: $0) } ?? Self.doppel(dazu: [Self.erika]))
            XCTAssertTrue(buehne.tippe("Bearbeiten"))
            await erreicht("Fertig") { self.frei("Fertig") }
            if danach == nil { await mitGast() } else {
                await rolleZu("Gast entfernen")
                XCTAssertTrue(buehne.tippe("Gast entfernen"))
                await buehne.atme(0.3)
            }
            for _ in 1...2 {
                await gelesen("Fertig")
                let ergebnisse = haptik.count
                XCTAssertTrue(buehne.tippe("Fertig"))
                await erreicht("Ergebnis") { self.haptik.count > ergebnisse }
                await sieht(Self.inzwischen)
            }
            XCTAssertEqual(gesendeteGaeste().count, bisher + 1, "aus Terminen: \(ausTerminen)")
            buehne.raeumeAb()
        }
    }

    /// Speichert das Doppel mit einem Gast aus einer eigenen Ansicht, ohne Oberflaeche. Sagt, ob der ✓ etwas annahm.
    @discardableResult
    private func speichere(gaeste: Int, dazu: [String] = [], _ sitzung: Sitzung, _ zustand: PlaetzeZustand) -> Bool {
        let (m, vorgang) = (PlaetzeModell(sitzung, zustand), Vorgang())
        let b = try! JSONDecoder().decode(TagesBelegung.self, from: JSONSerialization.data(withJSONObject: Self.buchung()))
        m.datum = Self.morgen
        func stand(_ mitglieder: [String], _ gaeste: Int) -> Kartenstand {
            Kartenstand(besetzung: Besetzung(mitglieder, Array(repeating: "Gast", count: gaeste)), suche: nil)
        }
        m.bearbeitungSpeichern(vorgang, b, alt: stand([], 1), neu: stand(dazu, gaeste)) { _ in }
        return vorgang.laeuft
    }

    /// Dieselbe Buchung aus zwei Ansichten: Solange die eine sendet oder erst nachsieht, geht aus der anderen nichts hinaus.
    /// Danach sieht auch die andere erst nach, bis eine Antwort kam.
    func testZweiAnsichtenNacheinander() async {
        let (sitzung, zustand) = (a.sitzung(), PlaetzeZustand())
        let (mitErika, kein) = (Self.doppel(dazu: [Self.erika]), Attrappe.Antwort.netzfehler(.timedOut))
        a.setze("tagesplan", kein)
        let sendet = warteschlange("buchung_mitspieler_setzen", kein)
        XCTAssertTrue(speichere(gaeste: 2, sitzung, zustand))
        await erreicht("sendet") { self.gesendeteGaeste() == [2] }
        XCTAssertFalse(speichere(gaeste: 1, dazu: [Self.erika], sitzung, zustand))
        sendet.leave()
        await erreicht("ohne Antwort") { self.haptik == [.error] && self.a.aufrufe("tagesplan").count == 2 }

        // Auch ein Nein danach laesst den ersten Versuch offen.
        a.setze("buchung_mitspieler_setzen", .fehler("P0001", "Das geht nicht mehr."))
        let siehtNach = warteschlange("tagesplan", Self.doppel())
        XCTAssertTrue(speichere(gaeste: 3, sitzung, zustand))
        await erreicht("sieht nach") { self.a.aufrufe("tagesplan").count == 3 }
        XCTAssertFalse(speichere(gaeste: 1, dazu: [Self.erika], sitzung, zustand))
        a.setze("tagesplan", mitErika)
        siehtNach.leave()
        await erreicht("Nein") { self.haptik == [.error, .error] }
        XCTAssertEqual(gesendeteGaeste(), [2, 3])

        a.setze("buchung_mitspieler_setzen", .leer)
        XCTAssertTrue(speichere(gaeste: 2, sitzung, zustand))
        await erreicht("dritter") { self.haptik.count == 3 }
        XCTAssertEqual(gesendeteGaeste(), [2, 3], "Sonst wäre Erika wieder ausgetragen.")
        XCTAssertEqual(haptik, [.error, .error, .error])

        // Bestaetigt: Danach geht es wieder ohne Nachsehen.
        a.setze("tagesplan", Self.doppel())
        for erwartet in [[2, 3, 2], [2, 3, 2, 3]] {
            speichere(gaeste: erwartet.last!, sitzung, zustand)
            await erreicht("\(erwartet)") { self.gesendeteGaeste() == erwartet && self.haptik.count == erwartet.count + 1 }
            a.setze("tagesplan", mitErika)
        }
    }

    /// Steht der eigene Entwurf schon im Plan, sagt das nichts ueber einen anderen, der noch offen ist.
    func testNachsehenHaktNichtsAb() async {
        let (sitzung, zustand) = (a.sitzung(), PlaetzeZustand())
        a.setze("buchung_mitspieler_setzen", .netzfehler(.timedOut))
        for (n, (plan, gaeste, dazu)) in ([
            (.netzfehler(.timedOut), 2, []), (Self.doppel(dazu: [Self.erika]), 1, [Self.erika]), (Self.doppel(gaeste: 2, dazu: [Self.erika]), 3, []),
        ] as [(Attrappe.Antwort, Int, [String])]).enumerated() {
            a.setze("tagesplan", plan)
            speichere(gaeste: gaeste, dazu: dazu, sitzung, zustand)
            await erreicht("Ergebnis \(n)") { self.haptik.count == n + 1 }
        }
        XCTAssertEqual(haptik, [.error, .success, .error])
        XCTAssertEqual(gesendeteGaeste(), [2], "Nur der erste ging hinaus.")
    }

    /// ✕, „Aenderungen verwerfen“, und wenn die Karte dann noch steht, noch einmal ✕. Auf iOS 18 geht sie hier mit der
    /// Rueckfrage zu.
    private func verwerfen(line: UInt = #line) async {
        XCTAssertTrue(buehne.tippe("Abbrechen"), line: line)
        await erreicht("Rückfrage", line: line) { self.buehne.tippeImDialog("Änderungen verwerfen") }
        await erreicht("verworfen", line: line) { !self.blattOffen || self.buehne.tippe("Schließen") }
        await blattZu(line: line)
    }

    /// Ohne verlorene Antwort bleibt ein Nein ein Nein, auch wenn die Besetzung schon so im Plan steht.
    func testNeinBeimSpeichern() async {
        a.setze("tagesplan", Self.doppel())
        a.setze("buchung_mitspieler_setzen") { [a] _ in
            a.setze("tagesplan", Self.doppel(gaeste: 2))
            return .fehler("23514", "Die Spielzeit hat bereits begonnen.")
        }
        await bearbeite()
        await sende("Fertig", "buchung_mitspieler_setzen")
        await sieht("Die Spielzeit hat bereits begonnen.")
        XCTAssertTrue(blattOffen)
        XCTAssertEqual(haptik, [.error])
        XCTAssertEqual(angesagt, ["Die Spielzeit hat bereits begonnen."])
        // Der Grund gilt der alten Eingabe.
        await mitGast()
        XCTAssertFalse(buehne.enthaelt("Die Spielzeit hat bereits begonnen."))
    }

    /// Waehrend der Anfrage steht statt des ✓ der Kreisel, die Eingaben ruhen, und ✕ schliesst ohne Rueckfrage.
    func testWaehrendDesSpeicherns() async {
        for klappt in [true, false] {
            a.setze("tagesplan", Self.doppel())
            let antwort = warteschlange("buchung_mitspieler_setzen", klappt ? .leer : .netzfehler(.timedOut))
            await bearbeite()
            await sende("Fertig", "buchung_mitspieler_setzen")
            await erreicht("Kreisel") { !self.buehne.knoten().contains { $0.label == "Fertig" } }
            XCTAssertFalse(frei("Gast entfernen"), "\(buehne.texte())")
            if !klappt { a.setze("tagesplan", .netzfehler(.timedOut)) }
            XCTAssertTrue(buehne.tippe("Schließen"), "\(buehne.texte())")
            await blattZu()
            antwort.leave()
            await sieht(klappt ? "Mitspieler aktualisiert."
                : "Keine Antwort erhalten. Die Mitspieler sind vielleicht schon gespeichert. Lade neu und sieh zuerst nach.")
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .error])
    }

    // MARK: - Suche

    private static let sucht: [String: Any] = ["sucht_mitspieler": true, "suche_lk_von": NSNull(), "suche_lk_bis": NSNull(), "suche_fuer": NSNull()]
    private static let suchtDamen = sucht.merging(["suche_fuer": "weiblich"]) { $1 }

    private struct Suche {
        let name: String, vorher: [String: Any], tipp: String, nachher: [String: Any], erfolg: String
    }

    private static let suchen = [
        Suche(name: "starten", vorher: [:], tipp: "Mitspieler gesucht", nachher: sucht, erfolg: "Die Buchung steht jetzt bei den offenen Spielen."),
        Suche(name: "ändern", vorher: sucht, tipp: "Damen", nachher: suchtDamen, erfolg: "Die Suche ist geändert."),
        Suche(name: "aus", vorher: sucht, tipp: "Mitspieler gesucht", nachher: [:], erfolg: "Die Buchung ist nicht mehr ausgeschrieben."),
    ]

    private func aendereSuche(_ s: Suche, line: UInt = #line) async {
        await rolleZu(s.tipp, line: line)
        XCTAssertTrue(buehne.tippe(s.tipp, genau: false), line: line)
        await buehne.atme(0.4)
    }

    func testSuche() async {
        for s in Self.suchen {
            a.setze("tagesplan", Self.doppel(s.vorher))
            await bearbeite(gast: false)
            await aendereSuche(s)
            await sende("Fertig", "buchung_suche_setzen")
            await blattZu()
            await sieht(s.erfolg)
            XCTAssertEqual(a.letzte("buchung_suche_setzen")?["p_sucht"] as? Bool, s.nachher["sucht_mitspieler"] as? Bool ?? false)
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.success, .success, .success])
        XCTAssertEqual(gesendeteGaeste(), [])
    }

    /// Steht es so im Plan, gilt es. Sonst „Keine Verbindung“, und ein zweiter Versuch schadet nicht.
    func testSucheOhneAntwort() async {
        for s in Self.suchen {
            a.setze("tagesplan", Self.doppel(s.vorher))
            a.setze("buchung_suche_setzen", .netzfehler(.timedOut))
            await bearbeite(gast: false)
            await aendereSuche(s)
            await sende("Fertig", "buchung_suche_setzen")
            await sieht(Self.keineVerbindung)
            XCTAssertTrue(blattOffen, s.name)
            let danach = Self.doppel(s.nachher)
            a.setze("buchung_suche_setzen") { [a] _ in
                a.setze("tagesplan", danach)
                return .fehler("P0001", "Das geht nicht mehr.")
            }
            await gelesen("Fertig")
            await sende("Fertig", "buchung_suche_setzen")
            await blattZu()
            await sieht(s.erfolg)
            buehne.raeumeAb()
        }
        XCTAssertEqual(haptik, [.error, .success, .error, .success, .error, .success])
    }

    /// Nach einer fehlenden Antwort zurueckgestellt: Vielleicht laeuft die Suche schon, also geht das Aus hinaus.
    func testSucheZurueckgestellt() async {
        let s = Self.suchen[0]
        a.setze("tagesplan", Self.doppel())
        a.setze("buchung_suche_setzen", .netzfehler(.timedOut))
        await bearbeite(gast: false)
        await aendereSuche(s)
        await sende("Fertig", "buchung_suche_setzen")
        await sieht(Self.keineVerbindung)
        await gelesen("Fertig")
        await aendereSuche(s)
        a.setze("buchung_suche_setzen", .leer)
        await sende("Fertig", "buchung_suche_setzen")
        XCTAssertEqual(a.letzte("buchung_suche_setzen")?["p_sucht"] as? Bool, false)
        await blattZu()
    }

    // MARK: - Mitspieler und Suche zusammen

    private func beides(line: UInt = #line) async {
        a.setze("tagesplan", Self.doppel())
        await bearbeite(line: line)
        await aendereSuche(Self.suchen[0], line: line)
    }

    func testBeidesZusammen() async {
        await beides()
        await sende("Fertig", "buchung_suche_setzen")
        await blattZu()
        await sieht("Gespeichert.")
        XCTAssertEqual(a.rpcs.filter { $0.hasPrefix("buchung_") }, ["buchung_mitspieler_setzen", "buchung_suche_setzen"])
        XCTAssertEqual(haptik, [.success])
    }

    /// Nur die Suche scheitert oder bleibt offen: Der Grund sagt es, und der naechste ✓ schickt nur noch sie.
    func testNurDieSucheScheitert() async {
        for (antwort, grund) in [
            (Attrappe.Antwort.fehler("P0001", "Das geht nicht mehr."), "Die Mitspieler sind gespeichert, die Suche nicht: Das geht nicht mehr."),
            (.netzfehler(.timedOut), "Die Mitspieler sind gespeichert, die Suche vielleicht nicht: \(Self.keineVerbindung)"),
        ] {
            let bisher = gesendeteGaeste().count
            await beides()
            a.setze("buchung_suche_setzen", antwort)
            a.setze("buchung_mitspieler_setzen") { [a] _ in
                a.setze("tagesplan", Self.doppel(gaeste: 2))
                return .leer
            }
            await sende("Fertig", "buchung_suche_setzen")
            await sieht(grund)
            XCTAssertTrue(blattOffen)
            a.setze("buchung_suche_setzen", .leer)
            await gelesen("Fertig")
            await sende("Fertig", "buchung_suche_setzen")
            await blattZu()
            await sieht("Die Buchung steht jetzt bei den offenen Spielen.")
            XCTAssertEqual(gesendeteGaeste().count, bisher + 1)
            buehne.raeumeAb()
        }
    }

    /// Voll besetzt schaltet die Datenbank eine laufende Suche aus. Scheitert danach deren Aenderung, geht sie beim naechsten ✓
    /// wieder mit, auch zurueckgestellt: Sonst staende sie auf der Karte an und waere aus.
    func testLaufendeSucheGehtNachVollerBesetzungWiederMit() async {
        a.setze("tagesplan", Self.doppel(gaeste: 2, Self.sucht))
        a.setze("buchung_mitspieler_setzen") { [a] _ in
            a.setze("tagesplan", Self.doppel(gaeste: 3))
            return .leer
        }
        a.setze("buchung_suche_setzen", .fehler("P0001", "Es ist kein Platz mehr frei."))
        await bearbeite()
        await aendereSuche(Self.suchen[1])
        await sende("Fertig", "buchung_suche_setzen")
        await sieht("Die Mitspieler sind gespeichert, die Suche nicht: Es ist kein Platz mehr frei.")
        await gelesen("Fertig")
        await rolleZu("Gast entfernen")
        XCTAssertTrue(buehne.tippe("Gast entfernen"))
        await buehne.atme(0.3)
        await rolleZu("Damen")
        XCTAssertTrue(buehne.tippe("Alle"), "\(buehne.texte())")
        await buehne.atme(0.4)
        a.setze("buchung_suche_setzen", .leer)
        await sende("Fertig", "buchung_suche_setzen")
        await blattZu()
        await sieht("Gespeichert.")
        XCTAssertEqual(gesendeteGaeste(), [3, 2])
        XCTAssertEqual(a.letzte("buchung_suche_setzen")?["p_sucht"] as? Bool, true)
        XCTAssertNil(a.letzte("buchung_suche_setzen")?["p_fuer"] as? String)
    }

    /// Ein Nein zum Ausschalten heisst: Sie laeuft noch. Zurueckgestellt geht sie nicht noch einmal hinaus.
    func testNeinZumAusschalten() async {
        a.setze("tagesplan", Self.doppel(gaeste: 2, Self.sucht))
        a.setze("buchung_suche_setzen", .fehler("P0001", "Ohne Suche braucht „Doppel“ mindestens 3 Spieler."))
        await bearbeite(gast: false)
        await rolleZu("Gast entfernen")
        XCTAssertTrue(buehne.tippe("Gast entfernen"))
        await buehne.atme(0.3)
        await aendereSuche(Self.suchen[2])
        await sende("Fertig", "buchung_suche_setzen")
        await sieht("Die Mitspieler sind gespeichert, die Suche nicht: Ohne Suche braucht „Doppel“ mindestens 3 Spieler.")
        await gelesen("Fertig")
        await aendereSuche(Self.suchen[2])
        XCTAssertTrue(buehne.tippe("Fertig"))
        // Nicht am Wort „Bearbeiten“ zu erkennen, so heisst auch der Titel.
        await erreicht("Karte") { !self.buehne.knoten().contains { ["Abbrechen", "Fertig"].contains($0.label) } }
        await buehne.atme(0.5)
        XCTAssertFalse(buehne.enthaelt("Fertig"), "\(buehne.texte())")
        XCTAssertEqual(a.aufrufe("buchung_suche_setzen").count, 1)
    }

    /// Nach einem Teilerfolg ersetzt die Karte die Liste noch einmal: Hat sich inzwischen jemand eingetragen oder laedt der Plan
    /// nicht, geht nichts hinaus. Eine Antwort fehlte dabei nie.
    func testKorrekturNachTeilerfolgSiehtErstNach() async {
        for (plan, grund) in [
            (Self.doppel(dazu: [Self.erika], Self.sucht), "Die Besetzung hat sich inzwischen geändert. Schließe das Blatt, lade neu und sieh zuerst nach."),
            (.netzfehler(.timedOut), Self.keineVerbindung),
        ] {
            let bisher = gesendeteGaeste().count
            a.setze("tagesplan", Self.doppel(gaeste: 2, Self.sucht))
            a.setze("buchung_mitspieler_setzen") { [a] _ in
                a.setze("tagesplan", plan)
                return .leer
            }
            a.setze("buchung_suche_setzen", .fehler("P0001", "Das geht nicht mehr."))
            await bearbeite(gast: false)
            await rolleZu("Gast entfernen")
            XCTAssertTrue(buehne.tippe("Gast entfernen"))
            await buehne.atme(0.3)
            await aendereSuche(Self.suchen[2])
            await sende("Fertig", "buchung_suche_setzen")
            await sieht("Die Mitspieler sind gespeichert, die Suche nicht: Das geht nicht mehr.")
            await gelesen("Fertig")
            await mitGast()
            let ergebnisse = haptik.count
            XCTAssertTrue(buehne.tippe("Fertig"))
            await erreicht("Ergebnis") { self.haptik.count > ergebnisse }
            await sieht(grund)
            XCTAssertFalse(buehne.enthaelt("Keine Antwort erhalten."), "\(buehne.texte())")
            XCTAssertEqual(Array(gesendeteGaeste().dropFirst(bisher)), [1], "Sonst wäre Erika wieder ausgetragen.")
            buehne.raeumeAb()
        }
    }

    /// Voll besetzt ohne Antwort: Vielleicht hat die Datenbank die Suche schon ausgeschaltet. Verkleinert geht sie darum mit.
    /// Derselbe Versuch noch einmal schickt sie nicht: Voll lehnte die Datenbank sie ab.
    func testSucheNachVollerBesetzungOhneAntwort() async {
        for verkleinert in [true, false] {
            let (bisher, suchen) = (gesendeteGaeste().count, a.aufrufe("buchung_suche_setzen").count)
            a.setze("tagesplan", Self.doppel(gaeste: 2, Self.sucht))
            a.setze("buchung_mitspieler_setzen") { [a] _ in
                a.setze("tagesplan", .netzfehler(.timedOut))
                return .netzfehler(.timedOut)
            }
            await bearbeite()
            if verkleinert { await aendereSuche(Self.suchen[2]) }
            await sende("Fertig", "buchung_mitspieler_setzen")
            await sieht(Self.speichernOffen)
            await gelesen("Fertig")
            a.setze("buchung_mitspieler_setzen", .leer)
            if verkleinert {
                a.setze("tagesplan", Self.doppel(gaeste: 3))
                await rolleZu("Gast entfernen")
                XCTAssertTrue(buehne.tippe("Gast entfernen"))
                await buehne.atme(0.3)
                await aendereSuche(Self.suchen[2])
            } else {
                a.setze("tagesplan", Self.doppel(gaeste: 2, Self.sucht))
            }
            await sende("Fertig", "buchung_mitspieler_setzen")
            await blattZu()
            await sieht(verkleinert ? "Gespeichert." : "Mitspieler aktualisiert.")
            XCTAssertEqual(Array(gesendeteGaeste().dropFirst(bisher)), verkleinert ? [3, 2] : [3, 3])
            XCTAssertEqual(a.aufrufe("buchung_suche_setzen").count, suchen + (verkleinert ? 1 : 0))
            if verkleinert { XCTAssertEqual(a.letzte("buchung_suche_setzen")?["p_sucht"] as? Bool, true) }
            buehne.raeumeAb()
        }
    }

    /// Bleiben die Mitspieler offen, geht die Suche nicht hinaus.
    func testMitspielerOffenDannKeineSuche() async {
        await beides()
        a.setze("buchung_mitspieler_setzen") { [a] _ in
            a.setze("tagesplan", .netzfehler(.timedOut))
            return .netzfehler(.timedOut)
        }
        await sende("Fertig", "buchung_mitspieler_setzen")
        await sieht(Self.speichernOffen)
        await buehne.atme(0.5)
        XCTAssertEqual(a.aufrufe("buchung_suche_setzen").count, 0)
    }

    // MARK: - Lesbar

    /// Der Grund steht fest unten und ganz im Bild, auch in der groessten Schrift.
    func testGrundImBild() async throws {
        for gross in [false, true] {
            a.setze("tagesplan", Self.plan())
            a.setze("buchung_umsetzen") { [a] _ in
                a.setze("tagesplan", .netzfehler(.timedOut))
                return .netzfehler(.timedOut)
            }
            await umsetzen(gross: gross)
            await sende("Hierhin umsetzen", "buchung_umsetzen")
            await imBild(Self.umsetzenOffen, "umsetzen\(gross ? "-gross" : "")")
            a.setze("tagesplan", Self.doppel())
            a.setze("buchung_mitspieler_setzen") { [a] _ in
                a.setze("tagesplan", .netzfehler(.timedOut))
                return .netzfehler(.timedOut)
            }
            await bearbeite(gross: gross)
            await sende("Fertig", "buchung_mitspieler_setzen")
            await imBild(Self.speichernOffen, "speichern\(gross ? "-gross" : "")")
        }
    }

    private func imBild(_ grund: String, _ name: String, line: UInt = #line) async {
        await sieht(grund, line: line)
        await buehne.atme(0.5)
        haengeAn(buehne.bild(), name: "plaetze-\(name)")
        XCTAssertNotNil(lage(grund), "\(name): \(String(describing: buehne.knoten().last { $0.label == grund }?.objekt.accessibilityFrame))", line: line)
        buehne.raeumeAb()
    }
}
