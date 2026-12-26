/**
 * Was das Segment "Mitglieder" der Verwaltung zeigt, als reine Funktionen (TCM-134)
 *
 * Saetze, Knoepfe und Auswahl der Seiten Mitglieder, Mitglied, Forderung,
 * Beitragsarten und Rechtstexte - ohne SwiftUI, damit sich jeder Satz ohne
 * Simulator pruefen laesst (MitgliederLogikTests). Wortlaut wie im Web und in
 * der Android-App (docs/begriffe.md). Was gerade moeglich ist, sagen die
 * Datenbank und Verwaltung.schluesselStand (Golden File), nicht diese Datei.
 */

import Foundation

enum MitgliederLogik {
    // MARK: - Einstieg

    /// Das Segment "Mitglieder" gibt es nur mit vollen Rechten; der Platzwart sieht Plaetze und Serien.
    static func ansichten(volleRechte: Bool?) -> [VerwaltungAnsicht] {
        volleRechte == true ? [.plaetze, .serien, .mitglieder] : [.plaetze, .serien]
    }

    /// "Pfand zurückzahlen · 50,00 €" oder "Schlüssel zurückfordern"
    static func hinweisText(_ h: PfandHinweis) -> String {
        let text = Verwaltung.pfandHinweisText(art: h.art ?? "", schluessel: h.schluessel ?? false)
        // Wie im Web nur ein Betrag ueber 0 (Pfand vor der App bei Pfand 0: kein "0,00 €").
        guard h.art == "zurueckzahlen", let cent = h.betragCent, cent > 0 else { return text }
        return "\(text) · \(Geld.formatCents(cent))"
    }

    /// "seit 20.12.2026"
    static func seitText(_ tag: String?) -> String? {
        guard let tag, !tag.isEmpty else { return nil }
        return "seit \(KontoLogik.tagDatum(tag))"
    }

    static let abhakenFrage = "Hinweis abhaken?"

    /// "{hinweis}: Bitte erst abhaken, wenn das erledigt ist."
    static func abhakenText(_ hinweis: String) -> String {
        "\(hinweis): Bitte erst abhaken, wenn das erledigt ist."
    }

    /// Den Satz der Rueckfrage fuer einen Hinweis aus pfand_hinweise; nennt wie die
    /// Zeile auch den ausstehenden Schluessel (pfand_erledigen hakt beides ab) und,
    /// wie im Web in der Liste, vorn den Namen: "Kai Elternteil, Pfand zurückzahlen: …".
    static func abhakenText(_ h: PfandHinweis) -> String {
        let hinweis = Verwaltung.pfandHinweisText(art: h.art ?? "", schluessel: h.schluessel ?? false)
        guard let name = h.name, !name.isEmpty else { return abhakenText(hinweis) }
        return abhakenText("\(name), \(hinweis)")
    }

    // MARK: - Mitglied: Kopf

    /// "Nr. 7" unter dem Namen; ohne Nummer nichts.
    /// Die Suche (personen_uebersicht) findet Name und E-Mail, nicht die Nummer.
    static let suchPlatzhalter = "Name oder E-Mail"

    static func nummerText(_ nummer: String?) -> String? {
        guard let nummer, !nummer.isEmpty else { return nil }
        return "Nr. \(nummer)"
    }

    /// Ob die Mitgliedschaft vor heute geendet hat (Berliner Tag).
    static func beendet(_ m: AkteMitgliedschaft?, heute: String) -> Bool {
        guard let ende = m?.ende else { return false }
        return ende < heute
    }

    // MARK: - Schluessel

    /// Fruehere Mitgliedschaften (nach mitgliedschaften[0]) mit offenem Hinweis.
    static func fruehereMitHinweis(_ alle: [AkteMitgliedschaft], heute: String) -> [AkteMitgliedschaft] {
        alle.dropFirst().filter { Verwaltung.schluesselStand($0, heute: heute).hinweis != nil }
    }

