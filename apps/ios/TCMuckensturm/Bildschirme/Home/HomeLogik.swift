/**
 * Was Home zeigt, als reine Funktionen
 *
 * Texte und Auswahl wie apps/mobile/app/(tabs)/home.tsx, ohne SwiftUI -
 * damit sich jeder Satz ohne Simulator und ohne Netz pruefen laesst
 * (HomeLogikTests). Die Bildschirme setzen nur noch zusammen.
 */

import Foundation

/// Ergebnis eines Abschnitts, der fuer sich laedt: ein Wert, ein Fehlertext oder noch keines von beiden.
/// Schlaegt einer fehl, steht dort der Fehler, und der Rest bleibt gefuellt.
enum Abschnitt<T> {
    case wert(T)
    /// `ohneAntwort`: Das Netz oder der Server fiel aus. Sonst hat die Datenbank abgelehnt.
    case fehler(String, ohneAntwort: Bool = false)
    /// Der Rest steht schon da, dieser Abschnitt wartet auf die frische Antwort.
    case laedt

    var wert: T? {
        if case let .wert(w) = self { return w }
        return nil
    }

    var fehler: String? {
        if case let .fehler(f, _) = self { return f }
        return nil
    }

    static func von(_ laden: () async throws -> T) async -> Abschnitt<T> {
        do {
            return .wert(try await laden())
        } catch {
            let meldung = Meldung.aus(error)
            return .fehler(meldung.text, ohneAntwort: meldung.ohneAntwort)
        }
    }
}

extension Abschnitt: Sendable where T: Sendable {}

extension Abschnitt: Equatable where T: Equatable {
    static func == (a: Abschnitt<T>, b: Abschnitt<T>) -> Bool {
        switch (a, b) {
        case let (.wert(x), .wert(y)): x == y
        case let (.fehler(x, _), .fehler(y, _)): x == y
        case (.laedt, .laedt): true
        default: false
        }
    }
}

extension Abschnitt {
    /// Der Wert umgewandelt, der Fehler bleibt.
    func map<U>(_ f: (T) -> U) -> Abschnitt<U> {
        switch self {
        case let .wert(w): .wert(f(w))
        case let .fehler(t, ohneAntwort): .fehler(t, ohneAntwort: ohneAntwort)
        case .laedt: .laedt
        }
    }
}

extension Abschnitt where T == Void {
    /// Derselbe Ausfall fuer einen Abschnitt, der daraus entstuende.
    func alsFehler<U>() -> Abschnitt<U>? {
        if case let .fehler(t, ohneAntwort) = self { .fehler(t, ohneAntwort: ohneAntwort) } else { nil }
    }
}

/// Start kann auch nur den nächsten buchbaren Tag anfordern.
struct Platzwunsch: Hashable, Sendable {
    let tag: String
    var sperreId: String?
    var platzId: String?
    var minute: Int?
}

/// Was "Jetzt frei" braucht - vier Quellen; fehlt eine, fehlt der Abschnitt.
struct FreiDaten: Sendable {
    let heute: String
    let plaetze: [AktiverPlatz]
    let belegung: [TagesBelegung]
    let einstellungen: Buchungsregeln?
    let dauer: Int
}

struct HomeInhalt: Sendable {
    var name: MeinName?
    let termine: Abschnitt<[MeineBuchung]>
    let frei: Abschnitt<FreiDaten>
    let offen: Abschnitt<[OffenesSpiel]>
    let events: Abschnitt<[MitgliedEvent]>
    /// Ob die angemeldete Person Mitglied ist (ich().mitglied); ohne Antwort von ich() true.
    var mitglied = true
    /// Die Antwort von ich(), aus der `mitglied` stammt; nil, wenn sie diesmal ausblieb.
    var ich: Ich?
    var geladen = Date()
    /// Gesetzt, wenn etwas aus einem frueheren Laden stehen blieb, weil diesmal keine Antwort kam.
    var veraltet: Veraltet?

    /// `seit`: von wann das Aelteste ist, `fehler`: woran das Laden scheiterte.
    struct Veraltet: Equatable, Sendable {
        let seit: Date
        let fehler: String
    }

    /**
     * Ohne Mitgliedschaft (ausgetreten, Thekenkonto): nichts
     * gefragt, denn die Datenbank lehnt diese Abschnitte ab (TCM-97, wie
     * apps/web/src/app/page.tsx). `frei` hat keinen Wert, Home zeigt es nicht.
     */
    static func ohneMitgliedschaft(name: MeinName?, ich: Ich? = nil) -> HomeInhalt {
        HomeInhalt(name: name, termine: .wert([]), frei: .fehler(""), offen: .wert([]), events: .wert([]), mitglied: false, ich: ich)
    }
}

