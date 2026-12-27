import SwiftUI
import UserNotifications
import XCTest
@testable import TCMuckensturm

/// Ein Geraet ohne Systemdialog und ohne APNs.
private final class Testgeraet: @unchecked Sendable {
    private let schloss = NSLock()
    private var _status: UNAuthorizationStatus = .notDetermined
    private var _gefragt = 0
    private var _angefordert = 0
    var status: UNAuthorizationStatus {
        get { schloss.withLock { _status } }
        set { schloss.withLock { _status = newValue } }
    }
    var gefragt: Int { schloss.withLock { _gefragt } }
    var angefordert: Int { schloss.withLock { _angefordert } }
    /// Was der Nutzer im Dialog antwortet.
    var erlaubt = true
    /// Was APNs liefert: die Marke, nil = Fehlschlag.
    var marke: Data? = Data([0xAB, 0x01, 0xFF])
    /// APNs meldet sich gar nicht.
    var schweigt = false
    @MainActor weak var zentrale: PushZentrale?

    var geraet: PushGeraet {
        PushGeraet(
            status: { self.status },
            erlaubnisErbitten: {
                self.schloss.withLock { self._gefragt += 1 }
                if self.erlaubt { self.status = .authorized } else { self.status = .denied }
                return self.erlaubt
            },
            markeAnfordern: {
                self.schloss.withLock { self._angefordert += 1 }
                guard !self.schweigt else { return }
                // Wie der App-Delegate: spaeter, auf dem Hauptthread.
                Task { @MainActor in self.zentrale?.markeAngekommen(self.marke) }
            },
            name: { "Testgerät" }
        )
    }
}

/// Die Marken wie in der Datenbank: Eine gehoert einer Person, eine fremde weist sie ab.
private final class Marken: @unchecked Sendable {
    private let schloss = NSLock()
    private var besitzer: [String: String] = [:]
    /// Der Server fuehrt das Anmelden aus, die Antwort kommt nicht an.
    private var _antwortFehlt = false
    var antwortFehlt: Bool {
        get { schloss.withLock { _antwortFehlt } }
        set { schloss.withLock { _antwortFehlt = newValue } }
    }
    /// Der Server fuehrt das Anmelden aus, die Antwort kommt erst, wenn der Test die Gruppe verlaesst.
    private var _spaet: DispatchGroup?
    var spaet: DispatchGroup? {
        get { schloss.withLock { _spaet } }
        set { schloss.withLock { _spaet = newValue } }
    }
    var angemeldet: [String: String] { schloss.withLock { besitzer } }

    func konto(_ person: String, _ a: Attrappe) -> Pushdaten {
        a.setze("push_geraet_anmelden") { [self] anfrage in
            schloss.withLock {
                let marke = anfrage.text("p_token")!
                if let wer = besitzer[marke], wer != person { return .fehler("23514", "Dieses Gerät ist noch für ein anderes Mitglied angemeldet.") }
                besitzer[marke] = person
                if let _spaet { return .sobald(_spaet, "", status: 204) }
                return _antwortFehlt ? .netzfehler(.networkConnectionLost) : .leer
            }
        }
        a.setze("push_geraet_abmelden") { [self] anfrage in
            schloss.withLock {
                let marke = anfrage.text("p_token")!
                guard besitzer[marke] == person else { return .json("false") }
                besitzer[marke] = nil
                return .json("true")
            }
        }
        return Pushdaten(client: a.client())
    }
}

/**
 * Der Push-Weg ohne echtes Geraet: Marke an- und abmelden (App/PushAnmeldung.swift,
 * Daten/Pushdaten.swift) ueber die Naht `PushGeraet`.
 */
@MainActor
final class PushAnmeldungTests: XCTestCase {
    private var a: Attrappe!
    private var geraet: Testgeraet!
    private var speicher: UserDefaults!
    private var zentrale: PushZentrale!
    private var daten: Pushdaten!
    private let suite = "tcm-push-tests"