    /// "Schlüssel, Mitgliedschaft bis 31.12.2025"
    static func fruehererSchluesselTitel(_ m: AkteMitgliedschaft) -> String {
        guard let ende = m.ende else { return "Schlüssel, frühere Mitgliedschaft" }
        return "Schlüssel, Mitgliedschaft bis \(KontoLogik.tagDatum(ende))"
    }

    enum PfandFall: Equatable {
        /// Es entsteht kein neues Pfand (Verwaltung.schluesselStand: keinNeuesPfand, der Satz dazu); kein Schalter.
        case keinNeues(String)
        /// Der Verein verlangt zurzeit kein Pfand: kein Schalter.
        case keinPfand
        /// Es entsteht eine Forderung, ausser der Schalter sagt "schon vor der App bezahlt".
        case fordern(cent: Int)
    }

    static func pfandFall(pfandCent: Int, keinNeuesPfand: String?) -> PfandFall {
        if let satz = keinNeuesPfand { return .keinNeues(satz) }
        if pfandCent <= 0 { return .keinPfand }
        return .fordern(cent: pfandCent)
    }

    /// Der Satz im Blatt "Schlüssel ausgeben".
    static func pfandSatz(_ fall: PfandFall, ohneForderung: Bool) -> String {
        switch fall {
        case let .keinNeues(satz): satz
        case .keinPfand: "Zurzeit verlangt der Verein kein Pfand."
        case let .fordern(cent):
            ohneForderung ? "Es entsteht keine Forderung." : "Der Verein fordert \(Geld.formatCents(cent)) Schlüsselpfand, fällig heute."
        }
    }

    /// p_ohne_forderung nur, wenn der Schalter gilt und an ist.
    static func ohneForderung(_ fall: PfandFall, schalter: Bool) -> Bool {
        if case .fordern = fall { return schalter }
        return false
    }

    static func aktionText(_ a: Verwaltung.SchluesselAktion) -> String {
        switch a {
        case .ausgeben: "Schlüssel ausgeben"
        case .zuruecknehmen: "Schlüssel zurücknehmen"
        case .abhaken: "Abhaken"
        }
    }

    // MARK: - Beitrag

    /// Die Zuordnung, die heute gilt, sonst nil (wie im Web): eine geplante zeigt
    /// kuenftigeZuordnung mit ihrem Datum, eine abgelaufene vergangenText.
    static func aktuelleZuordnung(_ z: [Beitragszuordnung], heute: String) -> Beitragszuordnung? {
        z.last { ($0.gueltigAb ?? "") <= heute && ($0.gueltigBis.map { $0 >= heute } ?? true) }
    }

    /// Ohne laufende Zuordnung: "Noch keine Beitragsart" oder, wenn es schon eine gab,
    /// "Heute gilt keine Beitragsart" (Web: BeitragsartenKarte).
    static func ohneZuordnungTitel(_ z: [Beitragszuordnung]) -> String {
        z.isEmpty ? "Noch keine Beitragsart" : "Heute gilt keine Beitragsart"
    }

    /// "Bis 31.12.2025: Aktiv" fuer die zuletzt abgelaufene Zuordnung.
    static func vergangenText(_ z: [Beitragszuordnung], heute: String) -> String? {
        guard let letzte = z.last(where: { ($0.gueltigBis ?? "9999") < heute }), let bis = letzte.gueltigBis else { return nil }
        return "Bis \(KontoLogik.tagDatum(bis)): \(letzte.beitragsartName ?? "")"
    }

    /// Eine geplante Zuordnung nach der aktuellen, fuer "Ab 01.01.2027: …".
    static func kuenftigeZuordnung(_ z: [Beitragszuordnung], aktuell: Beitragszuordnung?, heute: String) -> Beitragszuordnung? {
        z.first { ($0.gueltigAb ?? "") > heute && $0.id != aktuell?.id }
    }