/// Eine Zeile unter "Jetzt frei".
struct FreiKarte: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let minute: Int
    let bis: String
}

enum HomeLogik {
    static func titel(vorname: String?) -> String {
        if let vorname, !vorname.isEmpty { return "Hallo, \(vorname)" }
        return "Hallo"
    }

    /// Klein ueber dem Gruss: "Mittwoch, 18. November" (Berliner Zeit); der Kopf setzt es in Grossbuchstaben.
    static func kopfDatum(_ jetzt: Date) -> String {
        var stil = Date.FormatStyle(date: .omitted, time: .omitted, locale: Locale(identifier: "de_DE"), timeZone: TimeZone(identifier: "Europe/Berlin")!)
        stil = stil.weekday(.wide).day().month(.wide)
        return jetzt.formatted(stil)
    }

    /// Kicker und Marker der Terminkarte: aus "Heute · in 4 Stunden" wird ("Heute", "in 4 Stunden").
    static func terminKicker(_ t: MeineBuchung, jetzt: Date) -> (tag: String, wann: String?) {
        let teile = Startseite.bookingKicker(beginn: t.beginn, ende: t.ende, now: jetzt).components(separatedBy: " · ")
        return (teile.first ?? "", teile.count > 1 ? teile.dropFirst().joined(separator: " · ") : nil)
    }

    /// "Platz 3 · mit Jonas Weber"
    static func terminOrt(_ t: MeineBuchung, ich: MeinName?) -> String {
        "\(t.platzName ?? "") · \(mitText(t, ich: ich))"
    }

    /// "und 1 weiterer Termin" unter der Terminkarte; nil ohne weitere.
    static func weitereTermine(_ anzahl: Int) -> String? {
        anzahl > 0 ? "und \(anzahl) \(anzahl == 1 ? "weiterer Termin" : "weitere Termine")" : nil
    }

    /// Zaehler neben "Jetzt frei": "3 Plätze"
    static func freiZaehler(_ anzahl: Int) -> String {
        "\(anzahl) \(anzahl == 1 ? "Platz" : "Plätze")"
    }

    /// "17:00 – 18:00" in Berliner Zeit
    static func zeitSpanne(_ t: some Zeitraum) -> String {
        "\(Zeit.minutesToTime(Zeit.minutesOf(t.beginn))) – \(Zeit.minutesToTime(Zeit.minutesOf(t.ende)))"
    }

    /// Zeile unten auf der Terminkarte: "mit A, B", ohne Namen "Du hast gebucht" oder "Du spielst mit".
    static func mitText(_ t: MeineBuchung, ich: MeinName?) -> String {
        let mit = mitNamen(t, ich: ich)
        if !mit.isEmpty { return "mit \(mit.joined(separator: ", "))" }
        return t.binBucher == true ? "Du hast gebucht" : "Du spielst mit"
    }

    static func terminLabel(_ t: MeineBuchung, ich: MeinName?, jetzt: Date) -> String {
        "Dein Termin: \(Startseite.bookingKicker(beginn: t.beginn, ende: t.ende, now: jetzt)), \(zeitSpanne(t)), \(terminOrt(t, ich: ich))"
    }

    static func jetztFreiKarten(_ d: FreiDaten, jetzt: Date) -> [FreiKarte] {
        let auf = Zeit.timeToMinutes(d.einstellungen?.oeffnung ?? "08:00")
        let zu = Zeit.timeToMinutes(d.einstellungen?.schluss ?? "21:00")
        return Belegung.freeCourtsNow(
            day: d.heute,
            courtIds: d.plaetze.map(\.id),
            openingMinutes: auf,
            closingMinutes: zu,
            slotMinutes: d.einstellungen?.rasterMinuten ?? 30,
            durationMinutes: d.dauer,
            occupied: d.belegung,
            leadDays: d.einstellungen?.vorlaufTage,
            now: jetzt
        ).map { f in
            FreiKarte(
                id: f.courtId,
                name: d.plaetze.first { $0.id == f.courtId }?.name ?? "",
                minute: f.fromMinute,
                bis: Zeit.minutesToTime(f.untilMinute)
            )
        }
    }

