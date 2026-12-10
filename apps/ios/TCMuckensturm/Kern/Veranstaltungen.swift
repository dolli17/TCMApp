/**
 * Veranstaltungen fuer Mitglieder
 *
 * Portierung aus packages/core/src/veranstaltungen-mitglieder.ts und
 * veranstaltungen.ts, wie kern/Veranstaltungen.kt der Android-App: die naechsten zwei fuer "Demnächst im Verein", die
 * Liste nach Monat, die Texte der Karte (Datumskachel, Zeit und Ort, fette
 * Zeile, eigener Stand) und das Detail (Eckdaten, Belegung, Knoepfe,
 * Hinweise). Ob eine Anmeldung klappt, entscheiden die RPCs; hier steht nur,
 * was die Oberflaeche anbietet und wie sie es sagt. Gepruefte Faelle:
 * packages/core/golden/event*.json (KernGoldenTests).
 */

import Foundation

/// Eine Zeile aus veranstaltungen_fuer_mich(). Optional ist, was nicht offensichtlich Pflicht ist (app-api.md).
struct MitgliedEvent: Decodable, Equatable, Identifiable, Sendable {
    let id: String
    /// Enum veranstaltungsart: fest, termin, arbeitseinsatz
    var art: String?
    /// Enum veranstaltungsstand: entwurf, veroeffentlicht, abgesagt
    var stand: String?
    var titel: String?
    var beschreibung: String?
    var ort: String?
    let beginn: String
    var ende: String?
    var mitAnmeldung: Bool?
    var anmeldeschluss: String?
    var plaetze: Int?
    var begleitpersonenErlaubt: Bool?
    var gebuehrCent: Int?
    var stunden: Double?
    var personen: Int?
    var warteliste: Int?
    /// Enum anmeldestand: angemeldet, wartend, abgemeldet
    var meinStand: String?
    var meineBegleitpersonen: Int?
    var meineBemerkung: String?
    var meineStunden: Double?
    /// Die Gebuehr der eigenen Anmeldung; die Forderung entsteht erst nach dem Anmeldeschluss.
    var meineGebuehrCent: Int?
    var meineForderungId: String?
    /// Enum forderungsstand der eigenen Forderung, solange es eine gibt
    var meineForderungStand: String?

    enum CodingKeys: String, CodingKey {
        case id, art, stand, titel, beschreibung, ort, beginn, ende, anmeldeschluss, plaetze, stunden, personen, warteliste
        case mitAnmeldung = "mit_anmeldung"
        case begleitpersonenErlaubt = "begleitpersonen_erlaubt"
        case gebuehrCent = "gebuehr_cent"
        case meinStand = "mein_stand"
        case meineBegleitpersonen = "meine_begleitpersonen"
        case meineBemerkung = "meine_bemerkung"
        case meineStunden = "meine_stunden"
        case meineGebuehrCent = "meine_gebuehr_cent"
        case meineForderungId = "meine_forderung_id"
        case meineForderungStand = "meine_forderung_stand"
    }

