/**
 * Anmeldung (Entwurf AppLogin, docs/design/clubhaus)
 *
 * Wie apps/mobile/app/anmelden.tsx. Die Felder tragen textContentType
 * username/password, damit iOS gespeicherte Passwoerter aus dem Schluesselbund
 * anbietet. Nach dem Anmelden wechselt die Weiche (Sitzung) den Bildschirm -
 * sie kennt das offene Onboarding und "Kein Zugang".
 */

import SwiftUI

struct AnmeldenBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @State private var email = ""
    @State private var passwort = ""
    @State private var vorgang = Vorgang()
    /// Angemeldet, die Weiche laedt noch: Der Balken laeuft weiter, bis sie den Bildschirm wechselt.
    @State private var angemeldet = false
    @State private var vergessenOffen = false
    @FocusState private var feld: Feld?

    private enum Feld { case email, passwort }

    var body: some View {
        NavigationStack {
            AnmeldeSeite(
                titel: "Willkommen zurück auf dem Platz.",
                unterzeile: "Melde dich mit deiner Vereins-E-Mail an.",
                anmeldungLaeuft: sitzung.anmeldungLaeuft,
                kompakt: feld != nil,
                vorgang: vorgang
            ) {
                Section {
                    AnmeldeFeld(
                        beschriftung: "E-Mail",
                        text: $email,
                        inhaltsTyp: .username,
                        tastatur: .emailAddress,
                        beimAbsenden: { feld = .passwort }
                    )
                    .focused($feld, equals: .email)
                    AnmeldeFeld(
                        beschriftung: "Passwort",
                        text: $passwort,
                        passwort: true,
                        inhaltsTyp: .password,
                        absenden: .go,
                        beimAbsenden: absenden
                    )
                    .focused($feld, equals: .passwort)
                }
                KnopfZeile {
                    // Wie im Entwurf: der Verweis steht zwischen Feldern und Knopf.
                    LeiserVerweis(text: "Passwort vergessen?") { vergessenOffen = true }
                    MitGrund(vorgang: vorgang) {
                        BreiterKnopf(
                            text: "Anmelden", gesperrt: sitzung.anmeldungLaeuft && !vorgang.laeuft, vorgang: vorgang, aktion: absenden
                        )
                    }
                    // Der Mitgliedsantrag liegt im Web; ohne Adresse (lokal) bleibt die Zeile weg.
                    if let antrag = sitzung.umgebung.webLink("/antrag") {
                        AnmeldeFusszeile(text: "Noch kein Mitglied?", verweis: "Antrag stellen", ziel: antrag)
                            .padding(.top, 40)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .onChange(of: email + passwort) { vorgang.eingabeGeaendert() }
            // Die Weiche ist fertig und zeigt trotzdem noch die Anmeldung: von vorn.
            .onChange(of: sitzung.anmeldungLaeuft) { _, laeuft in
                if angemeldet, !laeuft { vonVorn() }
            }
            .navigationDestination(isPresented: $vergessenOffen) {
                PasswortVergessenBildschirm(email: email) { vergessenOffen = false }
            }
            .zurueckWischen()
        }
        #if DEBUG
        // Fuer Bildschirmfotos per simctl (README): `xcrun simctl launch … -TCMPasswortVergessen`
        .onAppear {
            if ProcessInfo.processInfo.arguments.contains("-TCMPasswortVergessen") { vergessenOffen = true }
        }
        #endif
    }

    private func absenden() {
        guard !sitzung.anmeldungLaeuft, let lauf = vorgang.starte() else { return }
        Task { [email, passwort] in
            let absage = await sitzung.anmelden(email: email, passwort: passwort)
            guard vorgang.gilt(lauf) else { return }
            if let absage {
                // "Zu viele Versuche" kann auch ein Proxy schicken: Dann soll man warten, nicht wiederholen.
                let warten = absage.text == Anmeldefehler.zuVieleVersuche
                // Der Text verraet bewusst nicht, ob die Adresse existiert.
                vorgang.gescheitert(lauf, Fehlschlag(
                    text: absage.text, wiederholbar: absage.ohneAntwort && !warten, ohneAntwort: absage.ohneAntwort
                ))
            } else if sitzung.anmeldungLaeuft {
                angemeldet = true
            } else {
                vonVorn()
            }
        }
    }

    private func vonVorn() {
        angemeldet = false
        vorgang.vergiss()
    }
}
