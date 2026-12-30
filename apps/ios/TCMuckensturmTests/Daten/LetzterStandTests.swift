import Supabase
import XCTest
@testable import TCMuckensturm

/// Die Datei mit dem letzten Stand: was hineinkommt und wann sie nicht gilt.
final class StandAblageTests: XCTestCase {
    private lazy var ablage = testAblage()

    func testKommtZurueckWieAbgelegt() throws {
        let stand = try testStand()
        ablage.schreiben(stand)
        XCTAssertEqual(ablage.lesen(), stand)
    }

    func testOhneBackupUndGeschuetztWieDerSchnappschussDerWidgets() throws {
        let stand = try testStand()
        ablage.schreiben(stand)
        ablage.schreiben(stand)
        XCTAssertEqual(try ablage.ordner.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: ablage.ordner.path), ["letzter-stand.json"])
        #if !targetEnvironment(simulator)
        let schutz = try FileManager.default.attributesOfItem(atPath: ablage.datei.path)[.protectionKey] as? FileProtectionType
        XCTAssertEqual(schutz, .completeUntilFirstUserAuthentication)
        #endif
    }

    /// Rechte koennen inzwischen entzogen sein, und wer bei fremden Spielen mitspielt, zeigt der Start nicht.
    func testOhneRechteUndOhneFremdeMitspieler() throws {
        let stand = try testStand(ich: testIch(platzRechte: true, volleRechte: true))
        XCTAssertFalse(stand.ich.platzRechte)
        XCTAssertFalse(VerwaltungLogik.sichtbar(stand.ich))
        XCTAssertTrue(stand.ich.mitglied)
        XCTAssertEqual(stand.offen.count, 2)
        XCTAssertTrue(stand.offen.allSatisfy { $0.spieler == nil && $0.bucherId == nil })
        ablage.schreiben(stand)
        let roh = try String(contentsOf: ablage.datei, encoding: .utf8)
        for wort in ["vorstand", "platzwart", "bucher_id"] { XCTAssertFalse(roh.contains(wort), wort) }
    }

    func testWerNichtInDieTabsKaemeWirdNichtGemerkt() {
        let anders: [(String, (inout Ich) -> Void)] = [
            ("gesperrt", { $0.zugang = false }), ("Onboarding offen", { $0.onboardingOffen = true }),
            ("Theke", { $0.theke = true }), ("ohne Person", { $0.person = nil }),
        ]
        for (name, aendern) in anders {
            var ich = testIch()
            aendern(&ich)
            XCTAssertNil(LetzterStand(nutzer: UUID(), ich: ich, termine: [], offen: [], events: [], geladen: Date()), name)
        }
    }

    private func verworfen(_ warum: String, jetzt: Date = Date(), line: UInt = #line) {
        XCTAssertNil(ablage.lesen(jetzt: jetzt), warum, line: line)
        XCTAssertFalse(ablage.da, "\(warum): geloescht", line: line)
    }

    func testWasNichtPasstGiltAlsNichtDaUndGehtWeg() throws {
        verworfen("keine Datei")
        let stand = try testStand()
        ablage.schreiben(stand)
        let ganz = try Data(contentsOf: ablage.datei)
        for rest in [0, 1, 40, ganz.count - 1] {
            try ganz.prefix(rest).write(to: ablage.datei)
            verworfen("abgeschnitten auf \(rest)")
        }
        for inhalt in ["kein JSON", "[]", #"{"version":1}"#, #"{"version":1,"nutzer":"a"}"#] {
            try Data(inhalt.utf8).write(to: ablage.datei)
            verworfen(inhalt)
        }
        var andere = stand
        andere.version += 1
        ablage.schreiben(andere)
        verworfen("andere Fassung")
        ablage.schreiben(stand)
        verworfen("zu alt", jetzt: stand.geladen + LetzterStand.hoechstalter)
        ablage.schreiben(stand)
        verworfen("aus der Zukunft", jetzt: stand.geladen - 3600)
    }

    /// Vor dem ersten Entsperren kommt niemand an die Datei. Danach gilt sie wieder.
    func testNichtLesbarBleibtLiegen() throws {
        let stand = try testStand()
        ablage.schreiben(stand)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: ablage.datei.path)
        XCTAssertNil(ablage.lesen())
        XCTAssertTrue(ablage.da)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: ablage.datei.path)
        XCTAssertEqual(ablage.lesen(), stand)
    }
}

