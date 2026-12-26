/**
 * Was „Ideen“ und das Blatt zum Einreichen zeigen, als reine Funktionen
 *
 * Texte nach docs/begriffe.md, Abschnitt „Ideen & Fehler“, und die
 * optimistische Stimme: Zahl und Herz wechseln sofort, die Antwort der
 * Datenbank setzt die Zahl, eine Ablehnung stellt den alten Stand her.
 * Keine Regeln der Datenbank: geprueft wird nur, dass der Titel nicht leer ist.
 * Geprueft in IdeenLogikTests.
 */

import Foundation

enum IdeenLogik {
    static let titel = "Ideen"
    static let unterzeile = "Was soll die App noch können?"
    static let vorschlagen = "Idee vorschlagen"
    static let fehlerMelden = "Fehler melden"
    static let deineIdee = "Deine Idee"
    static let leer = "Noch keine Ideen."
    static let hinweis = "Ideen sehen alle Mitglieder, ohne deinen Namen. Fehler sieht nur der Vorstand."

    // MARK: - Blatt

    /// Titel des Blatts: „Idee vorschlagen“ oder „Fehler melden“.
    static func blattTitel(_ art: RueckmeldungsArt) -> String {
        art == .idee ? vorschlagen : fehlerMelden
    }

    /// Der Knopf unten: „Idee senden“ oder „Fehler senden“.
    static func sendenKnopf(_ art: RueckmeldungsArt) -> String {
        art == .idee ? "Idee senden" : "Fehler senden"
    }

    /// Saetze unter den Feldern; Wortlaut gleich in iOS, Android und Web.
    static func titelHinweis(_ art: RueckmeldungsArt) -> String {
        art == .idee ? "Kurz, worum es geht" : "Kurz, was nicht geht"
    }

    static func beschreibungHinweis(_ art: RueckmeldungsArt) -> String {
        art == .idee ? "Was wünschst du dir, und wobei würde es dir helfen?" : "Was hast du gemacht, und was ist passiert?"
    }

    /// Die Bestaetigung nach dem Senden.
    static func danke(_ art: RueckmeldungsArt) -> String {
        art == .idee ? "Danke, deine Idee steht jetzt in der Liste." : "Danke, dein Fehler ist beim Vorstand angekommen."
    }

    /// Es kann angekommen sein. Eine Idee steht dann in der Liste, einen Fehler sieht nur der Vorstand.
    static func ohneAntwort(_ art: RueckmeldungsArt) -> String {
        art == .idee
            ? "Keine Antwort erhalten. Sieh zuerst unter „Ideen“ nach, ob deine Idee schon dasteht."
            : "Keine Antwort erhalten. Dein Fehler ist vielleicht schon angekommen. Frag beim Vorstand nach, bevor du ihn noch einmal sendest."
    }

    /// Senden geht erst mit einem Titel; alles Weitere sagt die Datenbank.
    static func kannSenden(titel: String) -> Bool {
        !titel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Karte

    /// „11.12.2026“ in Berliner Zeit; ohne lesbares Datum nil.
    static func datum(_ iso: String?) -> String? {
        guard let iso, let d = Zeit.datum(iso) else { return nil }
        return "\(Zeit.tagMonat(d))\(Zeit.jahr(d))"
    }

    /// „1 Herz“, „24 Herzen“.
    static func herzen(_ zahl: Int) -> String {
        zahl == 1 ? "1 Herz" : "\(zahl) Herzen"
    }

    /// Fuer VoiceOver: Zustand und Zahl; ausgewaehlt sagt das Merkmal dazu.
    static func herzLabel(dafuer: Bool, zahl: Int) -> String {
        "\(dafuer ? "Dafür gestimmt" : "Dafür stimmen"), \(herzen(zahl))"
    }

    // MARK: - Optimistische Stimme

    /**
     * Gleich nach dem Tippen: das eigene Herz gesetzt oder genommen, die Zahl
     * um eins mit (nie unter null). Steht die Stimme schon so, bleibt alles.
     */
    static func stimmeGeben(_ liste: [Idee], id: String, dafuer: Bool) -> [Idee] {
        liste.map { i in
            guard i.id == id, (i.meineStimme ?? false) != dafuer else { return i }
            var neu = i
            neu.meineStimme = dafuer
            neu.stimmen = max(0, (i.stimmen ?? 0) + (dafuer ? 1 : -1))
            return neu
        }
    }

    /**
     * Die Datenbank hat angenommen: ihre Zahl gilt, und das Herz steht wie
     * gewaehlt. Beides, weil die Liste inzwischen neu geladen sein kann und
     * dann noch den Stand vor der Stimme zeigt.
     */
    static func zahlSetzen(_ liste: [Idee], id: String, zahl: Int, dafuer: Bool) -> [Idee] {
        liste.map { i in
            guard i.id == id else { return i }
            var neu = i
            neu.stimmen = zahl
            neu.meineStimme = dafuer
            return neu
        }
    }

    /// Die Datenbank hat abgelehnt: zurueck auf den Stand vor dem Tippen.
    static func zuruecksetzen(_ liste: [Idee], alt: Idee) -> [Idee] {
        liste.map { $0.id == alt.id ? alt : $0 }
    }
}
