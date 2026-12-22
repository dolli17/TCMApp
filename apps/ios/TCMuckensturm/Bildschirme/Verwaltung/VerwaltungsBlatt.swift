/**
 * Geruest der Blaetter im Segment "Mitglieder" (TCM-134)
 *
 * Wie das Blatt "Idee vorschlagen" (RueckmeldungBlatt): klein der Kicker,
 * gross der Titel, rund ✕; darunter der Inhalt, unten fest der grosse
 * Knopf. Mit Eingaben fragt ✕ erst "Änderungen verwerfen?", und Wegwischen
 * geht nicht - so geht nichts Ungespeichertes verloren. Scheitert die
 * Aktion, steht der Satz der Datenbank oben im Blatt, und es bleibt offen.
 */

import SwiftUI

struct VerwaltungsBlatt<Inhalt: View>: View {
    let kicker: String
    let titel: String
    var knopf: String?
    var knopfStil: GrossKnopf.Stil = .haupt
    var gesperrt = false
    var geaendert = false
    var laeuft = false
    var fehler: String?
    var aktion: (() -> Void)?
    @ViewBuilder var inhalt: Inhalt

    @Environment(\.dismiss) private var schliessen
    @State private var verwerfen = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { leser in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(kicker)
                                .font(.footnote.weight(.bold))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Farbe.blueInk)
                                .lineLimit(1)
                            Text(titel)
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
                        .disabled(laeuft)
                        .confirmationDialog("Änderungen verwerfen?", isPresented: $verwerfen, titleVisibility: .visible) {
                            Button("Verwerfen", role: .destructive) { schliessen() }
                            Button("Weiter bearbeiten", role: .cancel) {}
                        }
                    }
                    .padding(.bottom, 8)
                    .id("oben")
                    if let fehler { BlattFehlerZeile(text: fehler) }
                    // Waehrend die Aktion laeuft, ist die Eingabe gesperrt: Die RPC
                    // nimmt den Stand vom Tippen, eine spaetere Aenderung ginge verloren.
                    Group { inhalt }.disabled(laeuft)
                }
                .padding(.horizontal, 20)
                .padding(.top, 28)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            // Ein neuer Fehler steht oben; im langen Textblatt sonst ausser Sicht.
            .onChange(of: fehler) { _, neu in
                if neu != nil { withAnimation { leser.scrollTo("oben", anchor: .top) } }
            }
            }
            if let knopf, let aktion {
                VStack {
                    GrossKnopf(titel: knopf, stil: knopfStil, laeuft: laeuft, gesperrt: gesperrt, aktion: aktion)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .overlay(alignment: .top) { Rectangle().fill(Farbe.line).frame(height: 1) }
            }
        }
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(geaendert || laeuft)
    }
}

/// Fehler der Datenbank als rote Zeile im Blatt.
struct BlattFehlerZeile: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(Farbe.redInk)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Farbe.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

/// Grauer Satz im Blatt.
struct BlattSatz: View {
    let text: String

    var body: some View {
        Text(text).font(.subheadline).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
    }
}

/// Ein Schalter in einer Karte: Text links, Schalter rechts.
struct SchalterZeile: View {
    let titel: String
    @Binding var an: Bool

    var body: some View {
        Toggle(isOn: $an) {
            Text(titel).font(.body).foregroundStyle(Farbe.ink)
        }
        .tint(Farbe.blue)
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }
}

/// Mehrzeiliges Feld wie die Beschreibung im Blatt "Idee vorschlagen".
struct MehrzeilenFeld: View {
    let label: String
    @Binding var text: String
    var zeilen: ClosedRange<Int> = 6...16

    var body: some View {
        TextField("", text: $text, prompt: Text(label).foregroundStyle(Farbe.muted), axis: .vertical)
            .lineLimit(zeilen)
            .font(.body)
            .foregroundStyle(Farbe.ink)
            .accessibilityLabel(label)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Farbe.line2, lineWidth: 1))
    }
}

/// Kleiner Knopf in einer Karte (hellblau; rot nur fuer Zerstoerendes).
struct KartenKnopf: View {
    let text: String
    var rot = false
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(rot ? Farbe.redInk : Farbe.blueInk)
                .padding(.horizontal, 16)
                .frame(minHeight: 40)
                .background(rot ? Farbe.red.opacity(0.1) : Farbe.blueSoft, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Zeile einer Karte mit Titel, grauer Unterzeile, rechts optional eine Pille und Pfeil.
struct TextZeile: View {
    let titel: String
    var unterzeile: String?
    var zweiteZeile: String?
    var pille: (text: String, ton: Pille.Ton)?
    var pfeil = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(titel).font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if let unterzeile, !unterzeile.isEmpty {
                    Text(unterzeile).font(.system(size: 15)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                }
                if let zweiteZeile, !zweiteZeile.isEmpty {
                    Text(zweiteZeile).font(.system(size: 14)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let pille { Pille(text: pille.text, ton: pille.ton) }
            if pfeil { ZeilenPfeil() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}