/// Der Start mit dem letzten Stand: wann er dasteht, wem er gehoert und wann er verschwindet.
@MainActor
final class LetzterStandStartTests: XCTestCase {
    private let a = Attrappe()
    private lazy var ablage = testAblage()
    /// Bis dahin haengt, worum es im Test geht.
    private let tor = DispatchGroup()

    override func setUp() async throws { ablage.schreiben(try testStand()) }

    private func ich(_ aendern: @escaping @Sendable (inout [String: Any]) -> Void = { _ in }) -> String { Beispiel.objekt("ich", aendern) }

    /// ich() antwortet erst, wenn der Test `tor` verlaesst.
    private func ichHaengt(_ json: String) {
        tor.enter()
        a.setze("ich", .sobald(tor, json))
    }

    private func gestartet(_ anmeldung: Attrappe.Anmeldung = .gueltig) -> Sitzung {
        let s = a.sitzung(anmeldung, standAblage: ablage)
        s.starten()
        return s
    }

    // MARK: - Er steht sofort da

    func testStehtDaBevorIrgendetwasAntwortet() {
        a.allesHaengt()
        let s = gestartet()
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertEqual(s.ich?.name?.vorname, "Lucas")
        XCTAssertTrue(s.vorlaeufig)
        XCTAssertEqual(s.ich?.rollen, [])
    }

    func testAuchMitAbgelaufenemToken() async {
        let s = gestartet(.abgelaufen)
        XCTAssertEqual(s.ziel, .tabs)
        await warte { !s.vorlaeufig }
        XCTAssertEqual(s.ich?.name?.vorname, "Noah")
        XCTAssertEqual(s.ziel, .tabs)
    }

    /// Weiche, Startseite und Verwaltung fragen zusammen einmal.
    func testIchNurEinmal() async {
        ichHaengt(ich())
        let s = gestartet()
        let seite = Task { await s.ichVomStart() }
        await warte { !self.a.aufrufe("ich").isEmpty }
        tor.leave()
        let antwort = await seite.value
        XCTAssertEqual(antwort?.name?.vorname, "Noah")
        await warte { !s.vorlaeufig }
        XCTAssertEqual(a.aufrufe("ich").count, 1)
        let danach = await s.ichVomStart()
        XCTAssertEqual(danach, antwort)
        XCTAssertEqual(a.aufrufe("ich").count, 1)
    }

    /// Die Startseite ist schon gefragt, bevor sie dasteht: einmal, nur fuer Mitglieder und nur bis zum Abmelden.
    func testStartseiteWirdVorabGefragt() async throws {
        let s = gestartet()
        let vorab = try XCTUnwrap(s.homeVomStart())
        XCTAssertNil(s.homeVomStart())
        let inhalt = await vorab.value
        XCTAssertEqual(inhalt.termine.wert?.count, 2)
        XCTAssertEqual(a.aufrufe("meine_buchungen").count, 1)

        ablage.schreiben(try testStand())
        let abgemeldet = gestartet()
        await abgemeldet.abmelden(uebergang: false)
        await warte { abgemeldet.ziel == .anmelden }
        XCTAssertNil(abgemeldet.homeVomStart())

        var ich = testIch()
        ich.mitglied = false
        ablage.schreiben(try testStand(ich: ich, termine: [], offen: []))
        let ohne = gestartet()
        XCTAssertEqual(ohne.ziel, .tabs)
        XCTAssertNil(ohne.homeVomStart())
    }