    /// Frühestes Angebot, auch wenn erst später am Tag ein Platz frei wird.
    static func naechsteZeit(_ d: FreiDaten, jetzt: Date) -> Platzwunsch? {
        let auf = Zeit.timeToMinutes(d.einstellungen?.oeffnung ?? "08:00")
        let zu = Zeit.timeToMinutes(d.einstellungen?.schluss ?? "21:00")
        let luecken = d.plaetze.compactMap { p in
            Platzplan.freeGaps(
                day: d.heute, courtId: p.id, openingMinutes: auf, closingMinutes: zu,
                slotMinutes: d.einstellungen?.rasterMinuten ?? 30, durationMinutes: d.dauer,
                occupied: d.belegung, leadDays: d.einstellungen?.vorlaufTage, now: jetzt
            ).first
        }
        let erste = luecken.min { $0.from == $1.from ? $0.until > $1.until : $0.from < $1.from }
        return erste.map { Platzwunsch(tag: d.heute, platzId: $0.courtId, minute: $0.from) }
    }

    /// 90 Minuten nach dem Spiel hat die Getränkekarte Vorrang.
    static func nachSpiel(_ termine: [MeineBuchung], jetzt: Date) -> Bool {
        guard !termine.contains(where: { fortschritt($0, jetzt: jetzt) != nil }) else { return false }
        return termine.contains { t in
            guard let ende = Zeit.datum(t.ende) else { return false }
            let seit = jetzt.timeIntervalSince(ende)
            return seit >= 0 && seit < 90 * 60
        }
    }

    /// Hinter dem Fehler, wenn noch der fruehere Stand dasteht: "Du siehst den Stand von heute, 14:05 Uhr."
    static func standText(seit: Date, jetzt: Date) -> String {
        let uhr = "\(Zeit.minutesToTime(Zeit.localMinutes(seit))) Uhr"
        return switch Zeit.tageZwischen(seit, jetzt) {
        case 0: "Du siehst den Stand von heute, \(uhr)."
        case 1: "Du siehst den Stand von gestern, \(uhr)."
        default: "Du siehst den Stand vom \(Zeit.tagMonat(seit)), \(uhr)."
        }
    }

    /// Hoechstens drei offene Spiele.
    static func offeneSpiele(_ liste: [OffenesSpiel]) -> [OffenesSpiel] {
        Array(liste.prefix(3))
    }

    /// "Morgen, 10:00" - der Tag aus dayTag, lesbar geschrieben.
    static func offenesSpielWann(_ o: OffenesSpiel, jetzt: Date) -> String {
        let tag = Startseite.dayTag(beginn: o.beginn, now: jetzt)
        return "\(tag.prefix(1))\(tag.dropFirst().lowercased()), \(Zeit.minutesToTime(Zeit.minutesOf(o.beginn)))"
    }

    /// "Platz 4 · Martin Keller"; beim eigenen Spiel "Platz 4 · dein Spiel".
    static func offenesSpielZeile(_ o: OffenesSpiel, eigenes: Bool = false) -> String {
        let name = (o.bucherName ?? "").trimmingCharacters(in: .whitespaces)
        return "\(o.platzName ?? "") · \(eigenes ? "dein Spiel" : name.isEmpty ? "Jemand" : name)"
    }

    /// Die Buchungen, die man selbst angelegt hat (fuer "dein Spiel").
    static func eigeneBuchungen(_ termine: [MeineBuchung]) -> Set<String> {
        Set(termine.filter { $0.binBucher == true }.map(\.belegungId))
    }

    /// Der Streifen zur naechsten Veranstaltung: "Samstag, 21. November" und der Titel.
    static func eventStreifen(_ e: MitgliedEvent) -> (datum: String, titel: String) {
        (Zeit.datum(e.beginn).map(Zeit.heuteLang) ?? "", e.titel ?? "")
    }

    /// Zahl wie in einem JavaScript-Template, aber mit deutschem Komma: 3 -> "3", 2.5 -> "2,5".
    static func jsZahl(_ d: Double) -> String {
        d == d.rounded() && abs(d) < 1e15 ? String(Int(d)) : "\(d)".replacingOccurrences(of: ".", with: ",")
    }

    // MARK: - Nachrichten und Glocke

    /// Fuer den Screenreader: "Neu: Titel. Text. vor 5 Min."
    static func nachrichtLabel(_ n: Benachrichtigung, neu: Bool, jetzt: Date) -> String {
        "\(neu ? "Neu: " : "")\(n.anzeigeTitel). \(n.text ?? ""). \(Startseite.relativeTimeLabel(n.angelegtAm, now: jetzt))"
    }

