/**
 * Passwort vergessen
 *
 * Wie apps/mobile/app/passwort-vergessen.tsx. Fordert den Link an; er fuehrt
 * auf <SITE_URL>/passwort-setzen (Universal Link) und oeffnet die App, sonst
 * das Web. Lokal ohne Web nimmt er das eigene Schema (Umgebung).
 */

import SwiftUI

struct PasswortVergessenBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    /// Vorbelegt mit dem, was auf der Anmeldung schon steht.
    var email = ""
    /// "Zurueck zur Anmeldung"
    let zurueck: () -> Void

    @State private var eingabe: String?
    @State private var meldung: String?
    @State private var fehler: String?
    @State private var versuche = 0
    @State private var laeuft = false

    private var adresse: Binding<String> {
        Binding(get: { eingabe ?? email }, set: { eingabe = $0 })
    }

    var body: some View {
        if meldung != nil {
            // Wie im Entwurf eine eigene Seite: der Link ist unterwegs.
            MittelSeite(titel: PasswortTexte.postfachTitel, text: PasswortTexte.postfachText(adresse.wrappedValue), zurueck: zurueck) {
                MittelBild.postfach
            } unten: {
                BreiterKnopf(text: "Zurück zur Anmeldung", aktion: zurueck)
                LeiserVerweis(text: "Noch einmal") { meldung = nil }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.success, trigger: meldung) { _, neu in neu != nil }
        } else {
            formular
        }
    }

    private var formular: some View {
        AnmeldeSeite(titel: PasswortTexte.vergessenTitel, unterzeile: PasswortTexte.vergessenUnterzeile, stil: .links, zurueck: zurueck) {
            Section {
                AnmeldeFeld(
                    beschriftung: "E-Mail",
                    text: adresse,
                    inhaltsTyp: .emailAddress,
                    tastatur: .emailAddress,
                    absenden: .send,
                    beimAbsenden: absenden
                )
                if let fehler {
                    AnmeldeHinweis(text: fehler, versuch: versuche)
                }
            }
        }
        // Wie im Entwurf: der Knopf fest unten; zurueck fuehrt der runde Knopf oben.
        .fussLeiste { BreiterKnopf(text: "Link anfordern", laeuft: laeuft, aktion: absenden) }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: eingabe) { fehler = nil }
        .sensoryFeedback(.error, trigger: fehler) { _, neu in neu != nil }
    }

    private func absenden() {
        guard !laeuft else { return }
        meldung = nil
        fehler = PasswortRegeln.adressePruefen(adresse.wrappedValue)
        versuche += 1
        guard fehler == nil else { return }
        laeuft = true
        Task {
            let stoerung = await sitzung.passwortLinkAnfordern(email: adresse.wrappedValue)
            laeuft = false
            if let stoerung {
                fehler = stoerung
            } else {
                meldung = PasswortTexte.unterwegs
            }
        }
    }
}