    // MARK: - Wem er gehoert

    func testStandEinesAnderenKontosErscheintNie() async throws {
        ablage.schreiben(try testStand(nutzer: UUID()))
        ichHaengt(ich())
        let s = gestartet()
        XCTAssertEqual(s.ziel, .laden)
        XCTAssertNil(s.ich)
        XCTAssertNil(s.letzterStand)
        XCTAssertFalse(ablage.da)
        tor.leave()
        await warte { s.ziel == .tabs }
        XCTAssertEqual(s.ich?.name?.vorname, "Noah")
    }

    func testOhneAnmeldungGehtErWeg() async {
        let s = gestartet(.keine)
        XCTAssertNil(s.letzterStand)
        await warte { s.ziel == .anmelden }
        XCTAssertFalse(ablage.da)
    }

    /// iOS startet die App vor dem ersten Entsperren: Dann ist der Schluesselbund zu, und es sieht aus wie abgemeldet.
    func testGesperrtesGeraetLoeschtIhnNicht() async {
        let s = Sitzung(umgebung: Attrappe.umgebung, client: a.client(.keine), ablage: GesperrteAblage(), standAblage: ablage)
        s.starten()
        XCTAssertNil(s.letzterStand)
        await warte { s.ziel == .anmelden }
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertTrue(ablage.da)
    }

    // MARK: - Was vor ihm kommt

    /// Ein Passwort-Link ist offen: Mit ihm kommt niemand in die App (TCM-115), auch nicht in den letzten Stand.
    func testOffenerPasswortLinkGehtVor() async throws {
        try LinkSperre(ablage: a.speicher).setzen()
        ichHaengt(ich())
        let s = gestartet()
        XCTAssertEqual(s.ziel, .laden)
        XCTAssertNil(s.letzterStand)
        await warte { s.passwort != nil }
        XCTAssertEqual(s.passwort, .bereit(konto: Beispiel.sitzung().user.email))
        s.standMerken(inhalt(), s.beleg())
        tor.leave()
        await warte { s.ziel == .tabs }
        XCTAssertEqual(ablage.lesen()?.vorname, "Lucas", "Solange der Link offen ist, kommt nichts dazu")
    }

    func testDieFrischeAntwortEntscheidet() async {
        for (name, feld, wert, ziel) in [
            ("Onboarding", "onboarding_offen", true, StartZiel.onboarding), ("gesperrt", "zugang", false, .keinZugang(ZugangsGrund(wert: nil))),
            ("Theke", "theke", true, .tabs),
        ] {
            ablage.schreiben(try! testStand())
            a.setze("ich", json: ich { $0[feld] = wert })
            let s = gestartet()
            XCTAssertEqual(s.ziel, .tabs, name)
            await warte { !s.vorlaeufig }
            XCTAssertEqual(s.ziel, ziel, name)
            XCTAssertFalse(ablage.da, name)
            XCTAssertNil(s.letzterStand, name)
        }
    }

    // MARK: - Er verschwindet mit der Anmeldung

    private func inhalt(_ termine: Abschnitt<[MeineBuchung]> = .wert([])) -> HomeInhalt {
        HomeInhalt(
            name: testIch().name, termine: termine, frei: .fehler(""), offen: .wert([]), events: .wert([]), mitglied: true, ich: testIch()
        )
    }

    /// Was vor dem Abmelden noch unterwegs war, legt ihn nicht wieder an - auch nicht, wenn dasselbe Konto wiederkommt.
    func testAbmeldenLoeschtUndSpaetesLegtNichtsAn() async {
        let s = gestartet()
        await warte { !s.vorlaeufig }
        XCTAssertTrue(ablage.da)
        let beleg = s.beleg()
        await s.abmelden(uebergang: false)
        XCTAssertFalse(ablage.da)
        s.standMerken(inhalt(), beleg)
        XCTAssertFalse(ablage.da, "abgemeldet")
        a.setze("/auth/v1/token", json: Beispiel.text("auth-token")!)
        let absage = await s.anmelden(email: "noah@example.com", passwort: "geheim123")
        XCTAssertNil(absage)
        await warte { s.ziel == .tabs }
        s.standMerken(inhalt(), beleg)
        XCTAssertFalse(ablage.da, "dasselbe Konto, neue Anmeldung")
        s.standMerken(inhalt(), s.beleg())
        XCTAssertTrue(ablage.da)
    }

