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

/// Die Marken beim Server. Er fuehrt die Aufrufe in der Reihenfolge aus, in der sie ankommen.
private final class Server: @unchecked Sendable {
    /// Was mit einem Aufruf geschieht.
    enum Weg: CaseIterable {
        case erfolg, nein
        /// Ausgefuehrt, aber die Antwort geht verloren.
        case ohneAntwort
        /// Kommt nie an.
        case verloren
        /// Ausgefuehrt, aber die Antwort kommt erst mit `weiter()`.
        case haengt
        /// Kommt erst mit `weiter()` an, oder wenn die App abbricht.
        case unterwegs
        /// Kommt nie an; ohne Abbruch merkt die App es erst mit `weiter()`.
        case verschollen
    }

    private let schloss = NSLock()
    private var besitzer: [String: String]
    private let halt = DispatchGroup()
    private var haelt = true

    init(_ angemeldet: [String: String] = [:]) {
        besitzer = angemeldet
        halt.enter()
    }

    deinit { weiter() }

    var angemeldet: [String: String] { schloss.withLock { besitzer } }

    func stilllegen(_ marke: String) { schloss.withLock { besitzer[marke] = nil } }

    /// Was hing oder unterwegs war, geht jetzt weiter.
    func weiter() {
        if schloss.withLock({ defer { haelt = false }; return haelt }) { halt.leave() }
    }

    /// Die naechsten Aufrufe ueber `a` kommen von `person` und nehmen der Reihe nach diese Wege, alle weiteren gelingen.
    /// `abmelden`: Diese Marken gehen beim Abmelden immer denselben Weg.
    @discardableResult
    func bediene(_ a: Attrappe, als person: String, _ wege: [Weg] = [], abmelden: [String: Weg] = [:]) -> Leitung {
        let leitung = Leitung(wege)
        a.setze("push_geraet_anmelden") { [self] anfrage in
            let marke = anfrage.text("p_token")!
            return antwort(leitung.naechster()) { [self] in
                if let wer = besitzer[marke], wer != person { return .fehler("23514", "Dieses Gerät ist noch für ein anderes Mitglied angemeldet.") }
                besitzer[marke] = person
                return .leer
            } erhalten: {
                if case .json("", _) = $0 { leitung.bestaetigt(marke) }
            }
        }
        a.setze("push_geraet_abmelden") { [self] anfrage in
            let marke = anfrage.text("p_token")!
            return antwort(abmelden[marke] ?? leitung.naechster()) { [self] in
                guard besitzer[marke] == person else { return .json("false") }
                besitzer[marke] = nil
                return .json("true")
            }
        }
        a.setze("push_geraet_aktiv") { [self] anfrage in .json(angemeldet[anfrage.text("p_token")!] == person ? "true" : "false") }
        return leitung
    }

    /// `erhalten`: Die App bekommt diese Antwort, sie hat nicht vorher abgebrochen.
    private func antwort(
        _ weg: Weg, _ aendern: @escaping @Sendable () -> Attrappe.Antwort, erhalten: @escaping @Sendable (Attrappe.Antwort) -> Void = { _ in }
    ) -> Attrappe.Antwort {
        let ausfuehren: @Sendable () -> Attrappe.Antwort = { [schloss] in schloss.withLock(aendern) }
        func spaeter(_ ankunft: @escaping @Sendable () -> Attrappe.Antwort) -> Attrappe.Antwort {
            .unterwegs(halt) { [self] in
                let antwort = ankunft()
                if !schloss.withLock({ haelt }) { erhalten(antwort) }
                return antwort
            }
        }
        switch weg {
        case .erfolg, .haengt:
            let antwort = ausfuehren()
            if weg == .haengt { return spaeter { antwort } }
            erhalten(antwort)
            return antwort
        case .nein: return .abgelaufen
        case .ohneAntwort: _ = ausfuehren(); return .netzfehler(.networkConnectionLost)
        case .verloren: return .netzfehler(.timedOut)
        case .unterwegs: return spaeter(ausfuehren)
        case .verschollen: return spaeter { .netzfehler(.timedOut) }
        }
    }

    /// Wie viele Aufrufe hinaus sind, und welche Anmeldungen die App bestaetigt bekam.
    final class Leitung: @unchecked Sendable {
        private let schloss = NSLock()
        private var wege: [Weg]
        private var _hinaus = 0
        private var _bestaetigt: Set<String> = []
        var hinaus: Int { schloss.withLock { _hinaus } }
        var bestaetigt: Set<String> { schloss.withLock { _bestaetigt } }

