import Supabase
import XCTest
@testable import TCMuckensturm

/**
 * Was ein Tageswechsel im Plan kostet und wann etwas neu laedt (TageswechselTest.kt in apps/android). Gezaehlt werden die
 * Abrufe. Ob ein Tag sofort dasteht, sagt das Modell im selben Augenblick wie der Tipp.
 */
@MainActor
final class TageswechselTests: XCTestCase {
    private nonisolated static let alles: Set = [
        "plaetze_aktiv", "buchungsregeln", "belegungsarten_aktiv", "belegungsarten_aktiv sperrung", "verzeichnis", "ich", "mein_kontingent",
    ]
    private nonisolated static let platz5 = PlaetzeTestfall.platz5

    /// Was der Server zurzeit weiss: je Tag die Belegungen.
    private final class Server: @unchecked Sendable {
        private let schloss = NSLock()
        private var tage: [Int: [[String: Any]]] = [:]

        subscript(_ n: Int) -> [[String: Any]] {
            get { schloss.withLock { tage[n] ?? [] } }
            set { schloss.withLock { tage[n] = newValue } }
        }

        func plan(_ tag: String) -> Attrappe.Antwort {
            let n = (-1...20).first { Beispiel.tag($0) == tag } ?? 99
            return .json(String(decoding: try! JSONSerialization.data(withJSONObject: self[n]), as: UTF8.self))
        }
    }

    private let a = Attrappe()
    private let server = Server()
    private var s: Sitzung!
    private var m: PlaetzeModell!
    private var vergangen: TimeInterval = 0
    private var gelesen = 0
    private var laden: Task<Void, Never>?

    override func setUp() async throws {
        try await super.setUp()
        a.setze("tagesplan") { [server] in server.plan($0.text("p_tag") ?? "") }
        s = a.sitzung()
        m = PlaetzeModell(s, uhr: { [unowned self] in Date() + vergangen })
    }

    // MARK: - Hilfen

    /// Die Abrufe seit dem letzten Mal, der Plan mit seinem Tag ab heute.
    private func neu() -> [String] {
        let alle = a.anfragen
        defer { gelesen = alle.count }
        return alle.dropFirst(gelesen).compactMap { anfrage in
            guard let rpc = anfrage.rpc else { return nil }
            if rpc == "tagesplan" { return "plan+\((-1...20).first { Beispiel.tag($0) == anfrage.text("p_tag") } ?? 99)" }
            return anfrage.text("p_sorte") == "sperrung" ? "\(rpc) sperrung" : rpc
        }
    }