    /// Beim Herunterziehen kommt eine neuere Antwort vor der vom Start.
    func testAeltereAntwortUeberholtKeineNeuere() async {
        ichHaengt(ich())
        let s = gestartet()
        await warte { !self.a.aufrufe("ich").isEmpty }
        a.setze("ich", json: ich { $0["onboarding_offen"] = true })
        await s.ladeIch()
        XCTAssertEqual(s.ziel, .onboarding, "Sie wartet nicht auf die vom Start")
        tor.leave()
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(s.ziel, .onboarding)
        XCTAssertEqual(s.ich?.onboardingOffen, true)
        XCTAssertFalse(ablage.da)
    }

    /// Die Sitzung verschwindet, waehrend der Stand schon dasteht.
    func testOhneSitzungNachDemZeigen() async {
        ichHaengt(ich())
        defer { tor.leave() }
        let s = gestartet()
        try? a.speicher.remove(key: Attrappe.speicherSchluessel)
        await warte { s.ziel == .anmelden }
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertFalse(s.vorlaeufig)
        XCTAssertNil(s.ich)
        XCTAssertNil(s.homeVomStart())
        XCTAssertFalse(ablage.da)
    }

    /// Wer erst spaeter auf die Startseite kommt (Start ueber eine Mitteilung), bekommt nichts Altes als frisch.
    func testVorabGefragtesVeraltet() async {
        let s = Sitzung(umgebung: Attrappe.umgebung, client: a.client(.gueltig), ablage: a.speicher, standAblage: ablage, frist: .milliseconds(300))
        s.starten()
        await warte { !self.a.aufrufe("ich").isEmpty }
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertNil(s.homeVomStart())
        let vorher = a.aufrufe("ich").count
        _ = await s.ichVomStart()
        XCTAssertEqual(a.aufrufe("ich").count, vorher + 1)
    }

    /// ich() ist noch unterwegs, waehrend abgemeldet wird.
    func testAbmeldenWaehrendDesStarts() async {
        ichHaengt(ich())
        let s = gestartet()
        await warte { !self.a.aufrufe("ich").isEmpty }
        await s.abmelden(uebergang: false)
        await warte { s.ziel == .anmelden }
        XCTAssertEqual(s.ziel, .anmelden)
        tor.leave()
        try? await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertNil(s.ich)
        XCTAssertFalse(ablage.da)
    }

    /// Haengt das Netz, kommt man trotzdem sofort zur Anmeldung.
    func testAbmeldenWartetNichtAufDenStart() async {
        a.setze("ich", .haengt)
        let s = gestartet()
        await warte { !self.a.aufrufe("ich").isEmpty }
        a.setze("/auth/v1/logout", .haengt)
        let abmelden = Task { await s.abmelden(uebergang: false) }
        let da = await warte(hoechstens: 3) { s.ziel == .anmelden }
        XCTAssertTrue(da, "Ziel: \(s.ziel)")
        XCTAssertFalse(ablage.da)
        await abmelden.value
    }

    /// Ohne Stand und ohne Netz geht es in die Tabs. Die erste Antwort danach entscheidet noch.
    func testAuchOhneStandEntscheidetDieNaechsteAntwort() async {
        ablage.loeschen()
        a.setze("ich", .netzfehler(.notConnectedToInternet))
        let s = gestartet()
        await warte { s.ziel == .tabs }
        XCTAssertTrue(s.vorlaeufig)
        a.setze("ich", json: ich { $0["onboarding_offen"] = true })
        await s.ladeIch()
        XCTAssertEqual(s.ziel, .onboarding)
    }

