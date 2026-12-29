/**
 * Zustand und Aktionen des Tabs Plaetze (apps/mobile/app/(tabs)/plaetze/index.tsx)
 *
 * Laedt den Tag, haelt ihn ueber Realtime aktuell und fuehrt aus, was im
 * Blatt angestossen wird. Klappt eine Aktion, schliesst das Blatt, die
 * Meldung kommt als Toast und die betroffene Belegung ist kurz
 * hervorgehoben (U16). Scheitert sie, bleibt das Blatt offen und der Grund
 * der Datenbank steht ueber dem Knopf. Buchen, Absagen und Mitspielen zeigen
 * ihren Ausgang am Knopf selbst (KnopfVorgang), beim ✓ im Kopf steht er
 * fest unten.
 */

import Foundation
import Observation
import Supabase

/// Was im Blatt gerade bearbeitet wird.
enum Fenster: Identifiable, Equatable {
    /// stunde ist der Anzeigeblock (bei 60 Minuten 17:00-18:00), start die vorgewaehlte Zeit.
    case buchen(courtId: String, platzName: String, tag: String, stunde: Int, start: Int)
    case verwalten(belegung: TagesBelegung, platzName: String, tag: String)

    var id: String {
        switch self {
        case let .buchen(courtId, _, tag, stunde, _): "buchen-\(courtId)-\(tag)-\(stunde)"
        case let .verwalten(b, _, _): "verwalten-\(b.belegungId)"
        }
    }

    var tag: String {
        switch self {
        case let .buchen(_, _, tag, _, _), let .verwalten(_, _, tag): tag
        }
    }

    var platzName: String {
        switch self {
        case let .buchen(_, name, _, _, _), let .verwalten(_, name, _): name
        }
    }
}

/// Die ausgewaehlte freie Stelle im Raster: Platz, Beginn und wie lange er frei ist.
struct Auswahl: Equatable {
    let courtId: String
    let minute: Int
    let bis: Int
}

/// Wohin nach einer Aktion der Blick soll: eine bestehende Buchung oder Platz und Beginn einer neuen.
/// Was die Bestaetigung nach dem Buchen zeigt.
struct Gebucht: Equatable {
    /// "Platz 5 ist gebucht"
    let titel: String
    /// "Donnerstag, 19. November · 10:00 – 11:00"
    let zeile: String
    /// "Einzel · 1 Platz ist noch frei"
    let art: String?
    let frei: Bool
    /// Das Ziel steht erst nach der Antwort des Tagesplans bereit.
    var ziel: Markierung?
    var mitspielerVorgemerkt = false
}

enum Markierung: Equatable {
    case buchung(String)
    case stelle(courtId: String, beginn: Date)

    func trifft(_ b: TagesBelegung) -> Bool {
        switch self {
        case let .buchung(id): b.belegungId == id
        case let .stelle(courtId, beginn): b.platzId == courtId && Zeit.datum(b.beginn) == beginn
        }
    }
}

struct ToastMeldung: Equatable, Identifiable {
    let id = UUID()
    let ok: Bool
    let text: String
    /// Der Knopf hat dazu schon vibriert.
    var gespuert = false
}

@MainActor @Observable
final class PlaetzeModell {
    let daten: Platzdaten
    private let sitzung: Sitzung
    private let zustand: PlaetzeZustand

    var datum = Zeit.berlinDay(Date())
    var auswahl: Auswahl?
    var nurFrei = false

    var plaetze: [AktiverPlatz] = []
    var belegung: [TagesBelegung] = []
    var arten: [Buchungsart] = []
    var blockungsarten: [Buchungsart] = []
    var verzeichnis: [Mitglied] = []
    var kontingent = Kontingent.leer
    var einstellungen: Buchungsregeln?
    var darfPlaetze = false
    var meineId: String?

