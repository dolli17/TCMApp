/**
 * Passwort vergessen und setzen: Regeln, Texte und der Ablauf beim Oeffnen
 * eines Links
 *
 * Texte wie apps/mobile/app/passwort-vergessen.tsx und passwort-setzen.tsx.
 * Als reine Funktionen, damit sie ohne Netz testbar sind; das Netz spricht
 * Sitzung.
 *
 * Sicherheitsvorgabe (Security-Audit, Login-CSRF): Ist beim Oeffnen eines
 * Links schon ein anderes Konto angemeldet, meldet die App nicht still ab und
 * loest ein. Sie fragt erst nach - sonst koennte jemand einem anderen einen
 * Link zum eigenen Konto unterschieben, und der gaebe danach dort seine Daten
 * ein. Expo-App und Web melden in diesem Fall noch ohne Rueckfrage ab.
 */

import Foundation
import SwiftUI

enum PasswortTexte {
    static let vergessenTitel = "Passwort vergessen"
    static let vergessenUnterzeile = "Wir schicken dir einen Link zum Neusetzen."
    /// Dieselbe Meldung, ob es die Adresse gibt oder nicht (passwortLinkAnfordern in daten.ts).
    static let unterwegs = "Wenn es zu dieser Adresse ein Konto gibt, ist die E-Mail unterwegs."
    /// Die Mail landet bei manchen Anbietern im Spam (U31).
    static let spam = "Schau auch im Spam-Ordner nach."
    /// Ohne Antwort kann die Aktion trotzdem angekommen sein: erst nachsehen, dann wiederholen.
    static let linkOhneAntwort = "Keine Antwort erhalten. Sieh zuerst in dein Postfach, bevor du einen neuen Link anforderst."
    static let setzenOhneAntwort =
        "Keine Antwort erhalten. Dein neues Passwort gilt vielleicht schon. Melde dich damit an, bevor du es noch einmal festlegst."
    /// Vor dem Anfordern, dieselben Saetze wie im Web (AnmeldeFeld.tsx).
    static let emailFehlt = "Bitte gib deine E-Mail-Adresse ein."
    static let emailUngueltig = "Bitte gib eine gültige E-Mail-Adresse ein."
    /// Seite nach "Link anfordern" (Entwurf "Schau in dein Postfach")
    static let postfachTitel = "Schau in dein Postfach"
    static func postfachText(_ email: String) -> Text {
        let a = email.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty else { return Text("\(unterwegs) \(spam)") }
        return Text("Wenn es zu ") + Text(a).bold().foregroundStyle(Farbe.ink) + Text(" ein Konto gibt, ist die E-Mail unterwegs. \(spam)")
    }

    static let setzenTitel = "Passwort festlegen"
    static let setzenUnterzeile = "Mindestens acht Zeichen."
    static let abgelaufen = "Dieser Link ist abgelaufen oder wurde schon benutzt."
    /// Titel der Fehlerseite: "Link abgelaufen", sonst allgemein.
    static func fehlerTitel(_ text: String) -> String {
        text == abgelaufen ? "Link abgelaufen" : "Link funktioniert nicht"
    }
    static let ohneToken =
        "Dieser Link ist unvollständig. Öffne ihn bitte direkt aus der E-Mail oder fordere einen neuen an."
    static let keinNetz = "Keine Verbindung zum Server. Prüfe dein Internet und öffne den Link noch einmal."
    static let zuKurz = "Das Passwort braucht mindestens acht Zeichen."
    static let ungleich = "Die beiden Eingaben stimmen nicht überein."

    static let rueckfrageTitel = "Anderes Konto"
    static func rueckfrage(email: String?) -> String {
        let wer = email.map { "als \($0)" } ?? "mit einem anderen Konto"
        return "Du bist \(wer) angemeldet. Mit diesem Link meldest du dich ab und setzt das Passwort für ein anderes Konto. Fortfahren?"
    }
}

enum PasswortRegeln {
    /// Wie Expo-App und Web (dort mit minLength=8).
    static let mindestlaenge = 8

    /// nil, wenn das Passwort so gespeichert werden darf; sonst der Hinweis.
    static func pruefen(passwort: String, wiederholung: String) -> String? {
        // Gezaehlt wie String.length in JavaScript, damit dieselben Passwoerter durchgehen.
        if passwort.utf16.count < mindestlaenge { return PasswortTexte.zuKurz }
        if passwort != wiederholung { return PasswortTexte.ungleich }
        return nil
    }

    /// nil, wenn an die Adresse ein Link gehen kann. Prueft nur die Form; ob es das Konto gibt, verraet die App nicht.
    static func adressePruefen(_ email: String) -> String? {
        let adresse = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if adresse.isEmpty { return PasswortTexte.emailFehlt }
        return adresse.wholeMatch(of: /[^\s@]+@[\p{L}0-9\-]+(\.[\p{L}0-9\-]+)*/) == nil ? PasswortTexte.emailUngueltig : nil
    }
}

/// Wer gerade angemeldet ist - so viel braucht die Rueckfrage.
struct AngemeldetesKonto: Equatable, Sendable {
    /// Kleingeschrieben, wie im Token (sub).
    let nutzerID: String
    let email: String?
}

enum PasswortAblauf {
    enum Schritt: Equatable, Sendable {
        /// Den Link einloesen; mit `abmelden` vorher die bisherige Sitzung beenden.
        case einloesen(abmelden: Bool)
        /// Erst fragen: ein anderes Konto ist angemeldet.
        case rueckfrage(email: String?)
        /// Ohne Link, aber angemeldet: das eigene Passwort aendern.
        case eigenesKonto
        case fehler(String)
    }

    /**
     * Was beim Oeffnen eines Links geschieht.
     *
     * Ein token_hash verraet nicht, zu welchem Konto er gehoert. Ist jemand
     * angemeldet, fragt die App deshalb immer. Beim Fragment ebenso: Die
     * Nutzer-ID darin ist ungeprueft, ein Angreifer kann die des Opfers
     * hineinschreiben (Security-Audit).
     */
    static func beimOeffnen(_ link: LinkInhalt, angemeldet: AngemeldetesKonto?) -> Schritt {
        switch link {
        case .ungueltig:
            return .fehler(PasswortTexte.abgelaufen)
        case .ohne:
            return angemeldet == nil ? .fehler(PasswortTexte.ohneToken) : .eigenesKonto
        case .token, .fragment:
            guard let angemeldet else { return .einloesen(abmelden: false) }
            return .rueckfrage(email: angemeldet.email)
        }
    }

    /// Nach "Fortfahren" in der Rueckfrage.
    static let nachBestaetigung = Schritt.einloesen(abmelden: true)

    /**
     * Text, wenn das Einloesen scheitert. Ohne Netz (oder nach der Frist) soll
     * niemand lesen, der Link sei abgelaufen - er gilt ja noch.
     */
    static func einloeseFehlerText(_ fehler: AuthFehlerForm?, zeitUeberschritten: Bool = false) -> String {
        if zeitUeberschritten { return PasswortTexte.keinNetz }
        guard let fehler else { return PasswortTexte.abgelaufen }
        if let stoerung = Anmeldefehler.stoerungText(fehler) {
            return stoerung == Anmeldefehler.verbindung ? PasswortTexte.keinNetz : stoerung
        }
        return PasswortTexte.abgelaufen
    }
}
