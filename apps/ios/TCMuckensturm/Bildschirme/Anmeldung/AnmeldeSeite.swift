/**
 * Der Rahmen der Anmeldeseiten
 *
 * Gestaltet wie die Anmeldung in den iOS-Einstellungen: oben das Vereinslogo
 * (dunkel in Weiss) oder ein Symbol als App-Kachel, grosser Titel und Erklaerung mittig, darunter die Felder als
 * gruppierte Liste, die eine Hauptaktion als breiter Knopf und leise Verweise.
 * Hell oder dunkel folgt dem Erscheinungsbild.
 *
 * Dazu die Bausteine aller Anmeldeseiten: Eingabezeile, Hinweiszeile, breiter
 * Knopf. Der Inhalt besteht aus Sections.
 */

import SwiftUI

struct AnmeldeSeite<Inhalt: View>: View {
    /// mitte: Logo oder Symbol, Titel mittig (Anmelden, Kein Zugang). links: wie eine Unterseite, Titel links.
    enum Stil { case mitte, links }
    let titel: String
    var unterzeile: String?
    /// Ohne Symbol steht oben das Vereinslogo (Anmelden, Passwort vergessen).
    var symbol: String?
    var stil: Stil = .mitte
    /// Links: rund "Zurueck" oben links; ohne Aktion klein das Logo.
    var zurueck: (() -> Void)?
    /// Nach erfolgreicher Anmeldung: ab hier schlaegt der Spieler im Logo auf (Aufschlag).
    var aufschlag: Date?
    @ViewBuilder let inhalt: Inhalt

    @Environment(Sitzung.self) private var sitzung

