/**
 * Aufbereitung fuer die Startseite
 *
 * Portierung aus packages/core/src/home.ts: welche Termine noch kommen, wie
 * ein Termin ueberschrieben wird, wie alt eine Nachricht ist, was im Monat an
 * Getraenken aufgelaufen ist und wie eine Belegung auf der kleinen Zeitleiste
 * liegt. Gerechnet wird in Europe/Berlin (Zeit).
 */

import Foundation

/// Etwas mit Beginn und Ende als ISO-Text (Buchung, Belegung, offenes Spiel)
protocol Zeitraum {
    var beginn: String { get }
    var ende: String { get }
}

/// Was eine Belegung ausmacht, soweit es fuer ihre Einordnung zaehlt (OccupancyFlags).
protocol Belegungsmerkmale {
    /// Enum belegungssorte: "buchung" oder "sperrung"
    var sorte: String? { get }
    /// Ich bin der Bucher (tagesplan.ist_eigene)
    var istEigene: Bool? { get }
    /// Als Mitspieler eingetragen (tagesplan.bin_dabei)
    var binDabei: Bool? { get }
    var suchtMitspieler: Bool? { get }
    var frei: Int? { get }
    var serieId: String? { get }
}

extension Belegungsmerkmale {
    /// Wer bin_dabei nicht kennt, ist nicht eingetragen.
    var binDabei: Bool? { nil }
}

/// Eine Zeile von meine_benachrichtigungen, soweit Startseite und Liste sie brauchen.
protocol Benachrichtigungsdaten {
    var angelegtAm: String { get }
    var gelesenAm: String? { get }
}

/// Eine Zeile von meine_entnahmen, soweit die Summe sie braucht.
protocol Getraenkekauf {
    var summeCent: Int? { get }
    var storniertAm: String? { get }
}

enum TimelineKind: String, Sendable, Codable {
    case belegt, eigen, sucht, serie, gesperrt
}

struct TimelineSegment: Equatable, Sendable {
    /// Anteil vom linken Rand, 0 bis 100
    let left: Double
    /// Breite, 0 bis 100
    let width: Double
    let art: TimelineKind
}

/// Wessen Termin: die Person aus dem Kreis, sie selbst oder ein Vertretener (TerminPerson in home.ts).
struct TerminPerson: Equatable, Sendable {
    let id: String
    let vorname: String
    /// Die angemeldete Person selbst: dann steht kein Name am Termin.
    let selbst: Bool
}

/// Ein Termin des Kreises: bei wem er steht und wer ihn noch teilt.
struct TerminImKreis<T: Zeitraum>: Identifiable {
    /// Der Schluessel des Termins (bei Buchungen belegung_id); jeder steht nur einmal da.
    let schluessel: String
    let termin: T
    let person: TerminPerson
    var auch: [TerminPerson] = []

    var id: String { schluessel }
    var namen: String? { Startseite.terminNamen(person: person, auch: auch) }
}

extension TerminImKreis: Equatable where T: Equatable {}
extension TerminImKreis: Sendable where T: Sendable {}

enum Startseite {
    /// So viele Tage bleibt eine gelesene Nachricht auf der Startseite stehen.
    static let neuigkeitenTage = 7

    /// Termine, die noch nicht vorbei sind, der naechste zuerst.
    static func upcomingBookings<T: Zeitraum>(_ termine: [T], now: Date = Date()) -> [T] {
        termine
            .filter { (Zeit.datum($0.ende)?.timeIntervalSince(now) ?? -1) > 0 }
            .enumerated()
            // stabil wie Array.prototype.sort
            .sorted { $0.element.beginn != $1.element.beginn ? $0.element.beginn < $1.element.beginn : $0.offset < $1.offset }
            .map(\.element)
    }