    var fenster: Fenster?
    var fensterFehler: String?
    var laedt = true
    /// Fuer welchen Tag die Daten gerade stehen.
    var geladenFuer: String?
    var aktualisiert = false
    var laeuft = false
    var meldung: ToastMeldung?
    /// Plan nicht ladbar: steht oben mit "Erneut versuchen" statt als Toast (U3).
    var ladeFehler: String?
    var markiert: Markierung?
    /// Nach dem Buchen: die Bestaetigung im Blatt statt einer Meldung.
    var gebucht: Gebucht?

    @ObservationIgnored private var letztesNachladen: Date?
    @ObservationIgnored private var nachladenWartet = false
    /// Was ohne Antwort blieb, je Inhalt, und woran man sie im Plan erkennt.
    @ObservationIgnored private var unbeantwortet: [[AnyHashable]: ([TagesBelegung]) -> Bool] = [:]

    init(_ sitzung: Sitzung, _ zustand: PlaetzeZustand = PlaetzeZustand()) {
        (self.sitzung, self.zustand) = (sitzung, zustand)
        daten = Platzdaten(sitzung.rpc)
    }

    // MARK: - Einstellungen

    var oeffnung: Int { Zeit.timeToMinutes(einstellungen?.oeffnung ?? "08:00") }
    var schluss: Int { Zeit.timeToMinutes(einstellungen?.schluss ?? "21:00") }
    var raster: Int { einstellungen?.rasterMinuten ?? 30 }
    var anzeige: Int { einstellungen?.anzeigeMinuten ?? 60 }
    var dauer: Int { arten.first?.dauerMinuten ?? 60 }
    var vorlauf: Int { einstellungen?.vorlaufTage ?? 7 }
    var gastgebuehr: Int { einstellungen?.gastgebuehrCent ?? 0 }
    var heute: String { Zeit.berlinDay(Date()) }
    var tage: [String] { PlaetzeLogik.tage(heute: heute, vorlauf: vorlauf) }

    // MARK: - Laden

    /**
     * still: ohne Ladekreis nachladen. Das Nachladen durch Realtime oder durch
     * Herunterziehen darf den Inhalt nicht gegen einen Ladekreis tauschen.
     */
    func laden(_ tag: String? = nil, still: Bool = false) async {
        let tag = tag ?? datum
        if !still { laedt = true }
        let d = daten
        // Ohne `async let`: mehrere davon brechen im optimierten Build ab (Daten/Gleichzeitig.swift, TCM-107).
        let (p, b, e, a, ba, v, i, k) = await gleichzeitig(
            { await Abschnitt.von { try await d.start.plaetze() } },
            { await Abschnitt.von { try await d.start.tagesplan(tag) } },
            { await Abschnitt.von { try await d.start.buchungsregeln() } },
            { await Abschnitt.von { try await d.start.buchungsarten() } },
            { await Abschnitt.von { try await d.sperrarten() } },
            { await Abschnitt.von { try await d.verzeichnis() } },
            { await Abschnitt.von { try await d.ich() } },
            { await Abschnitt.von { try await d.kontingent() } }
        )
        // Inzwischen auf einen anderen Tag gewechselt: diese Antwort gilt nicht mehr.
        guard tag == datum else { return }
        laedt = false
        guard let pw = p.wert, let bw = b.wert, let ew = e.wert, let aw = a.wert,
              let baw = ba.wert, let vw = v.wert, let iw = i.wert, let kw = k.wert
        else {
            ladeFehler = [p.fehler, b.fehler, e.fehler, a.fehler, ba.fehler, v.fehler, i.fehler, k.fehler]
                .compactMap { $0 }.first
            return
        }
        (plaetze, belegung, einstellungen, arten, blockungsarten, verzeichnis) = (pw, bw, ew, aw, baw, vw)
        kontingent = kw
        darfPlaetze = iw.platzRechte
        meineId = iw.person?.id
        geladenFuer = tag
        ladeFehler = nil
        if let a = auswahl, fenster == nil, !laeuft, !verfuegbar(a.courtId, a.minute) {
            auswahl = nil
            meldung = ToastMeldung(ok: false, text: Self.nichtFrei)
        }
    }

    /// Herunterziehen laedt nach, ohne den Plan gegen einen Ladekreis zu tauschen.
    func vonHand() async {
        aktualisiert = true
        await laden(still: true)
        aktualisiert = false
    }