    /// "120,00 € im Jahr 2026" bzw. "60,00 € im Jahr 2026 (50 %)"; ohne Preis fuer
    /// das Jahr nil (wie im Web: kein Betrag statt "0,00 €", das hiesse beitragsfrei).
    static func betragText(_ z: Beitragszuordnung) -> String? {
        guard let cent = z.betragCent else { return nil }
        var text = Geld.formatCents(cent)
        if let jahr = z.jahr { text += " im Jahr \(jahr)" }
        if let a = z.anteilProzent, a < 100 { text += " (\(Verwaltung.zahlText(a)) %)" }
        return text
    }

    static func kuenftigText(_ z: Beitragszuordnung) -> String {
        "Ab \(KontoLogik.tagDatum(z.gueltigAb ?? "")): \(z.beitragsartName ?? "")"
    }

    /// Den Knopf "Beitragsgemeinschaft bilden" gibt es ohne Partner und solange die Mitgliedschaft laeuft.
    static func kannGemeinschaftBilden(_ m: AkteMitgliedschaft?, heute: String) -> Bool {
        guard let m else { return false }
        return m.beitragsgemeinschaftId == nil && !beendet(m, heute: heute)
    }

    /// Fuer eine Beitragsgemeinschaft nur aktive Arten fuer Paare.
    static func paarArten(_ arten: [Beitragsart]) -> [Beitragsart] {
        arten.filter { $0.aktiv == true && $0.gemeinschaft == "paar" }
    }

    /// Gibt es nur eine Art, ist sie gewaehlt.
    static func vorgewaehlteArt(_ arten: [Beitragsart]) -> String? {
        arten.count == 1 ? arten.first?.id : nil
    }

    /// Der naechste 01.01. in Europe/Berlin: "01.01.2027"
    static func naechsterJahreswechsel(_ jetzt: Date) -> String {
        "01.01.\(Zeit.jahr(jetzt) + 1)"
    }

    /// Der Satz im Blatt "Beitragsgemeinschaft bilden", je nach Schalter "Schon ab diesem Jahr".
    static func gemeinschaftSatz(korrektur: Bool, jetzt: Date) -> String {
        if korrektur {
            return "Die Beitragsart gilt für beide schon in diesem Jahr. Beide brauchen dafür schon eine Beitragsart. "
                + "Ein offener Beitrag wird neu berechnet. Ist er bezahlt, erlassen oder bei der Bank, bleibt er stehen, "
                + "und du gleichst den Unterschied von Hand aus."
        }
        return "Der Beitrag wechselt für beide zum \(naechsterJahreswechsel(jetzt)). "
            + "Wer noch keine Beitragsart hat, bekommt sie ab dem Beginn der Mitgliedschaft."
    }

    /// Partner fuer die Gemeinschaft: Mitglieder ohne die Person selbst.
    static func partnerAuswahl(_ personen: [VerwaltetePerson], ohne personId: String) -> [VerwaltetePerson] {
        personen.filter { $0.id != personId }
    }

    static let aufloesenText = "Ab dem nächsten 01.01. zahlen beide wieder einzeln. Beide bekommen eine Nachricht."

    // MARK: - Bank & Mandat

    /// MANDATSSTAND (forderungen.ts)
    static func mandatStand(_ stand: String) -> (text: String, ton: Pille.Ton) {
        switch stand {
        case "aktiv": ("Aktiv", .gruen)
        case "gesperrt": ("Gesperrt", .rot)
        case "widerrufen": ("Widerrufen", .grau)
        case "erloschen": ("Erloschen", .grau)
        default: (stand, .grau)
        }
    }