    init(id: String, beginn: String) {
        self.id = id
        self.beginn = beginn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        beginn = try c.decode(String.self, forKey: .beginn)
        art = try? c.decodeIfPresent(String.self, forKey: .art)
        stand = try? c.decodeIfPresent(String.self, forKey: .stand)
        titel = try? c.decodeIfPresent(String.self, forKey: .titel)
        beschreibung = try? c.decodeIfPresent(String.self, forKey: .beschreibung)
        ort = try? c.decodeIfPresent(String.self, forKey: .ort)
        ende = try? c.decodeIfPresent(String.self, forKey: .ende)
        mitAnmeldung = try? c.decodeIfPresent(Bool.self, forKey: .mitAnmeldung)
        anmeldeschluss = try? c.decodeIfPresent(String.self, forKey: .anmeldeschluss)
        plaetze = try? c.decodeIfPresent(Int.self, forKey: .plaetze)
        begleitpersonenErlaubt = try? c.decodeIfPresent(Bool.self, forKey: .begleitpersonenErlaubt)
        gebuehrCent = try? c.decodeIfPresent(Int.self, forKey: .gebuehrCent)
        // numeric kommt als Zahl, manche Wege liefern Text
        stunden = ((try? c.decodeIfPresent(Zahl.self, forKey: .stunden)) ?? nil)?.wert
        personen = try? c.decodeIfPresent(Int.self, forKey: .personen)
        warteliste = try? c.decodeIfPresent(Int.self, forKey: .warteliste)
        meinStand = try? c.decodeIfPresent(String.self, forKey: .meinStand)
        meineBegleitpersonen = try? c.decodeIfPresent(Int.self, forKey: .meineBegleitpersonen)
        meineBemerkung = try? c.decodeIfPresent(String.self, forKey: .meineBemerkung)
        meineStunden = ((try? c.decodeIfPresent(Zahl.self, forKey: .meineStunden)) ?? nil)?.wert
        meineGebuehrCent = try? c.decodeIfPresent(Int.self, forKey: .meineGebuehrCent)
        meineForderungId = try? c.decodeIfPresent(String.self, forKey: .meineForderungId)
        meineForderungStand = try? c.decodeIfPresent(String.self, forKey: .meineForderungStand)
    }
}

/// Eine Zahl, die als JSON-Zahl oder als Text kommt (Postgres numeric).
struct Zahl: Decodable, Equatable, Sendable {
    let wert: Double

    init(_ wert: Double) { self.wert = wert }

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) {
            wert = d
        } else if let d = Double(try c.decode(String.self)) {
            wert = d
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Keine Zahl")
        }
    }
}

enum EventTon: String, Sendable {
    case gelb, gruen, blau, grau, rot
}

struct MeineMarke: Equatable, Sendable {
    let text: String
    let ton: EventTon
}

enum Veranstaltungen {
    /// EVENT_KIND_LABEL, Reihenfolge wie im Enum veranstaltungsart
    static let artLabel = ["fest": "Fest", "termin": "Termin", "arbeitseinsatz": "Arbeitseinsatz"]
    static let artTon: [String: EventTon] = ["fest": .gelb, "termin": .blau, "arbeitseinsatz": .grau]

    /// FORDERUNGSSTAND (forderungen.ts): Stand einer Forderung in Worten
    static let forderungsstand = [
        "offen": "Offen", "angekuendigt": "Angekündigt", "im_einzug": "Im Einzug", "bezahlt": "Bezahlt",
        "erlassen": "Erlassen", "storniert": "Storniert", "ruecklaeufer": "Rückläufer", "zur_klaerung": "Zur Klärung",
    ]

    /// Vorbei ist eine Veranstaltung mit ihrem Ende, ohne Ende mit dem Beginn.
    static func eventVorbei(_ e: MitgliedEvent, now: Date) -> Bool {
        guard let ende = Zeit.datum(e.ende ?? e.beginn) else { return false }
        return ende < now
    }

    /// Ab wann die Anmeldung feststeht: Anmeldeschluss, sonst Beginn.
    static func eventSchluss(_ e: MitgliedEvent) -> String {
        e.anmeldeschluss ?? e.beginn
    }

    static func eventSchlussVorbei(_ e: MitgliedEvent, now: Date) -> Bool {
        guard let schluss = Zeit.datum(eventSchluss(e)) else { return false }
        return schluss <= now
    }

    static func eventBegonnen(_ e: MitgliedEvent, now: Date) -> Bool {
        guard let beginn = Zeit.datum(e.beginn) else { return false }
        return beginn <= now
    }

    static func eventIchDabei(_ e: MitgliedEvent) -> Bool {
        e.meinStand == "angemeldet" || e.meinStand == "wartend"
    }

    static func eventAnmeldbar(_ e: MitgliedEvent, now: Date) -> Bool {
        e.stand == "veroeffentlicht" && e.mitAnmeldung == true && !eventSchlussVorbei(e, now: now) && !eventIchDabei(e)
    }