    override func setUp() async throws {
        a = Attrappe()
        a.setze("push_geraet_aktiv", json: "true")
        geraet = Testgeraet()
        UserDefaults().removePersistentDomain(forName: suite)
        speicher = UserDefaults(suiteName: suite)
        zentrale = PushZentrale(geraet: geraet.geraet, speicher: speicher)
        geraet.zentrale = zentrale
        daten = Pushdaten(client: a.client())
    }

    override func tearDown() async throws {
        UserDefaults().removePersistentDomain(forName: suite)
    }

    private var gespeichert: String? { speicher.string(forKey: PushZentrale.markeSchluessel) }

    func testMarkeAlsHex() {
        XCTAssertEqual(Pushmarke.hex(Data([0x00, 0x0F, 0xAB, 0xFF])), "000fabff")
        XCTAssertEqual(Pushmarke.hex(Data()), "")
    }

    func testErlaubt() {
        XCTAssertTrue(PushZentrale.erlaubt(.authorized))
        XCTAssertTrue(PushZentrale.erlaubt(.provisional))
        XCTAssertTrue(PushZentrale.erlaubt(.ephemeral))
        XCTAssertFalse(PushZentrale.erlaubt(.denied))
        XCTAssertFalse(PushZentrale.erlaubt(.notDetermined))
    }

    // MARK: - Anmelden

    func testAnmelden() async {
        let r = await zentrale.anmelden(daten)
        XCTAssertEqual(r, .erfolg("Benachrichtigungen sind eingeschaltet."))
        XCTAssertEqual(geraet.gefragt, 1)
        XCTAssertEqual(
            a.letzte("push_geraet_anmelden") as? [String: String],
            ["p_token": "ab01ff", "p_plattform": "ios", "p_geraetename": "Testgerät", "p_anbieter": "apns"]
        )
        XCTAssertEqual(gespeichert, "ab01ff")
        let an = await zentrale.istAngemeldet(daten)
        XCTAssertTrue(an)
        XCTAssertEqual(a.letzte("push_geraet_aktiv") as? [String: String], ["p_token": "ab01ff"])
    }

    /// Schon erlaubt: kein zweiter Dialog.
    func testAnmeldenOhneDialog() async {
        geraet.status = .provisional
        let r = await zentrale.anmelden(daten)
        XCTAssertTrue(r.ok)
        XCTAssertEqual(geraet.gefragt, 0)
    }

    func testAnmeldenOhneErlaubnis() async {
        // Im Dialog abgelehnt.
        geraet.erlaubt = false
        var r = await zentrale.anmelden(daten)
        XCTAssertEqual(r, .fehler("Ohne Erlaubnis des Geräts geht es nicht."))
        XCTAssertEqual(geraet.gefragt, 1)
        // Frueher abgelehnt: iOS fragt kein zweites Mal.
        r = await zentrale.anmelden(daten)
        XCTAssertFalse(r.ok)
        XCTAssertEqual(geraet.gefragt, 1)
        XCTAssertEqual(geraet.angefordert, 0)
        XCTAssertTrue(a.anfragen.isEmpty)
        XCTAssertNil(gespeichert)
    }

    func testAnmeldenOhneMarke() async {
        // APNs meldet einen Fehlschlag (Simulator ohne Push, kein Netz).
        geraet.marke = nil
        var r = await zentrale.anmelden(daten)
        XCTAssertEqual(r, .fehler("Das Gerät hat keine Kennung geliefert."))
        // APNs meldet sich gar nicht: nach der Frist dasselbe, kein Haenger.
        geraet.schweigt = true
        r = await PushZentrale(geraet: geraet.geraet, speicher: speicher, frist: .milliseconds(150)).anmelden(daten)
        XCTAssertEqual(r, .fehler("Das Gerät hat keine Kennung geliefert."))
        XCTAssertTrue(a.anfragen.isEmpty)
        XCTAssertNil(gespeichert)
    }

