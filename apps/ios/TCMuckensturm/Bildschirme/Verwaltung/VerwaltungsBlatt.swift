/**
 * Geruest der Blaetter im Segment "Mitglieder" (TCM-134)
 *
 * Wie das Blatt "Idee vorschlagen" (RueckmeldungBlatt): klein der Kicker,
 * gross der Titel, rund ✕; darunter der Inhalt, unten fest der grosse
 * Knopf. Mit Eingaben fragt ✕ erst "Änderungen verwerfen?", und Wegwischen
 * geht nicht - so geht nichts Ungespeichertes verloren. Scheitert die
 * Aktion, steht der Grund am Knopf, und das Blatt bleibt offen. Klappt sie,
 * wird der Knopf zum Haken, dann schliesst es (KnopfVorgang).
 */

import SwiftUI

struct VerwaltungsBlatt<Inhalt: View>: View {
    let kicker: String
    let titel: String
    var knopf: String?
    var knopfStil: GrossKnopf.Stil = .haupt
    var gesperrt = false
    var geaendert = false
    let vorgang: Vorgang
    var aktion: (() -> Void)?
    @ViewBuilder var inhalt: Inhalt

    @Environment(\.dismiss) private var schliessen
    @State private var verwerfen = false

    /// Ungespeichert: Schliessen fragt erst nach.
    private var offen: Bool { geaendert && !vorgang.bestaetigt }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    Text(kicker)
                        .font(.footnote.weight(.bold))
                        .tracking(0.6)
                        .textCase(.uppercase)
                        .foregroundStyle(Farbe.blueInk)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    RunderKnopf(symbol: "xmark", label: "Schließen", groesse: 36, farbe: Farbe.ink2) {
                        offen ? (verwerfen = true) : schliesse()
                    }
                    .disabled(vorgang.laeuft)
                    .verwerfenFragen($verwerfen, vorgang: vorgang, verwerfen: schliesse)
                }
                Text(titel)
                    .font(.system(size: 28, weight: .heavy))
                    .tracking(-0.6)
                    .foregroundStyle(Farbe.ink)
                    .lineLimit(knopf == nil ? nil : 2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 12)
            VorgangSeite(vorgang: vorgang, fuss: aktion.map {
                GrossKnopf(titel: knopf ?? "", stil: knopfStil, gesperrt: gesperrt, vorgang: vorgang, aktion: $0)
            }) {
                VStack(alignment: .leading, spacing: 14) { inhalt }
                    .eingabenStehen(vorgang.gesperrt)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Farbe.bg.ignoresSafeArea())
        .tint(Farbe.blue)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(offen || vorgang.laeuft)
    }

    private func schliesse() {
        schliessen()
        vorgang.verlassen()
    }
}

/// Was die Seite hinter dem Blatt vorfindet, wenn sie nach einem Fehler neu geladen hat.
enum Nachgesehen {
    /// Das Blatt passt noch: Der Grund steht am Knopf.
    case passt
    /// Es ist doch gespeichert, nur die Antwort fehlte.
    case gespeichert
    /// Hier geht es nicht weiter. Die Seite hat das Blatt geschlossen und sagt, warum.
    case geschlossen
}

/// Was die Seite hinter dem Blatt tut.
struct Blattweg {
    /// Gespeichert: gleich neu laden, schon unter dem Haken.
    let gespeichert: () -> Void
    /// Nicht geklappt: still neu laden, denn die Antwort kann nach dem Speichern verloren gegangen sein.
    let nachsehen: (Meldung) async -> Nachgesehen
    /// Nach dem Haken: Blatt zu.
    let fertig: (Haken) -> Void
}

extension Vorgang {
    /// Sendet aus einem Blatt der Verwaltung. `ohneAntwort`: was dann zuerst zu pruefen ist.
    func sende(_ weg: Blattweg, ohneAntwort: String, _ tun: @escaping () async -> Meldung?) {
        guard let lauf = starte() else { return }
        Task { await sende(lauf, weg, ohneAntwort: ohneAntwort, tun) }
    }

    /// Dasselbe in einem Versuch, der schon laeuft.
    func sende(_ lauf: Int, _ weg: Blattweg, ohneAntwort: String, _ tun: () async -> Meldung?) async {
        guard let fehler = await tun() else {
            weg.gespeichert()
            return gelungen(lauf, dann: weg.fertig)
        }
        switch await weg.nachsehen(fehler) {
        case .passt:
            gescheitert(lauf, Fehlschlag(text: fehler.ohneAntwort ? ohneAntwort : fehler.text, ohneAntwort: fehler.ohneAntwort))
        case .gespeichert: gelungen(lauf, dann: weg.fertig)
        case .geschlossen: ErgebnisHaptik.senden(.error)
        }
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
        .buttonStyle(.eintauchend(auf: rot ? Farbe.red.opacity(0.1) : Farbe.blueSoft, klein: true))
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