        init(_ wege: [Weg]) { self.wege = wege }

        func naechster() -> Weg {
            schloss.withLock {
                _hinaus += 1
                return wege.isEmpty ? .erfolg : wege.removeFirst()
            }
        }

        func bestaetigt(_ marke: String) { schloss.withLock { _ = _bestaetigt.insert(marke) } }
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
        a.setze("push_geraet_abmelden", json: "true")
        geraet = Testgeraet()
        UserDefaults().removePersistentDomain(forName: suite)
        speicher = UserDefaults(suiteName: suite)
        zentrale = PushZentrale(geraet: geraet.geraet, speicher: speicher)
        geraet.zentrale = zentrale
        daten = Pushdaten(client: a.client())
    }

    /// Push ist an mit Marke 01, und APNs hat inzwischen 02 vergeben.
    private func angemeldetMitNeuerMarke() -> Server {
        speicher.removePersistentDomain(forName: suite)
        speicher.set("01", forKey: PushZentrale.markeSchluessel)
        geraet.status = .authorized
        geraet.marke = Data([0x02])
        return Server(["01": "noah"])
    }

    /// Die App startet neu; gemerkt ist nur, was im Speicher steht.
    private func neustart() {
        zentrale = PushZentrale(geraet: geraet.geraet, speicher: speicher)
        geraet.zentrale = zentrale
    }

    /// Wie `warte`, aber eine abgelaufene Frist macht den Test rot.
    private func bis(_ was: String, datei: StaticString = #filePath, zeile: UInt = #line, _ bedingung: () -> Bool) async {
        let da = await warte(bis: bedingung)
        XCTAssertTrue(da, "Nie eingetreten: \(was)", file: datei, line: zeile)
    }

    /// Wartet nicht auf das Ende; danach steht der Aufruf in der Reihe.
    private func starte(_ aufruf: @escaping @MainActor () async -> Ergebnis) async -> Task<Ergebnis, Never> {
        var gerufen = false
        let aufgabe = Task { gerufen = true; return await aufruf() }
        await bis("Aufruf hat begonnen") { gerufen }
        return aufgabe
    }

    /// Das naechste Mitglied schaltet auf demselben iPhone ein.
    private func claraSchaltetEin(_ server: Server, datei: StaticString = #filePath, zeile: UInt = #line) async {
        let a = Attrappe()
        server.bediene(a, als: "clara")
        let r = await zentrale.anmelden(Pushdaten(client: a.client()))
        XCTAssertTrue(r.ok, r.meldung, file: datei, line: zeile)
        XCTAssertEqual(server.angemeldet[Pushmarke.hex(geraet.marke!)], "clara", file: datei, line: zeile)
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
        let an = await zentrale.istAngemeldet(daten)
        XCTAssertFalse(an)
        speicher.set("alt", forKey: PushZentrale.markeSchluessel)
        r = await zentrale.anmelden(daten)
        XCTAssertFalse(r.ok)
        XCTAssertEqual(gespeichert, "alt")
    }

    /// Das Einschalten kam an, die Antwort nicht. Nach einem Neustart sagt der Schalter, was beim Server steht, und das
    /// Abmelden nimmt die Marke weg - auch wenn ein zweiter Versuch ein Nein bekam: ueber den ersten sagt das nichts.
    func testAnmeldenOhneAntwort() async {
        for zweiter in [nil, Server.Weg.nein] {
            let server = Server()
            server.bediene(a, als: "noah", [.ohneAntwort] + [zweiter].compactMap(\.self))
            var r = await zentrale.anmelden(daten)
            XCTAssertEqual(r, Ergebnis(ok: false, meldung: DbFehler.verbindungsfehlerText, ohneAntwort: true))
            if zweiter != nil { r = await zentrale.anmelden(daten) }
            XCTAssertFalse(r.ok)
            neustart()
            let an = await zentrale.istAngemeldet(daten)
            XCTAssertTrue(an)
            _ = await zentrale.abmelden(daten)
            XCTAssertEqual(server.angemeldet, [:])
            await claraSchaltetEin(server)
            speicher.removePersistentDomain(forName: suite)
        }
    }