    /// Die naechsten n veroeffentlichten Veranstaltungen fuer die Startseite.
    static func eventDemnaechst(_ liste: [MitgliedEvent], now: Date, n: Int = 2) -> [MitgliedEvent] {
        let zeit = { (e: MitgliedEvent) in Zeit.datum(e.beginn) ?? .distantFuture }
        return Array(
            liste.filter { $0.stand == "veroeffentlicht" && !eventVorbei($0, now: now) }
                .enumerated()
                .sorted { zeit($0.element) != zeit($1.element) ? zeit($0.element) < zeit($1.element) : $0.offset < $1.offset }
                .map(\.element)
                .prefix(n)
        )
    }

    /// "19:00" -> "19", "23:30" bleibt (Intl mit zweistelliger Stunde, also "09").
    static func uhr(_ d: Date) -> String {
        let k = Zeit.berlin.dateComponents([.hour, .minute], from: d)
        let h = String(format: "%02d", k.hour ?? 0)
        return (k.minute ?? 0) == 0 ? h : "\(h):\(String(format: "%02d", k.minute ?? 0))"
    }

    static func uhrSpanne(beginn startsAt: String, ende endsAt: String?) -> String {
        guard let a = Zeit.datum(startsAt) else { return "" }
        guard let endsAt, let b = Zeit.datum(endsAt) else { return "\(uhr(a)) Uhr" }
        if Zeit.berlinDay(a) != Zeit.berlinDay(b) { return "ab \(uhr(a)) Uhr" }
        return "\(uhr(a))–\(uhr(b)) Uhr"
    }

    /// "Fr 19 Uhr · Clubhaus", "Sa 09–13 Uhr · Anlage"
    static func eventKartenZeit(_ e: MitgliedEvent) -> String {
        guard let a = Zeit.datum(e.beginn) else { return "" }
        let zeit = "\(Zeit.kurzerWochentag(a)) \(uhrSpanne(beginn: e.beginn, ende: e.ende))"
        if let ort = e.ort, !ort.isEmpty { return "\(zeit) · \(ort)" }
        return zeit
    }

    /// Datumskachel: Tag zweistellig und Monat kurz ("06", "Nov")
    static func eventDatumKachel(_ startsAt: String) -> (tag: String, monat: String) {
        guard let d = Zeit.datum(startsAt) else { return ("", "") }
        let k = Zeit.berlin.dateComponents([.month, .day], from: d)
        return (String(format: "%02d", k.day ?? 0), Zeit.monateKurz[(k.month ?? 1) - 1])
    }

    /// Stunden deutsch: 3 -> "3", 2.5 -> "2,5".
    static func stundenText(_ h: Double) -> String {
        let gerundet = (h * 100).rounded() / 100
        if gerundet == gerundet.rounded() { return String(Int(gerundet)) }
        return "\(gerundet)".replacingOccurrences(of: ".", with: ",")
    }

    /// Freie Plaetze, ohne Grenze nil.
    static func eventFrei(_ e: MitgliedEvent) -> Int? {
        guard let max = e.plaetze else { return nil }
        return Swift.max(0, max - (e.personen ?? 0))
    }

    private static func plaetzeFreiText(_ frei: Int) -> String {
        if frei == 0 { return "ausgebucht · Warteliste" }
        return "noch \(frei) \(frei == 1 ? "Platz" : "Plätze") frei"
    }