    /// "Erteilt am 19.10.2026 · Papier" bzw. "· online"
    static func mandatZeile(_ m: VerwaltungMandat, bank: VerwaltungBankverbindung?) -> String {
        var teile: [String] = []
        if let b = bank {
            let konto = [b.inhaber, b.ibanEnde.map { "IBAN …\($0)" }].compactMap { $0 }.filter { !$0.isEmpty }
                .joined(separator: ", ")
            if !konto.isEmpty { teile.append(konto) }
        }
        teile.append("erteilt am \(KontoLogik.tagDatum(m.erteiltAm))")
        teile.append(m.online ? "online" : "auf Papier")
        return teile.joined(separator: " · ")
    }

    static let entsperrenText = "Danach zieht der Verein wieder über dieses Mandat ein."

    // MARK: - Forderungen

    static func standText(_ stand: String) -> String {
        Veranstaltungen.forderungsstand[stand] ?? stand
    }

    /// FORDERUNGSSTAND.ton, als Pille.
    static func standTon(_ stand: String) -> Pille.Ton {
        switch stand {
        case "offen": .gold
        case "angekuendigt", "im_einzug": .blau
        case "bezahlt": .gruen
        case "ruecklaeufer", "zur_klaerung": .rot
        default: .grau
        }
    }

    /// Nachladen der Mitgliedsseite: Scheitert ein Teil (Finanzen, Forderungen,
    /// Beitrag), der schon da war, bleibt der alte Teil stehen und der Fehler
    /// kommt als Meldung zurueck, statt den Abschnitt zu ersetzen.
    static func zusammenfuehren(alt: MitgliedStand?, neu: MitgliedStand) -> (stand: MitgliedStand, fehler: String?) {
        // Die Teile gehoeren zur juengsten Mitgliedschaft: Ist es eine andere
        // (inzwischen wieder aufgenommen), bleibt nichts Altes stehen.
        guard let alt, alt.mitgliedschaft?.id == neu.mitgliedschaft?.id else { return (neu, nil) }
        var stand = neu
        var fehler: String?
        func behalte<T>(_ a: Abschnitt<T>, _ n: Abschnitt<T>) -> Abschnitt<T> {
            guard a.wert != nil, let f = n.fehler else { return n }
            fehler = fehler ?? f
            return a
        }
        stand.finanzen = behalte(alt.finanzen, neu.finanzen)
        stand.forderungen = behalte(alt.forderungen, neu.forderungen)
        stand.zuordnungen = behalte(alt.zuordnungen, neu.zuordnungen)
        return (stand, fehler)
    }

    /// Ob nach dem Neuladen noch dieselbe Buchung zuruecknehmbar ist; sonst
    /// (eine neuere Buchung, bezahlt, erlassen) schliesst das Blatt.
    static func gleicheBuchung(_ alt: ForderungAkte, _ neu: ForderungAkte?) -> Bool {
        guard let neu, zuruecknehmenKnopf(neu) != nil else { return false }
        return neu.ruecknehmbareZahlungId == alt.ruecknehmbareZahlungId && neu.zeile.stand == alt.zeile.stand
    }

    /// Der Knopf im Detail, nur bei zahlung_zuruecknehmbar.
    static func zuruecknehmenKnopf(_ a: ForderungAkte) -> String? {
        guard a.zahlungZuruecknehmbar else { return nil }
        return a.zeile.stand == "erlassen" ? "Erlass zurücknehmen" : "Zahlung zurücknehmen"
    }

    /// Der Satz im Blatt; beim Schluesselpfand storniert die Datenbank die Forderung selbst,
    /// wenn der Schluessel schon zurueck ist (Web: ForderungsTabelle).
    static func zuruecknehmenSatz(_ art: String) -> String {
        "Danach ist die Forderung wieder offen." + (art == "schluesselpfand" ? " Ist der Schlüssel schon zurück oder die Mitgliedschaft beendet, wird sie storniert, außer das Pfand war schon ausgezahlt." : "")
    }

    static func zuruecknehmenErfolg(_ stand: String) -> String {
        stand == "erlassen" ? "Erlass zurückgenommen." : "Zahlung zurückgenommen."
    }

