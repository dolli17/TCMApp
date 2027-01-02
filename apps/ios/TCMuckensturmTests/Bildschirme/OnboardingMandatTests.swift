import SwiftUI
import XCTest
@testable import TCMuckensturm

/**
 * "Mandat erteilen" samt Freischaltung (OnboardingServerAblaufTest in apps/android). `mandat_erteilen` legt bei jedem
 * Aufruf ein neues Mandat an und widerruft das alte: Deshalb zaehlt hier vor allem, wie oft es hinausgeht.
 */
final class OnboardingMandatTests: OnboardingTestfall {
    private nonisolated static let knopf = "Mandat erteilen"
    private nonisolated static let iban = "DE89370400440532013000"
    private nonisolated static let zustimmung = "Ich erteile dieses Mandat. Als Kontoinhaber oder mit dessen Einverständnis."
    private nonisolated static let kennung = #""c0000000-0000-4000-8000-000000000009""#

    override func setUp() async throws {
        try await super.setUp()
        stand(mandat: false)
        // Die Datenbank: Ab hier nennt mein_onboarding das Mandat.
        a.setze("mandat_erteilen") { [unowned a] _ in Self.stand(a, mandat: true); return .json(Self.kennung) }
    }

    // MARK: Hilfen

    /// Alles vor dem Mandat ist erledigt.
    private nonisolated static func onboarding(mandat: Bool, text: String? = nil, freiwillig: Bool = false) -> String {
        Beispiel.objekt("mein_onboarding-offen") { o in
            let davor = ["passwort", "stammdaten", "rechtliches", "notfallkontakt"] + (mandat ? ["mandat"] : [])
            o["schritte"] = (o["schritte"] as! [[String: Any]]).map {
                var s = $0
                s["erledigt"] = davor.contains(s["schluessel"] as! String)
                if freiwillig, s["schluessel"] as? String == "mandat" { s["pflicht"] = false }
                return s
            }
            if let text {
                var m = o["mandat_vorschau"] as! [String: Any]
                m["mandatstext"] = text
                o["mandat_vorschau"] = m
            }
        }
    }

    private nonisolated static func stand(_ a: Attrappe, mandat: Bool, text: String? = nil) {
        a.setze("mein_onboarding", json: onboarding(mandat: mandat, text: text))
    }

    private func stand(mandat: Bool, text: String? = nil) { Self.stand(a, mandat: mandat, text: text) }

    private var mandate: Int { a.aufrufe("mandat_erteilen").count }

    /// Bis der Schritt fertig ausgefuellt dasteht.
    private func ausgefuellt(iban: String = iban) async {
        buehne.zeige(OnboardingBildschirm().environment(s))
        await erreicht("Formular") { self.buehne.enthaelt("IBAN") }
        for (text, feld) in [("Eva Beispiel", "Kontoinhaber"), (iban, "IBAN")] { await trageEin(text, feld) }
        await stimmeZu()
    }

    private func stimmeZu() async {
        XCTAssertTrue(buehne.tippe(Self.zustimmung))
        await erreicht("Zugestimmt") { self.zugestimmt && self.frei(Self.knopf) }
    }

    private var zugestimmt: Bool { buehne.knoten().contains { $0.label == Self.zustimmung && $0.merkmale.contains(.selected) } }

    /// Der Knopf, wie er gerade heisst, sobald er etwas annimmt.
    private func tippeNochmal() async {
        let namen = [Self.knopf, "Erneut versuchen", "Weiter"]
        await erreicht("Knopf ist frei") { namen.contains(where: self.frei) }
        XCTAssertTrue(buehne.tippe(namen.first(where: frei) ?? Self.knopf))
    }

    /// Nichts ist mehr unterwegs, und der Knopf nimmt wieder etwas an.
    private func ruhe() async {
        await erreicht("Ergebnis") { !self.haptik.isEmpty || !self.angesagt.isEmpty || self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        await buehne.atme(0.8)
    }

    // MARK: Nie ein zweites Mandat

    /// Das Mandat steht, erst danach bricht es ab. Der naechste Tipp holt nur den Rest nach.
    func testNachDemMandatHoltDerNaechsteTippNurDenRest() async {
        a.setze("mandat_erteilen") { [unowned a] _ in
            a.setze("mein_onboarding", .netzfehler(.notConnectedToInternet))
            return .json(Self.kennung)
        }
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await ruhe()
        XCTAssertEqual(mandate, 1)
        XCTAssertTrue(a.aufrufe("onboarding_abschliessen").isEmpty)

        stand(mandat: true)
        await tippeNochmal()
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1, "Das gerade erteilte Mandat bleibt.")
        XCTAssertEqual(a.aufrufe("onboarding_abschliessen").count, 1)
    }

