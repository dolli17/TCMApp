/**
 * Passwort festlegen
 *
 * Ziel des Links aus der E-Mail (Einladung, Passwort vergessen), wie
 * apps/mobile/app/passwort-setzen.tsx. Den Link loest Sitzung ein; dieser
 * Bildschirm zeigt nur, was Sitzung.passwort meldet. Nach dem Speichern geht
 * es in die Weiche. Wer vorher zurueckgeht, kommt nicht in die App, sondern
 * zur Anmeldung (Sitzung.passwortSchliessen, TCM-115).
 *
 * Wie im Web steht ueber den Feldern, fuer welches Konto das Passwort gilt.
 */

import SwiftUI

struct PasswortSetzenBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    let zustand: PasswortZustand

    @State private var passwort = ""
    @State private var wiederholung = ""
    @State private var fehler: String?
    @State private var versuche = 0
    @State private var laeuft = false
    @State private var vergessenOffen = false
    @FocusState private var wiederholen: Bool

    var body: some View {
        NavigationStack {
            Group {
                if case let .fehler(text) = zustand {
                    // Wie im Entwurf eine eigene Seite mit Bild; der Satz kommt aus Sitzung.
                    MittelSeite(titel: PasswortTexte.fehlerTitel(text), text: Text(text)) {
                        MittelBild.abgelaufen
                    } unten: {
                        BreiterKnopf(text: "Neuen Link anfordern") { vergessenOffen = true }
                        LeiserVerweis(text: "Zur Anmeldung", aktion: sitzung.passwortSchliessen)
                    }
                } else {
                    AnmeldeSeite(titel: PasswortTexte.setzenTitel, unterzeile: unterzeile, stil: .links, zurueck: istBereit ? { zurueck() } : nil) {
                        inhalt
                    }
                    .modifier(SetzenFuss(aktiv: istBereit, laeuft: laeuft, speichern: speichern))
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $vergessenOffen) {
                PasswortVergessenBildschirm(zurueck: sitzung.passwortSchliessen)
            }
            .zurueckWischen()
        }
        // Ein neuer Link beginnt von vorn: sonst bliebe "Schau in dein Postfach" vom alten darueber stehen (TCM-115).
        // Keine neue Kennung fuer die Ansicht: dabei ginge eine offene Rueckfrage verloren.
        .onChange(of: sitzung.linkRunde) {
            vergessenOffen = false
            passwort = ""
            wiederholung = ""
            fehler = nil
        }
        .alert(PasswortTexte.rueckfrageTitel, isPresented: rueckfrageOffen) {
            Button("Abbrechen", role: .cancel) { sitzung.passwortSchliessen() }
            Button("Fortfahren", role: .destructive) { sitzung.linkBestaetigen() }
        } message: {
            if case let .rueckfrage(email) = zustand {
                Text(PasswortTexte.rueckfrage(email: email))
            }
        }
    }

    @ViewBuilder private var inhalt: some View {
        switch zustand {
        case .rueckfrage, .laden:
            Section {
                ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity, minHeight: 80)
            }
            .listRowBackground(Color.clear)
        case .fehler:
            // Steht als eigene Seite (body).
            EmptyView()
        case let .bereit(konto):
            Section {
                AnmeldeFeld(
                    beschriftung: "Neues Passwort",
                    text: $passwort,
                    passwort: true,
                    inhaltsTyp: .newPassword,
                    beimAbsenden: { wiederholen = true }
                )
                AnmeldeFeld(
                    beschriftung: "Noch einmal",
                    bedienName: "Passwort wiederholen",
                    text: $wiederholung,
                    passwort: true,
                    inhaltsTyp: .newPassword,
                    absenden: .go,
                    beimAbsenden: speichern
                )
                .focused($wiederholen)
                if let fehler {
                    AnmeldeHinweis(text: fehler, versuch: versuche)
                }
                Text(PasswortTexte.setzenUnterzeile).font(.footnote).foregroundStyle(Farbe.ink2)
            }
        }
    }

    /// Wie im Web: fuer welches Konto das Passwort gilt ("Für noah@example.com").
    private var unterzeile: String {
        if case let .bereit(konto) = zustand, let konto { return "Für \(konto)" }
        return PasswortTexte.setzenUnterzeile
    }

    private var istBereit: Bool {
        if case .bereit = zustand { true } else { false }
    }

    /// Nicht waehrend des Speicherns: die Antwort legte die gerade beendete Sitzung wieder ab.
    private func zurueck() {
        if !laeuft { sitzung.passwortSchliessen() }
    }

    private var rueckfrageOffen: Binding<Bool> {
        Binding(
            get: { if case .rueckfrage = zustand { true } else { false } },
            // Schliesst iOS den Dialog selbst, entscheiden die Knoepfe oben.
            set: { _ in }
        )
    }

    private func speichern() {
        guard !laeuft else { return }
        fehler = PasswortRegeln.pruefen(passwort: passwort, wiederholung: wiederholung)
        versuche += 1
        guard fehler == nil else { return }
        laeuft = true
        let runde = sitzung.linkRunde
        Task {
            let meldung = await sitzung.passwortSpeichern(passwort)
            laeuft = false
            // Inzwischen kam ein neuer Link: seine Rueckfrage bleibt stehen, dieses Ergebnis zaehlt nicht mehr.
            guard runde == sitzung.linkRunde else { return }
            if let meldung {
                fehler = meldung
            } else {
                // In die Weiche: sie kennt das offene Onboarding und "Kein Zugang".
                sitzung.passwortSchliessen()
            }
        }
    }
}

/// Der Knopf fest unten, sobald die Felder da sind.
private struct SetzenFuss: ViewModifier {
    let aktiv: Bool
    let laeuft: Bool
    let speichern: () -> Void

    func body(content: Content) -> some View {
        if aktiv {
            content.fussLeiste { BreiterKnopf(text: "Passwort festlegen", laeuft: laeuft, aktion: speichern) }
        } else {
            content
        }
    }
}