    /// Die fette Zeile der Karte ("18,00 € p. P. · noch 18 Plätze frei", "Ohne Anmeldung" ...).
    static func eventKartenZeile(_ e: MitgliedEvent, now: Date) -> String {
        if e.stand == "abgesagt" { return "Abgesagt" }
        let vorbei = eventVorbei(e, now: now)
        let personen = e.personen ?? 0

        if e.art == "arbeitseinsatz", let h = e.stunden, h != 0 {
            let stunden = "\(stundenText(h)) Std. Arbeitsdienst"
            if e.mitAnmeldung != true { return stunden }
            let belegt = e.plaetze.map { "\(personen) von \($0) Plätzen" } ?? "\(personen) angemeldet"
            return "\(stunden) · \(belegt)"
        }

        if e.mitAnmeldung != true { return "Ohne Anmeldung" }
        var teile: [String] = []
        if let fee = e.gebuehrCent, fee != 0 { teile.append("\(Geld.formatCents(fee)) p. P.") }
        if vorbei {
            teile.append(personen == 1 ? "1 Person war dabei" : "\(personen) Personen waren dabei")
        } else if eventSchlussVorbei(e, now: now) {
            teile.append("Anmeldung geschlossen")
        } else if let frei = eventFrei(e) {
            teile.append(plaetzeFreiText(frei))
        } else if let schluss = e.anmeldeschluss, let d = Zeit.datum(schluss) {
            teile.append("Anmeldung bis \(Zeit.tagMonat(d))")
        } else {
            teile.append("Anmeldung offen")
        }
        return teile.joined(separator: " · ")
    }

    /// Der eigene Stand als Marke; mit aufforderung (Startseite) auch "Anmelden".
    static func eventMeineMarke(_ e: MitgliedEvent, now: Date, aufforderung: Bool = false) -> MeineMarke? {
        if e.stand == "abgesagt" { return nil }
        if e.meinStand == "angemeldet" {
            let b = e.meineBegleitpersonen ?? 0
            return MeineMarke(text: b > 0 ? "Angemeldet · \(1 + b)" : "Angemeldet", ton: .gruen)
        }
        if e.meinStand == "wartend" { return MeineMarke(text: "Warteliste", ton: .gelb) }
        if aufforderung && eventAnmeldbar(e, now: now) { return MeineMarke(text: "Anmelden", ton: .gelb) }
        return nil
    }

    // MARK: - Liste

    struct Monat: Equatable, Sendable {
        /// "2026-11"
        let schluessel: String
        /// "November 2026"
        let titel: String
        var events: [MitgliedEvent]
    }

    /**
     * Kommende (bzw. mit vergangen: vergangene) Veranstaltungen nach Monat.
     * Kommendes der Reihe nach, Vergangenes neueste zuerst. Gleiche Zeiten
     * bleiben in der Reihenfolge der Liste (Array.sort in JavaScript ist stabil).
     */
    static func eventMonatsGruppen(_ liste: [MitgliedEvent], now: Date, vergangen: Bool = false) -> [Monat] {
        let zeit = { (e: MitgliedEvent) in Zeit.datum(e.beginn) ?? .distantFuture }
        let auswahl = liste
            .filter { $0.stand != "entwurf" && eventVorbei($0, now: now) == vergangen }
            .enumerated()
            .sorted {
                let a = zeit($0.element), b = zeit($1.element)
                if a == b { return $0.offset < $1.offset }
                return vergangen ? a > b : a < b
            }
            .map(\.element)
        var gruppen: [Monat] = []
        for e in auswahl {
            guard let d = Zeit.datum(e.beginn) else { continue }
            let schluessel = String(Zeit.berlinDay(d).prefix(7))
            if gruppen.last?.schluessel == schluessel {
                gruppen[gruppen.count - 1].events.append(e)
            } else {
                gruppen.append(Monat(schluessel: schluessel, titel: "\(Zeit.monatLang(d)) \(Zeit.jahr(d))", events: [e]))
            }
        }
        return gruppen
    }

    // MARK: - Detail

    /// "06.11."
    static func eventTagKurz(_ iso: String) -> String {
        guard let d = Zeit.datum(iso) else { return "" }
        return Zeit.tagMonat(d)
    }

    /// "Freitag, 6. November · 19–23:30 Uhr"
    static func eventLangeZeit(beginn startsAt: String, ende endsAt: String?) -> String {
        guard let a = Zeit.datum(startsAt) else { return "" }
        return "\(Zeit.heuteLang(a)) · \(uhrSpanne(beginn: startsAt, ende: endsAt))"
    }