    /**
     * Der Plan haelt sich selbst aktuell: Kanal plan-<datum> auf belegungen.
     * Eine Serienanlage mit sechzig Terminen loest sechzig Ereignisse in
     * Sekunden aus - hoechstens ein Nachladen pro Sekunde. Endet, wenn die
     * Aufgabe abgebrochen wird (Tageswechsel, Bildschirm weg).
     */
    func beobachte(tag: String) async {
        let client = daten.rpc.client
        let kanal = client.channel("plan-\(tag)")
        let aenderungen = kanal.postgresChange(AnyAction.self, schema: "public", table: "belegungen")
        do {
            try await kanal.subscribeWithError()
        } catch {
            // Ohne Kanal bleibt das Nachladen von Hand und beim Zurueckkehren.
        }
        for await _ in aenderungen {
            if Task.isCancelled { break }
            auffrischen()
        }
        await client.removeChannel(kanal)
    }

    private func auffrischen() {
        let warten = PlaetzeLogik.drosselWartezeit(jetzt: Date(), letzte: letztesNachladen)
        if warten <= 0 {
            letztesNachladen = Date()
            Task { await laden(still: true) }
            return
        }
        guard !nachladenWartet else { return }
        nachladenWartet = true
        Task {
            try? await Task.sleep(for: .seconds(warten))
            nachladenWartet = false
            letztesNachladen = Date()
            await laden(still: true)
        }
    }

    // MARK: - Tag

    func waehleTag(_ t: String) {
        guard t != datum else { return }
        datum = t
        auswahl = nil
        laedt = true
    }

    // MARK: - Blatt oeffnen

    func platz(_ id: String) -> AktiverPlatz? { plaetze.first { $0.id == id } }

    func oeffnebar(_ b: TagesBelegung) -> Bool { PlaetzeLogik.oeffnebar(b, darfPlaetze: darfPlaetze) }

    static let nichtFrei = "Diese Zeit ist nicht mehr frei. Bitte wähle eine andere."

    func verfuegbar(_ id: String, _ minute: Int) -> Bool {
        guard geladenFuer == datum, platz(id) != nil, minute >= oeffnung,
              (minute - oeffnung).isMultiple(of: max(1, raster)) else { return false }
        return Belegung.canStartAt(
            day: datum, courtId: id, minute: minute, durationMinutes: dauer, closingMinutes: schluss,
            occupied: belegung, leadDays: vorlauf, now: Date()
        )
    }

    func wunschOeffnen(_ wunsch: Platzwunsch) {
        auswahl = nil
        nurFrei = false
        guard ladeFehler == nil else { return }
        if let id = wunsch.sperreId {
            guard wunsch.tag == datum, let b = belegung.first(where: { $0.belegungId == id }),
                  Startseite.occupancyKind(b) == .gesperrt, oeffnebar(b), platz(b.platzId) != nil else {
                meldung = ToastMeldung(ok: false, text: "Diese Sperre ist nicht mehr verfügbar.")
                return
            }
            meldung = nil
            oeffne(b)
            return
        }
        guard let id = wunsch.platzId, let minute = wunsch.minute else { return }
        guard wunsch.tag == datum, let p = platz(id), verfuegbar(id, minute) else {
            nurFrei = true
            meldung = ToastMeldung(ok: false, text: Self.nichtFrei)
            return
        }
        meldung = nil
        buchenAuf(p, minute: minute)
    }

    func freieZeiten(_ jetzt: Date) -> [(minute: Int, plaetze: [FreeGap])] {
        guard !PlaetzeLogik.kontingentAus(kontingent) else { return [] }
        let luecken = plaetze.flatMap { p in
            Platzplan.freeGaps(
                day: datum, courtId: p.id, openingMinutes: oeffnung, closingMinutes: schluss,
                slotMinutes: raster, durationMinutes: dauer, occupied: belegung, leadDays: vorlauf, now: jetzt
            )
        }
        return stride(from: oeffnung, to: schluss, by: max(1, raster)).compactMap { minute in
            let frei = luecken.filter { $0.from <= minute && minute + dauer <= $0.until }
            return frei.isEmpty ? nil : (minute, frei)
        }
    }