    /// Die Zahl an der Glocke: ab zehn "9+".
    static func glockenZahl(_ ungelesen: Int) -> String {
        ungelesen > 9 ? "9+" : String(ungelesen)
    }

    static func glockenLabel(_ ungelesen: Int) -> String {
        ungelesen > 0 ? "Benachrichtigungen, \(ungelesen) ungelesen" : "Benachrichtigungen"
    }

    /// Wie weit ein laufender Termin ist, 0 bis 1; nil, wenn er nicht gerade laeuft.
    static func fortschritt(_ t: some Zeitraum, jetzt: Date) -> Double? {
        guard let beginn = Zeit.datum(t.beginn), let ende = Zeit.datum(t.ende),
              ende > beginn, beginn <= jetzt, jetzt < ende else { return nil }
        return jetzt.timeIntervalSince(beginn) / ende.timeIntervalSince(beginn)
    }

    /// Die Datumskachel der Terminkarte: ("NOV", "18") in Berliner Zeit.
    static func datumKachel(beginn: String) -> (monat: String, tag: String) {
        guard let d = Zeit.datum(beginn) else { return ("", "") }
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        let de = Locale(identifier: "de_DE")
        let monat = d.formatted(Date.FormatStyle(locale: de, timeZone: berlin).month(.abbreviated))
            .replacingOccurrences(of: ".", with: "").uppercased()
        let tag = d.formatted(Date.FormatStyle(locale: de, timeZone: berlin).day(.twoDigits))
        return (monat, tag)
    }

    /// Zweite Zeile der Terminkarte: "Platz 3 · Einzel"; ohne Art nur der Platz.
    static func terminArt(_ t: MeineBuchung) -> String {
        [t.platzName, t.artName ?? t.titel]
            .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /**
     * Mit wem man spielt, ohne einen selbst (wie mitspielerNamen im Web, lib/termin.ts).
     *
     * meine_buchungen nennt in `spieler` alle Mitspieler, auch einen selbst; wer
     * gebucht hat, steht nur in `bucher_name`. Ohne eigenen Namen laesst sich der
     * eigene Eintrag nicht finden, dann bleibt nur der Bucher.
     */
    static func mitNamen(_ t: MeineBuchung, ich: MeinName?) -> [String] {
        var spieler = (t.spieler ?? []).compactMap { Platzplan.nichtLeer($0) }
        if t.binBucher == true { return spieler }
        let bucher = Platzplan.nichtLeer(t.bucherName).map { [$0] } ?? []
        guard let ich else { return bucher }
        // Nur einmal entfernen: im Doppel kann noch jemand genauso heissen.
        if let selbst = spieler.firstIndex(of: ich.ganz) { spieler.remove(at: selbst) }
        return bucher + spieler
    }

    /// Initialen aus einem ganzen Namen: "Jonas Weber" -> "JW", "Cher" -> "C".
    static func initialen(name: String) -> String {
        let teile = name.split(separator: " ").filter { !$0.isEmpty }
        let erste = teile.first.map { String($0.prefix(1)) } ?? ""
        let letzte = teile.count > 1 ? String(teile.last!.prefix(1)) : ""
        return (erste + letzte).uppercased()
    }

    /// Uhrzeit links in der Zeile eines offenen Spiels: "18:30"
    static func uhrzeit(_ t: some Zeitraum) -> String {
        Zeit.minutesToTime(Zeit.minutesOf(t.beginn))
    }

    /// Klein unter der Uhrzeit: "heute", "morgen" oder der Wochentag ("Do").
    static func offenesSpielTag(_ o: OffenesSpiel, jetzt: Date) -> String {
        let tag = Startseite.dayTag(beginn: o.beginn, now: jetzt)
        return tag == "HEUTE" || tag == "MORGEN" ? tag.lowercased() : "\(tag.prefix(1))\(tag.dropFirst().lowercased())"
    }

    /// Titel eines offenen Spiels: "Doppel · 1 gesucht"; ohne Zahl nur die Art.
    static func offenesSpielTitel(_ o: OffenesSpiel) -> String {
        let art = o.artName ?? "Spiel"
        guard let frei = o.frei, frei > 0 else { return art }
        return "\(art) · \(frei) gesucht"
    }

    /// Initialen fuer den Avatar: "MM"
    static func initialen(_ name: MeinName?) -> String {
        guard let name else { return "" }
        return (String(name.vorname.prefix(1)) + String(name.nachname.prefix(1))).uppercased()
    }
}