    /// Lehnt die Datenbank ab, gilt das Geraet nicht als angemeldet.
    func testAnmeldenScheitertInDerDatenbank() async {
        a.setze("push_geraet_anmelden", .fehler("P0001", "Diese Kennung ist ungültig."))
        var r = await zentrale.anmelden(daten)
        XCTAssertEqual(r, .fehler("Diese Kennung ist ungültig."))
        XCTAssertNil(gespeichert)
        speicher.set("alt", forKey: PushZentrale.markeSchluessel)
        r = await zentrale.anmelden(daten)
        XCTAssertFalse(r.ok)
        XCTAssertEqual(gespeichert, "alt")
    }

    /// Das Anmelden kam an, die Antwort nicht. Nach dem Abmelden darf das Handy nicht beim alten Konto bleiben, auch
    /// nicht mit der Marke, die es davor hatte.
    func testAnmeldenOhneAntwort() async {
        let marken = Marken()
        let (noah, clara) = (marken.konto("noah", a), marken.konto("clara", Attrappe()))
        geraet.marke = Data([0x01])
        var r = await zentrale.anmelden(noah)
        geraet.marke = Data([0xAB, 0x01, 0xFF])
        marken.antwortFehlt = true
        r = await zentrale.anmelden(noah)
        XCTAssertEqual(r, Ergebnis(ok: false, meldung: DbFehler.verbindungsfehlerText, ohneAntwort: true))
        marken.antwortFehlt = false
        _ = await zentrale.abmelden(noah)
        XCTAssertEqual(marken.angemeldet, [:])
        r = await zentrale.anmelden(clara)
        XCTAssertTrue(r.ok, r.meldung)
        XCTAssertEqual(marken.angemeldet, ["ab01ff": "clara"])
    }

