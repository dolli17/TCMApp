/**
 * Zustand und Aktionen des Tabs Plaetze (apps/mobile/app/(tabs)/plaetze/index.tsx)
 *
 * Laedt den Tag, haelt ihn ueber Realtime aktuell und fuehrt aus, was im
 * Blatt angestossen wird. Klappt eine Aktion, schliesst das Blatt, die
 * Meldung kommt als Toast und die betroffene Belegung ist kurz
 * hervorgehoben (U16). Scheitert sie, bleibt das Blatt offen und der Grund
 * der Datenbank steht ueber dem Knopf.
 *
 * Ohne Umschalter (Entscheidung 13.12.2026): wer fuer wen bucht, waehlt das
 * Blatt ("Buchen für", vorbelegt mit der eigenen Person). Der Plan zeigt die
 * Spiele der Kinder wie eigene, mit ihrem Namen (IchLogik.kreisSicht); jede
 * Aktion an so einem Spiel laeuft mit dem Kopf des Kindes (fuerVon). Wie
 * PlaetzeModell.kt in Android.
 */

import Foundation
import Observation
import Supabase

/// Was im Blatt gerade bearbeitet wird.
enum Fenster: Identifiable, Equatable {
    /// stunde ist der Anzeigeblock (bei 60 Minuten 17:00-18:00), start die vorgewaehlte Zeit.
    case buchen(courtId: String, platzName: String, tag: String, stunde: Int, startzeiten: [Int], start: Int)
    case verwalten(belegung: TagesBelegung, platzName: String, tag: String)

    var id: String {
        switch self {
        case let .buchen(courtId, _, tag, stunde, _, _): "buchen-\(courtId)-\(tag)-\(stunde)"
        case let .verwalten(b, _, _): "verwalten-\(b.belegungId)"
        }
    }

    var tag: String {
        switch self {
        case let .buchen(_, _, tag, _, _, _), let .verwalten(_, _, tag): tag
        }
    }