    func buchenAuf(_ platz: AktiverPlatz, minute: Int) {
        if PlaetzeLogik.kontingentAus(kontingent) {
            meldung = ToastMeldung(ok: false, text: PlaetzeLogik.kontingentAusText)
            return
        }
        guard verfuegbar(platz.id, minute) else {
            auswahl = nil
            meldung = ToastMeldung(ok: false, text: Self.nichtFrei)
            return
        }
        let stunde = PlaetzeLogik.stunde(von: minute, oeffnung: oeffnung, anzeige: anzeige)
        fensterFehler = nil
        gebucht = nil
        fenster = .buchen(
            courtId: platz.id, platzName: platz.name ?? "", tag: datum, stunde: stunde,
            start: minute
        )
    }

    func oeffne(_ b: TagesBelegung) {
        guard oeffnebar(b), let platz = platz(b.platzId) else { return }
        fensterFehler = nil
        fenster = .verwalten(belegung: b, platzName: platz.name ?? "", tag: datum)
    }

    func schliesseFenster() {
        fenster = nil
        fensterFehler = nil
        gebucht = nil
    }

    /// "Mitspieler eintragen" auf der Bestaetigung: die Karte der neuen Buchung.
    func gebuchtOeffnen() {
        guard let ziel = gebucht?.ziel else {
            gebucht?.mitspielerVorgemerkt = true
            return
        }
        guard let b = belegung.first(where: ziel.trifft), b.istEigene == true else {
            schliesseFenster()
            meldung = ToastMeldung(ok: false, text: "Der Platz ist gebucht. Öffne dein Spiel später im Plan, um Mitspieler einzutragen.")
            return
        }
        gebucht = nil
        oeffne(b)
    }

    // MARK: - Aktionen

    private func mitLauf(_ arbeit: () async -> PlatzErgebnis) async -> PlatzErgebnis {
        laeuft = true
        defer { laeuft = false }
        return await arbeit()
    }

    private func ergebnis(_ r: PlatzErgebnis, ziel: Markierung? = nil) async {
        if r.ok {
            meldung = ToastMeldung(ok: true, text: r.meldung)
            markiert = ziel
            fenster = nil
            fensterFehler = nil
            auswahl = nil
            await laden(still: true)
        } else {
            fensterFehler = r.meldung
        }
    }

    /// Sendet aus dem Blatt. Klappt es, kommt erst der Haken am Knopf, dann schliesst das Blatt. `imKopf`: Es war ein ✓ in der
    /// Kopfleiste, dann schliesst es sofort.
    private func sende(
        _ v: Vorgang, ziel: Markierung? = nil, _ vielleicht: String? = nil, imKopf: Bool = false, _ tun: @escaping () async -> PlatzErgebnis
    ) {
        guard !laeuft, let lauf = v.starte() else { return }
        fensterFehler = nil
        let offen = fenster
        sitzung.imKonto { [self] in
            let r = await mitLauf(tun)
            if Task.isCancelled { return }
            guard r.ok else { return await scheitere(v, lauf, r, vielleicht, imKopf: imKopf) }
            // Bestaetigt: Was davor an dieser Buchung offen blieb, zaehlt nicht mehr.
            if case let .buchung(id)? = ziel { unbeantwortet = unbeantwortet.filter { $0.key.first != AnyHashable(id) } }
            v.gelungen(lauf, ohneHaken: imKopf) { [self] haken in
                markiert = ziel
                // Weggewischt, und schon ist ein anderes offen: Das bleibt. Dasselbe geht nach einer Aenderung mit zu, es
                // zeigt noch den alten Stand.
                if haken.schliesst || imKopf, fenster == offen { schliesseFenster() }
                if let text = haken.leiste(r.meldung) { meldung = ToastMeldung(ok: true, text: text, gespuert: true) }
            }
            await laden(still: true)
        }
    }

