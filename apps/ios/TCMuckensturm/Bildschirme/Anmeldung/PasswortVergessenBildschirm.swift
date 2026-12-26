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
    /// Adresse, an die der Link ging. Im Feld kann inzwischen eine andere stehen.
    @State private var gesendetAn: String?
    @State private var vorgang = Vorgang()

    private var adresse: Binding<String> {
        Binding(get: { eingabe ?? email }, set: { eingabe = $0 })
    }

    var body: some View {
        if let gesendetAn {
            // Wie im Entwurf eine eigene Seite: der Link ist unterwegs.
            MittelSeite(titel: PasswortTexte.postfachTitel, text: PasswortTexte.postfachText(gesendetAn), zurueck: zurueck) {
                MittelBild.postfach
            } unten: {
                BreiterKnopf(text: "Zurück zur Anmeldung", aktion: zurueck)
                LeiserVerweis(text: "Noch einmal") { self.gesendetAn = nil }
            }
            .toolbar(.hidden, for: .navigationBar)
        } else {
            formular
        }
    }

    private var formular: some View {
        // Wie im Entwurf: der Knopf fest unten; zurueck fuehrt der runde Knopf oben.
        AnmeldeSeite(
            titel: PasswortTexte.vergessenTitel, unterzeile: PasswortTexte.vergessenUnterzeile, stil: .links, zurueck: zurueck,
            vorgang: vorgang, fuss: BreiterKnopf(text: "Link anfordern", vorgang: vorgang, aktion: absenden)
        ) {
            Section {
                AnmeldeFeld(
                    beschriftung: "E-Mail",
                    text: adresse,
                    fehler: vorgang.feldfehler("email"),
                    inhaltsTyp: .emailAddress,
                    tastatur: .emailAddress,
                    absenden: .send,
                    beimAbsenden: absenden
                )
                .id("email")
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: eingabe) { vorgang.eingabeGeaendert() }
    }

    private func absenden() {
        guard let lauf = vorgang.starte() else { return }
        let ziel = adresse.wrappedValue
        if let fehler = PasswortRegeln.adressePruefen(ziel) {
            vorgang.gescheitert(lauf, Fehlschlag(text: fehler, feld: "email"))
            return
        }
        Task {
            if let absage = await sitzung.passwortLinkAnfordern(email: ziel) {
                // Die Mail kann trotzdem unterwegs sein, und ein neuer Link macht den alten ungueltig.
                vorgang.gescheitert(lauf, Fehlschlag(
                    text: absage.ohneAntwort ? PasswortTexte.linkOhneAntwort : absage.text, ohneAntwort: absage.ohneAntwort
                ))
            } else if vorgang.sofortGelungen(lauf, meldung: PasswortTexte.unterwegs) {
                gesendetAn = ziel
            }
        }
    }
}