    /**
     * Die kommenden Termine des ganzen Kreises (Teil 21, W13; termineImKreis
     * in home.ts): der angemeldeten Person und aller, die sie vertritt. Jede
     * Liste kommt aus einem eigenen Aufruf mit dem Kopf der Person. Ein Termin,
     * den mehrere aus dem Kreis teilen, steht einmal da, bei der ersten Person
     * in der Reihenfolge der Listen (die eigene zuerst); die anderen stehen in
     * `auch`. Golden File termineImKreis.json.
     */
    static func termineImKreis<T: Zeitraum>(
        _ listen: [(person: TerminPerson, termine: [T])],
        schluessel: (T) -> String,
        now: Date = Date()
    ) -> [TerminImKreis<T>] {
        var reihenfolge: [String] = []
        var nachSchluessel: [String: TerminImKreis<T>] = [:]
        for (person, termine) in listen {
            for t in upcomingBookings(termine, now: now) {
                let k = schluessel(t)
                if var schon = nachSchluessel[k] {
                    if schon.person.id != person.id && !schon.auch.contains(where: { $0.id == person.id }) {
                        schon.auch.append(person)
                        nachSchluessel[k] = schon
                    }
                } else {
                    nachSchluessel[k] = TerminImKreis(schluessel: k, termin: t, person: person)
                    reihenfolge.append(k)
                }
            }
        }
        // Stabil wie Array.prototype.sort: bei gleichem Beginn bleibt die Reihenfolge des Einfuegens.
        return reihenfolge.enumerated()
            .compactMap { i, k in nachSchluessel[k].map { (i, $0) } }
            .sorted { $0.1.termin.beginn != $1.1.termin.beginn ? $0.1.termin.beginn < $1.1.termin.beginn : $0.0 < $1.0 }
            .map(\.1)
    }

    /// Die Namen am Termin: nil, wenn er nur die eigene Person betrifft (terminNamen in home.ts).
    static func terminNamen(person: TerminPerson, auch: [TerminPerson]) -> String? {
        let andere = ([person] + auch).filter { !$0.selbst }.map(\.vorname)
        return andere.isEmpty ? nil : andere.joined(separator: ", ")
    }

    /**
     * Die Namen an einer Veranstaltung der Vertretenen: je Person der Vorname,
     * wer wartet mit Zusatz, in der Reihenfolge der Personen: "Kai (Warteliste),
     * Lina" (Teil 23, Z-d/Z-l; Wortlaut wie HomeLogik.eventFuerText in Android).
     */
    static func eventNamen(_ fuer: [(vorname: String, stand: String?)]) -> String {
        fuer.map { $0.stand == "wartend" ? "\($0.vorname) (Warteliste)" : $0.vorname }.joined(separator: ", ")
    }

    /**
     * Die Zeile ueber der Uhrzeit einer Terminkarte: "Heute · in 3 Stunden",
     * "Heute · läuft gerade", "Morgen", "Mittwoch · 30.09.".
     */
    static func bookingKicker(beginn startsAt: String, ende endsAt: String, now: Date = Date()) -> String {
        guard let beginn = Zeit.datum(startsAt) else { return "" }
        let tage = Zeit.tageZwischen(now, beginn)

        if tage <= 0 {
            if beginn <= now {
                let ende = Zeit.datum(endsAt) ?? beginn
                return ende > now ? "Heute · läuft gerade" : "Heute"
            }
            let minuten = jsRound(beginn.timeIntervalSince(now) / 60)
            if minuten < 60 { return "Heute · in \(minuten) \(minuten == 1 ? "Minute" : "Minuten")" }
            let stunden = jsRound(Double(minuten) / 60)
            return "Heute · in \(stunden) \(stunden == 1 ? "Stunde" : "Stunden")"
        }
        if tage == 1 { return "Morgen" }
        return "\(Zeit.langerWochentag(beginn)) · \(Zeit.tagMonat(beginn))"
    }

    /// Der Tag eines Termins in Worten: "Heute", "Morgen", "Donnerstag, 01.10."
    static func dayLabel(beginn startsAt: String, now: Date = Date()) -> String {
        guard let beginn = Zeit.datum(startsAt) else { return "" }
        let tage = Zeit.tageZwischen(now, beginn)
        if tage == 0 { return "Heute" }
        if tage == 1 { return "Morgen" }
        return "\(Zeit.langerWochentag(beginn)), \(Zeit.tagMonat(beginn))"
    }

    /// Kurzer Tag fuer die Datumsmarke eines offenen Spiels: "HEUTE", "MORGEN", "MI".
    static func dayTag(beginn startsAt: String, now: Date = Date()) -> String {
        guard let beginn = Zeit.datum(startsAt) else { return "" }
        let tage = Zeit.tageZwischen(now, beginn)
        if tage <= 0 { return "HEUTE" }
        if tage == 1 { return "MORGEN" }
        return Zeit.kurzerWochentag(beginn).uppercased()
    }