    // MARK: Ohne Antwort

    // Es kann trotzdem geklappt haben: was zuerst zu pruefen ist. Der Knopf behaelt seinen Namen.

    private static func ohneAntwort(_ vielleicht: String) -> String {
        "Keine Antwort erhalten. \(vielleicht) Schließe das Blatt, lade neu und sieh zuerst nach."
    }

    static let schluesselOhneAntwort = ohneAntwort("Der Schlüssel ist vielleicht schon ausgegeben.")
    static let gemeinschaftOhneAntwort = ohneAntwort("Die Beitragsgemeinschaft besteht vielleicht schon.")
    static let staffelOhneAntwort = ohneAntwort("Der Anteil ist vielleicht schon gespeichert.")
    static func zuruecknehmenOhneAntwort(_ stand: String) -> String {
        ohneAntwort(stand == "erlassen" ? "Der Erlass ist vielleicht schon zurückgenommen." : "Die Zahlung ist vielleicht schon zurückgenommen.")
    }
    // Hier hilft Schliessen nicht: Der Entwurf waere weg. Nachgesehen wird ohnehin (RechtstexteSeite).
    static let neueFassungOhneAntwort =
        "Keine Antwort erhalten. Die neue Fassung gilt vielleicht schon. Die App sieht nach, bevor sie noch einmal veröffentlicht."
    static let textOhneAntwort =
        "Keine Antwort erhalten. Der Text ist vielleicht schon gespeichert. Ein zweiter Versuch legt ihn nicht doppelt an."
    /// Das Blatt ist zu, die Seite darunter frisch geladen.
    static func aufDerSeite(_ fehler: Meldung) -> String {
        fehler.ohneAntwort ? "Keine Antwort erhalten. Sieh hier nach, ob es trotzdem geklappt hat." : fehler.text
    }

    static let grundGrenze = 500

    /// Der Grund ist Pflicht, hoechstens 500 Zeichen (zahlung_zuruecknehmen).
    static func grundGueltig(_ grund: String) -> Bool {
        let g = grund.trimmingCharacters(in: .whitespacesAndNewlines)
        return !g.isEmpty && zeichen(g) <= grundGrenze
    }

    /// Zeichen, wie PostgreSQL sie zaehlt (char_length: Unicode-Codepunkte).
    /// Eine Flagge ist fuer Swift ein Zeichen, fuer die Datenbank zwei.
    static func zeichen(_ text: String) -> Int { text.unicodeScalars.count }

    /// Kuerzt auf hoechstens `grenze` Codepunkte, ohne ein Zeichen zu zerteilen.
    static func gekuerzt(_ text: String, auf grenze: Int) -> String {
        guard zeichen(text) > grenze else { return text }
        var ergebnis = ""
        var anzahl = 0
        for z in text {
            let n = z.unicodeScalars.count
            if anzahl + n > grenze { break }
            ergebnis.append(z)
            anzahl += n
        }
        return ergebnis
    }

    struct VerlaufZeile: Equatable {
        enum Ton: Equatable { case gruen, rot, grau }
        let titel: String
        let text: String
        let ton: Ton
    }

    private static let lastschriftstand: [String: (String, VerlaufZeile.Ton)] = [
        "geplant": ("Angekündigt", .grau), "eingereicht": ("Eingereicht", .grau), "eingezogen": ("Eingezogen", .gruen),
        "zurueckgegeben": ("Zurückgegeben", .rot), "verworfen": ("Entfallen", .grau),
    ]
    private static let zahlungsweg = ["lastschrift": "Lastschrift", "ueberweisung": "Überweisung", "bar": "Bar", "erlass": "Erlass"]
    private static let rueckgabefolge = [
        "erneut": "Erneut einziehen", "bezahlt": "Anders bezahlt", "storniert": "Storniert", "melden": "Zur Klärung",
    ]