    /// "Fr 06.11.2026"
    private static func tagMitJahr(_ d: Date) -> String {
        let k = Zeit.berlin.dateComponents([.year, .month, .day], from: d)
        return "\(Zeit.kurzerWochentag(d)) \(String(format: "%02d.%02d.%04d", k.day ?? 0, k.month ?? 0, k.year ?? 0))"
    }

    /// "Fr 06.11.2026 · 19–23:30 Uhr", mehrtaegig "Fr 06.11.2026, 19 Uhr – Sa 07.11.2026, 02 Uhr".
    static func eventZeitText(beginn startsAt: String, ende endsAt: String?) -> String {
        guard let a = Zeit.datum(startsAt) else { return "" }
        let tagA = tagMitJahr(a)
        guard let endsAt, let b = Zeit.datum(endsAt) else { return "\(tagA) · \(uhr(a)) Uhr" }
        if Zeit.berlinDay(a) == Zeit.berlinDay(b) { return "\(tagA) · \(uhr(a))–\(uhr(b)) Uhr" }
        return "\(tagA), \(uhr(a)) Uhr – \(tagMitJahr(b)), \(uhr(b)) Uhr"
    }

    /// Die Statusmarke: "Anmeldung offen", "Abgeschlossen", "Abgesagt" ...
    static func eventStatusMarke(_ e: MitgliedEvent, now: Date) -> MeineMarke {
        if e.stand == "entwurf" { return MeineMarke(text: "Entwurf", ton: .grau) }
        if e.stand == "abgesagt" { return MeineMarke(text: "Abgesagt", ton: .rot) }
        if eventVorbei(e, now: now) { return MeineMarke(text: "Abgeschlossen", ton: .gruen) }
        if eventBegonnen(e, now: now) { return MeineMarke(text: "Läuft", ton: .gelb) }
        if e.mitAnmeldung != true { return MeineMarke(text: "Veröffentlicht", ton: .grau) }
        return eventSchlussVorbei(e, now: now)
            ? MeineMarke(text: "Anmeldung geschlossen", ton: .gelb)
            : MeineMarke(text: "Anmeldung offen", ton: .blau)
    }

    /// Begleitpersonen und Bemerkung aendern geht bis zum Anmeldeschluss.
    static func eventAenderbar(_ e: MitgliedEvent, now: Date) -> Bool {
        e.stand == "veroeffentlicht" && eventIchDabei(e) && !eventSchlussVorbei(e, now: now)
    }

    /// Abmelden geht bis zum Beginn - nach dem Anmeldeschluss kostet es trotzdem.
    static func eventAbmeldbar(_ e: MitgliedEvent, now: Date) -> Bool {
        e.stand == "veroeffentlicht" && eventIchDabei(e) && !eventBegonnen(e, now: now)
    }

    /// Was eine Anmeldung kostet: Preis pro Person, Begleitpersonen eingerechnet.
    static func eventGebuehrCents(_ feeCents: Int?, begleitpersonen: Int) -> Int {
        (feeCents ?? 0) * (1 + Swift.max(0, begleitpersonen))
    }

    /// Wuerde diese Gruppe nur noch auf die Warteliste passen?
    static func eventNurWarteliste(_ e: MitgliedEvent, begleitpersonen: Int) -> Bool {
        guard let max = e.plaetze else { return false }
        return (e.personen ?? 0) + 1 + Swift.max(0, begleitpersonen) > max
    }

    /// "62 angemeldet · noch 18 frei", ohne Grenze "62 angemeldet". Nur Zahlen, keine Namen.
    static func eventBelegungText(_ e: MitgliedEvent) -> String {
        var teile = ["\(e.personen ?? 0) angemeldet"]
        if let frei = eventFrei(e) { teile.append(frei > 0 ? "noch \(frei) frei" : "ausgebucht") }
        if let w = e.warteliste, w > 0 { teile.append("\(w) auf der Warteliste") }
        return teile.joined(separator: " · ")
    }

