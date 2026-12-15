/**
 * „Idee vorschlagen“ / „Fehler melden“ (TCM-102): ein Blatt wie die
 * Anmeldekarte einer Veranstaltung (AnmeldeKarte)
 *
 * Kicker „Neu“, gross der Titel, rund ✕; darunter „Idee | Fehler“ als
 * ReiterWahl, Titel und Beschreibung (freiwillig), der Satz, wer was sieht,
 * unten der grosse Knopf. Titel und Knopf folgen dem Segment. Die App prueft
 * nur, dass ein Titel da ist; alles andere sagt die Datenbank, ihr Satz steht
 * dann oben im Blatt, und das Blatt bleibt offen. Klappt es, zeigt der Knopf
 * kurz den Haken, das Blatt schliesst, und `fertig` bekommt den Dank.
 *
 * Mitgeschickt werden p_plattform "ios" und die Version der App (Ideendaten).
 */

import SwiftUI

struct RueckmeldungBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.dismiss) private var schliessen
    /// Nach dem Senden: die gesendete Art und der Dank fuer die Bestaetigung.
    let fertig: (RueckmeldungsArt, String) -> Void

    @State private var art: RueckmeldungsArt
    @State private var titel = ""
    @State private var beschreibung = ""
    @State private var fehler: String?
    @State private var laeuft = false
    @State private var erledigt: Erledigt?
    @State private var verwerfen = false
    @FocusState private var feld: Bool

    /// - Parameter art: womit das Blatt aufgeht: „Idee“ aus der Liste, „Fehler“ aus dem Konto.
    init(art: RueckmeldungsArt, fertig: @escaping (RueckmeldungsArt, String) -> Void) {
        _art = State(initialValue: art)
        self.fertig = fertig
    }

    private var geaendert: Bool { !titel.isEmpty || !beschreibung.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Neu")
                                .font(.footnote.weight(.bold))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Farbe.blueInk)
                            Text(IdeenLogik.blattTitel(art))
                                .font(.system(size: 30, weight: .heavy))
                                .tracking(-0.6)
                                .foregroundStyle(Farbe.ink)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityAddTraits(.isHeader)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        RunderKnopf(symbol: "xmark", label: "Schließen", groesse: 36, farbe: Farbe.ink2) {
                            geaendert ? (verwerfen = true) : schliessen()
                        }
                        // Solange gesendet wird, nicht: verworfen kaeme die Meldung trotzdem an.
                        .disabled(laeuft || erledigt != nil)
                        .confirmationDialog("Änderungen verwerfen?", isPresented: $verwerfen, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive) { schliessen() }
                            Button("Weiter bearbeiten", role: .cancel) {}
                        }
                    }
                    .padding(.bottom, 20)

                    ReiterWahl(
                        optionen: RueckmeldungsArt.allCases.map { ($0, $0.text) },
                        auswahl: Binding(get: { art }, set: { art = $0; fehler = nil })
                    )
                    .padding(.bottom, 22)

                    if let fehler {
                        Label(fehler, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Farbe.redInk)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Farbe.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .padding(.bottom, 16)
                    }

                    AbschnittKopf(titel: "Titel").padding(.bottom, 10)
                    TextField("", text: $titel, prompt: Text(IdeenLogik.titelPlatzhalter(art)).foregroundStyle(Farbe.muted))
                        .focused($feld)
                        .font(.body)
                        .foregroundStyle(Farbe.ink)
                        .accessibilityLabel("Titel")
                        .padding(.horizontal, 14)
                        .frame(minHeight: 48)
                        .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    AbschnittKopf(titel: "Beschreibung (freiwillig)").padding(.top, 22).padding(.bottom, 10)
                    TextField(
                        "", text: $beschreibung,
                        prompt: Text(IdeenLogik.beschreibungPlatzhalter(art)).foregroundStyle(Farbe.muted),
                        axis: .vertical
                    )
                    .lineLimit(4...10)
                    .font(.body)
                    .foregroundStyle(Farbe.ink)
                    .accessibilityLabel("Beschreibung")
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(minHeight: 48)
                    .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    Text(IdeenLogik.hinweis)
                        .font(.subheadline)
                        .foregroundStyle(Farbe.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                }
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            VStack {
                GrossKnopf(
                    titel: IdeenLogik.sendenKnopf(art),
                    laeuft: laeuft,
                    gesperrt: !IdeenLogik.kannSenden(titel: titel),
                    erledigt: erledigt,
                    aktion: absenden
                )
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
        }
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(geaendert || laeuft || erledigt != nil)
    }

    private func absenden() {
        guard IdeenLogik.kannSenden(titel: titel), !laeuft else { return }
        let daten = Ideendaten(client: sitzung.client)
        let (a, t, b) = (art, titel, beschreibung)
        feld = false
        fehler = nil
        Task {
            laeuft = true
            let r = await daten.anlegen(art: a, titel: t, beschreibung: b)
            laeuft = false
            if r.ok {
                erledigt = Erledigt(text: "Gesendet")
                try? await Task.sleep(for: .seconds(0.8))
                fertig(a, r.meldung)
                schliessen()
            } else {
                fehler = r.meldung
            }
        }
    }
}
