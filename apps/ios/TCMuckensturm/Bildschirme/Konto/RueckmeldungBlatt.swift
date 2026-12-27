/**
 * „Idee vorschlagen“ / „Fehler melden“ (TCM-102): ein Blatt wie die
 * Anmeldekarte einer Veranstaltung (AnmeldeKarte)
 *
 * Kicker „Neu“, gross der Titel, rund ✕; darunter „Idee | Fehler“ als
 * ReiterWahl, Titel und Beschreibung (freiwillig), der Satz, wer was sieht,
 * unten der grosse Knopf. Titel und Knopf folgen dem Segment. Die App prueft
 * nur, dass ein Titel da ist; alles andere sagt die Datenbank, ihr Satz steht
 * dann am Knopf, und das Blatt bleibt offen. Klappt es, wird der Knopf zum
 * Haken, das Blatt schliesst, und `fertig` bekommt den Dank.
 *
 * Mitgeschickt werden p_plattform "ios" und die Version der App (Ideendaten).
 */

import SwiftUI

struct RueckmeldungBlatt: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.dismiss) private var schliessen
    /// Es kann etwas Neues in der Liste stehen: gleich neu laden.
    let geaendert: (RueckmeldungsArt) async -> Void
    /// Der Dank fuer die Bestaetigung auf der Seite dahinter.
    let fertig: (String) -> Void

    @State private var art: RueckmeldungsArt
    @State private var titel = ""
    @State private var beschreibung = ""
    @State private var vorgang = Vorgang()
    @State private var verwerfen = false

    /// - Parameter art: womit das Blatt aufgeht: „Idee“ aus der Liste, „Fehler“ aus dem Konto.
    init(
        art: RueckmeldungsArt, geaendert: @escaping (RueckmeldungsArt) async -> Void = { _ in }, fertig: @escaping (String) -> Void
    ) {
        _art = State(initialValue: art)
        self.geaendert = geaendert
        self.fertig = fertig
    }

    /// Ungesendet: Schliessen fragt erst nach.
    private var offen: Bool { !(titel.isEmpty && beschreibung.isEmpty) && !vorgang.bestaetigt }

    var body: some View {
        VorgangSeite(vorgang: vorgang, fuss: GrossKnopf(
            titel: IdeenLogik.sendenKnopf(art), gesperrt: !IdeenLogik.kannSenden(titel: titel), vorgang: vorgang, aktion: absenden
        )) {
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
                        offen ? (verwerfen = true) : schliesse()
                    }
                    // Solange gesendet wird, nicht: verworfen kaeme die Meldung trotzdem an.
                    .disabled(vorgang.laeuft)
                    .verwerfenFragen($verwerfen, vorgang: vorgang, verwerfen: schliesse)
                }
                .padding(.bottom, 20)

                VStack(alignment: .leading, spacing: 0) {
                    ReiterWahl(
                        optionen: RueckmeldungsArt.allCases.map { ($0, $0.text) },
                        auswahl: Binding(get: { art }, set: { art = $0; vorgang.eingabeGeaendert() })
                    )
                    .padding(.bottom, 22)

                    RahmenFeld(label: "Titel", text: $titel, stil: .grau, hinweis: IdeenLogik.titelHinweis(art))
                        .padding(.bottom, 14)
                    RahmenFeld(
                        label: "Beschreibung (freiwillig)", text: $beschreibung, stil: .grau, zeilen: 4...10,
                        hinweis: IdeenLogik.beschreibungHinweis(art)
                    )
                }
                .eingabenStehen(vorgang.gesperrt)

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
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(offen || vorgang.laeuft)
        .onChange(of: titel) { vorgang.eingabeGeaendert() }
        .onChange(of: beschreibung) { vorgang.eingabeGeaendert() }
    }

    private func schliesse() {
        schliessen()
        vorgang.verlassen()
    }

    private func absenden() {
        guard IdeenLogik.kannSenden(titel: titel), let lauf = vorgang.starte() else { return }
        let daten = Ideendaten(client: sitzung.client)
        let (art, titel, beschreibung) = (art, titel, beschreibung)
        Task {
            let r = await daten.anlegen(art: art, titel: titel, beschreibung: beschreibung)
            guard r.ok else {
                // Der Grund schickt zu den Ideen: Dann steht dort schon, was vielleicht doch angekommen ist.
                if r.ohneAntwort { await geaendert(art) }
                let text = r.ohneAntwort ? IdeenLogik.ohneAntwort(art) : r.meldung
                vorgang.gescheitert(lauf, Fehlschlag(text: text, ohneAntwort: r.ohneAntwort))
                return
            }
            vorgang.gelungen(lauf) { haken in
                if haken.schliesst { schliessen() }
                // Der Dank sagt mehr als der Haken und bleibt darum immer.
                fertig(r.meldung)
            }
            await geaendert(art)
        }
    }
}