    /// Der Grund steht am Knopf, und wenn das Blatt schon zu ist, in der Leiste. Dahinter laedt der Plan neu.
    private func scheitere(_ v: Vorgang, _ lauf: Int, _ r: PlatzErgebnis, _ vielleicht: String?, imKopf: Bool = false) async {
        let vielleicht = r.ohneAntwort ? r.vielleicht ?? vielleicht : nil
        func text(imBlatt: Bool) -> String { vielleicht.map { Fehlschlag.ohneAntwort($0, imBlatt: imBlatt) } ?? r.meldung }
        // Wer weggerollt hat, saehe ihn am Knopf nicht.
        let feld = v.knopfImBild && !imKopf ? nil : Fehlschlag.unten
        let grund = Fehlschlag(text: text(imBlatt: true), feld: feld, ohneAntwort: r.ohneAntwort, sofort: imKopf)
        if !v.gescheitert(lauf, grund, dahinter: true) {
            ErgebnisHaptik.senden(.error)
            meldung = ToastMeldung(ok: false, text: text(imBlatt: false), gespuert: true)
        }
        await laden(still: true)
    }

    /**
     * Ohne Antwort zaehlt, was im neuen Plan steht. Nach einem Nein nur, wenn davor derselbe Versuch ohne Antwort blieb:
     * Vielleicht heisst es nur Nein, weil der schon ankam. `steht` bekommt jeden Eintrag und ob er seit dem ersten
     * Versuch neu ist.
     */
    private func versuche(
        _ was: [AnyHashable], tag: String, erfolg: String, _ senden: () async -> PlatzErgebnis,
        steht: @escaping (TagesBelegung, _ neu: Bool) -> Bool
    ) async -> PlatzErgebnis {
        let davor = geladenFuer == tag ? Set(belegung.map(\.belegungId)) : nil
        let nochOffen = unbeantwortet[was]
        let erkannt = nochOffen ?? { plan in plan.contains { steht($0, davor?.contains($0.belegungId) == false) } }
        var r = await senden()
        if !r.ok, r.ohneAntwort || nochOffen != nil {
            let plan = await self.plan(tag)
            // Ein Nein nach einem Versuch ohne Antwort, und der Plan laedt nicht: Auch das bleibt offen.
            r = plan.map(erkannt) == true ? PlatzErgebnis(ok: true, meldung: erfolg)
                : PlatzErgebnis(ok: false, meldung: r.meldung, ohneAntwort: r.ohneAntwort || plan == nil)
        }
        if r.ok { unbeantwortet[was] = nil } else if r.ohneAntwort { unbeantwortet[was] = erkannt }
        return r
    }

    /// Zum Nachsehen, nil ohne Antwort. Lange warten darf der Knopf darauf nicht.
    private func plan(_ tag: String) async -> [TagesBelegung]? {
        let start = daten.start
        return try? await mitFrist(.seconds(5)) { try await start.tagesplan(tag) }
    }

