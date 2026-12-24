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
    var anmeldungLaeuft = false
    /// Mitte: solange die Tastatur offen ist, weichen Logo und Unterzeile, damit Felder und Knopf darueber passen.
    var kompakt = false
    @ViewBuilder let inhalt: Inhalt

    @Environment(Sitzung.self) private var sitzung
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        ScrollView {
            VStack(alignment: stil == .mitte ? .center : .leading, spacing: 12) {
                if stil == .mitte { kopfMitte } else { kopfLinks }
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
        .animation(ruhig ? nil : .snappy(duration: 0.25), value: kompakt)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity)
        .background(Farbe.bg.ignoresSafeArea())
        .statusleisteFrei()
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
            } else if !kompakt {
                VereinsLogo(anmeldungLaeuft: anmeldungLaeuft)
                    .padding(.bottom, 18)
            }
            Text(titel)
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(Farbe.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let unterzeile, !kompakt {
                Text(unterzeile)
                    .font(.system(size: 16))
                    .foregroundStyle(Farbe.ink2)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, kompakt ? 16 : 70)
        .padding(.bottom, 8)
    }

    private var kopfLinks: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let zurueck {
                // An derselben Stelle wie auf den Seiten mit Bild (MittelSeite), sonst springt er beim Wechsel.
                RunderKnopf(symbol: "chevron.left", label: "Zurück", aktion: zurueck)
                    .padding(.leading, -4)
                    .padding(.bottom, 16)
            } else {
                VereinsLogo(breite: 130)
                    .padding(.bottom, 18)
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
        .padding(.top, 8)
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
    @FocusState private var imFeld: Bool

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
            .focused($imFeld)
            .foregroundStyle(Farbe.ink)
            .accessibilityLabel(bedienName ?? beschriftung)
            .frame(minHeight: 24)
          }
            if passwort {
                PasswortSchalter(sichtbar: Binding(get: { sichtbar }, set: { neu in
                    // Das Feld wird dabei ausgetauscht; ohne neuen Fokus ginge die Tastatur mitten im Tippen zu.
                    let schreibt = imFeld
                    sichtbar = neu
                    if schreibt { Task { imFeld = true } }
                }))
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
    let aktion: () -> Void

    var body: some View {
        GrossKnopf(titel: text, stil: rolle == .destructive ? .rot : .haupt, laeuft: laeuft, gesperrt: gesperrt, aktion: aktion)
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

/// Gemeinsame Motive aus packages/ui. Der Text darunter nennt den Zustand.
enum MittelBild {
    private static func motiv(_ name: String) -> some View {
        Image(vereinsbild: name).resizable().scaledToFit().frame(width: 232).accessibilityHidden(true)
    }

    static var postfach: some View { motiv("tcm_postfach") }
    static var abgelaufen: some View { motiv("tcm_abgelaufen") }
    static var keinZugang: some View { motiv("tcm_tor") }

    static var freigeschaltet: some View {
        Vereinsbild(motiv: .clubhaus, format: 3, licht: true)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