    /// Ein Eintrag aus forderung_akte als Zeile im Verlauf (verlaufZeile in ForderungsTabelle.tsx).
    static func verlaufZeile(_ v: ForderungVerlaufEintrag) -> VerlaufZeile {
        let tag = { (w: String) in KontoLogik.tagDatum(w) }
        let wann = tag(v.datum ?? v.zeit)
        func verbunden(_ teile: [String?]) -> String { teile.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }
        switch v.art {
        case "angelegt":
            return VerlaufZeile(titel: "Angelegt", text: tag(v.zeit), ton: .gruen)
        case "lastschrift":
            let l = lastschriftstand[v.stand ?? ""] ?? (v.stand ?? "", .grau)
            return VerlaufZeile(
                titel: "Lastschrift · \(l.0)",
                text: verbunden([v.einzugstag.map { "Abbuchung \(tag($0))" }, v.gilt == false ? "nicht mehr dabei" : nil]),
                ton: l.1
            )
        case "zahlung":
            let weg = zahlungsweg[v.weg ?? ""] ?? (v.weg ?? "")
            let zurueck = (v.betragCent ?? 0) < 0
            if v.weg == "erlass" {
                return VerlaufZeile(titel: zurueck ? "Erlass zurückgenommen" : "Erlassen", text: verbunden([wann, v.notiz]), ton: .grau)
            }
            return VerlaufZeile(
                titel: zurueck ? "Zahlung zurückgenommen" : "Bezahlt",
                text: verbunden(["\(weg), \(wann)", v.notiz, v.gebuchtVon.map { "von \($0)" }]),
                ton: zurueck ? .rot : .gruen
            )
        case "rueckgabe":
            return VerlaufZeile(
                titel: "Zurückgegeben",
                text: verbunden([
                    wann, v.grund,
                    v.folge.map { "Folge: \(rueckgabefolge[$0] ?? $0)" },
                    v.aufloesung.map { "geklärt: \(rueckgabefolge[$0] ?? $0)" },
                    (v.bankgebuehrCent ?? 0) != 0 ? "Bankgebühr \(Geld.formatCents(v.bankgebuehrCent ?? 0))" : nil,
                ]),
                ton: .rot
            )
        case "storniert":
            return VerlaufZeile(titel: "Storniert", text: verbunden([tag(v.zeit), v.grund]), ton: .grau)
        default:
            return VerlaufZeile(titel: v.art, text: tag(v.zeit), ton: .grau)
        }
    }

    // MARK: - Beitragsarten und Anteil im Eintrittsjahr

    /// "120,00 € im Jahr"; ohne Preis "—" wie in der Web-Pflege der Beitragsarten.
    static func preisText(_ cent: Int?) -> String {
        guard let cent else { return "—" }
        return "\(Geld.formatCents(cent)) im Jahr"
    }

    /// Eine Zeile, wie sie im Blatt getippt wird: Monate gewaehlt, der Anteil als Text.
    struct StaffelEingabe: Equatable, Identifiable {
        let id: UUID
        var monatVon: Int
        var monatBis: Int
        var anteil: String

        init(id: UUID = UUID(), monatVon: Int, monatBis: Int, anteil: String) {
            self.id = id
            self.monatVon = monatVon
            self.monatBis = monatBis
            self.anteil = anteil
        }
    }

    static func eingabe(_ staffel: [Verwaltung.StaffelZeile]) -> [StaffelEingabe] {
        staffel.map { StaffelEingabe(monatVon: $0.monatVon, monatBis: $0.monatBis, anteil: Verwaltung.zahlText($0.anteilProzent)) }
    }

