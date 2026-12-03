/**
 * Eine Veranstaltung als Karte in der Liste (EventKarte.tsx) und die kleinen Marken dazu
 */

import SwiftUI

/**
 * Eine Veranstaltung als Listenzeile (statt EventKarte.tsx): links das Datum
 * wie das Kalender-Symbol, daneben Titel, Zeit und Ort, darunter Plaetze oder
 * Frist. Rechts der eigene Stand - gelb heisst "deins" - oder bei
 * Arbeitsdiensten die Stunden, die es gibt.
 */
struct EventZeile: View {
    let e: MitgliedEvent
    let jetzt: Date
    /// Im Arbeitsdienst: Pfeil rechts und die Stunden als Marke unter der Zeit.
    var arbeitsdienst = false
    let aktion: () -> Void

    var body: some View {
        let vorbei = Veranstaltungen.eventVorbei(e, now: jetzt) || e.status == "cancelled"
        let marke = Veranstaltungen.eventMeineMarke(e, now: jetzt)
        var zeile = Veranstaltungen.eventKartenZeile(e, now: jetzt)
        let stunden = e.kind == "arbeitsdienst" ? e.workHours.flatMap { $0 > 0 && !vorbei ? "+\(Veranstaltungen.stundenText($0)) h" : nil } : nil
        if arbeitsdienst, zeile.hasPrefix("Arbeitsdienst · ") { zeile = String(zeile.dropFirst("Arbeitsdienst · ".count)) }
        return Button(action: aktion) {
            HStack(alignment: .center, spacing: 16) {
                DatumsKachel(startsAt: e.startsAt, leise: vorbei)
                VStack(alignment: .leading, spacing: 3) {
                    Text(e.title ?? "")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(vorbei ? Farbe.ink2 : Farbe.ink)
                        .multilineTextAlignment(.leading)
                    Text(Veranstaltungen.eventKartenZeit(e))
                        .font(.system(size: 16))
                        .foregroundStyle(Farbe.ink2)
                    if arbeitsdienst, let stunden {
                        HStack(spacing: 10) {
                            StundenMarke(text: stunden)
                            if !zeile.isEmpty { Text(zeile).font(.subheadline).foregroundStyle(Farbe.ink2) }
                        }
                        .padding(.top, 3)
                    } else if !zeile.isEmpty {
                        Text(zeile).font(.system(size: 15)).foregroundStyle(Farbe.ink2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if e.meinStatus == "registered", let marke {
                    Text(marke.text)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Farbe.goldInk)
                        .lineLimit(1)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 28)
                        .background(Farbe.goldSoft, in: Capsule())
                        .overlay(Capsule().strokeBorder(Farbe.goldLine, lineWidth: 1.5))
                } else if let marke {
                    Text(marke.text)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Farbe.ink2)
                        .lineLimit(1)
                        .padding(.horizontal, 11)
                        .frame(minHeight: 28)
                        .background(Farbe.chip, in: Capsule())
                } else if !arbeitsdienst, let stunden {
                    StundenMarke(text: stunden)
                }
                if arbeitsdienst { ZeilenPfeil() }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(e.title ?? ""), \(Veranstaltungen.eventKartenZeit(e))\(marke.map { ", \($0.text)" } ?? "")"
        )
        .accessibilityAddTraits(.isButton)
    }
}

/// "+3 h": die Stunden, die ein Einsatz bringt.
struct StundenMarke: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 14, weight: .bold))
            .monospacedDigit()
            .foregroundStyle(Farbe.blueInk)
            .padding(.horizontal, 10)
            .frame(minHeight: 26)
            .background(Farbe.blueSoft, in: Capsule())
    }
}

/// Zeilen untereinander mit feiner Linie dazwischen, eingerueckt ab dem Titel (wie im Entwurf).
struct ZeilenStapel<Daten: RandomAccessCollection, Zeile: View>: View where Daten.Element: Identifiable {
    let daten: Daten
    var einzug: CGFloat = 60
    @ViewBuilder let zeile: (Daten.Element) -> Zeile

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(daten.enumerated()), id: \.element.id) { i, d in
                if i > 0 { Rectangle().fill(Farbe.line).frame(height: 1).padding(.leading, einzug) }
                zeile(d)
            }
        }
    }
}

/// Das Datum als Kachel wie im Entwurf: oben klein der Monat, darunter gross der Tag, auf Hellblau.
struct DatumsKachel: View {
    let startsAt: String
    var leise = false

    var body: some View {
        let k = Veranstaltungen.eventDatumKachel(startsAt)
        // Wie im Entwurf ohne Flaeche: klein blau der Monat, gross der Tag.
        VStack(spacing: 0) {
            Text(k.monat.uppercased())
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(leise ? Farbe.muted : Farbe.blueInk)
            Text(k.tag)
                .font(.system(size: 26, weight: .heavy))
                .monospacedDigit()
                .foregroundStyle(leise ? Farbe.muted : Farbe.ink)
        }
        .frame(width: 44)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }
}

/// .marke-klein: Status und Art sind grau oder hellblau. Gelb gibt es hier nicht - Gelb heisst
/// "deins" und steht im DeinMarker (docs/design/stitch).
struct MarkeKlein: View {
    let text: String
    let ton: EventTon

    var body: some View {
        let (grund, tinte): (Color, Color) = switch ton {
        case .blau: (Farbe.blueSoft, Farbe.blueInk)
        case .gelb: (Farbe.chip, Farbe.ink2)
        case .gruen: (Farbe.green.opacity(0.16), Farbe.greenInk)
        case .grau: (Farbe.chip, Farbe.ink2)
        case .rot: (Farbe.red.opacity(0.14), Farbe.redInk)
        }
        Text(text)
            .font(Schrift.text(.halbfett, Tokens.Schrift.klein))
            .foregroundStyle(tinte)
            .padding(.vertical, 3)
            .padding(.horizontal, 8)
            .background(grund, in: Capsule())
    }
}