    /// Eine Seite mit Status 200, die nicht von der Datenbank kommt, hat nichts angemeldet.
    func testHtmlBeimAnmelden() async {
        a.setze("push_geraet_anmelden", .json("<html></html>"))
        let r = await zentrale.anmelden(daten)
        XCTAssertFalse(r.ok)
        XCTAssertTrue(r.ohneAntwort)
    }

    /// In der Sicherung steht die Marke des alten iPhones. Wer auf dem neuen einschaltet, nimmt sie dort nicht weg, auch
    /// nicht nach einem Neustart, wenn die Antwort fehlte.
    func testEinschaltenLaesstDasAlteIPhone() async {
        for weg in [Server.Weg.erfolg, .ohneAntwort] {
            let server = angemeldetMitNeuerMarke()
            geraet.status = .notDetermined // Hier hat die App noch nie gefragt.
            server.bediene(a, als: "noah", [weg])
            _ = await zentrale.anmelden(daten)
            neustart()
            await zentrale.auffrischen(daten)
            _ = await zentrale.anmelden(daten)
            XCTAssertEqual(server.angemeldet, ["01": "noah", "02": "noah"])
        }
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

    /// Das Abmelden kam nicht an: Beim naechsten Mal geht es noch einmal zum Server, auch wenn sich dazwischen ein anderes
    /// Mitglied abgemeldet hat. Das darf die Marke nicht loeschen, die Datenbank antwortet dann mit `false`.
    func testAbmeldenOhneAntwort() async {
        for claraDazwischen in [false, true] {
            let server = angemeldetMitNeuerMarke()
            server.bediene(a, als: "noah", [.verloren])
            var r = await zentrale.abmelden(daten)
            XCTAssertEqual(r, Ergebnis(ok: false, meldung: DbFehler.verbindungsfehlerText, ohneAntwort: true))
            XCTAssertNil(gespeichert)
            if claraDazwischen {
                server.bediene(a, als: "clara")
                let an = await zentrale.istAngemeldet(daten)
                XCTAssertFalse(an)
                r = await zentrale.abmelden(daten)
                XCTAssertTrue(r.ok)
                server.bediene(a, als: "noah")
            }
            let an = await zentrale.istAngemeldet(daten)
            XCTAssertTrue(an)
            r = await zentrale.abmelden(daten)
            XCTAssertTrue(r.ok)
            XCTAssertEqual(server.angemeldet, [:])
        }
    }

    // MARK: - Reihenfolge

    /// Beim Abmelden ist noch eine Anmeldung unterwegs, und dahinter wartet das Einschalten. Beide werden abgebrochen,
    /// statt die Frist zu verbrauchen, und keine kommt danach an.
    func testAbmeldenWaehrendDesAuffrischens() async throws {
        for weg in [Server.Weg.unterwegs, .haengt] {
            let server = angemeldetMitNeuerMarke()
            server.bediene(a, als: "noah", [weg])
            let (zentrale, daten, davor) = (zentrale!, daten!, a.anfragen.count)
            let auffrischen = Task { await zentrale.auffrischen(daten) }
            await bis("Anmeldung ist hinaus") { a.anfragen.count > davor }
            let einschalten = await starte { await zentrale.anmelden(daten) }
            let r = try await mitFrist(Sitzung.frist) { await zentrale.abmelden(daten) }
            XCTAssertTrue(r.ok, r.meldung)
            server.weiter()
            await auffrischen.value
            let an = await einschalten.value
            XCTAssertFalse(an.ok)
            XCTAssertEqual(server.angemeldet, [:], "\(weg)")
            await claraSchaltetEin(server)
        }
    }

    /// Aus und gleich wieder an: Das Einschalten wartet auf das Ausschalten, sonst kaeme das zuletzt an.
    func testAusUndGleichWiederAn() async {
        let server = angemeldetMitNeuerMarke()
        geraet.marke = Data([0x01])
        server.bediene(a, als: "noah", [.unterwegs])
        let (zentrale, daten) = (zentrale!, daten!)
        let aus = Task { await zentrale.abmelden(daten) }
        await bis("Abmeldung ist hinaus") { a.aufrufe("push_geraet_abmelden").count == 1 }
        let an = await starte { await zentrale.anmelden(daten) }
        let zuFrueh = await warte(hoechstens: 0.5) { !a.aufrufe("push_geraet_anmelden").isEmpty }
        XCTAssertFalse(zuFrueh)
        server.weiter()
        let (r1, r2) = (await aus.value, await an.value)
        XCTAssertTrue(r1.ok && r2.ok)
        XCTAssertEqual(server.angemeldet, ["01": "noah"])
        XCTAssertEqual(gespeichert, "01")
    }

    /// Der Wechsel auf 02 ist bestaetigt, nur die Antwort auf das Abmelden von 01 fehlte. Der naechste Start wiederholt
    /// nichts, was nach einem Abmelden ankommen koennte.
    func testAbmeldenNachBestaetigtemWechsel() async {
        let server = angemeldetMitNeuerMarke()
        server.bediene(a, als: "noah", [.erfolg, .ohneAntwort, .unterwegs])
        await zentrale.auffrischen(daten)
        XCTAssertEqual(server.angemeldet, ["02": "noah"])
        neustart()
        await zentrale.auffrischen(daten)
        XCTAssertEqual(a.rpcs, ["push_geraet_anmelden", "push_geraet_abmelden"])
        server.bediene(a, als: "noah")
        _ = await zentrale.abmelden(daten)
        XCTAssertEqual(a.letzte("push_geraet_abmelden") as? [String: String], ["p_token": "02"])
        XCTAssertEqual(server.angemeldet, [:])
        await claraSchaltetEin(server)
    }

    /// Der Wechsel auf 02 ist bestaetigt, aber 01 laesst sich nicht abmelden, auch nicht beim Ausschalten danach. Bei Apple
    /// gilt 01 nicht mehr: Beim naechsten Start darf sie Push nicht wieder einschalten.
    func testAbmeldenWaehrendDesWechsels() async {
        let server = angemeldetMitNeuerMarke()
        server.bediene(a, als: "noah", abmelden: ["01": .verschollen])
        let (zentrale, daten) = (zentrale!, daten!)
        let auffrischen = Task { await zentrale.auffrischen(daten) }
        await bis("Abmeldung von 01 ist hinaus") { a.aufrufe("push_geraet_abmelden").count == 1 }
        let aus = await starte { await zentrale.abmelden(daten) }
        await bis("02 ist weg") { server.angemeldet == ["01": "noah"] }
        server.weiter()
        await auffrischen.value
        let r = await aus.value
        XCTAssertTrue(r.ok, r.meldung)
        neustart()
        await self.zentrale.auffrischen(daten)
        XCTAssertEqual(server.angemeldet, ["01": "noah"], "02 bleibt weg")
        await claraSchaltetEin(server)
    }

    /// Bricht der Aufrufer des Auffrischens ab (die Tabs sind weg), laeuft das Einschalten davor weiter.
    func testAuffrischenAbgebrochen() async {
        let server = angemeldetMitNeuerMarke()
        server.bediene(a, als: "noah", [.unterwegs])
        let (zentrale, daten) = (zentrale!, daten!)
        let einschalten = await starte { await zentrale.anmelden(daten) }
        await bis("Anmeldung ist hinaus") { a.aufrufe("push_geraet_anmelden").count == 1 }
        let auffrischen = await starte { await zentrale.auffrischen(daten); return .erfolg("") }
        auffrischen.cancel()
        server.weiter()
        let r = await einschalten.value
        XCTAssertTrue(r.ok, r.meldung)
        _ = await auffrischen.value
        XCTAssertEqual(gespeichert, "02")
        XCTAssertEqual(server.angemeldet, ["02": "noah"])
    }

    /// Die Marke von APNs kommt erst, als sich die Person schon abmeldet: Dann meldet sie niemand mehr an, auch kein
    /// Aufruf, der noch wartet.
    func testAbmeldenWaehrendDesWartensAufApns() async throws {
        geraet.schweigt = true
        let (zentrale, daten) = (zentrale!, daten!)
        let vorgang = Task { await zentrale.anmelden(daten) }
        await bis("APNs ist gefragt") { geraet.angefordert == 1 }
        let naechster = await starte { await zentrale.anmelden(daten) }
        _ = try await mitFrist(.seconds(5)) { await zentrale.abmelden(daten) }
        zentrale.markeAngekommen(Data([0x01]))
        let (r1, r2) = (await vorgang.value, await naechster.value)
        XCTAssertFalse(r1.ok || r2.ok)
        XCTAssertTrue(a.anfragen.isEmpty)
        XCTAssertNil(gespeichert)
    }

    /// Das Abmelden selbst laeuft in die Frist: Es endet sofort, Push gilt als aus, und die Marke bleibt fuer den
    /// naechsten Versuch gemerkt.
    func testAbmeldenAbgebrochen() async {
        let server = angemeldetMitNeuerMarke()
        server.bediene(a, als: "noah", [.verloren])
        await zentrale.auffrischen(daten)
        a.setze("push_geraet_abmelden", .haengt)
        let (zentrale, daten) = (zentrale!, daten!)
        var fertig = false
        let aus = Task { defer { fertig = true }; return await zentrale.abmelden(daten) }
        // Eine haengt, die andere geht trotzdem hinaus.
        await bis("Beide Abmeldungen sind hinaus") { Set(a.aufrufe("push_geraet_abmelden").map { $0.text("p_token") }) == ["01", "02"] }
        aus.cancel()
        await bis("Es endet sofort") { fertig }
        let abgebrochen = await aus.value
        XCTAssertFalse(abgebrochen.ok)
        XCTAssertNil(gespeichert)
        server.bediene(a, als: "clara")
        await zentrale.auffrischen(daten)
        XCTAssertEqual(a.aufrufe("push_geraet_anmelden").count, 1, "Der Start schaltet beim naechsten Mitglied nichts ein")
        server.bediene(a, als: "noah")
        let r = await zentrale.abmelden(daten)
        XCTAssertTrue(r.ok)
        XCTAssertEqual(server.angemeldet, [:])
    }

    // MARK: - Schalter

    /// Der Stand vom Oeffnen der Seite trifft erst ein, nachdem jemand geschaltet hat: Hat das geklappt, gilt es. Sonst gilt
    /// der Stand, denn Push kann schon an gewesen sein.
    func testSchalterMitSpaetemStand() async throws {
        let buehne = try await Buehne()
        defer { buehne.raeumeAb() }
        geraet.status = .authorized
        for klappt in [true, false] {
            let a = Attrappe()
            let stand = DispatchGroup()
            stand.enter()
            speicher.set("ab01ff", forKey: PushZentrale.markeSchluessel)
            a.setze("push_geraet_aktiv", .sobald(stand, klappt ? "false" : "true"))
            if !klappt { a.setze("push_geraet_anmelden", .fehler("P0001", "Nein.")) }
            buehne.zeige(PushSchalter(zentrale: zentrale).environment(a.sitzung()).id(klappt))
            func an() -> Bool { buehne.knoten().contains { $0.label == PushSchalter.titel && $0.wert == "1" } }
            await bis("Der Stand ist gefragt") { a.aufrufe("push_geraet_aktiv").count == 1 }
            XCTAssertTrue(buehne.tippe(PushSchalter.titel))
            await bis("Geschaltet") { buehne.enthaelt(klappt ? "Benachrichtigungen sind eingeschaltet." : "Nein.") && an() == klappt }
            stand.leave()
            let gewechselt = await buehne.warte(hoechstens: 1) { an() != klappt }
            XCTAssertEqual(gewechselt, !klappt, "Der Schalter steht auf \(an() ? "an" : "aus")")
        }
    }

    /// Noahs Sitzung endet ohne "Abmelden", waehrend APNs noch nicht geantwortet hat: Sein Einschalten gilt nicht dem
    /// naechsten Konto.
    func testEinschaltenEndetMitDerSitzung() async throws {
        let buehne = try await Buehne()
        defer { buehne.raeumeAb() }
        (geraet.status, geraet.schweigt) = (.authorized, true)
        let s = a.sitzung()
        s.starten()
        await bis("Noah ist angemeldet") { s.ziel == .tabs }
        buehne.zeige(PushSchalter(zentrale: zentrale).environment(s))
        await bis("Schalter") { buehne.enthaelt(PushSchalter.titel) }
        XCTAssertTrue(buehne.tippe(PushSchalter.titel))
        await bis("APNs ist gefragt") { geraet.angefordert == 1 }
        // Wie supabase-swift, wenn der Server die Sitzung nicht mehr kennt.
        try await s.client.auth.signOut()
        await bis("Die Sitzung ist zu Ende") { s.ziel == .anmelden }
        a.setze("/auth/v1/token", json: Beispiel.anmeldung("clara"))
        let absage = await s.anmelden(email: "clara@example.com", passwort: "geheim123")
        XCTAssertNil(absage)
        await bis("Clara ist angemeldet") { s.ziel == .tabs && s.client.auth.currentSession?.accessToken == "clara" }
        zentrale.markeAngekommen(Data([0x01]))
        await buehne.atme(0.5)
        XCTAssertEqual(a.aufrufe("push_geraet_anmelden").count, 0)
        XCTAssertNil(gespeichert)
    }

    // MARK: - Alle Folgen

    private enum Aktion: CaseIterable {
        case einschalten
        /// APNs hat eine neue Marke vergeben - oder es ist noch die vom letzten Auffrischen.
        case auffrischen, nochmalAuffrischen
        case ausschalten, kontoAbmelden

        var frischtAuf: Bool { self == .auffrischen || self == .nochmalAuffrischen }
        var schaltetAus: Bool { self == .ausschalten || self == .kontoAbmelden }
    }

    /// Eine Aktion und was mit ihrem ersten Aufruf und den weiteren geschieht. `sofort`: Die naechste Aktion beginnt,
    /// bevor ihr erster Aufruf hinaus ist.
    private struct Schritt {
        let aktion: Aktion
        let erster: Server.Weg
        var danach = Server.Weg.erfolg
        var sofort = false

        /// Nur, was sich unterscheidet: Beide Arten abzumelden sind derselbe Aufruf, im Konto kommt die Frist dazu.
        static let alle = Aktion.allCases.flatMap { aktion in
            Server.Weg.allCases.map { Schritt(aktion: aktion, erster: $0) }.filter { aktion != .kontoAbmelden || $0.haelt }
                + Server.Weg.allCases.filter { !aktion.schaltetAus && $0 != .erfolg }.map { Schritt(aktion: aktion, erster: .erfolg, danach: $0) }
                + (aktion == .kontoAbmelden ? [] : [Schritt(aktion: aktion, erster: .erfolg, sofort: true)])
        }

        var haelt: Bool { [erster, danach].contains { [.haengt, .unterwegs, .verschollen].contains($0) } }
        var text: String { "\(aktion) \(erster)" + (danach == .erfolg ? "" : ", \(danach)") + (sofort ? " sofort" : "") }
    }

    /// Einschalten, Ausschalten, Auffrischen und Konto abmelden in jeder Reihenfolge, mit Erfolg, Nein und fehlender
    /// Antwort, auch ueberlappend. Danach stimmen Speicher und Server ueberein, und das Abmelden laesst nichts stehen.
    /// Folgen von drei Aktionen dauern eine Viertelstunde: `TEST_RUNNER_TCM_FOLGEN=3 xcodebuild test …`
    func testAlleFolgen() async {
        let laenge = ProcessInfo.processInfo.environment["TCM_FOLGEN"].flatMap(Int.init) ?? 2
        let zugaenge = (0...laenge).map { _ in Attrappe() }.map { ($0, Pushdaten(client: $0.client())) }
        var fehler: [String] = []
        func weiter(_ folge: [Schritt], warAn: Bool) async {
            for schritt in Schritt.alle where fehler.count < 10 {
                // Ohne Wirkung: War Push nie an, gibt es davor nichts aufzufrischen oder auszuschalten.
                if folge.isEmpty && !warAn && schritt.aktion != .einschalten { continue }
                if schritt.aktion == .nochmalAuffrischen && !folge.contains(where: { $0.aktion == .auffrischen }) { continue }
                fehler += await spiele(folge + [schritt], warAn: warAn, zugaenge)
                if folge.count + 1 < laenge { await weiter(folge + [schritt], warAn: warAn) }
            }
        }
        for warAn in [true, false] { await weiter([], warAn: warAn) }
        XCTAssertEqual(fehler.count, 0, fehler.prefix(10).joined(separator: "\n"))
    }

    private func spiele(_ folge: [Schritt], warAn: Bool, _ zugaenge: [(Attrappe, Pushdaten)]) async -> [String] {
        let server = Server(warAn ? ["01": "noah"] : [:])
        speicher.removePersistentDomain(forName: suite)
        if warAn { speicher.set("01", forKey: PushZentrale.markeSchluessel) }
        geraet.status = .authorized
        geraet.marke = Data([0x01])
        neustart()
        let zentrale = zentrale!
        var fehler: [String] = []
        var laufend: [Task<Bool, Never>] = []
        var fertig = 0
        var leitungen: [Server.Leitung] = []
        for (schritt, (a, daten)) in zip(folge, zugaenge) {
            let leitung = server.bediene(a, als: "noah", [schritt.erster] + Array(repeating: schritt.danach, count: 4))
            if schritt.aktion == .auffrischen { geraet.marke![0] += 1 }
            leitungen.append(leitung)
            var gerufen = false
            let aufgabe = Task {
                gerufen = true
                defer { fertig += 1 }
                switch schritt.aktion {
                case .einschalten: return await zentrale.anmelden(daten).ok
                case .auffrischen, .nochmalAuffrischen: await zentrale.auffrischen(daten); return true
                case .ausschalten, .kontoAbmelden: return await zentrale.abmelden(daten).ok
                }
            }
            laufend.append(aufgabe)
            func ende() -> Bool { fertig == laufend.count }
            if schritt.haelt {
                // Bis der angehaltene Aufruf hinaus ist - oder keiner kommt, weil er davor wartet oder nichts zu tun ist.
                let hinaus = schritt.erster == .erfolg ? 2 : 1
                let wartet = !schritt.aktion.schaltetAus && fertig < laufend.count - 1
                await zuegig("\(folge.map(\.text)) \(schritt.aktion)", &fehler) { gerufen && (ende() || leitung.hinaus >= hinaus || wartet) }
                // Die Frist von Sitzung.abmeldenJetzt laeuft ab.
                if schritt.aktion == .kontoAbmelden { aufgabe.cancel(); _ = await aufgabe.value }
            } else if schritt.sofort || fertig < laufend.count - 1 {
                await zuegig("gerufen", &fehler) { gerufen }
            } else {
                _ = await aufgabe.value
            }
        }
        server.weiter()
        var ok: [Bool] = []
        for aufgabe in laufend { ok.append(await aufgabe.value) }
        // Was vor der zuletzt bestaetigten Marke kam, gilt bei APNs nicht mehr und darf beim Server stehen bleiben.
        let gueltig = leitungen.flatMap(\.bestaetigt).max() ?? ""
        func abgemeldet() -> Bool { gespeichert == nil && server.angemeldet.keys.allSatisfy { $0 < gueltig } }

        func pruefe(_ stimmt: Bool, _ was: String) {
            if !stimmt { fehler.append("\(warAn ? "an" : "aus"), \(folge.map(\.text)): \(was), Server \(server.angemeldet), gemerkt \(gespeichert ?? "-")") }
        }
        if let gespeichert { pruefe(server.angemeldet[gespeichert] == "noah", "Gemerkte Marke fehlt beim Server") }
        if let i = folge.lastIndex(where: { !$0.aktion.frischtAuf }), ok[i] {
            if folge[i].aktion == .einschalten {
                pruefe(gespeichert != nil, "Eingeschaltet, aber nicht gemerkt")
            } else {
                pruefe(abgemeldet(), "Abgemeldet, aber noch beim Server")
            }
        }
        // Zum Schluss meldet sich das Konto ab, und das naechste Mitglied schaltet ein.
        let (a, daten) = zugaenge.last!
        server.bediene(a, als: "noah")
        let r = await zentrale.abmelden(daten)
        pruefe(r.ok && abgemeldet(), "Nach dem Abmelden noch beim Server")
        server.bediene(a, als: "clara")
        let clara = await zentrale.anmelden(daten)
        pruefe(clara.ok && server.angemeldet[Pushmarke.hex(geraet.marke!)] == "clara", "Clara kann nicht einschalten")
        return fehler
    }

    /// Wie `bis`, nur ohne Pausen: Hier laufen tausende Folgen.
    private func zuegig(_ was: String, _ fehler: inout [String], _ bedingung: () -> Bool) async {
        let ende = Date().addingTimeInterval(5)
        while !bedingung() {
            if Date() > ende { return fehler.append("Nie eingetreten: \(was)") }
            await Task.yield()
        }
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
        _ = await zentrale.abmelden(daten)
        XCTAssertEqual(a.aufrufe("push_geraet_abmelden").map { $0.text("p_token") }, ["alt"], "Die abgelehnte ist nicht angemeldet")
    }

    /// Beim ersten Einschalten fehlte die Antwort: Der Start fragt den Server, ob Push an ist, und frischt nur dann auf.
    func testAuffrischenNachEinschaltenOhneAntwort() async {
        for weg in [Server.Weg.ohneAntwort, .verloren] {
            let server = Server()
            server.bediene(a, als: "noah", [weg])
            geraet.marke = Data([0x01])
            _ = await zentrale.anmelden(daten)
            geraet.marke = Data([0x02])
            neustart()
            await zentrale.auffrischen(daten)
            XCTAssertEqual(server.angemeldet, weg == .ohneAntwort ? ["02": "noah"] : [:])
            speicher.removePersistentDomain(forName: suite)
        }
    }

    /// Ob die neue Marke ankam, ist offen: Der naechste Start fragt noch einmal, und Abmelden nimmt beide weg.
    func testAuffrischenOhneAntwort() async {
        for abmelden in [false, true] {
            let server = angemeldetMitNeuerMarke()
            server.bediene(a, als: "noah", [.ohneAntwort])
            await zentrale.auffrischen(daten)
            XCTAssertEqual(server.angemeldet, ["01": "noah", "02": "noah"])
            neustart()
            server.stilllegen("01") // APNs kennt sie nicht mehr.
            let an = await zentrale.istAngemeldet(daten)
            XCTAssertTrue(an)
            if abmelden { _ = await zentrale.abmelden(daten) } else { await zentrale.auffrischen(daten) }
            XCTAssertEqual(server.angemeldet, abmelden ? [:] : ["02": "noah"])
        }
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

    /// iOS verlangt die Rueckmeldung nach dem Tippen auf dem Hauptthread, sonst stuerzt die App ab. Gerufen wie von iOS.
    func testRueckmeldungNachDemTippenAufDemHauptthread() async throws {
        let antwort = try XCTUnwrap(UNNotificationResponse(coder: LeererCoder(requiringSecureCoding: false)))
        let delegate: any UNUserNotificationCenterDelegate = PushAppDelegate()
        let gemeldet = expectation(description: "Rueckmeldung")
        delegate.userNotificationCenter?(.current(), didReceive: antwort) {
            XCTAssertTrue(Thread.isMainThread)
            gemeldet.fulfill()
        }
        await fulfillment(of: [gemeldet], timeout: 5)
    }
}

/// UNNotificationResponse hat keinen oeffentlichen Initialisierer; so entsteht eine leere.
private final class LeererCoder: NSKeyedArchiver {
    override func decodeObject(forKey key: String) -> Any? { nil }
    override func decodeInt64(forKey key: String) -> Int64 { 0 }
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

    private func oeffne(
        _ daten: [String: String], kaltstart: Bool = false, ich: String = "ich", erwartet: [String],
        datei: StaticString = #filePath, zeile: UInt = #line
    ) async {
        let a = Attrappe()
        a.setze("ich", json: Beispiel.text(ich)!)
        // Kaltstart: das Tippen kam, bevor die Tabs stehen.
        if kaltstart { PushZentrale.shared.geoeffnet(daten) }
        buehne.zeige(HauptTabs().environment(a.sitzung()))
        if !kaltstart {
            await buehne.erwarte(["Hallo, Noah"], file: datei, line: zeile)
            PushZentrale.shared.geoeffnet(daten)
        }
        var fehlt = await buehne.warteAuf(erwartet)
        // Es bleibt auch da, wenn der Start zu Ende ist.
        await buehne.atme(0.6)
        if fehlt.isEmpty { fehlt = await buehne.warteAuf(erwartet, hoechstens: 0) }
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

    /// Mit Platzrechten kommt kurz nach dem Start der Tab "Verwaltung" dazu. Die Spiele blieben dabei leer.
    func testSpieleBeimKaltstartMitPlatzrechten() async {
        await oeffne(["ziel": "/plaetze/spiele"], kaltstart: true, ich: "ich-admin", erwartet: ["Verwaltung", "Deine Termine"])
    }

    func testBelegung() async {
        await oeffne(["ziel": "/plaetze"], kaltstart: true, erwartet: ["Belegung nach Plätzen und Uhrzeit"])
    }

    func testKonto() async {
        await oeffne(["ziel": "/konto"], erwartet: ["Abrechnung"])
    }
}
