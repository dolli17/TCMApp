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
    @State private var vorgang = Vorgang()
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
                    AnmeldeSeite(
                        titel: PasswortTexte.setzenTitel, unterzeile: unterzeile, stil: .links, zurueck: istBereit ? { zurueck() } : nil,
                        vorgang: vorgang,
                        // Der Knopf fest unten, sobald die Felder da sind.
                        fuss: istBereit ? BreiterKnopf(text: "Passwort festlegen", vorgang: vorgang, aktion: speichern) : nil
                    ) {
                        inhalt
                    }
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
            vorgang.vergiss()
        }
        .onChange(of: passwort) { vorgang.eingabeGeaendert() }
        // "Zu kurz" haengt nicht an der Wiederholung.
        .onChange(of: wiederholung) { if vorgang.fehlerfeld != "passwort" { vorgang.eingabeGeaendert() } }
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
                    fehler: vorgang.feldfehler("passwort"),
                    inhaltsTyp: .newPassword,
                    beimAbsenden: { wiederholen = true }
                )
                .id("passwort")
                AnmeldeFeld(
                    beschriftung: "Noch einmal",
                    bedienName: "Passwort wiederholen",
                    text: $wiederholung,
                    passwort: true,
                    fehler: vorgang.feldfehler("wiederholung"),
                    inhaltsTyp: .newPassword,
                    absenden: .go,
                    beimAbsenden: speichern
                )
                .focused($wiederholen)
                .id("wiederholung")
                Text(PasswortTexte.setzenUnterzeile).font(.footnote).foregroundStyle(Farbe.ink2)
            }
            .eingabenStehen(vorgang.gesperrt)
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
        guard !vorgang.laeuft else { return }
        // Vor dem Schliessen, solange die Runde noch gilt: Steht der Haken schon, wird das Ergebnis dabei noch vorgelesen.
        vorgang.vergiss()
        sitzung.passwortSchliessen()
    }

    private var rueckfrageOffen: Binding<Bool> {
        Binding(
            get: { if case .rueckfrage = zustand { true } else { false } },
            // Schliesst iOS den Dialog selbst, entscheiden die Knoepfe oben.
            set: { _ in }
        )
    }

    private func speichern() {
        guard let lauf = vorgang.starte() else { return }
        if let fehler = PasswortRegeln.pruefen(passwort: passwort, wiederholung: wiederholung) {
            let feld = fehler == PasswortTexte.zuKurz ? "passwort" : "wiederholung"
            vorgang.gescheitert(lauf, Fehlschlag(text: fehler, feld: feld))
            return
        }
        let (neu, runde) = (passwort, sitzung.linkRunde)
        Task {
            let absage = await sitzung.passwortSpeichern(neu)
            // Inzwischen kam ein neuer Link: seine Rueckfrage bleibt stehen, dieses Ergebnis zaehlt nicht mehr.
            guard runde == sitzung.linkRunde else { return }
            if let absage {
                vorgang.gescheitert(lauf, Fehlschlag(
                    text: absage.ohneAntwort ? PasswortTexte.setzenOhneAntwort : absage.text, ohneAntwort: absage.ohneAntwort
                ))
            } else {
                vorgang.gelungen(lauf) { haken in
                    // Ueber der Rueckfrage zu einem neuen Link gehoert das nicht mehr dazu.
                    guard runde == sitzung.linkRunde else { return }
                    // In die Weiche: sie kennt das offene Onboarding und "Kein Zugang". Nach Zurueck nicht noch einmal.
                    if haken.schliesst { sitzung.passwortSchliessen() }
                    FehlerAnsage.beimWechsel("Passwort gespeichert.")
                }
            }
        }
    }
}