    /// "50" oder "12,5" -> Zahl; Leeres oder kein Zahl wird NaN, das staffelFehler ablehnt.
    static func staffel(_ eingabe: [StaffelEingabe]) -> [Verwaltung.StaffelZeile] {
        eingabe.map { e in
            let t = e.anteil.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            return Verwaltung.StaffelZeile(monatVon: e.monatVon, monatBis: e.monatBis, anteilProzent: Double(t) ?? .nan)
        }
    }

    /// Erste freie Monatsfolge. Ohne Staffel bleibt das zweite Halbjahr der Vorschlag.
    static func neueZeile(_ eingabe: [StaffelEingabe]) -> StaffelEingabe? {
        let frei = (1...12).filter { monat in
            !eingabe.contains { $0.monatVon <= monat && monat <= $0.monatBis }
        }
        guard let von = eingabe.isEmpty ? 7 : frei.first else { return nil }
        let bis = (von...12).prefix(while: frei.contains).last ?? von
        return StaffelEingabe(monatVon: von, monatBis: bis, anteil: "50")
    }

    static let staffelSatz = "Wer im Laufe des Jahres eintritt, zahlt im ersten Jahr nur diesen Anteil, gerundet auf volle Euro. "
        + "Monate ohne Zeile zahlen den vollen Beitrag."

    // MARK: - Rechtstexte

    /// "Fassung 2 · gültig ab 01.10.2026"
    static func fassungText(_ r: RechtstextZeile) -> String {
        var t = "Fassung \(r.fassung)"
        if let ab = r.gueltigAb, !ab.isEmpty { t += " · gültig ab \(KontoLogik.tagDatum(ab))" }
        return t
    }

    static let neueFassungSatz = "Der neue Text gilt sofort. Zustimmen muss ihm, wer das Onboarding noch vor sich hat. "
        + "Wer es abgeschlossen hat, wird nicht neu gefragt."
    /// Die Rueckfrage vor dem Veroeffentlichen nennt die Folge (Web: RechtstextePflege).
    static func neueFassungFrage(aktiveFassung: Int?) -> String {
        aktiveFassung.map { "Sie ersetzt sofort Fassung \($0)." } ?? "Sie ist danach sofort öffentlich lesbar."
    }

    /// Gleich wie in PostgreSQL: Zeichen fuer Zeichen (Unicode-Skalare), nicht
    /// kanonisch gleich wie Swifts `==` (U+FA19 und U+795E sind dort gleich).
    static func genauGleich(_ a: String, _ b: String) -> Bool {
        a.unicodeScalars.elementsEqual(b.unicodeScalars)
    }

    /// Ob im Blatt noch genau der gesendete Entwurf steht (Titel getrimmt).
    static func gleicherEntwurf(
        gesendet: (titel: String, text: String, giltFuer: String), jetzt: (titel: String, text: String, giltFuer: String)
    ) -> Bool {
        let t = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        return genauGleich(t(gesendet.titel), t(jetzt.titel)) && genauGleich(gesendet.text, jetzt.text)
            && gesendet.giltFuer == jetzt.giltFuer
    }

    /// Nach einem Fehler beim Speichern: Gilt jetzt genau der Entwurf (die Antwort
    /// ging verloren, die Datenbank hat gespeichert)? Nur dann schliesst das Blatt;
    /// sonst bleibt es mit Fehler und Entwurf offen. Verglichen wird die geltende
    /// Fassung nach `vorher` mit genau diesem Titel (den trimmt die Datenbank) und
    /// Text (den speichert sie wie gesendet). `id`: "Text bearbeiten" behaelt die
    /// Zeile und vergibt ihr die naechste Nummer - nur sie zaehlt. Eine neue
    /// Fassung muss auch im Kreis passen. Eine schon wieder abgeloeste eigene
    /// Fassung ist nicht sicher von einer fremden zu unterscheiden: Das Blatt
    /// bleibt offen; ein zweiter Versuch fragt nach ("ersetzt sofort Fassung N")
    /// bzw. lehnt die Datenbank ab (p_fassung).
    static func entwurfGilt(
        _ aktiv: RechtstextZeile?, vorher: Int?, id: String?, titel: String, text: String, giltFuer: String
    ) -> Bool {
        guard let a = aktiv, a.fassung > (vorher ?? 0) else { return false }
        let t = titel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard genauGleich(a.titel, t), genauGleich(a.textMd ?? "", text) else { return false }
        if let id { return a.id == id }
        return a.giltFuer == giltFuer
    }