    /// Gesperrtes oder geloeschtes Konto, beendete Sitzung: Der Server nimmt das Token nicht mehr an.
    func testBeendeteSitzungLoeschtIhn() async {
        a.setze("/auth/v1/token", .authFehler("refresh_token_not_found", "Invalid Refresh Token: Refresh Token Not Found"))
        let s = gestartet(.abgelaufen)
        XCTAssertEqual(s.ziel, .tabs)
        await warte { s.ziel == .anmelden }
        XCTAssertEqual(s.ziel, .anmelden)
        XCTAssertFalse(ablage.da)
        XCTAssertEqual(a.rpcs, [], "Nichts fragt ohne Anmeldung")
    }

    func testPasswortLinkLoeschtIhn() async {
        let s = gestartet()
        await warte { !s.vorlaeufig }
        a.setze("/auth/v1/verify", json: Beispiel.anmeldung("clara"))
        XCTAssertTrue(s.linkOeffnen(URL(string: "tcmlokal://passwort-setzen?token_hash=clara&type=recovery")!))
        s.linkBestaetigen()
        await warte { !self.a.eingeloest.isEmpty }
        XCTAssertFalse(ablage.da)
        XCTAssertNil(s.letzterStand)
    }

    /// Faellt nur das Netz aus, bleibt er; verweigert die Datenbank einen Abschnitt daraus, geht er weg.
    func testVerweigerterAbschnittLoeschtIhn() async {
        let s = gestartet()
        await warte { !s.vorlaeufig }
        func mit(_ termine: Abschnitt<[MeineBuchung]>) -> HomeInhalt {
            HomeInhalt(name: nil, termine: termine, frei: .fehler(""), offen: .wert([]), events: .wert([]), ich: testIch())
        }
        s.standMerken(mit(.fehler("Keine Verbindung", ohneAntwort: true)), s.beleg())
        XCTAssertEqual(ablage.lesen()?.vorname, "Lucas")
        s.standMerken(mit(.fehler("Dafür fehlt dir die Berechtigung.")), s.beleg())
        XCTAssertFalse(ablage.da)
        XCTAssertNil(s.letzterStand)
    }

    /// Eine Antwort fuer das vorige Konto wird nicht unter dem neuen abgelegt.
    func testBelegGiltNurFuerSeinKonto() async throws {
        let s = gestartet()
        await warte { !s.vorlaeufig }
        let beleg = s.beleg()
        a.setze("/auth/v1/token", json: Beispiel.anmeldung("clara"))
        let runde = s.kontoRunde
        try await s.client.auth.signIn(email: "clara@example.com", password: "geheim123")
        await warte { s.kontoRunde > runde }
        XCTAssertGreaterThan(s.kontoRunde, runde, "Die Seiten des vorigen Kontos stehen noch")
        s.standMerken(inhalt(), beleg)
        XCTAssertFalse(ablage.da)
    }

    /// Das Widget loescht eine Sitzung, die es nicht erneuern kann; die App erfaehrt es erst beim naechsten Laden.
    func testVomWidgetGeloeschteSitzungLoeschtIhn() async {
        let s = gestartet()
        await warte { !s.vorlaeufig }
        try? a.speicher.remove(key: Attrappe.speicherSchluessel)
        // Wie bei einem Nichtmitglied: Ohne Anmeldung faellt ich() aus, und Home fragt sonst nichts.
        s.standMerken(inhalt(.fehler("Keine Verbindung", ohneAntwort: true)), s.beleg())
        XCTAssertFalse(ablage.da)
    }

    // MARK: - Ohne Antwort