    /// Bis nichts mehr hinausgeht und alles beantwortet ist. `drossel`: auch das Nachladen nach einer Meldung.
    private func ruhe(drossel: Bool = false) async {
        var (zuletzt, ruhigSeit) = (-1, Date())
        while Date().timeIntervalSince(ruhigSeit) < (drossel ? 1.3 : 0.25) {
            if a.anfragen.count != zuletzt { (zuletzt, ruhigSeit) = (a.anfragen.count, Date()) }
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Wie der Bildschirm: Nach jedem Wechsel laedt er und bricht ab, was fuer den Tag davor noch wartet.
    private func tippe(_ n: Int) {
        m.waehleTag(Beispiel.tag(n))
        laden?.cancel()
        laden = Task { await m.tagLaden() }
    }

    private func erscheine() async {
        await m.tagLaden()
        await ruhe()
    }

    private func steht(_ n: Int, line: UInt = #line) {
        XCTAssertEqual(m.geladenFuer, Beispiel.tag(n), line: line)
        XCTAssertFalse(m.laedt, line: line)
    }

    private nonisolated static func buchung(_ id: String, _ tag: Int, _ anders: [String: Any] = [:]) -> [String: Any] {
        let beginn = Zeit.berlinTime(day: Beispiel.tag(tag), minutes: 600)
        return PlaetzeTestfall.buchung("ff", [
            "belegung_id": id, "beginn": Zeit.iso(beginn), "ende": Zeit.iso(beginn + 3600), "ist_eigene": false,
        ].merging(anders) { $1 })
    }

    private func melde(_ art: Planmeldung.Art, _ id: String?, _ tag: Int? = nil, sperrung: Bool = false) async {
        let beginn = tag.map { Zeit.berlinTime(day: Beispiel.tag($0), minutes: 600) }
        m.melde(Planmeldung(art: art, id: id, beginn: beginn, ende: beginn.map { $0 + 3600 }, sperrung: sperrung))
        await ruhe(drossel: true)
    }

    // MARK: - Tageswechsel

    func testBeimErstenMalAllesUndDerNaechsteTag() async {
        await erscheine()
        let abrufe = neu()
        XCTAssertEqual(Set(abrufe), Self.alles.union(["plan+0", "plan+1"]))
        XCTAssertEqual(abrufe.count, 9)
    }

    /// Vorher: 16 Abrufe und zweimal ein Ladekreis.
    func testHinUndZurueck() async {
        await erscheine()
        _ = neu()
        tippe(1)
        steht(1)
        await ruhe()
        tippe(0)
        steht(0)
        await ruhe()
        XCTAssertEqual(neu(), ["plan+2"])
    }

    func testFuenfTageWeiter() async {
        await erscheine()
        _ = neu()
        for n in 1...5 {
            tippe(n)
            steht(n)
            await ruhe()
        }
        XCTAssertEqual(neu(), (2...6).map { "plan+\($0)" })
    }

    /// Schnelles Tippen fragt nichts doppelt und laedt fuer uebersprungene Tage nichts vor.
    func testUnbekannterTagHoltNurSeinenPlan() async {
        await erscheine()
        _ = neu()
        tippe(4)
        XCTAssertTrue(m.laedt)
        tippe(6)
        tippe(4)
        await ruhe()
        steht(4)
        XCTAssertEqual(neu().sorted(), ["plan+3", "plan+4", "plan+5"])
    }

    func testSpaeteAntwortZeigtNichtDenAltenTag() async {
        await erscheine()
        (server[4], server[6]) = ([Self.buchung("vier", 4)], [Self.buchung("sechs", 6)])
        let antwort = DispatchGroup()
        antwort.enter()
        a.setze("tagesplan") { [server] in
            let tag = $0.text("p_tag")!
            return tag == Beispiel.tag(4) ? .unterwegs(antwort) { server.plan(tag) } : server.plan(tag)
        }
        tippe(4)
        await ruhe()
        tippe(6)
        await ruhe()
        XCTAssertEqual(m.belegung.map(\.belegungId), ["sechs"])
        antwort.leave()
        await ruhe()
        steht(6)
        XCTAssertEqual(m.belegung.map(\.belegungId), ["sechs"])
        tippe(4)
        steht(4)
        XCTAssertEqual(m.belegung.map(\.belegungId), ["vier"], "umsonst war sie nicht")
    }

    /// Nach zehn Sekunden steht der gehaltene Plan sofort da und laedt dahinter neu.
    func testGehaltenerPlanFrischtStillAuf() async {
        await erscheine()
        _ = neu()
        vergangen = 20
        server[1] = [Self.buchung("neu", 1)]
        tippe(1)
        steht(1)
        XCTAssertEqual(m.belegung, [])
        m.auswahl = Auswahl(courtId: Self.platz5, minute: 600, bis: 1260)
        await ruhe()
        XCTAssertEqual(m.belegung.map(\.belegungId), ["neu"])
        XCTAssertNil(m.auswahl, "Die Zeit ist inzwischen weg.")
        XCTAssertEqual(m.meldung?.text, PlaetzeModell.nichtFrei)
        XCTAssertEqual(neu(), ["plan+1", "plan+2"])
    }

    func testFehlerBeimAuffrischenStehtUeberDemGehaltenenPlan() async {
        await erscheine()
        vergangen = 20
        a.setze("tagesplan", .fehler("P0001", "Der Plan ist gerade nicht lesbar."))
        tippe(1)
        await ruhe()
        steht(1)
        XCTAssertEqual(m.ladeFehler, "Der Plan ist gerade nicht lesbar.")
        a.setze("tagesplan", json: "[]")
        tippe(0)
        await ruhe()
        XCTAssertNil(m.ladeFehler)
    }

    /// Das Vorladen scheiterte still. Waehlt man den Tag, laedt er, und kein alter Fehler steht darueber.
    func testGescheitertesVorladenIstKeinFehler() async {
        a.setze("tagesplan") { [server] in
            let tag = $0.text("p_tag")!
            return tag == Beispiel.tag(1) ? .fehler("P0001", "Kaputt.") : server.plan(tag)
        }
        await erscheine()
        XCTAssertNil(m.ladeFehler)
        tippe(1)
        XCTAssertNil(m.ladeFehler)
        XCTAssertTrue(m.laedt)
        await ruhe()
        XCTAssertEqual(m.ladeFehler, "Kaputt.")
        tippe(2)
        XCTAssertNil(m.ladeFehler)
        await ruhe()
        steht(2)
    }

    // MARK: - Stammdaten

    /// Ohne Verzeichnis fehlt nur die Mitspielersuche. Vorher blieb der Plan leer.
    func testPlanWartetNurAufPlaetzeUndRegeln() async {
        a.setze("verzeichnis", .haengt)
        a.setze("ich", .fehler("P0001", "Kaputt."))
        tippe(0)
        await ruhe()
        steht(0)
        XCTAssertFalse(m.darfPlaetze)
        XCTAssertTrue(neu().contains("plan+1"), "Auch das Vorladen wartet nicht darauf.")
        server[0] = [Self.buchung("neu", 0)]
        await melde(.neu, "neu", 0)
        XCTAssertEqual(m.belegung.count, 1, "und der Kanal auch nicht")
        a.setze("mein_kontingent", .haengt)
        for n in 2...3 {
            server[0] += [Self.buchung("neu\(n)", 0)]
            await melde(.neu, "neu\(n)", 0)
            XCTAssertEqual(m.belegung.count, n, "auch nicht auf das Kontingent")
        }
        a.setze("mein_kontingent", json: Beispiel.text("mein_kontingent")!)
        a.setze("verzeichnis", .fehler("P0001", "Kaputt."))
        await m.laden()
        steht(0)
        XCTAssertEqual(m.ladeFehler, "Kaputt.")
        a.setze("verzeichnis", json: "[]")
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        _ = neu()
        await erscheine()
        XCTAssertNil(m.ladeFehler)
        XCTAssertTrue(m.darfPlaetze)
        XCTAssertEqual(Set(neu()), ["verzeichnis", "ich", "plan+1"], "Nur, was fehlt.")
        XCTAssertTrue(m.vollstaendig)
    }

    func testRechteUndRegelnKommenFrischWieder() async {
        await erscheine()
        for (admin, warten) in [(true, false), (false, false), (true, true)] {
            a.setze("ich", json: Beispiel.text(admin ? "ich-admin" : "ich")!)
            _ = neu()
            if warten {
                vergangen = 5 * 60 + 1
                tippe(1)
                steht(1)
                await ruhe()
            } else {
                await m.laden()
            }
            XCTAssertEqual(m.darfPlaetze, admin)
            XCTAssertTrue(Set(neu()).isSuperset(of: Self.alles), "warten: \(warten)")
        }
    }

    /// Ohne Kanal hat niemand hingesehen.
    func testZurueckAufDemTab() async {
        await erscheine()
        _ = neu()
        m.verpasst()
        steht(0)
        await erscheine()
        XCTAssertEqual(neu().sorted(), ["mein_kontingent", "plan+0", "plan+1"])
    }

    /// Mit dem Bildschirm geht das Modell und mit ihm alles Gehaltene.
    func testNichtsBleibtNachDemModell() async {
        await erscheine()
        await melde(.neu, "x", 0)
        laden = nil
        weak let rest = m
        m = nil
        await ruhe()
        XCTAssertNil(rest)
    }

    // MARK: - Realtime

    /// Die Sitzung endet, waehrend der Plan laedt, und im Kanal liegt noch eine Meldung. Vorher wartete sie endlos auf ihn.
    func testMeldungNachDemAbbruch() async {
        await erscheine()
        a.setze("tagesplan", .haengt)
        tippe(4)
        await ruhe()
        s.beendeVorgaenge()
        a.setze("tagesplan") { [server] in server.plan($0.text("p_tag") ?? "") }
        await melde(.neu, "x", 4)
        steht(4)
    }

    func testMeldungLaedtNurWasBetroffenIst() async {
        server[0] = [Self.buchung("eigen", 0, ["ist_eigene": true]), Self.buchung("fremd", 0)]
        await erscheine()
        _ = neu()
        await melde(.neu, "x", 3, sperrung: true)
        XCTAssertEqual(neu(), [], "ein Tag, den hier niemand haelt")
        await melde(.neu, "x", 3)
        XCTAssertEqual(neu(), ["mein_kontingent"], "vielleicht die eigene")
        await melde(.geaendert, "eigen", 3)
        XCTAssertEqual(neu().sorted(), ["mein_kontingent", "plan+0"], "verlegt: Nur die Kennung verraet den alten Tag.")
        let beides = ["mein_kontingent", "plan+0"]
        server[0] += [Self.buchung("x", 0)]
        await melde(.geaendert, "x", 0)
        XCTAssertEqual(neu().sorted(), beides, "hierher verlegt")
        XCTAssertEqual(m.belegung.count, 3)
        await melde(.neu, "x", 0)
        XCTAssertEqual(neu(), ["mein_kontingent"], "steht schon da")
        server[0].removeLast()
        await melde(.weg, "x")
        XCTAssertEqual(neu().sorted(), beides, "geloescht: nur die Kennung")
        await melde(.geaendert, "ohne Zeit")
        XCTAssertEqual(neu().sorted(), beides, "im Zweifel beides")
        // Ohne Grenze zaehlt niemand mit.
        a.setze("mein_kontingent", json: "[]")
        await m.laden()
        _ = neu()
        server[0] += [Self.buchung("x", 0)]
        await melde(.neu, "x", 0)
        XCTAssertEqual(neu(), ["plan+0"])
        await melde(.neu, "y", 3)
        XCTAssertEqual(neu(), [])
    }

    /// Ein gehaltener Tag laedt erst, wenn man ihn ansieht, dann aber auch in den ersten zehn Sekunden.
    func testMeldungFuerEinenGehaltenenTag() async {
        await erscheine()
        _ = neu()
        server[1] = [Self.buchung("neu", 1)]
        await melde(.neu, "neu", 1)
        XCTAssertEqual(neu(), ["mein_kontingent"], "vielleicht die eigene")
        tippe(1)
        steht(1)
        await ruhe()
        XCTAssertEqual(m.belegung.map(\.belegungId), ["neu"])
        XCTAssertEqual(neu(), ["plan+1", "plan+2"])
        // Auch wenn der Plan davor noch laedt.
        a.setze("tagesplan") { [server] in
            let tag = $0.text("p_tag")!
            return tag == Beispiel.tag(1) ? .haengt : server.plan(tag)
        }
        await melde(.neu, "haengt", 1)
        server[2] = [Self.buchung("zwei", 2)]
        await melde(.neu, "zwei")
        tippe(2)
        await ruhe()
        XCTAssertEqual(m.belegung.map(\.belegungId), ["zwei"])
        server[2] = [Self.buchung("drei", 2)]
        await melde(.neu, "drei", 2)
        XCTAssertEqual(m.belegung.map(\.belegungId), ["drei"], "Der Tag davor haengt immer noch.")
    }

    func testKontingentKommtMitDerEigenenBuchung() async {
        await erscheine()
        _ = neu()
        server[0] = [Self.buchung("web", 0, ["ist_eigene": true])]
        a.setze("mein_kontingent", json: #"[{"belegt":3,"erlaubt":3}]"#)
        await melde(.neu, "web", 0)
        XCTAssertEqual(neu().sorted(), ["mein_kontingent", "plan+0"])
        XCTAssertEqual(m.kontingent, Kontingent(belegt: 3, erlaubt: 3))
    }

    /// Der letzte freie Platz im Doppel an einem anderen Tag: Der gehaltene Plan nennt die Buchung noch fremd.
    func testBeigetretenZaehltAuchAnderswo() async {
        server[1] = [Self.buchung("doppel", 1)]
        await erscheine()
        _ = neu()
        a.setze("mein_kontingent", json: #"[{"belegt":3,"erlaubt":3}]"#)
        await melde(.geaendert, "doppel", 1)
        XCTAssertEqual(neu(), ["mein_kontingent"])
        XCTAssertEqual(m.kontingent.belegt, 3)
        a.setze("mein_kontingent", json: #"[{"belegt":2,"erlaubt":3}]"#)
        await melde(.weg, "doppel", 1)
        XCTAssertEqual(neu(), ["mein_kontingent"], "Auch beim Absagen weiss der ueberholte Plan nicht, wer dabei war.")
        XCTAssertEqual(m.kontingent.belegt, 2)
        a.setze("mein_kontingent", json: #"[{"belegt":3,"erlaubt":3}]"#)
        await m.laden()
        // Ein eigenes Spiel ist vorbei. Das meldet niemand.
        a.setze("mein_kontingent", json: #"[{"belegt":2,"erlaubt":3}]"#)
        vergangen = 20
        tippe(1)
        await ruhe()
        XCTAssertEqual(m.kontingent.belegt, 2)
    }

    /// Eine Serienanlage: hoechstens ein Laden je Sekunde, und keines fuer andere Tage.
    func testSerieLaedtHoechstensEinmalJeSekunde() async {
        await erscheine()
        for (tag, hoechstens) in [(0, 3), (5, 0)] {
            _ = neu()
            let beginn = Zeit.berlinTime(day: Beispiel.tag(tag), minutes: 600)
            let seit = Date()
            for i in 0..<60 {
                m.melde(Planmeldung(art: .neu, id: "serie\(i)", beginn: beginn, ende: beginn + 3600, sperrung: true))
                try? await Task.sleep(for: .milliseconds(20))
            }
            // Auf einem langsamen Rechner dauert das Melden laenger.
            let erlaubt = hoechstens == 0 ? 0 : hoechstens + Int(Date().timeIntervalSince(seit))
            await ruhe(drossel: true)
            let abrufe = neu()
            XCTAssertTrue(abrufe.count <= erlaubt && Set(abrufe) == (tag == 0 ? ["plan+0"] : []), "\(abrufe)")
        }
    }

    /**
     * Mit dem echten Kanal: Was waehrend einer Unterbrechung geschah, meldet niemand nach. Sobald der Server wieder Aenderungen
     * schickt, laedt der gezeigte Tag genau einmal, die anderen beim Ansehen. Das erste Verbinden laedt nichts.
     */
    func testNachEinerUnterbrechungLaedtDerPlanEinmal() async throws {
        let kanal = try Realtimeserver()
        s = a.sitzung(realtime: kanal.adresse)
        // Die Uhr steht: Kein Tag laedt nur, weil er zu alt ist.
        m = PlaetzeModell(s, uhr: { [jetzt = Date()] in jetzt })
        await erscheine()
        _ = neu()
        // Lange Frist: Auf einem langsamen Rechner gilt das erste Verbinden sonst als verspaetet.
        let beobachtet = Task { [m] in await m!.beobachte(frist: .seconds(60)) }
        await warte(hoechstens: 20) { kanal.abonniert == 1 }
        XCTAssertEqual(kanal.abonniert, 1)
        await ruhe(drossel: true)
        XCTAssertEqual(neu(), [], "Das erste Verbinden laedt nichts.")

        // Die Leitung reisst zweimal, und einmal abonniert der Server von sich aus neu.
        for n in 2...4 {
            server[0] = [Self.buchung("verpasst\(n)", 0)]
            if n < 4 { kanal.reisst() } else { kanal.abonniere() }
            await warte(hoechstens: 20) { kanal.abonniert == n }
            XCTAssertEqual(kanal.abonniert, n)
            await warte(hoechstens: 20) { a.anfragen.count > gelesen }
            await ruhe(drossel: true)
            XCTAssertEqual(neu().sorted(), ["mein_kontingent", "plan+0"], "\(n)")
            XCTAssertEqual(m.belegung.map(\.belegungId), ["verpasst\(n)"])
        }

        // Der Kanal lebt noch.
        let heute = Zeit.berlinTime(day: Beispiel.tag(0), minutes: 600)
        kanal.neueZeile("heute", Zeit.iso(heute), Zeit.iso(heute + 3600))
        await warte(hoechstens: 20) { a.anfragen.count > gelesen }
        await ruhe(drossel: true)
        XCTAssertEqual(neu(), ["plan+0"])

        server[1] = [Self.buchung("morgen", 1)]
        tippe(1)
        steht(1)
        await ruhe()
        XCTAssertEqual(m.belegung.map(\.belegungId), ["morgen"], "gehalten, aber veraltet")
        beobachtet.cancel()
        await beobachtet.value
    }

    /// supabase-swift gibt den Beitritt irgendwann auf, am Anfang und nach einem Abriss. Was bis zum naechsten geschah, meldet
    /// niemand nach.
    func testKommtDerKanalErstSpaeterLaedtDerPlanEinmal() async throws {
        let kanal = try Realtimeserver()
        kanal.verhalten = .lehntAb
        s = a.sitzung(realtime: kanal.adresse)
        m = PlaetzeModell(s, uhr: { [jetzt = Date()] in jetzt })
        await erscheine()
        _ = neu()
        let beobachtet = Task { [m] in await m!.beobachte(frist: .milliseconds(100)) }
        for n in 1...2 {
            let bisher = kanal.beitritte
            if n == 2 { kanal.reisst() }
            await warte(hoechstens: 30) { kanal.beitritte >= bisher + 3 }
            XCTAssertGreaterThanOrEqual(kanal.beitritte, bisher + 3)
            await ruhe(drossel: true)
            XCTAssertEqual(neu(), [], "Ein gescheiterter Beitritt laedt nichts.")

            server[0] = [Self.buchung("verpasst\(n)", 0)]
            kanal.verhalten = .nimmtAn
            await warte(hoechstens: 20) { a.anfragen.count > gelesen }
            await ruhe(drossel: true)
            XCTAssertEqual(neu().sorted(), ["mein_kontingent", "plan+0"], "\(n)")
            XCTAssertEqual(m.belegung.map(\.belegungId), ["verpasst\(n)"])
            XCTAssertEqual(kanal.abonniert, n)
            XCTAssertEqual(s.client.channels.count, 1)
            kanal.verhalten = .lehntAb
        }

        let heute = Zeit.berlinTime(day: Beispiel.tag(0), minutes: 600)
        kanal.neueZeile("heute", Zeit.iso(heute), Zeit.iso(heute + 3600))
        await warte(hoechstens: 20) { a.anfragen.count > gelesen }
        await ruhe(drossel: true)
        XCTAssertEqual(neu(), ["plan+0"])
        beobachtet.cancel()
        await beobachtet.value
        XCTAssertEqual(s.client.channels.count, 0)
    }

    /// Bildschirm weg, waehrend der Beitritt, der naechste Versuch oder die Anmeldung noch aussteht: Danach tritt niemand mehr bei.
    func testOhneBildschirmKeinKanal() async throws {
        let kanal = try Realtimeserver()
        s = a.sitzung(realtime: kanal.adresse)
        for (n, verhalten) in [Realtimeserver.Verhalten.schweigt, .lehntAb].enumerated() {
            kanal.verhalten = verhalten
            let wartet = Task { [m = PlaetzeModell(s)] in await m.beobachte(frist: .seconds(60)) }
            await warte(hoechstens: 20) { kanal.beitritte == n + 1 && (verhalten == .schweigt || s.client.channels.isEmpty) }
            XCTAssertEqual(kanal.beitritte, n + 1)
            XCTAssertEqual(s.client.channels.count, verhalten == .schweigt ? 1 : 0)
            let geht = Date()
            wartet.cancel()
            await wartet.value
            XCTAssertLessThan(Date().timeIntervalSince(geht), 5)
            XCTAssertEqual(s.client.channels.count, 0)
            await warte { kanal.abmeldungen == 1 }
            XCTAssertEqual(kanal.abmeldungen, 1, "Wer noch wartet, meldet sich ab.")
        }

        // Nach einem Abriss tritt die Bibliothek von sich aus wieder bei.
        kanal.verhalten = .nimmtAn
        let verbunden = Task { [m = PlaetzeModell(s)] in await m.beobachte(frist: .seconds(60)) }
        await warte(hoechstens: 20) { kanal.abonniert == 1 }
        kanal.verhalten = .schweigt
        kanal.reisst()
        await warte(hoechstens: 30) { kanal.beitritte == 4 }
        XCTAssertEqual(kanal.beitritte, 4)
        verbunden.cancel()
        await verbunden.value
        await warte { kanal.abmeldungen == 2 }
        XCTAssertEqual(kanal.abmeldungen, 2, "Auch dieser Beitritt endet.")
        XCTAssertEqual(s.client.channels.count, 0)

        kanal.verhalten = .nimmtAn
        let anmeldung = DispatchGroup()
        anmeldung.enter()
        a.setze("/auth/v1/token", .sobald(anmeldung, Beispiel.text("auth-token")!))
        s = a.sitzung(.abgelaufen, realtime: kanal.adresse)
        let ohneAnmeldung = Task { [m = PlaetzeModell(s)] in await m.beobachte() }
        await warte(hoechstens: 20) { a.anfragen.contains { $0.pfad == "/auth/v1/token" } }
        ohneAnmeldung.cancel()
        anmeldung.leave()
        await ohneAnmeldung.value
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(kanal.beitritte, 4)
        XCTAssertEqual(s.client.channels.count, 0)
    }

    func testMeldungLesen() {
        let zeit: AnyJSON = #"["2026-10-29 23:30:00+00","2026-10-30 00:30:00+00")"#
        let neu = Planmeldung(.neu, ["id": "a", "zeit": zeit, "storniert_am": .null, "sorte": "buchung"])
        XCTAssertEqual(neu, Planmeldung(art: .neu, id: "a", beginn: Zeit.datum("2026-10-29T23:30:00Z"), ende: Zeit.datum("2026-10-30T00:30:00Z")))
        XCTAssertEqual([neu.liegtAn("2026-10-29"), neu.liegtAn("2026-10-30"), neu.liegtAn("2026-10-31")], [false, true, false], "Berliner Tage")
        XCTAssertEqual(Planmeldung(.geaendert, ["id": "a", "storniert_am": "2026-10-29 10:00:00+00"]).art, .weg)
        XCTAssertTrue(Planmeldung(.neu, ["id": "a", "sorte": "sperrung"]).sperrung)
        XCTAssertEqual(Planmeldung(.weg, ["id": "a"]), Planmeldung(art: .weg, id: "a"))
        for kaputt: AnyJSON in ["", "empty", #"["2026-10-29 23:30:00+00",)"#, .null, 5] {
            XCTAssertNil(Planmeldung(.neu, ["id": "a", "zeit": kaputt]).liegtAn("2026-10-29"), "\(kaputt)")
        }
        XCTAssertTrue(Planmeldung(.neu, [:]).aendert("2026-10-29", []), "Im Zweifel laden.")
    }

    // MARK: - Eigene Vorgaenge

    private nonisolated static let kennung = "b0000000-0000-4000-8000-0000000000ff"

    /// Morgen, wie `buche` sie anlegt.
    private nonisolated static var meine: [String: Any] {
        buchung(kennung, 1, ["ist_eigene": true, "art_schluessel": "einzel", "spieler_ids": [String](), "gaeste": ["Gast"]])
    }

    private func buche(_ tag: Int) async -> Vorgang {
        let v = Vorgang()
        let bisher = a.aufrufe("buchung_anlegen").count
        m.gebucht = nil
        m.buchen(
            v, courtId: Self.platz5, tag: Beispiel.tag(tag), start: 600, dauer: 60, typ: "einzel", mitglieder: [], gaeste: ["Gast"], suche: nil,
            bestaetigung: Gebucht(titel: "Platz 5 ist gebucht", zeile: "", art: nil, frei: false)
        )
        await warte { a.aufrufe("buchung_anlegen").count > bisher && !m.laeuft }
        await ruhe()
        return v
    }

    /// Die eigene Meldung kommt nach dem neuen Plan oder noch vor der Antwort. Vorher: 16 Abrufe.
    func testEigeneBuchungLaedtDenPlanEinmal() async {
        await erscheine()
        for waehrenddessen in [false, true] {
            server[0] = []
            await m.laden()
            await ruhe()
            _ = neu()
            let beginn = Zeit.berlinTime(day: Beispiel.tag(0), minutes: 600)
            let meldung = Planmeldung(art: .neu, id: Self.kennung, beginn: beginn, ende: beginn + 3600)
            a.setze("buchung_anlegen") { [server, m] _ in
                server[0] = [Self.buchung(Self.kennung, 0, ["ist_eigene": true])]
                if waehrenddessen { DispatchQueue.main.async { MainActor.assumeIsolated { m!.melde(meldung) } } }
                return .json("\"\(Self.kennung)\"")
            }
            _ = await buche(0)
            if !waehrenddessen { m.melde(meldung) }
            await ruhe(drossel: true)
            let abrufe = neu().filter { $0 != "buchung_anlegen" }
            // Kommt die Meldung danach, laedt nur noch einmal das Kontingent.
            let danach = waehrenddessen ? [] : ["mein_kontingent"]
            XCTAssertEqual(abrufe.sorted(), danach + ["mein_kontingent", "plan+0"], "vor der Antwort: \(waehrenddessen)")
            XCTAssertEqual(m.belegung.map(\.belegungId), [Self.kennung])
        }
    }

    /// Die Buchung gab es schon, nur der gehaltene Plan kennt sie nicht. Bleibt der neue Versuch ohne Antwort, ist sie kein
    /// Beweis: Sie ist nicht von ihm.
    func testGehaltenerPlanBeweistNichts() async {
        a.setze("buchung_anlegen", .netzfehler(.timedOut))
        for alter in [0.0, 20] {
            server[1] = []
            vergangen = 0
            m = PlaetzeModell(a.sitzung(), uhr: { [unowned self] in Date() + vergangen })
            await erscheine()
            vergangen = alter
            server[1] = [Self.buchung("davor", 1, ["ist_eigene": true])]
            m.waehleTag(Beispiel.tag(1))
            XCTAssertEqual(m.belegung, [], "Gezeigt wird noch der gehaltene.")
            _ = await buche(1)
            XCTAssertNil(m.gebucht)
            XCTAssertNotEqual(m.meldung?.ok, true)
        }
    }

    /// Ein Beitritt, den der gehaltene Plan nicht kennt: Die Karte darf niemanden austragen, den sie nicht zeigt.
    func testAlteKarteTraegtNiemandenAus() async throws {
        server[1] = [Self.buchung("doppel", 1, ["ist_eigene": true, "art_schluessel": "doppel", "frei": 2])]
        await erscheine()
        server[1] = [Self.buchung("doppel", 1, ["ist_eigene": true, "art_schluessel": "doppel", "frei": 1, "spieler": ["Erika"], "spieler_ids": ["e1"]])]
        for warten in [false, true] {
            tippe(1)
            let b = try XCTUnwrap(warten ? JSONDecoder().decode([TagesBelegung].self, from: JSONSerialization.data(withJSONObject: [
                Self.buchung("doppel", 1, ["ist_eigene": true, "art_schluessel": "doppel", "frei": 2]),
            ])).first : m.belegung.first)
            m.oeffne(b)
            // Hinter der Karte laedt der Plan neu und kennt Erika dann.
            if warten { await ruhe() }
            let v = Vorgang()
            m.bearbeitungSpeichern(
                v, b, alt: Kartenstand(b), neu: Kartenstand(besetzung: Besetzung([], ["Gast", "Gast"]), suche: nil)
            ) { _ in }
            await warte { v.fehler != nil }
            XCTAssertEqual(v.fehler?.text.contains("inzwischen geändert"), true, "\(String(describing: v.fehler))")
            XCTAssertEqual(a.aufrufe("buchung_mitspieler_setzen").count, 0)
            m.schliesseFenster()
            await ruhe()
        }
    }

    /// Ebenso eine Sperrung, die inzwischen jemand verlegt hat: Die alte Karte schriebe sie zurueck.
    func testAlteKarteVerlegtKeineSperrungZurueck() async throws {
        a.setze("ich", json: Beispiel.text("ich-admin")!)
        a.setze("sperrung_aendern", json: #"[{"angelegt":1,"verdraengt":0}]"#)
        let sperrung = Self.buchung("sperre", 1, ["sorte": "sperrung", "art_schluessel": "platzpflege"])
        server[1] = [sperrung]
        await erscheine()
        for verlegt in [true, false] {
            if verlegt { server[1] = [sperrung.merging(["ende": Zeit.iso(Zeit.berlinTime(day: Beispiel.tag(1), minutes: 720))]) { $1 }] }
            tippe(1)
            m.oeffne(try XCTUnwrap(m.belegung.first))
            await ruhe()
            let v = Vorgang()
            m.sperreAendern(
                v, "sperre", platzIds: [Self.platz5], tag: Beispiel.tag(1), von: 600, bis: 660, typ: "platzpflege", grund: "Neu", verdraengen: false
            ) { _ in true }
            await warte { !v.gesperrt && !m.laeuft }
            XCTAssertEqual(v.fehler?.text.contains("inzwischen geändert"), verlegt ? true : nil)
            XCTAssertEqual(a.aufrufe("sperrung_aendern").count, verlegt ? 0 : 1)
            if verlegt {
                v.vergiss()
                m.sperreAufheben(v, "sperre")
                await warte { v.fehler != nil }
                XCTAssertEqual(v.fehler?.text.contains("inzwischen geändert"), true)
                XCTAssertEqual(a.aufrufe("sperrung_aufheben").count, 0)
            }
            await ruhe()
            m.schliesseFenster()
            tippe(0)
            await ruhe()
        }
    }

    /// Der erste Versuch hatte keinen Vergleich, und nichts kam an. Der zweite hat einen und darf sich damit beweisen.
    func testZweiterVersuchVergleichtNeu() async {
        await erscheine()
        tippe(1)
        a.setze("buchung_anlegen", .netzfehler(.timedOut))
        _ = await buche(1)
        XCTAssertNotEqual(m.meldung?.ok, true)
        m.meldung = nil
        a.setze("buchung_anlegen") { [server] _ in
            server[1] = [Self.meine]
            return .netzfehler(.timedOut)
        }
        _ = await buche(1)
        XCTAssertTrue(m.meldung?.ok == true || m.gebucht != nil)
    }

    /// Ein Nein kann daran liegen, dass das Platzrecht gerade weg ist.
    func testNachEinemNeinSindDieRechteNeu() async {
        await erscheine()
        a.setze("buchung_anlegen", .fehler("42501", "Das darfst du nicht."))
        _ = neu()
        _ = await buche(0)
        XCTAssertTrue(neu().contains("ich"))
    }

    /// Eine Meldung wartet noch auf die Drossel. Bis dahin taugt der gezeigte Plan nicht mehr zum Vergleich.
    func testWartendeMeldungEntwertetDenPlan() async {
        let doppel: [String: Any] = ["ist_eigene": true, "art_schluessel": "doppel", "frei": 2]
        server[0] = [Self.buchung("doppel", 0, doppel)]
        await erscheine()
        let beginn = Zeit.berlinTime(day: Beispiel.tag(0), minutes: 600)
        // Hat gerade geladen, die naechste wartet darum eine Sekunde.
        m.melde(Planmeldung(art: .neu, id: "davor", beginn: beginn, ende: beginn + 3600))
        await ruhe()
        let b = m.belegung[0]
        m.oeffne(b)
        server[0] = [Self.buchung("doppel", 0, doppel.merging(["frei": 1, "spieler": ["Erika"], "spieler_ids": ["e1"]]) { $1 })]
        m.melde(Planmeldung(art: .geaendert, id: "doppel", beginn: beginn, ende: beginn + 3600))
        let v = Vorgang()
        m.bearbeitungSpeichern(
            v, b, alt: Kartenstand(b), neu: Kartenstand(besetzung: Besetzung([], ["Gast", "Gast"]), suche: nil)
        ) { _ in }
        await warte { v.fehler != nil }
        XCTAssertEqual(v.fehler?.text.contains("inzwischen geändert"), true, "\(String(describing: v.fehler))")
        XCTAssertEqual(a.aufrufe("buchung_mitspieler_setzen").count, 0)
    }

    /// Vorgeladen, bevor jemand beitrat, und beim Wechsel noch unterwegs: Zeigen darf man das, vergleichen nicht.
    func testAuchDasLaufendeVorladenBeweistNichts() async {
        let doppel: [String: Any] = ["ist_eigene": true, "art_schluessel": "doppel", "frei": 2]
        let antwort = DispatchGroup()
        antwort.enter()
        let alt = String(decoding: try! JSONSerialization.data(withJSONObject: [Self.buchung("doppel", 5, doppel)]), as: UTF8.self)
        a.setze("tagesplan") { [server] in
            let tag = $0.text("p_tag")!
            return tag == Beispiel.tag(5) ? .sobald(antwort, alt) : server.plan(tag)
        }
        await erscheine()
        tippe(4)
        await warte { a.aufrufe("tagesplan").contains { $0.text("p_tag") == Beispiel.tag(5) } }
        tippe(5)
        antwort.leave()
        await ruhe()
        a.setze("tagesplan") { [server] in server.plan($0.text("p_tag") ?? "") }
        server[5] = [Self.buchung("doppel", 5, doppel.merging(["frei": 1, "spieler": ["Erika"], "spieler_ids": ["e1"]]) { $1 })]
        let b = m.belegung[0]
        XCTAssertEqual(b.spielerIds?.isEmpty ?? true, true)
        m.oeffne(b)
        let v = Vorgang()
        m.bearbeitungSpeichern(
            v, b, alt: Kartenstand(b), neu: Kartenstand(besetzung: Besetzung([], ["Gast", "Gast"]), suche: nil)
        ) { _ in }
        await warte { v.fehler != nil }
        XCTAssertEqual(v.fehler?.text.contains("inzwischen geändert"), true, "\(String(describing: v.fehler))")
        XCTAssertEqual(a.aufrufe("buchung_mitspieler_setzen").count, 0)
    }

    /// Und umgekehrt: Der gehaltene Plan zeigt sie noch nicht, der frische beweist sie.
    func testBeweisKommtImmerVomServer() async {
        await erscheine()
        tippe(1)
        await ruhe()
        _ = neu()
        m.buchenAuf(m.platz(Self.platz5)!, minute: 600)
        await ruhe()
        XCTAssertEqual(neu(), ["plan+1"], "Hinter dem Blatt laedt der gehaltene Plan neu.")
        a.setze("buchung_anlegen") { [server] _ in
            server[1] = [Self.meine]
            return .netzfehler(.timedOut)
        }
        _ = await buche(1)
        XCTAssertTrue(m.meldung?.ok == true || m.gebucht != nil)
        XCTAssertEqual(neu().filter { $0 == "plan+1" }.count, 2, "Nachsehen und danach neu laden.")
    }
}
