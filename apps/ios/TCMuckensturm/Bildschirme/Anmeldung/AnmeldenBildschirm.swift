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
    @State private var laeuft = false
    @State private var vergessenOffen = false
    /// Aufschlag im Logo, dann "Hallo" (nach erfolgreicher Anmeldung).
    @State private var aufschlag: Date?
    @State private var hallo = false
    @State private var vorname: String?
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        NavigationStack {
            AnmeldeSeite(titel: "Willkommen zurück auf dem Platz.", unterzeile: "Melde dich mit deiner Vereins-E-Mail an.", aufschlag: ruhig ? nil : aufschlag) {
                Section {
                    AnmeldeFeld(
                        beschriftung: "E-Mail",
                        text: $email,
                        inhaltsTyp: .username,
                        tastatur: .emailAddress
                    )
                    AnmeldeFeld(
                        beschriftung: "Passwort",
                        text: $passwort,
                        passwort: true,
                        inhaltsTyp: .password,
                        absenden: .go,
                        beimAbsenden: absenden
                    )
                    // Die Meldung verraet bewusst nicht, ob die Adresse existiert.
                    if let fehler {
                        AnmeldeHinweis(text: fehler)
                    }
                }
                KnopfZeile {
                    // Wie im Entwurf: der Verweis steht zwischen Feldern und Knopf.
                    LeiserVerweis(text: "Passwort vergessen?") { vergessenOffen = true }
                    BreiterKnopf(
                        text: "Anmelden", laeuft: laeuft || (sitzung.begruessung && aufschlag == nil),
                        erledigt: aufschlag == nil ? nil : Erledigt(text: "Angemeldet"), aktion: absenden
                    )
                    // Der Mitgliedsantrag liegt im Web; ohne Adresse (lokal) bleibt die Zeile weg.
                    if let antrag = sitzung.umgebung.webLink("/antrag") {
                        AnmeldeFusszeile(text: "Noch kein Mitglied?", verweis: "Antrag stellen", ziel: antrag)
                            .padding(.top, 40)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sensoryFeedback(.error, trigger: fehler) { _, neu in neu != nil }
            .sensoryFeedback(.impact(weight: .medium), trigger: hallo) { _, neu in neu && !ruhig }
            .overlay {
                if hallo {
                    HalloBlatt(vorname: vorname) { sitzung.begruessungFertig() }
                        .transition(.opacity)
                }
            }
            .onChange(of: sitzung.ziel) { _, neu in
                if sitzung.begruessung, aufschlag == nil, neu == .tabs || neu == .onboarding { aufschlagen() }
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

    /// Spieler schlaegt auf; nach 2,2 Sekunden kommt "Hallo". Ohne Bewegung sofort "Hallo".
    private func aufschlagen() {
        // Die Tastatur geht weg, damit Logo und Ball frei stehen.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        aufschlag = .now
        Task { vorname = try? await Startdaten(client: sitzung.client).meinName()?.vorname }
        Task {
            if !ruhig { try? await Task.sleep(for: .seconds(AufschlagZeit.hallo)) }
            withAnimation(.easeInOut(duration: 0.35)) { hallo = true }
        }
    }

    private func absenden() {
        guard !laeuft else { return }
        fehler = nil
        laeuft = true
        Task {
            let meldung = await sitzung.anmelden(email: email, passwort: passwort)
            laeuft = false
            fehler = meldung
        }
    }
}