    /// Der Zeitpunkt wird in Europe/Berlin gebildet, nicht in der Zeitzone des Telefons. Statt des Hakens kommt sofort
    /// die Bestaetigung.
    func buchen(
        _ v: Vorgang, courtId: String, tag: String, start: Int, dauer: Int, typ: String, mitglieder: [String], gaeste: [String],
        suche: Suchfilter?, bestaetigung: Gebucht
    ) {
        guard !laeuft, let lauf = v.starte() else { return }
        let (beginn, ende) = (Zeit.berlinTime(day: tag, minutes: start), Zeit.berlinTime(day: tag, minutes: start + dauer))
        let (ziel, offen) = (Markierung.stelle(courtId: courtId, beginn: beginn), fenster)
        let was: [AnyHashable] = [courtId, beginn, ende, typ, Set(mitglieder), gaeste.sorted(), suche]
        sitzung.imKonto { [self] in
            let r = await mitLauf {
                await versuche(was, tag: tag, erfolg: Platzdaten.gebucht) {
                    await daten.bucheplatz(
                        courtId: courtId, beginn: beginn, typ: typ, mitspieler: mitglieder, gaeste: gaeste,
                        sucheMitspieler: suche != nil, filter: suche ?? .offen
                    )
                } steht: { b, neu in
                    neu && ziel.trifft(b) && Zeit.datum(b.ende) == ende && b.istEigene == true && b.artSchluessel == typ
                        && Set((b.spielerIds ?? []).compactMap { $0 }) == Set(mitglieder)
                        && (b.gaeste ?? []).compactMap { $0 }.sorted() == gaeste.sorted()
                        && (b.suchtMitspieler == true ? b.suchfilter : nil) == suche
                }
            }
            if Task.isCancelled { return }
            // Ohne Antwort bleibt auch eine andere Auswahl, die sich damit ueberschneidet.
            if r.ok || r.ohneAntwort && auswahl?.minute == start { raeumeAuswahl(courtId, tag: tag, von: start, dauer: dauer) }
            guard r.ok else { return await scheitere(v, lauf, r, "Der Platz ist vielleicht schon gebucht.") }
            markiert = ziel
            nurFrei = false
            fensterFehler = nil
            if v.nochOffen, v.sofortGelungen(lauf, meldung: "\(bestaetigung.titel), \(bestaetigung.zeile)") {
                gebucht = bestaetigung
            } else {
                // Das Blatt ist zu oder geht gerade: gebucht ist trotzdem, also melden.
                if fenster == offen { schliesseFenster() }
                ErgebnisHaptik.senden(.success)
                meldung = ToastMeldung(ok: true, text: r.meldung, gespuert: true)
            }
            await laden(still: true)
            guard fenster == offen, gebucht != nil else { return }
            gebucht?.ziel = ziel
            if gebucht?.mitspielerVorgemerkt == true { gebuchtOeffnen() }
        }
    }

    /// Dort steht jetzt die eigene Buchung: "Nicht mehr frei" waere falsch. Eine andere Auswahl bleibt.
    private func raeumeAuswahl(_ courtId: String, tag: String, von: Int, dauer: Int) {
        if datum == tag, let a = auswahl, a.courtId == courtId, a.minute < von + dauer, von < a.minute + self.dauer { auswahl = nil }
    }

    // Beim Absagen beweist der Plan nichts: Fehlt die Buchung dort, liegt sie vielleicht nur an einem anderen Tag.

    func stornieren(_ v: Vorgang, _ id: String, grund: String) {
        sende(v, "Die Buchung ist vielleicht schon storniert.") { [daten] in await daten.storniereBuchung(id, grund: grund) }
    }

    /// Als Mitspieler austragen - das storniert die ganze Buchung.
    func austragen(_ v: Vorgang, _ id: String) {
        sende(v, "Die Buchung ist vielleicht schon storniert.") { [daten] in await daten.verlasseBuchung(id) }
    }

    func terminAbsagen(_ v: Vorgang, _ id: String, grund: String) {
        sende(v, "Der Termin ist vielleicht schon abgesagt.") { [daten] in await daten.sageSerienterminAb(id, grund: grund) }
    }

    func sperreAufheben(_ v: Vorgang, _ id: String) {
        sende(v, "Die Sperrung ist vielleicht schon aufgehoben.") { [daten] in await daten.hebeSperreAuf(id) }
    }