    /// Fuellstand fuer den Balken (0...1), ohne Grenze nil.
    static func eventBelegungAnteil(_ e: MitgliedEvent) -> Double? {
        guard let max = e.plaetze, max != 0 else { return nil }
        return Swift.min(1, Double(e.personen ?? 0) / Double(max))
    }

    /// "Du allein", "Du + 1 Begleitperson", "Du + 2 Begleitpersonen".
    static func eventPersonenText(_ begleitpersonen: Int) -> String {
        if begleitpersonen <= 0 { return "Du allein" }
        return "Du + \(begleitpersonen) \(begleitpersonen == 1 ? "Begleitperson" : "Begleitpersonen")"
    }

    /// Beschriftung des Anmeldeknopfs: "Verbindlich anmelden · 36,00 €", "Auf die Warteliste".
    static func eventAnmeldenKnopf(_ e: MitgliedEvent, begleitpersonen: Int) -> String {
        if eventNurWarteliste(e, begleitpersonen: begleitpersonen) { return "Auf die Warteliste" }
        guard let fee = e.gebuehrCent, fee != 0 else { return "Anmelden" }
        return "Verbindlich anmelden · \(Geld.formatCents(eventGebuehrCents(fee, begleitpersonen: begleitpersonen)))"
    }

    /// "Abmelden (bis 30.10. kostenlos)", nach dem Schluss "Abmelden (Gebühr bleibt)".
    static func eventAbmeldenKnopf(_ e: MitgliedEvent, now: Date) -> String {
        if (e.gebuehrCent ?? 0) == 0 || e.meinStand == "wartend" { return "Abmelden" }
        return eventSchlussVorbei(e, now: now)
            ? "Abmelden (Gebühr bleibt)"
            : "Abmelden (bis \(eventTagKurz(eventSchluss(e))) kostenlos)"
    }

    /**
     * Der Hinweis zur Gebuehr vor dem Anmelden. Die Gebuehr wird nach dem
     * Anmeldeschluss faellig; bis dahin ist Abmelden kostenlos, danach bleibt sie.
     */
    static func eventGebuehrHinweis(_ e: MitgliedEvent) -> String? {
        guard let fee = e.gebuehrCent, fee != 0 else { return nil }
        let begleit = e.begleitpersonenErlaubt == true ? " – auch für jede Begleitperson" : ""
        return "\(Geld.formatCents(fee)) pro Person\(begleit). Die Gebühr wird nach dem Anmeldeschluss am "
            + "\(eventTagKurz(eventSchluss(e))) fällig und per Lastschrift eingezogen. "
            + "Bis dahin kannst du dich kostenlos abmelden, danach bleibt die Gebühr."
    }

    /// Der Stand auf der Warteliste: "Platz 2 von 3 auf der Warteliste. ..."
    static func eventWartelisteText(platz: Int?, laenge: Int) -> String {
        let wo = platz.map { "Platz \($0) von \(Swift.max($0, laenge))" } ?? "Du stehst"
        return "\(wo) auf der Warteliste. Wird ein Platz frei, rückst du bis zum Anmeldeschluss automatisch nach."
    }

    /**
     * Die eigene Gebuehr nach der Anmeldung: vor dem Lauf Betrag und Faelligkeit,
     * danach der Stand der Forderung. Ohne Gebuehr nil.
     */
    static func eventMeineGebuehrText(_ e: MitgliedEvent) -> String? {
        guard let cent = e.meineGebuehrCent, cent != 0 else { return nil }
        let betrag = Geld.formatCents(cent)
        guard let stand = e.meineForderungStand, !stand.isEmpty else {
            return "\(betrag) · wird nach dem Anmeldeschluss am \(eventTagKurz(eventSchluss(e))) fällig"
        }
        return "\(betrag) · \(forderungsstand[stand] ?? stand)"
    }
}