    var body: some View {
        ScrollView {
            VStack(alignment: stil == .mitte ? .center : .leading, spacing: 12) {
                // Der Ball fliegt beim Aufschlag ueber die Felder darunter.
                if stil == .mitte { kopfMitte.zIndex(1) } else { kopfLinks }
                VStack(alignment: .leading, spacing: 12) { inhalt }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10)
                // Unten leise Datenschutz und Impressum (liegen im Web; lokal ohne Adresse fehlen sie).
                if let datenschutz = sitzung.umgebung.webLink("/datenschutz"), let impressum = sitzung.umgebung.webLink("/impressum") {
                    HStack(spacing: 8) {
                        Link("Datenschutz", destination: datenschutz)
                        Text("·").accessibilityHidden(true)
                        Link("Impressum", destination: impressum)
                    }
                    .font(.footnote)
                    .tint(Farbe.muted)
                    .foregroundStyle(Farbe.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .padding(.top, 12)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Farbe.bg.ignoresSafeArea())
    }

    private var kopfMitte: some View {
        VStack(spacing: 12) {
            if let symbol {
                // Wie im Entwurf: ein grosser grauer Kreis mit dem Symbol, ohne App-Kachel.
                Image(systemName: symbol)
                    .symbolRenderingMode(.palette)
                    // Mit Abzeichen (Kein Zugang): das X rot, die Person grau; sonst blau.
                    .foregroundStyle(
                        symbol.contains("badge.xmark") ? Farbe.red : Farbe.blueInk,
                        symbol.contains("badge.xmark") ? Farbe.muted : Farbe.blueInk
                    )
                    .font(.system(size: 64, weight: .light))
                    .frame(width: 140, height: 140)
                    .background(symbol.contains("badge.xmark") ? Farbe.chip : Farbe.blueSoft, in: Circle())
                    .padding(.bottom, 12)
                    .accessibilityHidden(true)
            } else {
                AufschlagLogo(breite: 200, start: aufschlag)
                    .padding(.bottom, 18)
                    // Der Ball fliegt auch ueber Titel und Unterzeile.
                    .zIndex(1)
                    .accessibilityLabel("TC Muckensturm")
            }
            Text(titel)
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(Farbe.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let unterzeile {
                Text(unterzeile)
                    .font(.system(size: 16))
                    .foregroundStyle(Farbe.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 70)
        .padding(.bottom, 8)
    }

    private var kopfLinks: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let zurueck {
                RunderKnopf(symbol: "chevron.left", label: "Zurück", groesse: 36, aktion: zurueck)
                    .padding(.bottom, 16)
            } else {
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 130)
                    .padding(.bottom, 18)
                    .accessibilityLabel("TC Muckensturm")
            }
            Text(titel)
                .font(.system(size: 30, weight: .heavy))
                .tracking(-0.6)
                .foregroundStyle(Farbe.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let unterzeile {
                Text(unterzeile)
                    .font(.system(size: 16))
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 12)
    }
}

/// Eingabezeile der Anmeldeseiten: die Beschriftung steht als Platzhalter im Feld.
/// Mit `passwort` verdeckt es die Eingabe und traegt rechts ein Auge zum Anzeigen.
struct AnmeldeFeld: View {
    let beschriftung: String
    /// Fuer VoiceOver, wenn die Beschriftung allein nicht reicht ("Noch einmal").
    var bedienName: String?
    @Binding var text: String
    var passwort = false
    var inhaltsTyp: UITextContentType?
    var tastatur: UIKeyboardType = .default
    var absenden: SubmitLabel = .next
    var beimAbsenden: () -> Void = {}
    /// Das Etikett klein ueber dem Wert (Passwort vergessen, Neues Passwort).
    var etikett = false

    @State private var sichtbar = false

    var body: some View {
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 2) {
            if etikett && !text.isEmpty {
                Text(beschriftung).font(.caption).foregroundStyle(Farbe.ink2).accessibilityHidden(true)
            }
            Group {
                if passwort && !sichtbar {
                    SecureField("", text: $text, prompt: Text(beschriftung).foregroundStyle(Farbe.muted))
                } else {
                    TextField("", text: $text, prompt: Text(beschriftung).foregroundStyle(Farbe.muted))
                }
            }
            .textContentType(inhaltsTyp)
            .keyboardType(tastatur)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(absenden)
            .onSubmit(beimAbsenden)
            .foregroundStyle(Farbe.ink)
            .accessibilityLabel(bedienName ?? beschriftung)
            .frame(minHeight: 24)
          }
            if passwort {
                PasswortSchalter(sichtbar: $sichtbar)
            }
        }
        // Wie im Entwurf: graues Feld ohne Rand.
        .padding(.leading, 16)
        .padding(.trailing, passwort ? 4 : 16)
        .frame(minHeight: 56)
        .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Das Auge am Passwortfeld (U31). Die Beschriftung sagt, was ein Tippen tut.
struct PasswortSchalter: View {
    @Binding var sichtbar: Bool

    var body: some View {
        Button {
            sichtbar.toggle()
        } label: {
            Image(systemName: sichtbar ? "eye.slash" : "eye")
                .foregroundStyle(Farbe.muted)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Passwort anzeigen")
        .accessibilityValue(sichtbar ? "Ein" : "Aus")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Leiser Verweis in Blau, etwa "Passwort vergessen?" - als Zeile ohne Grund.
struct LeiserVerweis: View {
    let text: String
    var rechts = false
    let aktion: () -> Void

    var body: some View {
        Button(text, action: aktion)
            .buttonStyle(.borderless)
            .font(.system(size: 16, weight: .semibold))
            .tint(Farbe.blueInk)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: rechts ? .trailing : .center)
    }
}

/// Hinweis als Zeile: Fehler rot mit Warnsymbol, Erfolg gruen mit Haken.
struct AnmeldeHinweis: View {
    let text: String
    var ok = false

    var body: some View {
        Label(text, systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(ok ? Farbe.greenInk : Farbe.redInk)
            .font(.subheadline.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background((ok ? Farbe.green : Farbe.red).opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

/// Die eine Hauptaktion: breit, gefuellt, Kapsel - wie "Anmelden" im Event.
struct BreiterKnopf: View {
    let text: String
    var laeuft = false
    var gesperrt = false
    var rolle: ButtonRole?
    var erledigt: Erledigt?
    let aktion: () -> Void

    var body: some View {
        GrossKnopf(titel: text, stil: rolle == .destructive ? .rot : .haupt, laeuft: laeuft, gesperrt: gesperrt, erledigt: erledigt, aktion: aktion)
    }
}

/// Der breite Knopf als Zeile ohne Grund am Ende der Liste.
struct KnopfZeile<Inhalt: View>: View {
    @ViewBuilder let inhalt: Inhalt

    var body: some View {
        VStack(spacing: 8) { inhalt }.padding(.top, 4)
    }
}

/// "Noch kein Mitglied? Antrag stellen" - Text leise, der Verweis in Blau.
struct AnmeldeFusszeile: View {
    let text: String
    let verweis: String
    let ziel: URL

    var body: some View {
        HStack(spacing: 4) {
            Text(text).foregroundStyle(Farbe.muted)
            Link(verweis, destination: ziel)
                .fontWeight(.semibold)
                .tint(Farbe.blueInk)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: 44)
    }
}

// MARK: - Seite mit Bild in der Mitte

/**
 * Wie im Entwurf ("Schau in dein Postfach", "Link abgelaufen", "Kein Zugang
 * mehr", "Dein Konto ist freigeschaltet"): oben optional rund zurueck, in der
 * Mitte ein Bild im Kreis, Titel und Satz, unten fest die Aktionen.
 */
struct MittelSeite<Bild: View, Mitte: View, Unten: View>: View {
    let titel: String
    let text: Text
    var zurueck: (() -> Void)?
    @ViewBuilder let bild: Bild
    /// Unter dem Satz, etwa eine Liste (freigeschaltet).
    @ViewBuilder var mitte: Mitte
    @ViewBuilder let unten: Unten

    var body: some View {
        VStack(spacing: 0) {
            if let zurueck {
                HStack {
                    RunderKnopf(symbol: "chevron.left", label: "Zurück", groesse: 40, aktion: zurueck)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            }
            ScrollView {
                VStack(spacing: 12) {
                    bild.padding(.bottom, 16).accessibilityHidden(true)
                    Text(titel)
                        .font(.system(size: 28, weight: .heavy))
                        .tracking(-0.4)
                        .foregroundStyle(Farbe.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    text
                        .font(.system(size: 16))
                        .foregroundStyle(Farbe.ink2)
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                    mitte
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: .infinity)
                .containerRelativeFrame(.vertical, alignment: .center) { h, _ in h }
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 10) { unten }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Farbe.bg.ignoresSafeArea())
    }
}

extension MittelSeite where Mitte == EmptyView {
    init(titel: String, text: Text, zurueck: (() -> Void)? = nil, @ViewBuilder bild: () -> Bild, @ViewBuilder unten: () -> Unten) {
        self.init(titel: titel, text: text, zurueck: zurueck, bild: bild, mitte: { EmptyView() }, unten: unten)
    }
}

/// Die Bilder der Mittelseiten aus Kreisen und SF Symbols, nachgezeichnet nach dem Entwurf.
enum MittelBild {
    /// Brief im hellblauen Kreis, links ein Papierflieger, rechts ein Tennisball.
    static var postfach: some View {
        ZStack {
            Circle().fill(Farbe.blueSoft).frame(width: 144, height: 144)
            Image(systemName: "envelope")
                .font(.system(size: 76, weight: .light))
                .foregroundStyle(Farbe.blue)
            Image(systemName: "paperplane")
                .font(.system(size: 34, weight: .regular))
                .foregroundStyle(Farbe.blueInk)
                .offset(x: -58, y: -52)
            ball.offset(x: 62, y: -48)
        }
        .frame(width: 200, height: 160)
    }

    /// Grauer Brief im rosa Kreis, rechts oben eine rote Uhr.
    static var abgelaufen: some View {
        ZStack {
            Circle().fill(Farbe.red.opacity(0.1)).frame(width: 144, height: 144)
            Image(systemName: "envelope")
                .font(.system(size: 76, weight: .ultraLight))
                .foregroundStyle(Farbe.line2)
            Image(systemName: "clock")
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(Farbe.red)
                .background(Circle().fill(Farbe.bg).frame(width: 44, height: 44))
                .offset(x: 50, y: -42)
        }
        .frame(width: 200, height: 160)
    }

    /// Person im grauen Kreis, unten rechts ein rotes X.
    static var keinZugang: some View {
        ZStack {
            Circle().fill(Farbe.chip).frame(width: 144, height: 144)
            Image(systemName: "person")
                .font(.system(size: 70, weight: .ultraLight))
                .foregroundStyle(Farbe.line2)
            Image(systemName: "xmark")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Farbe.red, in: Circle())
                .offset(x: 46, y: 40)
        }
        .frame(width: 200, height: 160)
    }

    /// Zwei Personen im hellblauen Kreis und ein Tennisball (Kind wartet auf das Elternteil).
    static var familie: some View {
        ZStack {
            Circle().fill(Farbe.blueSoft).frame(width: 144, height: 144)
            Image(systemName: "figure.and.child.holdinghands")
                .font(.system(size: 66, weight: .light))
                .foregroundStyle(Farbe.blue)
            ball.offset(x: 62, y: -48)
        }
        .frame(width: 200, height: 160)
    }

    /// Blauer Haken im hellblauen Kreis, rundherum Konfetti und ein Tennisball.
    static var freigeschaltet: some View {
        ZStack {
            Circle().fill(Farbe.blueSoft).frame(width: 140, height: 140)
            Image(systemName: "checkmark")
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 92, height: 92)
                .background(Farbe.blue, in: Circle())
            ball.offset(x: 74, y: -56)
            konfetti("plus", Farbe.blue).offset(x: -94, y: -8)
            konfetti("plus", Farbe.gold).offset(x: 96, y: -12)
            Circle().fill(Farbe.blueInk).frame(width: 9, height: 9).offset(x: -74, y: 36)
            Circle().fill(Farbe.blueInk).frame(width: 7, height: 7).offset(x: 40, y: -82)
            RoundedRectangle(cornerRadius: 2).fill(Farbe.gold).frame(width: 9, height: 9).rotationEffect(.degrees(20)).offset(x: -76, y: -60)
            RoundedRectangle(cornerRadius: 2).fill(Farbe.blue).frame(width: 9, height: 9).rotationEffect(.degrees(20)).offset(x: 84, y: 30)
        }
        .frame(width: 220, height: 170)
    }

    private static var ball: some View {
        Image(systemName: "tennisball")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(Farbe.onGold)
            .frame(width: 34, height: 34)
            .background(Farbe.gold, in: Circle())
    }

    private static func konfetti(_ symbol: String, _ farbe: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16, weight: .bold)).foregroundStyle(farbe)
    }
}