    /// Eine Seite mit Status 200, die nicht von der Datenbank kommt, hat nichts angemeldet.
    func testHtmlBeimAnmelden() async {
        a.setze("push_geraet_anmelden", .json("<html></html>"))
        let r = await zentrale.anmelden(daten)
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.ohneAntwort)
    }

    /// Die Absage kommt erst an, als schon das naechste Konto auf dem Geraet Push eingeschaltet hat.
    func testSpaeteAbsageSchreibtNichtsZurueck() async {
        for auffrischen in [false, true] {
            geraet.status = .authorized
            speicher.set("alt", forKey: PushZentrale.markeSchluessel)
            let a = Attrappe()
            let (daten, spaet) = (Pushdaten(client: a.client()), DispatchGroup())
            spaet.enter()
            a.setze("push_geraet_anmelden", .sobald(spaet, #"{"code":"23514","message":"Nein."}"#, status: 400))
            let zentrale = zentrale!
            let vorgang = Task { if auffrischen { await zentrale.auffrischen(daten) } else { _ = await zentrale.anmelden(daten) } }
            await warte { a.aufrufe("push_geraet_anmelden").count == 1 }
            _ = await zentrale.abmelden(daten)
            XCTAssertNil(gespeichert)
            let r = await zentrale.anmelden(self.daten)
            XCTAssertTrue(r.ok)
            spaet.leave()
            await vorgang.value
            XCTAssertEqual(gespeichert, "ab01ff")
        }
    }

    /// Zwei Versuche zugleich: Der Schalter wurde neu geoeffnet, oder die App frischt gerade auf. Welcher von beiden auch
    /// abgelehnt wird: Das Abmelden nimmt die Marke des iPhones weg, und das naechste Konto kann einschalten.
    func testZweiVersucheZugleich() async {
        geraet.status = .authorized
        let nein = #"{"code":"PGRST301","message":"JWT expired"}"#
        for auffrischen in [false, true] {
            for ersterAbgelehnt in [true, false] {
                let (a, marken, spaet, fall) = (Attrappe(), Marken(), DispatchGroup(), "\(auffrischen) \(ersterAbgelehnt)")
                var noah = marken.konto("noah", a)
                let zentrale = zentrale!
                if auffrischen {
                    geraet.marke = Data([0x01])
                    _ = await zentrale.anmelden(noah)
                }
                geraet.marke = Data([0x02])
                let davor = a.aufrufe("push_geraet_anmelden").count
                spaet.enter()
                if ersterAbgelehnt { a.setze("push_geraet_anmelden", .sobald(spaet, nein, status: 401)) } else { marken.spaet = spaet }
                let erster = Task { [noah] in
                    if auffrischen { await zentrale.auffrischen(noah) } else { _ = await zentrale.anmelden(noah) }
                }
                await warte { a.aufrufe("push_geraet_anmelden").count == davor + 1 }
                if ersterAbgelehnt { noah = marken.konto("noah", a) } else { a.setze("push_geraet_anmelden", .json(nein, status: 401)) }
                let zweiter = await zentrale.anmelden(noah)
                XCTAssertEqual(zweiter.ok, ersterAbgelehnt, fall)
                spaet.leave()
                await erster.value
                marken.spaet = nil
                XCTAssertEqual(marken.angemeldet["02"], "noah", fall)
                _ = await zentrale.abmelden(noah)
                XCTAssertNil(marken.angemeldet["02"], fall)
                let clara = await zentrale.anmelden(marken.konto("clara", Attrappe()))
                XCTAssertTrue(clara.ok, "\(fall): \(clara.meldung)")
                speicher.removePersistentDomain(forName: suite)
            }
        }
    }

    /// Aus und gleich wieder an: Die spaete Antwort auf das Ausschalten vergisst die neue Anmeldung nicht.
    func testAusUndGleichWiederAn() async {
        _ = await zentrale.anmelden(daten)
        let (zentrale, daten, spaet) = (zentrale!, daten!, DispatchGroup())
        spaet.enter()
        a.setze("push_geraet_abmelden", .sobald(spaet, "true"))
        let aus = Task { await zentrale.abmelden(daten) }
        await warte { self.a.aufrufe("push_geraet_abmelden").count == 1 }
        let an = await zentrale.anmelden(daten)
        XCTAssertTrue(an.ok)
        spaet.leave()
        _ = await aus.value
        XCTAssertEqual(gespeichert, "ab01ff")
    }

    /// Die Marke von APNs kommt erst, als sich die Person schon abmeldet: Dann meldet sie niemand mehr an.
    func testAbmeldenWaehrendDesWartensAufApns() async {
        geraet.schweigt = true
        let (zentrale, daten) = (zentrale!, daten!)
        let vorgang = Task { await zentrale.anmelden(daten) }
        await warte { self.geraet.angefordert == 1 }
        _ = await zentrale.abmelden(daten)
        zentrale.markeAngekommen(Data([0x01]))
        let r = await vorgang.value
        XCTAssertFalse(r.ok)
        XCTAssertTrue(a.anfragen.isEmpty)
        XCTAssertNil(gespeichert)
    }

    // MARK: - Abmelden

    func testAbmelden() async {
        // Nichts angemeldet: nichts zu tun.
        var r = await zentrale.abmelden(daten)
        XCTAssertEqual(r, .erfolg(""))
        XCTAssertTrue(a.anfragen.isEmpty)

        _ = await zentrale.anmelden(daten)
        r = await zentrale.abmelden(daten)
        XCTAssertEqual(r, .erfolg("Benachrichtigungen sind ausgeschaltet."))
        XCTAssertEqual(a.letzte("push_geraet_abmelden") as? [String: String], ["p_token": "ab01ff"])
        XCTAssertNil(gespeichert)
        let an = await zentrale.istAngemeldet(daten)
        XCTAssertFalse(an)
    }

    /// Scheitert das Entfernen, vergisst das Geraet die Marke trotzdem - der Fehler steht im Ergebnis.
    func testAbmeldenMitFehler() async {
        speicher.set("alt", forKey: PushZentrale.markeSchluessel)
        a.setze("push_geraet_abmelden", .netzfehler(.timedOut))
        let r = await zentrale.abmelden(daten)
        XCTAssertEqual(r, .fehler(DbFehler.verbindungsfehlerText))
        XCTAssertNil(gespeichert)
    }

    // MARK: - Zustand

    func testIstAngemeldet() async {
        var an = await zentrale.istAngemeldet(daten)
        XCTAssertFalse(an, "Ohne gespeicherte Marke")
        XCTAssertTrue(a.anfragen.isEmpty)

        speicher.set("ab01ff", forKey: PushZentrale.markeSchluessel)
        geraet.status = .denied
        an = await zentrale.istAngemeldet(daten)
        XCTAssertFalse(an, "In den Einstellungen abgeschaltet")
        XCTAssertTrue(a.anfragen.isEmpty)

        geraet.status = .authorized
        an = await zentrale.istAngemeldet(daten)
        XCTAssertTrue(an)
        // Stillgelegt oder fremd.
        a.setze("push_geraet_aktiv", json: "false")
        an = await zentrale.istAngemeldet(daten)
        XCTAssertFalse(an)
        a.setze("push_geraet_aktiv", json: "null")
        an = await zentrale.istAngemeldet(daten)
        XCTAssertFalse(an)
        a.setze("push_geraet_aktiv", .netzfehler(.notConnectedToInternet))
        an = await zentrale.istAngemeldet(daten)
        XCTAssertFalse(an)
    }

    // MARK: - Auffrischen

    func testAuffrischenOhneAnmeldung() async {
        geraet.status = .authorized
        await zentrale.auffrischen(daten)
        XCTAssertEqual(geraet.angefordert, 0, "War Push nie an, wird APNs nicht gefragt")
        XCTAssertTrue(a.anfragen.isEmpty)
    }

    func testAuffrischenGleicheMarke() async {
        geraet.status = .authorized
        speicher.set("ab01ff", forKey: PushZentrale.markeSchluessel)
        await zentrale.auffrischen(daten)
        XCTAssertEqual(geraet.angefordert, 1)
        XCTAssertTrue(a.anfragen.isEmpty)
        // Erlaubnis entzogen: gar nicht erst fragen.
        geraet.status = .denied
        await zentrale.auffrischen(daten)
        XCTAssertEqual(geraet.angefordert, 1)
    }

    /// APNs hat eine neue Marke vergeben: neue anmelden, alte entfernen.
    func testAuffrischenNeueMarke() async {
        geraet.status = .authorized
        speicher.set("alt", forKey: PushZentrale.markeSchluessel)
        await zentrale.auffrischen(daten)
        XCTAssertEqual(a.letzte("push_geraet_anmelden")?["p_token"] as? String, "ab01ff")
        XCTAssertEqual(a.letzte("push_geraet_abmelden") as? [String: String], ["p_token": "alt"])
        XCTAssertEqual(a.rpcs, ["push_geraet_anmelden", "push_geraet_abmelden"])
        XCTAssertEqual(gespeichert, "ab01ff")
    }

    func testAuffrischenScheitert() async {
        geraet.status = .authorized
        speicher.set("alt", forKey: PushZentrale.markeSchluessel)
        a.setze("push_geraet_anmelden", .fehler("P0001", "Nein."))
        await zentrale.auffrischen(daten)
        XCTAssertEqual(gespeichert, "alt", "Die alte Marke bleibt, bis die neue angemeldet ist")
        XCTAssertTrue(a.aufrufe("push_geraet_abmelden").isEmpty)
    }

    /// Ob die neue Marke ankam, ist offen: Der naechste Start fragt noch einmal, und Abmelden nimmt beide weg. Das bleibt
    /// so, wenn der naechste Versuch abgelehnt wird - ueber den ersten sagt das nichts.
    func testAuffrischenOhneAntwort() async {
        geraet.status = .authorized
        for (abgelehnt, abmelden) in [(false, false), (false, true), (true, true)] {
            let marken = Marken()
            let noah = marken.konto("noah", a)
            geraet.marke = Data([0x01])
            _ = await zentrale.anmelden(noah)
            geraet.marke = Data([0x02])
            marken.antwortFehlt = true
            await zentrale.auffrischen(noah)
            XCTAssertEqual(marken.angemeldet, ["01": "noah", "02": "noah"])
            marken.antwortFehlt = false
            if abgelehnt {
                a.setze("push_geraet_anmelden", .fehler("P0001", "Nein."))
                await zentrale.auffrischen(noah)
            }
            if abmelden { _ = await zentrale.abmelden(noah) } else { await zentrale.auffrischen(noah) }
            XCTAssertEqual(marken.angemeldet, abmelden ? [:] : ["02": "noah"])
        }
    }

    /// Die Marke wechselt noch einmal, waehrend die davor offen ist: Abmelden kennt trotzdem alle.
    func testAbmeldenKenntAlleMarken() async {
        let marken = Marken()
        let noah = marken.konto("noah", a)
        geraet.marke = Data([0x01])
        _ = await zentrale.anmelden(noah)
        marken.antwortFehlt = true
        for marke in [0x02, 0x03] as [UInt8] {
            geraet.marke = Data([marke])
            await zentrale.auffrischen(noah)
        }
        XCTAssertEqual(marken.angemeldet, ["01": "noah", "02": "noah", "03": "noah"])
        _ = await zentrale.abmelden(noah)
        XCTAssertEqual(marken.angemeldet, [:])
    }

    /// Aus einer Sicherung kommt die Marke des alten iPhones mit. Wer auf dem neuen einschaltet, nimmt sie dort nicht weg,
    /// auch nicht beim naechsten Start und auch nicht, wenn erst der zweite Versuch eine Antwort bekam.
    func testEinschaltenLaesstDasAlteIPhone() async {
        let marken = Marken()
        let noah = marken.konto("noah", a)
        geraet.marke = Data([0x01])
        _ = await zentrale.anmelden(noah)
        geraet.marke = Data([0x02])
        for antwortFehlt in [true, false] {
            marken.antwortFehlt = antwortFehlt
            _ = await zentrale.anmelden(noah)
        }
        await zentrale.auffrischen(noah)
        XCTAssertEqual(marken.angemeldet, ["01": "noah", "02": "noah"])
    }

    // MARK: - Tippen auf eine Nachricht

    func testGeoeffnet() {
        XCTAssertNil(zentrale.offenesZiel)
        zentrale.geoeffnet([:])
        XCTAssertNil(zentrale.offenesZiel, "Ohne Ziel oeffnet sich nur die App")
        zentrale.geoeffnet(["ziel": "https://boese.example"])
        XCTAssertNil(zentrale.offenesZiel)
        zentrale.geoeffnet(["art": "buchung_eingetragen", "ziel": "/plaetze/spiele"])
        XCTAssertEqual(zentrale.offenesZiel, .plaetze(.spiele(offeneZuerst: false)))
        zentrale.geoeffnet(["art": "veranstaltung_neu", "veranstaltung_id": "e0000000-0000-4000-8000-000000000001"])
        XCTAssertEqual(zentrale.offenesZiel, .veranstaltung(id: "e0000000-0000-4000-8000-000000000001"))
        zentrale.geoeffnet(["art": "irgendwas"])
        XCTAssertEqual(zentrale.offenesZiel, .nachrichten)
        // Eine Nachricht ohne Ziel verdraengt das wartende nicht.
        zentrale.geoeffnet([:])
        XCTAssertEqual(zentrale.offenesZiel, .nachrichten)
    }

    /// Die Nutzdaten, wie APNs sie liefert: Texte neben `aps`.
    func testNutzdaten() {
        let userInfo: [AnyHashable: Any] = [
            "aps": ["alert": ["title": "Jemand spielt mit"]], "art": "buchung_eingetragen", "ziel": "/plaetze/spiele", "zahl": 3,
        ]
        let texte = PushZiel.texte(userInfo)
        XCTAssertEqual(texte, ["art": "buchung_eingetragen", "ziel": "/plaetze/spiele"])
        zentrale.geoeffnet(texte)
        XCTAssertEqual(zentrale.offenesZiel, .plaetze(.spiele(offeneZuerst: false)))
    }

    /// Der App-Delegate haengt sich an die Mitteilungszentrale und reicht die Marke weiter.
    func testAppDelegate() {
        let zentrale = UNUserNotificationCenter.current()
        let vorher = zentrale.delegate
        defer { zentrale.delegate = vorher }
        let delegate = PushAppDelegate()
        XCTAssertTrue(delegate.application(UIApplication.shared, didFinishLaunchingWithOptions: nil))
        XCTAssertTrue(zentrale.delegate === delegate)
        // Niemand wartet: beide Wege duerfen dann nichts tun.
        delegate.application(UIApplication.shared, didRegisterForRemoteNotificationsWithDeviceToken: Data([1, 2]))
        delegate.application(UIApplication.shared, didFailToRegisterForRemoteNotificationsWithError: URLError(.unknown))
    }
}

/// Navigation aus einer Mitteilung: das wartende Ziel oeffnet sich, sobald die Tabs stehen (App/PushNavigation.swift).
final class PushNavigationTests: BildschirmTestfall {
    override func setUp() async throws {
        try await super.setUp()
        await MainActor.run { PushZentrale.shared.offenesZiel = nil }
    }

    override func tearDown() async throws {
        await MainActor.run { PushZentrale.shared.offenesZiel = nil }
        try await super.tearDown()
    }

    private func oeffne(_ daten: [String: String], kaltstart: Bool = false, erwartet: [String], datei: StaticString = #filePath, zeile: UInt = #line) async {
        let a = Attrappe()
        // Kaltstart: das Tippen kam, bevor die Tabs stehen.
        if kaltstart { PushZentrale.shared.geoeffnet(daten) }
        buehne.zeige(HauptTabs().environment(a.sitzung()))
        _ = await buehne.warteAuf(["Hallo, Noah"])
        if !kaltstart { PushZentrale.shared.geoeffnet(daten) }
        let fehlt = await buehne.warteAuf(erwartet)
        XCTAssertEqual(fehlt, [], "in \(buehne.texte())", file: datei, line: zeile)
        XCTAssertNil(PushZentrale.shared.offenesZiel, "Jedes Ziel wird nur einmal geoeffnet", file: datei, line: zeile)
        haengeAn(buehne.bild(), name: "push-\(daten["ziel"] ?? daten["art"] ?? "")".replacingOccurrences(of: "/", with: "-"))
    }

    func testNachrichten() async {
        await oeffne(["art": "buchung_storniert"], erwartet: ["Neuigkeiten", "Jemand spielt mit", "Schließen"])
    }

    func testNachrichtenBeimKaltstart() async {
        await oeffne(["ziel": "/nachrichten"], kaltstart: true, erwartet: ["Neuigkeiten", "Jemand spielt mit"])
    }

    func testVeranstaltung() async {
        await oeffne(["art": "veranstaltung_neu", "veranstaltung_id": "e0000000-0000-4000-8000-000000000001"], erwartet: ["Sommerfest", "Clubhaus"])
    }

    func testSpiele() async {
        await oeffne(["ziel": "/plaetze/spiele?zeige=offen"], erwartet: ["Meine & offene Spiele", "Mitspielen"])
    }

    func testBelegung() async {
        await oeffne(["ziel": "/plaetze"], kaltstart: true, erwartet: ["Belegung nach Plätzen und Uhrzeit"])
    }

    func testKonto() async {
        await oeffne(["ziel": "/konto"], erwartet: ["Abrechnung"])
    }
}