    func testOhneNetzBleibtErUndDieNaechsteAntwortEntscheidet() async {
        a.netzAus()
        let s = gestartet()
        _ = await s.ichVomStart()
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertTrue(s.vorlaeufig)
        XCTAssertTrue(ablage.da)
        a.setzeFuerAlle(nil)
        a.setze("ich", json: ich { $0["onboarding_offen"] = true })
        await s.ladeIch()
        XCTAssertEqual(s.ziel, .onboarding)
        XCTAssertFalse(ablage.da)
    }

    /// Beim ersten Mal gibt es keinen Stand: Auch dann steht niemand lange vor dem Logo.
    func testHaengendesNetzOhneStandFuehrtInDieTabs() async {
        ablage.loeschen()
        ichHaengt(ich { $0["onboarding_offen"] = true })
        let s = a.sitzung(standAblage: ablage, startFrist: .milliseconds(200))
        s.starten()
        XCTAssertEqual(s.ziel, .laden)
        await warte { s.ziel == .tabs }
        XCTAssertEqual(s.ziel, .tabs)
        XCTAssertNil(s.ich)
        tor.leave()
        await warte { s.ziel == .onboarding }
        XCTAssertEqual(s.ziel, .onboarding, "Die Antwort entscheidet noch")
    }

    func testFristGiltNichtFuerDieAnmeldung() async {
        ablage.loeschen()
        let s = a.sitzung(.keine, standAblage: ablage, startFrist: .milliseconds(50))
        s.starten()
        try? await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(s.ziel, .anmelden)
    }

    /// Laesst sich das Token nicht erneuern, fragte supabase-swift ohne Anmeldung, und es hiesse "keine Berechtigung".
    func testOhneTokenGehtNichtsHinaus() async {
        for ausfall in [Attrappe.Antwort.netzfehler(.notConnectedToInternet), .authFehler("unexpected_failure", "Oops", status: 500), .json("<html>Anmelden im WLAN</html>", status: 403)] {
            a.setze("/auth/v1/token", ausfall)
            do {
                _ = try await Startdaten(Rpc(client: a.client(.abgelaufen))).meineBuchungen()
                XCTFail("Ohne Token keine Termine")
            } catch {
                XCTAssertTrue(Meldung.aus(error).ohneAntwort)
            }
        }
        XCTAssertEqual(a.rpcs, [])
    }

    /// Das Widget teilt den Schluesselbund: Hat es die Sitzung zuerst erneuert, verwirft supabase-swift die eigene Antwort.
    func testVomWidgetErneuerteSitzungGilt() async throws {
        let client = a.client(.abgelaufen)
        let speicher = a.speicher
        a.setze("/auth/v1/token") { _ in
            var vomWidget = Beispiel.sitzung()
            vomWidget.refreshToken = "vom-widget"
            speicher.lege(vomWidget, unter: Attrappe.speicherSchluessel)
            return .json(Beispiel.anmeldung("zu-spaet"))
        }
        let termine = try await Startdaten(Rpc(client: client)).meineBuchungen()
        XCTAssertEqual(termine.count, 2)
        XCTAssertEqual(a.aufrufe("meine_buchungen").first?.kopf["Authorization"], "Bearer \(Beispiel.sitzung().accessToken)")
    }

    func testLaengstensWartetNichtAufUnabbrechbares() async {
        let von = ContinuousClock.now
        do {
            try await laengstens(.milliseconds(100)) {
                await withCheckedContinuation { weiter in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { weiter.resume() }
                }
            }
            XCTFail("Frist abgelaufen")
        } catch {
            XCTAssertEqual((error as? URLError)?.code, .timedOut)
        }
        XCTAssertLessThan(ContinuousClock.now - von, .seconds(2))
    }
}

/// Der Schluesselbund vor dem ersten Entsperren.
private struct GesperrteAblage: AuthLocalStorage {
    struct Gesperrt: Error {}
    func store(key: String, value: Data) throws { throw Gesperrt() }
    func retrieve(key: String) throws -> Data? { throw Gesperrt() }
    func remove(key: String) throws { throw Gesperrt() }
}
