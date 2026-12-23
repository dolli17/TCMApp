/**
 * Die Benachrichtigungen (NachrichtenListe.tsx)
 *
 * Nach Tagen gruppiert (groupNotifications), je Art ein rundes Symbol
 * (notificationSymbol), relative Zeit. Gestaltung nach dem Entwurf "hell und
 * luftig": Ungelesenes auf Hellblau, Gelesenes auf Weiss, durchgehende Zeilen.
 *
 * Nennt eine Nachricht eine Veranstaltung, fuehrt ein Tippen dorthin.
 *
 * Gelesen markiert wird beim Oeffnen. Die Hervorhebung bleibt aber stehen,
 * bis man sie ausblendet. Alle Zeilen wechseln gleichzeitig.
 */

import SwiftUI

/// SF Symbol je Art der Nachricht
func symbolName(_ symbol: NotificationSymbol) -> String {
    switch symbol {
    case .platz: "tennis.racket"
    case .storno: "xmark"
    case .geld: "eurosign"
    case .person: "person"
    case .glocke: "bell"
    }
}

/// Die Nachrichten als Abschnitte einer schlichten Liste, je Tag einer.
struct NachrichtenListe: View {
    let liste: [Benachrichtigung]
    let ausgeblendet: Bool
    /// Nennt eine Nachricht eine Veranstaltung, fuehrt ein Tippen dorthin.
    var zuVeranstaltung: (String) -> Void

    var body: some View {
        let jetzt = Date()
        if liste.isEmpty {
            // Derselbe Satz wie auf Start und im Web (U76).
            VStack(spacing: 10) {
                Image(systemName: "bell")
                    .font(.system(size: 26))
                    .foregroundStyle(Farbe.blueInk)
                    .frame(width: 64, height: 64)
                    .background(Farbe.blueSoft, in: Circle())
                    .accessibilityHidden(true)
                Text("Keine Neuigkeiten.").font(.system(size: 19, weight: .bold)).foregroundStyle(Farbe.ink).padding(.top, 4)
                Text("Hier erfährst du, wenn jemand mitspielt, sich eine Buchung ändert oder im Verein etwas ansteht.")
                    .font(.subheadline)
                    .foregroundStyle(Farbe.ink2)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity)
            .padding(.top, 140)
            .padding(.bottom, 80)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        } else {
            ForEach(Startseite.groupNotifications(liste, now: jetzt), id: \.label) { gruppe in
                Section {
                    ForEach(gruppe.items) { n in
                        NachrichtZeile(
                            n: n, neu: n.gelesenAm == nil && !ausgeblendet, jetzt: jetzt,
                            zuVeranstaltung: zuVeranstaltung
                        )
                    }
                } header: {
                    Text(gruppe.label.uppercased())
                        .font(.footnote.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(Farbe.ink2)
                        .padding(.top, 4)
                        .accessibilityAddTraits(.isHeader)
                }
            }
        }
    }
}

/// Eine Nachricht: rundes Symbol, Titel und Zeit, darunter der Text; ungelesen auf Hellblau.
struct NachrichtZeile: View {
    let n: Benachrichtigung
    let neu: Bool
    let jetzt: Date
    @Environment(\.accessibilityReduceMotion) private var ruhig
    var zuVeranstaltung: (String) -> Void

    var body: some View {
        let ziel = Benachrichtigungen.notificationZiel(veranstaltungId: n.veranstaltungId)
        let symbol = Benachrichtigungen.notificationSymbol(art: n.art ?? "", gruppe: n.gruppe)
        let (farbe, grund) = farben(symbol)
        let inhalt = HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbolName(symbol))
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(farbe)
                .frame(width: 42, height: 42)
                // Auf Hellblau traegt eine hellblaue Kachel nicht: dort weiss.
                .background(neu && grund == Farbe.blueSoft ? Farbe.surf : grund, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(n.anzeigeTitel)
                        .font(.body.weight(neu ? .bold : .semibold))
                        .foregroundStyle(Farbe.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(Startseite.relativeTimeLabel(n.angelegtAm, now: jetzt))
                        .font(.footnote.weight(neu ? .semibold : .regular))
                        .foregroundStyle(neu ? Farbe.blueInk : Farbe.muted)
                        .lineLimit(1)
                }
                Text(n.text ?? "")
                    .font(.subheadline)
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if ziel != nil {
                    Text("Zur Veranstaltung ›")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Farbe.blueInk)
                        .padding(.top, 4)
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, Tokens.Abstand.rand)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(HomeLogik.nachrichtLabel(n, neu: neu, jetzt: jetzt))

        Group {
            if let ziel {
                Button { zuVeranstaltung(ziel.veranstaltungId) } label: { inhalt }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(.isLink)
                    .accessibilityHint("Öffnet die Veranstaltung")
            } else {
                inhalt
            }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(
            (neu ? Farbe.blueSoft : Farbe.bg)
                .animation(ruhig ? nil : .easeOut(duration: 0.2), value: neu)
        )
        .listRowSeparatorTint(neu ? Farbe.bg : Farbe.line)
    }

    /// Je Art Symbolfarbe und Grund: Plaetze blau, Absage rot, Geld gruen, Personen und Allgemeines hellblau.
    private func farben(_ s: NotificationSymbol) -> (Color, Color) {
        switch s {
        case .platz: (Farbe.blue, Farbe.blueSoft)
        case .storno: (Farbe.redInk, Farbe.red.opacity(0.12))
        case .geld: (Farbe.greenInk, Farbe.green.opacity(0.14))
        case .person, .glocke: (Farbe.blueInk, Farbe.blueSoft)
        }
    }
}