    /// rechtstext_aendern vergibt die naechste Fassungsnummer (Web: RechtstextePflege).
    static let textBearbeitenSatz = "Der geänderte Text bekommt die nächste Fassungsnummer und gilt ab heute."
    static let textHilfe = "Überschriften mit ##, Aufzählungen mit -, fett mit **Sternchen**."
    static let titelGrenze = 200

    static func titelFehler(_ titel: String) -> String? {
        let t = titel.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return "Bitte gib einen Titel an." }
        if zeichen(t) > titelGrenze { return "Der Titel darf höchstens \(titelGrenze) Zeichen lang sein." }
        return nil
    }

    // MARK: - Markdown der Rechtstexte

    enum TextBlock: Equatable {
        case ueberschrift(String, ebene: Int)
        case liste([String])
        case absatz([String])
    }

    /**
     * Ein schmaler Markdown-Leser wie MarkdownText im Web (MarkdownText.tsx):
     * Zeile fuer Zeile. Eine Ueberschrift (#, ##, ###) gilt nur fuer ihre
     * Zeile, eine Aufzaehlung (- ) beginnt auch direkt unter einem Satz,
     * Leerzeilen trennen Absaetze. `ohneTitel`: Die erste Ueberschrift mit #
     * wiederholt den Titel des Blatts und entfaellt. Fett (**…**) zeigt die
     * Ansicht beim Setzen der Zeilen.
     */
    static func bloecke(_ md: String, ohneTitel: Bool = false) -> [TextBlock] {
        var liste: [TextBlock] = []
        var leer = true
        var anfang = true
        for roh in md.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let zeile = roh.trimmingCharacters(in: .whitespaces)
            let ueberschrift = zeile.range(of: #"^#{1,6}\s+"#, options: .regularExpression)
            let punkt = zeile.range(of: #"^[-*]\s+"#, options: .regularExpression)
            let folgt = !leer
            leer = zeile.isEmpty
            if leer { continue }
            let ebene = ueberschrift.map { zeile[$0].filter { $0 == "#" }.count }
            let titel = anfang && ebene == 1
            anfang = false
            if let ueberschrift, let ebene {
                if !titel || !ohneTitel { liste.append(.ueberschrift(String(zeile[ueberschrift.upperBound...]), ebene: ebene)) }
            } else if let punkt {
                let text = String(zeile[punkt.upperBound...])
                if folgt, case let .liste(z)? = liste.last { liste[liste.count - 1] = .liste(z + [text]) } else { liste.append(.liste([text])) }
            } else if folgt, case let .absatz(z)? = liste.last {
                liste[liste.count - 1] = .absatz(z + [zeile])
            } else {
                liste.append(.absatz([zeile]))
            }
        }
        return liste
    }

    /// "Text mit **fett**" -> Teile (Text, fett?); wie im Web nur `**…**` ohne Sternchen darin.
    static func inline(_ text: String) -> [(text: String, fett: Bool)] {
        var teile: [(String, Bool)] = []
        var rest = Substring(text)
        while let r = rest.range(of: #"\*\*[^*]+\*\*"#, options: .regularExpression) {
            if r.lowerBound > rest.startIndex { teile.append((String(rest[..<r.lowerBound]), false)) }
            teile.append((String(rest[r].dropFirst(2).dropLast(2)), true))
            rest = rest[r.upperBound...]
        }
        if !rest.isEmpty { teile.append((String(rest), false)) }
        return teile
    }
}