    /**
     * Wie alt ist eine Nachricht? "gerade eben", "vor 5 Min.", "vor 2 Std.",
     * "gestern", innerhalb einer Woche der Wochentag ("Sa"), danach das Datum.
     */
    static func relativeTimeLabel(_ iso: String, now: Date = Date()) -> String {
        guard let zeit = Zeit.datum(iso) else { return "" }
        let minuten = Int((now.timeIntervalSince(zeit) / 60).rounded(.down))
        let tage = Zeit.tageZwischen(zeit, now)

        if tage <= 0 {
            if minuten < 1 { return "gerade eben" }
            if minuten < 60 { return "vor \(minuten) Min." }
            return "vor \(minuten / 60) Std."
        }
        if tage == 1 { return "gestern" }
        if tage < 7 { return Zeit.kurzerWochentag(zeit) }
        return Zeit.tagMonat(zeit)
    }

    /**
     * Was die Startseite unter "Neuigkeiten" zeigt: Ungelesenes, egal wie alt,
     * und Gelesenes der letzten sieben Tage, hoechstens `max` Stueck. Die
     * Reihenfolge bleibt die der Liste.
     */
    static func startseitenNeuigkeiten<T: Benachrichtigungsdaten>(_ liste: [T], now: Date = Date(), max: Int = 3) -> [T] {
        let grenze = now.addingTimeInterval(TimeInterval(-neuigkeitenTage * 86_400))
        return Array(
            liste.filter { n in
                n.gelesenAm == nil || (Zeit.datum(n.angelegtAm).map { $0 >= grenze } ?? false)
            }
            .prefix(max)
        )
    }

    /// Summe der Getraenke, die nicht zurueckgenommen wurden.
    static func sumOpenDrinks<T: Getraenkekauf>(_ kaeufe: [T]) -> Int {
        kaeufe.reduce(0) { s, k in s + ((k.storniertAm ?? "").isEmpty ? (k.summeCent ?? 0) : 0) }
    }

    /// Die Art einer Belegung; die Reihenfolge zaehlt (siehe home.ts).
    static func occupancyKind(_ b: some Belegungsmerkmale) -> TimelineKind {
        if let serie = b.serieId, !serie.isEmpty { return .serie }
        if b.sorte == "sperrung" { return .gesperrt }
        if b.istEigene == true || b.binDabei == true { return .eigen }
        if b.suchtMitspieler == true, (b.frei ?? 0) > 0 { return .sucht }
        return .belegt
    }

    /// Wo eine Belegung auf der Zeitleiste von Oeffnung bis Schluss liegt, in Prozent.
    static func timelineSegments<T: Zeitraum & Belegungsmerkmale>(
        _ belegungen: [T], openingMinutes: Int, closingMinutes: Int
    ) -> [TimelineSegment] {
        let spanne = closingMinutes - openingMinutes
        guard spanne > 0 else { return [] }
        return belegungen.compactMap { b in
            let von = Swift.max(openingMinutes, Zeit.minutesOf(b.beginn))
            let bis = Swift.min(closingMinutes, Zeit.minutesOf(b.ende))
            guard bis > von else { return nil }
            return TimelineSegment(
                left: Double(von - openingMinutes) / Double(spanne) * 100,
                width: Double(bis - von) / Double(spanne) * 100,
                art: occupancyKind(b)
            )
        }
    }

    /// Position einer Minute auf derselben Zeitleiste, in Prozent (0 bis 100).
    static func timelinePosition(_ minute: Int, openingMinutes: Int, closingMinutes: Int) -> Double {
        let spanne = closingMinutes - openingMinutes
        guard spanne > 0 else { return 0 }
        return Swift.min(100, Swift.max(0, Double(minute - openingMinutes) / Double(spanne) * 100))
    }

    // MARK: - Benachrichtigungen (Symbol, Ziel, Titel: Benachrichtigungen.swift)

    struct Gruppe<T> {
        let label: String
        var items: [T]
    }

    /**
     * Nachrichten nach Tagen gruppiert (Berlin): Heute, Gestern, Diese Woche
     * (die letzten sieben Tage), Früher. Leere Gruppen fallen weg.
     */
    static func groupNotifications<T: Benachrichtigungsdaten>(_ liste: [T], now: Date = Date()) -> [Gruppe<T>] {
        var gruppen: [Gruppe<T>] = ["Heute", "Gestern", "Diese Woche", "Früher"].map { Gruppe(label: $0, items: []) }
        for n in liste {
            let tage = Zeit.datum(n.angelegtAm).map { Zeit.tageZwischen($0, now) } ?? 0
            let i = tage <= 0 ? 0 : tage == 1 ? 1 : tage < 7 ? 2 : 3
            gruppen[i].items.append(n)
        }
        return gruppen.filter { !$0.items.isEmpty }
    }
}