    /**
     * Bearbeiten im Blatt (✓): erst die Mitspieler, dann die Suche - wie bei Kontakte ein Speichern fuer alles, mit einer
     * Meldung am Ende. Hinaus geht nur, was sich seit `alt` geaendert hat oder noch offen ist. Schlaegt das Erste fehl oder
     * bleibt es offen, unterbleibt das Zweite. `merke` bekommt, was danach gilt.
     */
    func bearbeitungSpeichern(
        _ v: Vorgang, _ id: String, alt: Kartenstand, neu: Kartenstand, merke: @escaping (Kartenstand) -> Void
    ) {
        let tag = fenster?.tag ?? datum
        let mitspieler = !alt.versucht.isEmpty || alt.besetzung != neu.besetzung
        // Voll besetzt schaltet die Datenbank eine laufende Suche aus. Blieb eine groessere Besetzung ohne Antwort, geht die
        // Suche darum wieder mit; dieselbe noch einmal lehnte sie nur ab.
        let suche = alt.sucheOffen || alt.suche != neu.suche
            || neu.suche != nil && alt.versucht.contains { $0.zahl > neu.besetzung.zahl }
        sende(v, ziel: .buchung(id), imKopf: true) { [self] in
            var stand = alt
            defer { merke(stand) }
            if mitspieler {
                let r = await setzeBesetzung(id, tag: tag, neu.besetzung, &stand)
                if r.ok { (stand.besetzung, stand.versucht) = (neu.besetzung, []) }
                if !r.ok || !suche || Task.isCancelled { return r }
            }
            let erfolg = neu.suche == nil ? "Die Buchung ist nicht mehr ausgeschrieben."
                : alt.suche == nil ? "Die Buchung steht jetzt bei den offenen Spielen." : "Die Suche ist geändert."
            let r = await versuche([id, neu.suche], tag: tag, erfolg: erfolg) {
                await daten.sucheMitspieler(id, gesucht: neu.suche != nil, filter: neu.suche ?? .offen, erfolg: erfolg)
            } steht: { b, _ in
                b.belegungId == id && !Platzplan.namenVerborgen(b) && Kartenstand(b).suche == neu.suche
            }
            // Auch nach einem Nein: Dann war es voll.
            stand.sucheOffen = !r.ok && (alt.sucheOffen || r.ohneAntwort || mitspieler && alt.suche != nil && neu.suche != nil)
            if r.ok { stand.suche = neu.suche }
            guard mitspieler else { return r }
            // Die Karte bleibt offen. Ersetzt sie die Liste noch einmal, sieht sie erst nach.
            if !r.ok { zustand.besetzungOffen[id] = UUID() }
            return r.ok ? PlatzErgebnis(ok: true, meldung: "Gespeichert.") : PlatzErgebnis(
                ok: false, meldung: "Die Mitspieler sind gespeichert, die Suche \(r.ohneAntwort ? "vielleicht " : "")nicht: \(r.meldung)",
                ohneAntwort: r.ohneAntwort
            )
        }
    }

    /**
     * Die Liste ersetzt die ganze Besetzung. Blieb schon ein Versuch ohne Antwort, kommt darum erst der Plan: Hat sich dort
     * inzwischen jemand ein- oder ausgetragen, geht nichts hinaus. Bekannt ist nur, was diese Karte zeigt oder selbst
     * geschickt hat.
     */
    private func setzeBesetzung(_ id: String, tag: String, _ neu: Besetzung, _ stand: inout Kartenstand) async -> PlatzErgebnis {
        let (davor, bekannt) = (zustand.besetzungOffen[id], stand.versucht.union([stand.besetzung]))
        func offen(_ vielleicht: String) -> PlatzErgebnis { PlatzErgebnis(ok: false, meldung: "", ohneAntwort: true, vielleicht: vielleicht) }
        let geaendert = offen("Die Besetzung hat sich inzwischen geändert.")
        /// nil: Dort steht, was man hier schon kennt.
        func nachsehen() async -> PlatzErgebnis? {
            let jetzt = await plan(tag)?.first { $0.belegungId == id && !Platzplan.namenVerborgen($0) }.map { Besetzung($0) }
            if jetzt == neu { return PlatzErgebnis(ok: true, meldung: Platzdaten.besetzt) }
            guard let jetzt else { return offen("Die Mitspieler sind vielleicht schon gespeichert.") }
            return bekannt.contains(jetzt) ? nil : geaendert
        }
        if davor != nil {
            let ergebnis = await nachsehen()
            // Dabei hat eine andere Ansicht gesendet: Was hier steht, ist aelter.
            if zustand.besetzungOffen[id] != davor { return geaendert }
            if let ergebnis { return ergebnis }
        }
        let versuch = UUID()
        zustand.besetzungOffen[id] = versuch
        var r = await daten.aendereMitspieler(bookingId: id, mitglieder: neu.mitglieder.sorted(), gaeste: neu.gaeste)
        if r.ohneAntwort {
            // Noch einmal: Unter "Meine & offene Spiele" kann sie inzwischen auch gespeichert und abgehakt sein.
            zustand.besetzungOffen[id] = versuch
            stand.versucht.insert(neu)
            r = await nachsehen() ?? r
        }
        // Nur den eigenen Versuch: Dort kann auch einer ohne Antwort geblieben sein.
        if r.ok || davor == nil && !r.ohneAntwort, zustand.besetzungOffen[id] == versuch { zustand.besetzungOffen[id] = nil }
        return r
    }

