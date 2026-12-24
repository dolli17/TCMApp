/**
 * Zustand und Aktionen des Tabs Plaetze (apps/mobile/app/(tabs)/plaetze/index.tsx)
 *
 * Laedt den Tag, haelt ihn ueber Realtime aktuell und fuehrt aus, was im
 * Blatt angestossen wird. Klappt eine Aktion, schliesst das Blatt, die
 * Meldung kommt als Toast und die betroffene Belegung ist kurz
 * hervorgehoben (U16). Scheitert sie, bleibt das Blatt offen und der Grund
 * der Datenbank steht ueber dem Knopf.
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
}

@MainActor @Observable
final class PlaetzeModell {
    let daten: Platzdaten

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
    /// Nach Mitspielen oder Stornieren zeigt der Knopf kurz den Erfolg, dann schliesst das Blatt (Animationen).
    var erledigt: Erledigt?
    /// Nach dem Buchen: die Bestaetigung im Blatt statt einer Meldung.
    var gebucht: Gebucht?

    @ObservationIgnored private var letztesNachladen: Date?
    @ObservationIgnored private var nachladenWartet = false

    init(_ rpc: Rpc) {
        daten = Platzdaten(rpc)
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
        erledigt = nil
        fenster = .buchen(
            courtId: platz.id, platzName: platz.name ?? "", tag: datum, stunde: stunde,
            start: minute
        )
    }

    func oeffne(_ b: TagesBelegung) {
        guard oeffnebar(b), let platz = platz(b.platzId) else { return }
        fensterFehler = nil
        erledigt = nil
        fenster = .verwalten(belegung: b, platzName: platz.name ?? "", tag: datum)
    }

    func schliesseFenster() {
        fenster = nil
        fensterFehler = nil
        gebucht = nil
        erledigt = nil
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

    private func ergebnis(_ r: PlatzErgebnis, ziel: Markierung? = nil, erledigt e: Erledigt? = nil) async {
        if r.ok {
            // Erst zeigt der Knopf den Erfolg, dann schliesst das Blatt. Ist in der
            // Zwischenzeit ein anderes Blatt offen, bleibt es offen.
            let offen = fenster
            if let e {
                erledigt = e
                try? await Task.sleep(for: .seconds(0.9))
                if fenster == offen { erledigt = nil }
            }
            meldung = ToastMeldung(ok: true, text: r.meldung)
            markiert = ziel
            if fenster == offen {
                fenster = nil
                fensterFehler = nil
            }
            auswahl = nil
            await laden(still: true)
        } else {
            fensterFehler = r.meldung
        }
    }

    /// Der Zeitpunkt wird in Europe/Berlin gebildet, nicht in der Zeitzone des Telefons.
    func buchen(
        courtId: String, tag: String, start: Int, typ: String, mitglieder: [String], gaeste: [String], sucht: Bool,
        filter: Suchfilter = .offen, bestaetigung: Gebucht? = nil
    ) async {
        let beginn = Zeit.berlinTime(day: tag, minutes: start)
        let offen = fenster
        let r = await mitLauf {
            await daten.bucheplatz(
                courtId: courtId, beginn: beginn, typ: typ, mitspieler: mitglieder, gaeste: gaeste, sucheMitspieler: sucht,
                filter: filter
            )
        }
        let ziel = Markierung.stelle(courtId: courtId, beginn: beginn)
        guard r.ok, let bestaetigung else { return await ergebnis(r, ziel: ziel) }
        markiert = ziel
        nurFrei = false
        auswahl = nil
        if fenster == offen, offen != nil {
            gebucht = bestaetigung
            erledigt = nil
            fensterFehler = nil
        } else {
            // Blatt in der Zwischenzeit weggewischt: gebucht ist trotzdem, also melden.
            meldung = ToastMeldung(ok: true, text: r.meldung)
        }
        await laden(still: true)
        guard fenster == offen, gebucht != nil else { return }
        gebucht?.ziel = ziel
        if gebucht?.mitspielerVorgemerkt == true { gebuchtOeffnen() }
    }

    func speichern(_ id: String, mitglieder: [String], gaeste: [String]) async {
        await ergebnis(
            await mitLauf { await daten.aendereMitspieler(bookingId: id, mitglieder: mitglieder, gaeste: gaeste) },
            ziel: .buchung(id)
        )
    }

    func stornieren(_ id: String, grund: String) async {
        await ergebnis(
            await mitLauf { await daten.storniereBuchung(id, grund: grund) },
            erledigt: Erledigt(text: "Storniert", stil: .grau)
        )
    }

    /// Als Mitspieler austragen - das storniert die ganze Buchung.
    func austragen(_ id: String) async {
        await ergebnis(
            await mitLauf { await daten.verlasseBuchung(id) },
            erledigt: Erledigt(text: "Ausgetragen", stil: .grau)
        )
    }

    func terminAbsagen(_ id: String, grund: String) async {
        await ergebnis(await mitLauf { await daten.sageSerienterminAb(id, grund: grund) })
    }

    func sperreAufheben(_ id: String) async {
        await ergebnis(await mitLauf { await daten.hebeSperreAuf(id) })
    }

    /**
     * Bearbeiten im Blatt (✓): erst die Mitspieler, dann die Suche - wie bei
     * Kontakte ein Speichern fuer alles. Eine Meldung am Ende; schlaegt das
     * Erste fehl, unterbleibt das Zweite.
     */
    func bearbeitungSpeichern(
        _ id: String, mitspieler: (mitglieder: [String], gaeste: [String])?, suche: (gesucht: Bool, filter: Suchfilter)?
    ) async {
        let r = await mitLauf {
            var letztes = PlatzErgebnis(ok: true, meldung: "Gespeichert.")
            if let mitspieler {
                letztes = await daten.aendereMitspieler(bookingId: id, mitglieder: mitspieler.mitglieder, gaeste: mitspieler.gaeste)
                if !letztes.ok { return letztes }
            }
            if let suche {
                letztes = await daten.sucheMitspieler(id, gesucht: suche.gesucht, filter: suche.filter)
            }
            return letztes
        }
        await ergebnis(r, ziel: .buchung(id))
    }

    func beitreten(_ id: String) async {
        await ergebnis(
            await mitLauf { await daten.spieleMit(id) },
            ziel: .buchung(id),
            erledigt: Erledigt(text: "Du bist dabei", stil: .gelb)
        )
    }

    func umsetzen(_ id: String, courtId: String, tag: String, minute: Int, grund: String) async {
        await ergebnis(
            await mitLauf { await daten.setzeUm(bookingId: id, platzId: courtId, tag: tag, minute: minute, grund: grund) },
            ziel: .buchung(id)
        )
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
    func tagesplan(_ tag: String) async throws -> [TagesBelegung] {
        try await daten.start.tagesplan(tag)
    }
}
