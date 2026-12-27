/**
 * Bausteine der gruppierten Listen im Stil der iOS-Einstellungen
 *
 * Home, Plaetze und Konto stehen als eingerueckte, gruppierte Listen
 * (`.insetGrouped`) auf einem kuehlen Grund. Die Farben bleiben die des
 * Vereins (Tokens): Blau fuer Aktionen und Symbole, Gelb fuer "deins".
 */

import SwiftUI

/**
 * Der Grund hinter den Gruppen. Seit dem Entwurf "hell und luftig" (Dezember
 * 2026) weiss bzw. der dunkle Grund; die Gruppen heben sich als zart getoente
 * Flaechen (chip) davon ab statt als weisse Karten auf Grau.
 */
struct GruppenGrund: View {
    var body: some View {
        Farbe.bg.ignoresSafeArea()
    }
}

/// Abschnittsueberschrift wie in den iOS-Einstellungen; rechts ein leiser Zusatz oder ein Verweis.
struct GruppenKopf: View {
    let titel: String
    var zusatz: String?
    /// Beschriftung des Verweises rechts ("Alle anzeigen"); braucht `aktion`.
    var verweis: String?
    var aktion: (() -> Void)?

    // Wie im Entwurf "hell und luftig": 21 Punkt fett, normal geschrieben; rechts grau ein Zusatz oder blau ein Verweis.
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titel)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.3)
                .foregroundStyle(Farbe.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let verweis, let aktion {
                Button(verweis, action: aktion)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Farbe.blueInk)
                    .buttonStyle(.borderless)
            } else if let zusatz {
                Text(zusatz).font(.system(size: 15)).foregroundStyle(Farbe.ink2)
            }
        }
        .textCase(nil)
        .padding(.bottom, 4)
    }
}

/// Datumskachel aus dem Entwurf: oben klein Monat oder Wochentag ("DEZ", "DO"), darunter gross der Tag.
struct DatumKachel: View {
    let oben: String
    let tag: String
    var groesse: CGFloat = 50
    var grund: Color = Farbe.blueSoft
    var leise = false

    var body: some View {
        let gross = groesse >= 64
        VStack(spacing: 0) {
            Text(oben).font((gross ? Font.footnote : .caption2).weight(.bold)).foregroundStyle(leise ? Farbe.muted : Farbe.blueInk)
            Text(tag).font((gross ? Font.largeTitle : .title3).weight(.heavy)).monospacedDigit().foregroundStyle(leise ? Farbe.muted : Farbe.ink)
        }
        .frame(width: groesse, height: groesse + 2)
        // Die Kachel waechst nicht mit, groesser liefe das Datum heraus. Der Tag gehoert deshalb auch in den Text daneben.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .background(grund, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityHidden(true)
    }
}

extension DatumKachel {
    /// Wochentag und Tag ("DO", "19") in Berliner Zeit.
    static func wochentag(_ iso: String) -> (oben: String, tag: String) {
        guard let d = Zeit.datum(iso) else { return ("", "") }
        return (Zeit.kurzerWochentag(d).uppercased(), HomeLogik.datumKachel(beginn: iso).tag)
    }
}

/// Grauer Pfeil am Ende einer Zeile, die weiterfuehrt.
struct ZeilenPfeil: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Farbe.line2)
            .accessibilityHidden(true)
    }
}

/// Symbol in einer abgerundeten Kachel links in einer Zeile - einheitlich im Vereinsblau, rot fuer Gefaehrliches.
struct IconKachel: View {
    let symbol: String
    var farbe: Color = Farbe.blue

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 29, height: 29)
            .background(farbe, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityHidden(true)
    }
}

extension View {
    /// Zeilengrund wie im Entwurf: offen auf dem weissen Grund, dazwischen feine Linien.
    func gruppenZeile() -> some View {
        listRowBackground(Farbe.bg).listRowSeparatorTint(Farbe.line)
    }

    /// Ein RahmenFeld in einer Liste: eigener Kasten statt Zeile, mit Platz fuer den Ring des aktiven Felds.
    func feldZeile() -> some View {
        listRowInsets(EdgeInsets(top: 6, leading: Entwurf.rand, bottom: 6, trailing: Entwurf.rand))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }

    /// Die gemeinsame Gestalt der Listen: eingerueckt gruppiert auf dem Vereinsgrund.
    func gruppenListe() -> some View {
        listStyle(.insetGrouped)
            // Wie im Entwurf beginnt der Inhalt 16 Punkt vom Rand; die Gruppen haben keine eigene Flaeche mehr.
            .contentMargins(.horizontal, 0, for: .scrollContent)
            .listSectionSpacing(24)
            .scrollContentBackground(.hidden)
            .background(GruppenGrund())
            .tint(Farbe.blue)
    }

    /// Unterzeile unter dem grossen Titel (ab iOS 26 nativ, vorher ohne).
    @ViewBuilder func titelUnterzeile(_ text: String?) -> some View {
        if #available(iOS 26.0, *), let text {
            navigationSubtitle(text)
        } else {
            self
        }
    }
}

/// Ein Ladefehler als Zeile, mit "Erneut versuchen".
struct FehlerZeile: View {
    let text: String
    let erneut: Erneut

    // Wie im Entwurf: rot getoente Flaeche, rotes "!", rechts blau "Noch einmal".
    var body: some View {
        HStack(spacing: 12) {
            Text("!")
                .font(.system(size: 16, weight: .heavy))
                .foregroundStyle(Farbe.onBrand)
                .frame(width: 28, height: 28)
                .background(Farbe.red, in: Circle())
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Farbe.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(erneut.laeuft ? "Lädt …" : "Noch einmal", action: erneut.aktion)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Farbe.blueInk)
                .disabled(erneut.laeuft)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(Farbe.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Bestaetigung

/**
 * Rueckmeldung nach einer Aktion als Leiste unten ueber der Tab-Leiste - sichtbar,
 * egal wohin gerollt ist oder welche Unterseite offen ist. Erfolg verschwindet
 * nach ein paar Sekunden, ein Fehler bleibt laenger; Antippen schliesst sie.
 * VoiceOver sagt sie an.
 */
private struct BestaetigungsLeiste: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @Binding var text: String?
    let ok: Bool

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if let text {
                HStack(spacing: 8) {
                    if ok {
                        ZeichnenderHaken(farbe: Farbe.greenInk, groesse: 18, dauer: 0.18, verzug: 0)
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill").accessibilityHidden(true)
                    }
                    Text(text)
                }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ok ? Farbe.greenInk : Farbe.redInk)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .onTapGesture { self.text = nil }
                    .transition(ruhig ? .identity : .opacity)
                    .onAppear { if !ok { FehlerAnsage.senden(text) } }
                    .task(id: text) {
                        // Ein Erfolg hinter einem anderen Tab: Die Aufgabe ist schon abgebrochen, er wartet, bis man zurueck ist.
                        let gesehen = ok && !Task.isCancelled
                        if gesehen { FehlerAnsage.senden(text) }
                        try? await Task.sleep(for: .seconds(ok ? 4 : 8))
                        if gesehen || !Task.isCancelled, self.text == text { self.text = nil }
                    }
            }
        }
        .animation(ruhig ? nil : .easeOut(duration: 0.18), value: text)
    }
}

extension View {
    /// Zeigt `text` als Bestaetigung (oder mit `ok: false` als Fehler) unten an.
    func bestaetigung(_ text: Binding<String?>, ok: Bool = true) -> some View {
        modifier(BestaetigungsLeiste(text: text, ok: ok))
    }
}