    var platzName: String {
        switch self {
        case let .buchen(_, name, _, _, _, _), let .verwalten(_, name, _): name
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
    var ziel: Markierung?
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
    /// Die Aufrufe ohne Kopf; fuer wen gehandelt wird, sagt jede Aktion selbst (daten(fuer:)).
    @ObservationIgnored private let rpcQuelle: @MainActor () -> Rpc
    var daten: Platzdaten { Platzdaten(rpcQuelle()) }

    var datum = Zeit.berlinDay(Date())
    var auswahl: Auswahl?

    var plaetze: [AktiverPlatz] = []
    var belegung: [TagesBelegung] = []
    var arten: [Buchungsart] = []
    var blockungsarten: [Buchungsart] = []
    var verzeichnis: [Mitglied] = []
    var kontingent = Kontingent.leer
    var einstellungen: Buchungsregeln?
    var darfPlaetze = false
    /// Die eigene Person ("Du"); fuer die Spiele der Kinder steht ihr Name in fuerJe.
    var meineId: String?
    var meinName: MeinName?
    var ich: Ich?
    /// Wer buchen kann, die eigene Person zuerst (IchLogik.buchbarePersonen).
    var personen: [IchPerson] = []
    /// Aus wessen Sicht der Tagesplan geladen ist: vorbelegtePerson, sonst niemand.
    var planPersonId: String?
    /// Kontingent je buchbarer Person.
    var kontingente: [String: Kontingent] = [:]
    /// Spiele, an denen ein Kind beteiligt ist und man selbst nicht: fuer wen man dort handelt.
    var fuerJe: [String: IchLogik.FuerPerson] = [:]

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

    init(rpc: @escaping @MainActor () -> Rpc) {
        rpcQuelle = rpc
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
        do {
            // Erst ich(): davon haengt ab, aus wessen Sicht geladen wird (tagesplan,
            // plaetze_aktiv, Regeln, Arten und Verzeichnis verlangen eine
            // Mitgliedschaft der handelnden Person) und wessen Kontingent zaehlt.
            let i = try await d.ich()
            let buchbar = IchLogik.buchbarePersonen(i)
            let planPerson = IchLogik.vorbelegtePerson(i)
            let selbst = i.person?.id
            guard let planDaten = d.fuer(planPerson?.id == selbst ? nil : planPerson?.id, ich: i) else {
                throw Meldung(text: Platzdaten.nichtErlaubt)
            }
            async let p = planDaten.start.plaetze()
            async let e = planDaten.start.buchungsregeln()
            async let a = planDaten.start.buchungsarten()
            async let ba = planDaten.sperrarten()
            async let v = planDaten.verzeichnis()
            async let b = planDaten.start.tagesplan(tag)
            let kont = try await Self.kontingente(d, ich: i, personen: buchbar)
            let werte = try await (p, b, e, a, ba, v)
            // Inzwischen auf einen anderen Tag gewechselt: diese Antwort gilt nicht mehr.
            guard tag == datum else { return }
            (plaetze, einstellungen, arten, blockungsarten, verzeichnis) = (werte.0, werte.2, werte.3, werte.4, werte.5)
            ich = i
            personen = buchbar
            planPersonId = planPerson?.id
            kontingente = kont
            kontingent = planPerson.flatMap { kont[$0.id] } ?? .leer
            let kreis = Self.kreisPlan(i, werte.1)
            belegung = kreis.plan
            fuerJe = kreis.fuer
            darfPlaetze = i.platzRechte
            meineId = selbst
            meinName = i.name
            geladenFuer = tag
            ladeFehler = nil
        } catch {
            if tag == datum { ladeFehler = Meldung.aus(error).text }
        }
        if tag == datum { laedt = false }
    }

    /// mein_kontingent je buchbarer Person, die eigene ohne Kopf.
    nonisolated private static func kontingente(_ d: Platzdaten, ich: Ich, personen: [IchPerson]) async throws -> [String: Kontingent] {
        try await withThrowingTaskGroup(of: (String, Kontingent).self) { gruppe in
            for person in personen {
                let fuer = person.id == ich.person?.id ? nil : person.id
                guard let pd = d.fuer(fuer, ich: ich) else { continue }
                gruppe.addTask { (person.id, try await pd.kontingent()) }
            }
            var alle: [String: Kontingent] = [:]
            for try await (id, k) in gruppe { alle[id] = k }
            return alle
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

    /// Ausgeschoepft erst, wenn niemand mehr buchen kann, fuer den man bucht.
    var kontingentAus: Bool {
        guard !personen.isEmpty else { return PlaetzeLogik.kontingentAus(kontingent) }
        return personen.allSatisfy { PlaetzeLogik.kontingentAus(kontingente[$0.id] ?? .leer) }
    }

    /// Fuer wen man an einer Belegung handelt: das Kind aus fuerJe, sonst man selbst (nil).
    func fuerVon(_ belegungId: String) -> String? { fuerJe[belegungId]?.personId }

    /// "Ich" oder der Vorname, wie unter "Buchen für".
    func fuerText(_ person: IchPerson) -> String { ich.map { IchLogik.fuerText($0, person) } ?? person.vorname }

    /// Vorname der Person, deren Kontingent oben steht, wenn man es nicht selbst ist.
    var kontingentVon: String? {
        personen.first { $0.id == planPersonId }.flatMap { $0.id == meineId ? nil : $0.vorname }
    }

    /// Die Daten fuer eine Person; nil, wenn man fuer sie nicht handeln darf. Die eigene laeuft ohne Kopf.
    func daten(fuer personId: String?) -> Platzdaten? {
        daten.fuer(personId == meineId ? nil : personId, ich: ich)
    }

    func buchenAuf(_ platz: AktiverPlatz, minute: Int) {
        if kontingentAus {
            meldung = ToastMeldung(ok: false, text: PlaetzeLogik.kontingentAusText(von: kontingentVon))
            return
        }
        let stunde = PlaetzeLogik.stunde(von: minute, oeffnung: oeffnung, anzeige: anzeige)
        fensterFehler = nil
        gebucht = nil
        erledigt = nil
        fenster = .buchen(
            courtId: platz.id, platzName: platz.name ?? "", tag: datum, stunde: stunde,
            startzeiten: PlaetzeLogik.startzeiten(
                tag: datum, courtId: platz.id, stunde: stunde, anzeige: anzeige, raster: raster, dauer: dauer,
                schluss: schluss, belegung: belegung, vorlauf: vorlauf, jetzt: Date()
            ),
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
        guard let ziel = gebucht?.ziel, let b = belegung.first(where: ziel.trifft) else { return schliesseFenster() }
        gebucht = nil
        oeffne(b)
    }

    // MARK: - Aktionen

    /// Eine Aktion fuer eine Person; darf man fuer sie nicht handeln, kommt kein Aufruf.
    private func mitLauf(fuer personId: String?, _ arbeit: (Platzdaten) async -> PlatzErgebnis) async -> PlatzErgebnis {
        guard let d = daten(fuer: personId) else { return PlatzErgebnis(ok: false, meldung: Platzdaten.nichtErlaubt) }
        return await mitLauf { await arbeit(d) }
    }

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
        filter: Suchfilter = .offen, bestaetigung: Gebucht? = nil, fuer: String? = nil
    ) async {
        let beginn = Zeit.berlinTime(day: tag, minutes: start)
        let r = await mitLauf(fuer: fuer) { daten in
            await daten.bucheplatz(
                courtId: courtId, beginn: beginn, typ: typ, mitspieler: mitglieder, gaeste: gaeste, sucheMitspieler: sucht,
                filter: filter
            )
        }
        let ziel = Markierung.stelle(courtId: courtId, beginn: beginn)
        guard r.ok, var bestaetigung else { return await ergebnis(r, ziel: ziel) }
        // Der Knopf wird gruen ("Gebucht"), dann die Bestaetigung im Blatt.
        let offen = fenster
        erledigt = Erledigt(text: "Gebucht")
        try? await Task.sleep(for: .seconds(0.7))
        markiert = ziel
        auswahl = nil
        if fenster == offen, offen != nil {
            bestaetigung.ziel = ziel
            gebucht = bestaetigung
            erledigt = nil
            fensterFehler = nil
        } else {
            // Blatt in der Zwischenzeit weggewischt: gebucht ist trotzdem, also melden.
            meldung = ToastMeldung(ok: true, text: r.meldung)
        }
        await laden(still: true)
    }

    func speichern(_ id: String, mitglieder: [String], gaeste: [String]) async {
        await ergebnis(
            await mitLauf(fuer: fuerVon(id)) { await $0.aendereMitspieler(bookingId: id, mitglieder: mitglieder, gaeste: gaeste) },
            ziel: .buchung(id)
        )
    }

    func stornieren(_ id: String, grund: String) async {
        await ergebnis(
            await mitLauf(fuer: fuerVon(id)) { await $0.storniereBuchung(id, grund: grund) },
            erledigt: Erledigt(text: "Storniert", stil: .grau)
        )
    }

    func terminAbsagen(_ id: String, grund: String) async {
        await ergebnis(await mitLauf { await daten.sageSerienterminAb(id, grund: grund) })
    }

    func sperreAufheben(_ id: String) async {
        await ergebnis(await mitLauf { await daten.hebeSperreAuf(id) })
    }

    func ausschreiben(_ id: String, gesucht: Bool, filter: Suchfilter = .offen) async {
        await ergebnis(await mitLauf(fuer: fuerVon(id)) { await $0.sucheMitspieler(id, gesucht: gesucht, filter: filter) }, ziel: .buchung(id))
    }

    /// Den Filter einer laufenden Suche aendern - dieselbe RPC, eigene Meldung.
    func filterAendern(_ id: String, filter: Suchfilter) async {
        await ergebnis(
            await mitLauf(fuer: fuerVon(id)) {
                await $0.sucheMitspieler(id, gesucht: true, filter: filter, erfolg: PlaetzeLogik.filterGespeichert(filter))
            },
            ziel: .buchung(id)
        )
    }

    /**
     * Bearbeiten im Blatt (✓): erst die Mitspieler, dann die Suche - wie bei
     * Kontakte ein Speichern fuer alles. Eine Meldung am Ende; schlaegt das
     * Erste fehl, unterbleibt das Zweite.
     */
    func bearbeitungSpeichern(
        _ id: String, mitspieler: (mitglieder: [String], gaeste: [String])?, suche: (gesucht: Bool, filter: Suchfilter)?
    ) async {
        let r = await mitLauf(fuer: fuerVon(id)) { daten in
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

    /// Mitspielen, fuer sich oder ("Mitspielen für") ein Kind.
    func beitreten(_ id: String, fuer: String? = nil) async {
        let kind = personen.first { $0.id == fuer && $0.id != meineId }
        await ergebnis(
            await mitLauf(fuer: kind?.id) { await $0.spieleMit(id, erfolg: kind == nil ? nil : "Eingetragen. Viel Spaß!") },
            ziel: .buchung(id),
            erledigt: Erledigt(text: kind.map { "\($0.vorname) ist dabei" } ?? "Du bist dabei", stil: .gelb)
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
        guard let d = daten(fuer: planPersonId) else { throw Meldung(text: Platzdaten.nichtErlaubt) }
        return try await d.start.tagesplan(tag)
    }

    /**
     * Der Plan aus Sicht des Kreises: ist_eigene und bin_dabei aus kreisSicht
     * (tagesplan rechnet sie nur fuer eine Person), dazu je Spiel eines
     * Kindes, fuer wen man dort handelt.
     */
    nonisolated static func kreisPlan(_ ich: Ich?, _ plan: [TagesBelegung]) -> (plan: [TagesBelegung], fuer: [String: IchLogik.FuerPerson]) {
        guard let ich else { return (plan, [:]) }
        var fuer: [String: IchLogik.FuerPerson] = [:]
        let neu = plan.map { b -> TagesBelegung in
            guard b.sorte == "buchung" else { return b }
            let sicht = IchLogik.kreisSicht(ich, b.bucherId, b.spielerIds?.compactMap { $0 })
            if let f = sicht.fuer { fuer[b.belegungId] = f }
            var c = b
            c.istEigene = sicht.istEigene
            c.binDabei = sicht.binDabei
            return c
        }
        return (neu, fuer)
    }
}