    func beitreten(_ v: Vorgang, _ id: String) {
        let tag = fenster?.tag ?? datum
        sende(v, ziel: .buchung(id), "Du bist vielleicht schon eingetragen.") { [self] in
            await versuche([id], tag: tag, erfolg: Platzdaten.eingetragen) { await daten.spieleMit(id) } steht: { b, _ in
                b.belegungId == id && b.binDabei == true
            }
        }
    }

    func umsetzen(_ v: Vorgang, _ id: String, courtId: String, tag: String, minute: Int, dauer: Int, grund: String) {
        let ziel = Markierung.stelle(courtId: courtId, beginn: Zeit.berlinTime(day: tag, minutes: minute))
        sende(v, ziel: .buchung(id), "Die Buchung ist vielleicht schon umgesetzt.", imKopf: true) { [self] in
            let r = await versuche([id, courtId, tag, minute, Platzplan.nichtLeer(grund)], tag: tag, erfolg: Platzdaten.umgesetzt) {
                await daten.setzeUm(bookingId: id, platzId: courtId, tag: tag, minute: minute, grund: grund)
            } steht: { b, _ in b.belegungId == id && ziel.trifft(b) }
            if r.ok { raeumeAuswahl(courtId, tag: tag, von: minute, dauer: dauer) }
            return r
        }
    }

    /**
     * Sperren. Liegen Buchungen im Weg, kommt deren Zahl zurueck und das Blatt
     * fragt selbst nach ("1 Buchung verdraengen") - sonst nil.
     */
    func sperren(courtId: String, tag: String, von: Int, bis: Int, typ: String, grund: String, verdraengen: Bool) async -> Int? {
        let beginn = Zeit.berlinTime(day: tag, minutes: von)
        let r = await mitLauf {
            await daten.sperre(
                platzId: courtId, von: beginn, bis: Zeit.berlinTime(day: tag, minutes: bis), typCode: typ,
                grund: grund, verdraengen: verdraengen
            )
        }
        return await kollisionOderErgebnis(r, ziel: .stelle(courtId: courtId, beginn: beginn))
    }

    func sperreAendern(
        _ id: String, platzIds: [String], tag: String, von: Int, bis: Int, typ: String, grund: String, verdraengen: Bool
    ) async -> Int? {
        let r = await mitLauf {
            await daten.aendereSperre(
                bookingId: id, platzIds: platzIds, von: Zeit.berlinTime(day: tag, minutes: von),
                bis: Zeit.berlinTime(day: tag, minutes: bis), typCode: typ, grund: grund, verdraengen: verdraengen
            )
        }
        return await kollisionOderErgebnis(r, ziel: .buchung(id))
    }

    private func kollisionOderErgebnis(_ r: PlatzErgebnis, ziel: Markierung) async -> Int? {
        if let n = r.kollisionen, !r.ok {
            fensterFehler = nil
            return n
        }
        await ergebnis(r, ziel: ziel)
        return nil
    }

    /// Belegung eines anderen Tages, fuer das Umsetzen dorthin.
    func tagesplan(_ tag: String, _ dann: @escaping (Abschnitt<[TagesBelegung]>) -> Void) {
        let start = daten.start
        sitzung.imKonto {
            let plan = await Abschnitt.von { @Sendable in try await start.tagesplan(tag) }
            if !Task.isCancelled { dann(plan) }
        }
    }
}