    /// Das Mandat kam an, nur die Antwort nicht. Die App laedt neu und sieht es.
    func testOhneAntwortEntscheidetDerNeueStand() async {
        a.setze("mandat_erteilen") { [unowned a] _ in Self.stand(a, mandat: true); return .netzfehler(.timedOut) }
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1)
    }

    /// Eine Seite von davor mit Status 200 ist keine Antwort der Datenbank.
    func testHtmlGiltNichtAlsMandat() async {
        a.setze("mandat_erteilen", json: Self.html)
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await ruhe()
        XCTAssertFalse(buehne.enthaelt(OnboardingLogik.freigeschaltetTitel), "\(buehne.texte())")
        XCTAssertTrue(a.aufrufe("onboarding_abschliessen").isEmpty)
        XCTAssertTrue(buehne.enthaelt(OnboardingLogik.mandatOffen), "\(buehne.texte())")
    }

    func testHtmlGiltNichtAlsFreischaltung() async {
        a.setze("onboarding_abschliessen", json: Self.html)
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await ruhe()
        XCTAssertFalse(buehne.enthaelt(OnboardingLogik.freigeschaltetTitel), "\(buehne.texte())")
        a.setze("onboarding_abschliessen", json: Self.abgeschlossen)
        await tippeNochmal()
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1)
    }

    func testDoppeltipp() async {
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        buehne.tippe(Self.knopf)
        await erreicht("Freigeschaltet") { self.buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }
        XCTAssertEqual(mandate, 1)
        XCTAssertEqual(a.aufrufe("onboarding_abschliessen").count, 1)
    }

    /// Ohne brauchbare Antwort ist nicht nachgesehen, und dann geht nichts hinaus.
    func testOhneNachsehenGehtNichtsHinaus() async {
        let faelle: [(String, Attrappe.Antwort)] = [
            ("keine Person", .json("{}")), ("null", .json("null")), ("HTML", .json(Self.html)), ("kein Netz", .netzfehler(.notConnectedToInternet)),
            ("leere Person", .json(Beispiel.objekt("mein_onboarding-offen") { $0["person_id"] = NSNull() })),
            ("ohne Stand", .json(Self.onboarding(mandat: true).replacingOccurrences(of: "\"erledigt\"", with: "\"fremd\""))),
        ]
        await ausgefuellt()
        for (fall, antwort) in faelle {
            a.setze("mein_onboarding", antwort)
            let bisher = haptik.count
            await tippeNochmal()
            await erreicht(fall) { self.haptik.count > bisher }
            await buehne.atme(0.8)
            XCTAssertEqual(mandate, 0, fall)
            XCTAssertTrue(buehne.enthaelt("IBAN"), "\(fall): \(buehne.texte())")
        }
    }

    // MARK: Haken

    private var freigeschaltet: Bool { buehne.enthaelt(OnboardingLogik.freigeschaltetTitel) }

    /// Kreis und Haken stehen erst da, dann wechselt die Seite. Zu spueren und zu hoeren ist es zusammen einmal.
    func testHakenDannFreigeschaltet() async {
        let uhr = stelleUhr()
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await uhr.bis(340)
        XCTAssertFalse(frei(Self.knopf))
        XCTAssertEqual(haptik, [])
        await uhr.ablauf(340)
        XCTAssertFalse(freigeschaltet)
        XCTAssertEqual(haptik, [.success])
        haengeAn(buehne.bild(), name: "mandat-haken")
        await uhr.ablauf(240)
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        await buehne.atme(0.5)
        XCTAssertEqual(haptik, [.success])
        XCTAssertEqual(angesagt, [OnboardingLogik.freigeschaltetTitel])
        XCTAssertEqual(mandate, 1)
    }

    /// Solange gesendet wird, bleibt der Schritt stehen. Steht der Haken, fuehrt "Zurück" sofort weiter.
    func testZurueck() async {
        let uhr = stelleUhr()
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("mandat_erteilen") { [unowned a] _ in Self.stand(a, mandat: true); return .sobald(antwort, Self.kennung) }
        await ausgefuellt()
        XCTAssertTrue(frei("Zurück"))
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Unterwegs") { self.mandate == 1 }
        XCTAssertFalse(frei("Zurück"))
        XCTAssertTrue(buehne.enthaelt("IBAN"))
        // Was jetzt getippt wuerde, ginge mit der Seite verloren.
        buehne.aktivesFeld?.insertText("9")
        buehne.tippe(Self.zustimmung)
        await buehne.atme()
        XCTAssertTrue(zugestimmt)
        XCTAssertFalse(buehne.enthaelt(Self.iban + "9"))

        antwort.leave()
        await uhr.bis(340)
        await erreicht("Zurück ist frei") { self.frei("Zurück") }
        XCTAssertFalse(freigeschaltet)
        XCTAssertTrue(buehne.tippe("Zurück"))
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        await uhr.vor(340)
        await uhr.vor(240)
        await buehne.atme(0.5)
        XCTAssertTrue(freigeschaltet)
        XCTAssertEqual(haptik, [.success])
        XCTAssertEqual(angesagt, [OnboardingLogik.freigeschaltetTitel])
    }

    /// Ohne dass die Uhr geht, also ohne Haken: Das Mandat lag schon vor.
    func testVorhandenesMandatBekommtKeinenHaken() async {
        _ = stelleUhr()
        stand(mandat: true)
        buehne.zeige(OnboardingBildschirm().environment(s))
        await erreicht("Weiter") { self.frei("Weiter") }
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        XCTAssertEqual(haptik, [.success])
        XCTAssertEqual(angesagt, [OnboardingLogik.freigeschaltetTitel])
    }

    /// Inzwischen im Web erteilt: Die App ersetzt es nicht. Der Grund kommt ohne roten Kreis und laesst sich erst lesen, danach
    /// geht es ohne Haken weiter.
    func testInzwischenErteiltBekommtKeinenHaken() async {
        let uhr = stelleUhr()
        await ausgefuellt()
        stand(mandat: true)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatInzwischen) }
        XCTAssertFalse(frei("Weiter"))
        await uhr.vor(320)
        await uhr.vor(400)
        await tippeNochmal()
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        XCTAssertEqual(haptik, [.error, .success])
        XCTAssertEqual(angesagt, [OnboardingLogik.mandatInzwischen, OnboardingLogik.freigeschaltetTitel])
        XCTAssertEqual(mandate, 0)
    }

    /// Erst ohne Antwort, dann mit denselben Angaben abgelehnt: Das Mandat, das spaeter dasteht, ist nicht dieses.
    func testAbgelehnteAngabenBekommenKeinenHaken() async {
        let uhr = stelleUhr()
        a.setze("mandat_erteilen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        XCTAssertTrue(buehne.enthaelt(OnboardingLogik.mandatOffen), "\(buehne.texte())")
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"), "Auf dem Mandat selbst nie.")

        a.setze("mandat_erteilen", .fehler("P0001", "Diese Bank nimmt nicht teil."))
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        XCTAssertTrue(buehne.enthaelt("Diese Bank nimmt nicht teil."), "\(buehne.texte())")

        stand(mandat: true)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatInzwischen) }
        XCTAssertEqual(mandate, 2)
    }

    /// Zwei Versuche mit verschiedenen Angaben blieben ohne Antwort: Welcher ankam, weiss niemand.
    func testZweiOffeneVersucheBekommenKeinenHaken() async {
        let uhr = stelleUhr()
        a.setze("mandat_erteilen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        await trageEin(" Muster", "Kontoinhaber")
        a.setze("mandat_erteilen") { [unowned a] _ in Self.stand(a, mandat: true); return .netzfehler(.timedOut) }
        await tippeNochmal()
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatInzwischen) }
        XCTAssertEqual(mandate, 2)
        XCTAssertEqual(a.letzte("mandat_erteilen")?["p_inhaber"] as? String, "Eva Beispiel Muster", "Was beim Tipp im Feld stand")
    }

    /// Kam der offene Versuch doch noch an, ist es genau dieses Mandat.
    func testOffenerVersuchKamDochAn() async {
        let uhr = stelleUhr()
        a.setze("mandat_erteilen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        // Solange niemand nachsehen kann, bleibt er offen.
        a.setze("mein_onboarding", .netzfehler(.notConnectedToInternet))
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        XCTAssertTrue(buehne.enthaelt(OnboardingLogik.mandatOffen), "\(buehne.texte())")
        stand(mandat: true)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await uhr.ablauf(340)
        await uhr.ablauf(240)
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        XCTAssertEqual(mandate, 1)
    }

    // MARK: Der Rest

    /// Das Mandat steht, die Freischaltung sagt Nein. Der Grund kommt ohne roten Kreis, der naechste Tipp bekommt den Haken.
    func testNeinBeimFreischalten() async {
        let uhr = stelleUhr()
        a.setze("onboarding_abschliessen", .fehler("P0001", "Gerade gesperrt."))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt("Gerade gesperrt.") }
        XCTAssertTrue(frei("Weiter"), "Ein Nein laedt nicht zum Wiederholen ein: \(buehne.texte())")
        XCTAssertEqual(haptik, [.error])

        a.setze("onboarding_abschliessen", json: Self.abgeschlossen)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await uhr.ablauf(340)
        XCTAssertFalse(freigeschaltet)
        await uhr.ablauf(240)
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        XCTAssertEqual(mandate, 1)
        XCTAssertEqual(haptik, [.error, .success])
    }

    /// Zwischen Mandat und Freischaltung widerrufen: Das Konto ist frei, aber kein Haken bestaetigt das Mandat.
    func testWiderrufenesMandatBekommtKeinenHaken() async {
        _ = stelleUhr()
        a.setze("onboarding_abschliessen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        stand(mandat: false)
        a.setze("onboarding_abschliessen", json: Self.abgeschlossen)
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        XCTAssertEqual(mandate, 1)
    }

    /// Widerrufen, und die Freischaltung bleibt wieder ohne Antwort: "Erneut versuchen" erteilte dann ein neues Mandat.
    func testWiderrufenUndOhneAntwort() async {
        let uhr = stelleUhr()
        a.setze("onboarding_abschliessen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        stand(mandat: false)
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Formular") { self.buehne.enthaelt("IBAN") && self.haptik.count == 2 }
        // Noch im roten Kreis: Ein schneller zweiter Tipp zaehlt nicht, egal wie der Knopf gerade heisst.
        _ = buehne.tippe("Erneut versuchen") || buehne.tippe(Self.knopf)
        await buehne.atme(0.8)
        XCTAssertEqual(mandate, 1, "Der zweite Tipp")
        await bisZumGrund(uhr)
        XCTAssertTrue(frei(Self.knopf), "\(buehne.texte())")
        XCTAssertFalse(zugestimmt, "Das Ja galt dem widerrufenen.")
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        XCTAssertEqual(mandate, 1, "Ohne neues Ja geht nichts hinaus.")
    }

    /// Ein Versuch ohne Antwort kam an und ist widerrufen. Steht danach wieder ein Mandat da, ist es nicht dieser Versuch.
    func testAlterVersuchGiltNachDemWiderrufNichtMehr() async {
        a.setze("mandat_erteilen") { [unowned a] _ in a.setze("mein_onboarding", .netzfehler(.notConnectedToInternet)); return .netzfehler(.timedOut) }
        a.setze("onboarding_abschliessen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatOffen) }
        stand(mandat: true)
        await tippeNochmal()
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        stand(mandat: false)
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await erreicht("Formular") { self.buehne.enthaelt("IBAN") && self.frei(Self.knopf) }
        if !zugestimmt { await stimmeZu() }
        stand(mandat: true)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatInzwischen) }
        XCTAssertEqual(mandate, 1)
    }

    /// Eine Antwort ohne Schritte ist nichts, woran der Assistent weitermachen koennte, und kein Grund fuer die Tabs.
    func testOhneSchritteGehtEsNichtWeiter() async {
        a.setze("mandat_erteilen") { [unowned a] _ in
            a.setze("mein_onboarding", json: Beispiel.objekt("mein_onboarding-offen") { $0["schritte"] = NSNull() })
            return .json(Self.kennung)
        }
        a.setze("onboarding_abschliessen", .fehler("P0001", "Gerade gesperrt."))
        await ausgefuelltInDerApp()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        XCTAssertEqual(mandate, 1)
        XCTAssertTrue(a.aufrufe("onboarding_abschliessen").isEmpty)
        XCTAssertEqual(s.ziel, .onboarding)
    }

    // MARK: Überspringen nach einem Widerruf

    private func freiwilligerStand(mandat: Bool) { a.setze("mein_onboarding", json: Self.onboarding(mandat: mandat, freiwillig: true)) }

    /// Wer nicht zahlt, darf das Mandat ueberspringen. Scheitert das, sagt der neue Stand, dass es widerrufen ist: Dann steht das
    /// leere Ja da, und nichts gilt mehr als erteilt.
    private func pruefeWiderrufBeimUeberspringen(line: UInt = #line) async {
        freiwilligerStand(mandat: false)
        a.setze("onboarding_abschliessen", .netzfehler(.timedOut))
        let (bisher, erteilt) = (haptik.count, mandate)
        XCTAssertTrue(buehne.tippe("Überspringen"), line: line)
        await erreicht("Gescheitert", line: line) { self.haptik.count > bisher && self.frei("Überspringen") }
        XCTAssertFalse(buehne.enthaelt("Für dich liegt ein SEPA-Mandat vor"), "\(buehne.texte())", line: line)
        await erreicht("Formular", line: line) { self.buehne.enthaelt("IBAN") && self.frei(Self.knopf) }
        XCTAssertFalse(zugestimmt, "Das Ja galt dem widerrufenen.", line: line)
        // Bis der Grund gelesen sein kann, zaehlt ein Tipp noch nicht.
        let gescheitert = haptik.count
        await erreicht("Tipp zaehlt", line: line) { self.haptik.count > gescheitert || !self.buehne.tippe(Self.knopf) }
        await erreicht("Ohne Ja", line: line) { self.buehne.enthaelt("Bitte bestätige das Mandat ausdrücklich.") }
        XCTAssertEqual(mandate, erteilt, line: line)
    }

    /// Schon das Nachladen nach der Erteilung scheiterte: Der gezeigte Stand kennt das Mandat gar nicht.
    func testWiderrufBeimUeberspringenOhneNeuenStand() async {
        freiwilligerStand(mandat: false)
        a.setze("mandat_erteilen") { [unowned a] _ in a.setze("mein_onboarding", .netzfehler(.notConnectedToInternet)); return .json(Self.kennung) }
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Erteilt") { self.frei("Erneut versuchen") && self.buehne.enthaelt("Für dich liegt ein SEPA-Mandat vor") }
        await pruefeWiderrufBeimUeberspringen()
    }

    func testWiderrufBeimUeberspringenNachDerFreischaltung() async {
        freiwilligerStand(mandat: false)
        a.setze("mandat_erteilen") { [unowned a] _ in
            a.setze("mein_onboarding", json: Self.onboarding(mandat: true, freiwillig: true))
            return .json(Self.kennung)
        }
        a.setze("onboarding_abschliessen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Erteilt") { self.frei("Erneut versuchen") && self.buehne.enthaelt("Für dich liegt ein SEPA-Mandat vor") }
        await pruefeWiderrufBeimUeberspringen()
    }

    /// Das widerrufene war eins aus dem Web. Auch ihm galt das Ja hier nicht.
    func testWiderrufBeimUeberspringenNachFremdemMandat() async {
        freiwilligerStand(mandat: false)
        await ausgefuellt()
        freiwilligerStand(mandat: true)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Inzwischen") { self.buehne.enthaelt(OnboardingLogik.mandatInzwischen) && self.frei("Weiter") }
        await pruefeWiderrufBeimUeberspringen()
    }

    /// Ohne Widerruf bleibt alles stehen: was eingetragen ist, das Ja und ein Versuch, der noch ankommen kann.
    func testUeberspringenScheitertOhneWiderruf() async {
        let uhr = stelleUhr()
        freiwilligerStand(mandat: false)
        a.setze("mandat_erteilen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        a.setze("onboarding_abschliessen", .fehler("P0001", "Gerade gesperrt."))
        XCTAssertTrue(buehne.tippe("Überspringen"))
        await bisZumGrund(uhr)
        XCTAssertTrue(buehne.enthaelt("Gerade gesperrt."), "\(buehne.texte())")
        XCTAssertTrue(zugestimmt)
        freiwilligerStand(mandat: true)
        a.setze("onboarding_abschliessen", json: Self.abgeschlossen)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await uhr.ablauf(340)
        await uhr.ablauf(240)
        await erreicht("Freigeschaltet") { self.freigeschaltet }
        XCTAssertEqual(mandate, 1)
    }

    /// Widerrufen, und die Freischaltung verlangt wieder eins: Dann steht das Formular da, mit dem Grund.
    func testWiderrufenUndVerlangt() async {
        let uhr = stelleUhr()
        a.setze("onboarding_abschliessen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Erneut versuchen") { self.frei("Erneut versuchen") }
        stand(mandat: false)
        a.setze("onboarding_abschliessen", .fehler("23514", "Es fehlt noch: SEPA-Mandat."))
        XCTAssertTrue(buehne.tippe("Erneut versuchen"))
        await bisZumGrund(uhr)
        XCTAssertTrue(buehne.enthaelt("Es fehlt noch: SEPA-Mandat."), "\(buehne.texte())")
        XCTAssertTrue(buehne.enthaelt("IBAN"))
        XCTAssertTrue(frei(Self.knopf))
    }

    /// Fehlt ein anderer Schritt, springt der Assistent dorthin. Er erbt nichts vom Mandat.
    func testFehltEinAndererSchritt() async {
        _ = stelleUhr()
        let ohneRechtliches = Beispiel.objekt("mein_onboarding-offen") { o in
            o["schritte"] = (o["schritte"] as! [[String: Any]]).map {
                var s = $0
                s["erledigt"] = ["passwort", "stammdaten", "mandat"].contains(s["schluessel"] as! String)
                return s
            }
        }
        a.setze("mandat_erteilen") { [unowned a] _ in a.setze("mein_onboarding", json: ohneRechtliches); return .json(Self.kennung) }
        a.setze("onboarding_abschliessen", .fehler("23514", "Es fehlt noch: Vereinsregeln."))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Rechtliches") { self.buehne.enthaelt("Satzung") && !self.buehne.enthaelt("IBAN") }
        XCTAssertEqual(buehne.texte().filter { $0.contains("Es fehlt noch: Vereinsregeln.") }.count, 1, "\(buehne.texte())")
        XCTAssertTrue(frei("Weiter"))
        XCTAssertEqual(haptik, [])
    }

    /// Wer nicht zahlt, braucht kein Mandat und kann es ueberspringen. Solange das laeuft, bleibt der Schritt stehen, und
    /// scheitert es, steht dort der neue Stand.
    func testUeberspringenHaeltDenSchrittFest() async {
        func freiwillig(ohne weg: String? = nil) -> String {
            Beispiel.objekt("mein_onboarding-offen") { o in
                o["schritte"] = (o["schritte"] as! [[String: Any]]).filter { $0["schluessel"] as? String != weg }.map {
                    var s = $0
                    let davor = ["passwort", "stammdaten", "rechtliches"].contains(s["schluessel"] as! String)
                    (s["pflicht"], s["erledigt"]) = (davor, davor)
                    return s
                }
            }
        }
        a.setze("mein_onboarding", json: freiwillig())
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("onboarding_abschliessen", .sobald(antwort, #"{"code":"P0001","message":"Gerade gesperrt."}"#, status: 400))
        buehne.zeige(OnboardingBildschirm().environment(s))
        await erreicht("Mandat") { self.buehne.enthaelt("Schritt 5 von 5") && self.frei("Zurück") }
        // Ein Schritt weniger: Daran ist zu sehen, dass der neue Stand da ist.
        a.setze("mein_onboarding", json: freiwillig(ohne: "rechtliches"))
        XCTAssertTrue(buehne.tippe("Überspringen"))
        await erreicht("Unterwegs") { !self.a.aufrufe("onboarding_abschliessen").isEmpty }
        XCTAssertFalse(frei("Zurück"))
        antwort.leave()
        await erreicht("Neuer Stand") { self.buehne.enthaelt("Schritt 4 von 4") && self.buehne.enthaelt("Gerade gesperrt.") }
        XCTAssertTrue(buehne.enthaelt("IBAN"), "\(buehne.texte())")
        XCTAssertTrue(frei("Zurück"))
    }

    // MARK: Zustimmung

    /// Zum alten Text gesagt, gilt das Ja nicht fuer den neuen.
    func testNeuerMandatstext() async {
        let uhr = stelleUhr()
        await ausgefuellt()
        stand(mandat: false, text: "Neuer Text mit neuem Gläubiger")
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        XCTAssertTrue(buehne.enthaelt(KontoLogik.mandatstextNeu), "\(buehne.texte())")
        XCTAssertTrue(buehne.enthaelt("Neuer Text mit neuem Gläubiger"))
        XCTAssertFalse(zugestimmt)
        XCTAssertEqual(mandate, 0)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        XCTAssertEqual(mandate, 0, "Ohne neues Ja geht nichts hinaus.")
        await stimmeZu()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Gesendet") { self.mandate == 1 }
    }

    /// Der Verein hat die Lastschrift abgeschaltet: Der Satz steht einmal da, und der Knopf ist gesperrt.
    func testLastschriftInzwischenAbgeschaltet() async {
        let uhr = stelleUhr()
        await ausgefuellt()
        stand(mandat: false, text: "")
        XCTAssertTrue(buehne.tippe(Self.knopf))
        // Das Formular ist dann weg und mit ihm der rote Kreis, auf den `bisZumGrund` wartet.
        await buehne.erwarte([OnboardingLogik.mandatFehlt])
        for ms in [220, 320, 400] { await uhr.vor(ms) }
        await buehne.atme(0.5)
        XCTAssertEqual(buehne.texte().filter { $0.contains(OnboardingLogik.mandatFehlt) }.count, 1, "\(buehne.texte())")
        XCTAssertFalse(frei("Weiter"))
        XCTAssertEqual(mandate, 0)
    }

    /// Die falsche IBAN steht am Feld, nicht noch einmal am Knopf, und nichts geht hinaus.
    func testIbanFehlerStehtAmFeld() async {
        let uhr = stelleUhr()
        await ausgefuellt(iban: "DE00123")
        let bisher = a.rpcs.count
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await bisZumGrund(uhr)
        let satz = "Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen."
        XCTAssertEqual(buehne.knoten().filter { $0.label == satz }.count, 1, "\(buehne.texte())")
        XCTAssertEqual(angesagt, [satz])
        XCTAssertEqual(haptik, [.error])
        XCTAssertEqual(a.rpcs.count, bisher)
        await trageEin("4", "IBAN")
        await erreicht("Korrigiert") { !self.buehne.enthaelt(satz) }
    }

    // MARK: Weiter, Überspringen und Zurück

    /// Beim Notfallkontakt, einen Schritt vor dem Mandat. Er ist freiwillig.
    private func beimNotfallkontakt() async {
        a.setze("mein_profil", json: Beispiel.objekt("mein_profil") {
            for feld in ["notfall_name", "notfall_telefon", "notfall_beziehung"] { $0[feld] = NSNull() }
        })
        buehne.zeige(OnboardingBildschirm().environment(s))
        await erreicht("Mandat") { self.buehne.enthaelt("IBAN") }
        XCTAssertTrue(buehne.tippe("Zurück"))
        await erreicht("Notfallkontakt") { self.frei("Überspringen") }
    }

    /// Scheitert "Überspringen", behaelt es seinen Namen. Was eingetragen ist, steht noch da, und "Weiter" speichert es.
    func testUeberspringenScheitertUndWeiterSpeichert() async {
        await beimNotfallkontakt()
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("mein_onboarding", .sobald(antwort, Self.html, status: 502))
        await trageEin("Eva", "Name")
        XCTAssertTrue(buehne.tippe("Überspringen"))
        await buehne.atme(0.6)
        XCTAssertFalse(frei("Weiter"))
        antwort.leave()
        await erreicht("Grund") { self.buehne.enthaelt("Bitte versuche es erneut.") && self.frei("Weiter") }
        XCTAssertTrue(frei("Überspringen"))
        XCTAssertFalse(buehne.enthaelt("Erneut versuchen"))
        XCTAssertEqual(haptik, [.error])

        await trageEin("0711 1", "Telefon")
        stand(mandat: false)
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Mandat") { self.buehne.enthaelt("IBAN") }
        let gespeichert = a.letzte("person_aendern")?["p_aenderung"] as? [String: Any]
        XCTAssertEqual(gespeichert?["notfall_name"] as? String, "Eva")
        XCTAssertFalse(buehne.enthaelt("Bitte versuche es erneut."))
        XCTAssertEqual(haptik, [.error], "Weiter geht es ohne Haken.")
    }

    /// Der Grund des einen Knopfs verschwindet, sobald der andere beginnt. Sonst staenden am Ende beide da.
    func testNurEinGrund() async {
        await beimNotfallkontakt()
        a.setze("mein_onboarding", .fehler("P0001", "Grund vom Überspringen."))
        XCTAssertTrue(buehne.tippe("Überspringen"))
        await erreicht("Grund") { self.buehne.enthaelt("Grund vom Überspringen.") }
        await trageEin("Eva", "Name")
        await trageEin("0711 1", "Telefon")
        a.setze("person_aendern", .fehler("P0001", "Grund vom Weiter."))
        XCTAssertTrue(buehne.tippe("Weiter"))
        await erreicht("Neuer Grund") { self.buehne.enthaelt("Grund vom Weiter.") }
        XCTAssertFalse(buehne.enthaelt("Grund vom Überspringen."), "\(buehne.texte())")
    }

    /// Zurueck und wieder vor: Weder Grund noch Versuch bleiben haengen.
    func testNachZurueckBeginntDerSchrittVonVorn() async {
        a.setze("mandat_erteilen", .netzfehler(.timedOut))
        await ausgefuellt()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatOffen) && self.frei(Self.knopf) }
        XCTAssertTrue(buehne.tippe("Zurück"))
        await erreicht("Notfallkontakt") { self.frei("Überspringen") }
        XCTAssertFalse(buehne.enthaelt(OnboardingLogik.mandatOffen))
        XCTAssertTrue(buehne.tippe("Überspringen"))
        await erreicht("Mandat") { self.buehne.enthaelt("IBAN") }
        XCTAssertFalse(buehne.enthaelt(OnboardingLogik.mandatOffen))
        XCTAssertFalse(zugestimmt)
        // Kam der Versuch von vorhin doch an, weiss dieser Schritt nichts mehr davon: kein Haken, aber auch kein zweites Mandat.
        for (text, feld) in [("Eva Beispiel", "Kontoinhaber"), (Self.iban, "IBAN")] { await trageEin(text, feld) }
        await stimmeZu()
        stand(mandat: true)
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Grund") { self.buehne.enthaelt(OnboardingLogik.mandatInzwischen) }
        XCTAssertEqual(mandate, 1)
    }

    // MARK: Abmelden

    private func ausgefuelltInDerApp() async {
        inDerApp()
        await erreicht("Formular") { self.buehne.enthaelt("IBAN") }
        for (text, feld) in [("Eva Beispiel", "Kontoinhaber"), (Self.iban, "IBAN")] { await trageEin(text, feld) }
        await stimmeZu()
    }

    /// Die Abmeldung selbst haengt noch, trotzdem geht ab dem Tipp kein Mandat mehr hinaus.
    func testAbmeldenWaehrendDesNachsehens() async {
        await ausgefuelltInDerApp()
        let (stand, geraet) = (DispatchGroup(), DispatchGroup())
        [stand, geraet].forEach { $0.enter() }
        UserDefaults.standard.set("ab01", forKey: PushZentrale.markeSchluessel)
        addTeardownBlock { UserDefaults.standard.removeObject(forKey: PushZentrale.moeglicheSchluessel) }
        a.setze("push_geraet_abmelden", .sobald(geraet, "true"))
        a.setze("mein_onboarding", .sobald(stand, Self.onboarding(mandat: false)))
        let bisher = a.aufrufe("mein_onboarding").count
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await erreicht("Sieht nach") { self.a.aufrufe("mein_onboarding").count > bisher }
        XCTAssertTrue(buehne.tippe("Abmelden"))
        await erreicht("Abmelden wartet") { !self.a.aufrufe("push_geraet_abmelden").isEmpty }
        stand.leave()
        await buehne.atme(0.6)
        XCTAssertEqual(mandate, 0)
        geraet.leave()
        await erreicht("Abgemeldet") { self.s.ziel == .anmelden }
        XCTAssertEqual(mandate, 0)
        XCTAssertEqual(haptik, [])
        XCTAssertEqual(angesagt.filter { $0 != "Wird geladen" }, [])
    }

    /// Der gruene Kreis laeuft schon. Trotzdem wechselt und meldet er nichts mehr.
    func testAbmeldenWaehrendDesHakens() async {
        await abgemeldetWaehrendDesHakens { XCTAssertTrue(self.buehne.tippe("Abmelden")) }
        XCTAssertEqual(haptik, [])
    }

    /// Endet die Sitzung ohne den Knopf, verschwindet nur die Seite, und der Wechsel kommt sofort. Er sagt nichts mehr an.
    func testSitzungEndetWaehrendDesHakens() async {
        await abgemeldetWaehrendDesHakens { await self.s.abmelden() }
    }

    private func abgemeldetWaehrendDesHakens(_ abmelden: () async -> Void) async {
        let uhr = stelleUhr()
        await ausgefuelltInDerApp()
        XCTAssertTrue(buehne.tippe(Self.knopf))
        await uhr.bis(340)
        await abmelden()
        await uhr.vor(340)
        await uhr.vor(240)
        await erreicht("Abgemeldet") { self.s.ziel == .anmelden }
        await buehne.atme(0.5)
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertEqual(angesagt, [])
    }
}
