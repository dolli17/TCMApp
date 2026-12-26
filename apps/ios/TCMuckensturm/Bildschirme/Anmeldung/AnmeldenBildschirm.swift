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
    @State private var fehler: String?
    @State private var versuche = 0
    @State private var vergessenOffen = false
    @FocusState private var feld: Feld?

    private enum Feld { case email, passwort }

    var body: some View {
        NavigationStack {
            AnmeldeSeite(
                titel: "Willkommen zurück auf dem Platz.",
                unterzeile: "Melde dich mit deiner Vereins-E-Mail an.",
                anmeldungLaeuft: sitzung.anmeldungLaeuft,
                kompakt: feld != nil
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
                    // Die Meldung verraet bewusst nicht, ob die Adresse existiert.
                    if let fehler {
                        AnmeldeHinweis(text: fehler, versuch: versuche)
                    }
                }
                KnopfZeile {
                    // Wie im Entwurf: der Verweis steht zwischen Feldern und Knopf.
                    LeiserVerweis(text: "Passwort vergessen?") {
                        // Sonst wuerde der alte Fehler nach dem Zurueck noch einmal angesagt.
                        fehler = nil
                        vergessenOffen = true
                    }
                    BreiterKnopf(text: "Anmelden", laeuft: sitzung.anmeldungLaeuft, aktion: absenden)
                    // Der Mitgliedsantrag liegt im Web; ohne Adresse (lokal) bleibt die Zeile weg.
                    if let antrag = sitzung.umgebung.webLink("/antrag") {
                        AnmeldeFusszeile(text: "Noch kein Mitglied?", verweis: "Antrag stellen", ziel: antrag)
                            .padding(.top, 40)
                    }
                }
            }
            .platzUnterFeld()
            .toolbar(.hidden, for: .navigationBar)
            // Wer korrigiert, braucht die alte Meldung nicht mehr; ohne sie bleibt der Knopf auch auf dem iPhone SE ueber der Tastatur.
            .onChange(of: email + passwort) { fehler = nil }
            .sensoryFeedback(.error, trigger: fehler) { _, neu in neu != nil }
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
        fehler = nil
        Task {
            fehler = await sitzung.anmelden(email: email, passwort: passwort)
            versuche += 1
        }
    }
}
