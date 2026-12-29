/**
 * Das Buchungsblatt (apps/mobile/src/components/BuchungsFenster.tsx)
 *
 * Dasselbe Blatt fuer Buchen, Bearbeiten, Mitspielen, Stornieren und - als
 * eigene Ansicht im selben Blatt - fuer Sperren und Umsetzen mit
 * Platzrechten. Aufbau nach docs/design/stitch ("Platz buchen", "Eigenes
 * Spiel", "Umsetzen", "Plaetze sperren"): oben fest die Uhrzeit gross mit dem
 * Schliessen-Knopf, in der Mitte der rollende Inhalt mit Kicker-Abschnitten,
 * unten fest und abgesetzt die eine Hauptaktion. Nur
 * Darstellung: ob gebucht werden darf, entscheidet buchung_anlegen; die
 * Startzeiten, die hier waehlbar sind, kommen aus canStartAt, die Knoepfe aus
 * bookingActions. Texte wortgleich mit der Expo-App.
 */

import SwiftUI

/**
 * Gaeste haben keinen Namen - es geht um die Gebuehr und den belegten Platz.
 * Die Datenbank verlangt einen Namen je Gast (p_gaeste), also traegt jeder
 * Gastplatz genau dieses Wort.
 */
private let gast = "Gast"

/// Alle heissen gleich. An der Kennung haengt, wen ein ✕ entfernt, auch wenn zwei im selben Moment getippt werden.
private struct Gast: Identifiable {
    let id = UUID()
    var name = gast
}

struct Buchungsblatt: View {
    @Environment(\.dismiss) private var schliessen
    let modell: PlaetzeModell
    let fenster: Fenster

    var body: some View {
        Group {
            switch fenster {
            case let .buchen(courtId, platzName, tag, stunde, start):
                BuchenInhalt(
                    modell: modell, courtId: courtId, platzName: platzName, tag: tag, stunde: stunde,
                    vorgabe: start, kicker: kicker
                )
                .presentationDetents([.large])
            case let .verwalten(b, _, tag):
                // Die Karte waehlt ihre Hoehen selbst (halb und ganz, wie in Karten).
                VerwaltenInhalt(modell: modell, b: b, tag: tag, kicker: kicker)
            }
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(Tokens.Radius.blatt)
        .presentationBackground(Farbe.surf)
        .environment(\.blattSchliessen) { schliessen() }
    }

    private var kicker: String { "\(fenster.platzName) · \(PlaetzeLogik.tagText(fenster.tag))" }
}

private struct BlattSchliessenSchluessel: EnvironmentKey {
    static let defaultValue: @MainActor () -> Void = {}
}

private extension EnvironmentValues {
    var blattSchliessen: @MainActor () -> Void {
        get { self[BlattSchliessenSchluessel.self] }
        set { self[BlattSchliessenSchluessel.self] = newValue }
    }
}

// MARK: - Bausteine

/// Eine Spielform als Karte: Personen-Symbole, Name, "2 Spieler"; gewaehlt hellblau mit blauem Rand.
private struct SpielformKarte: View {
    let name: String
    let spieler: Int
    let gewaehlt: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 2) {
                    ForEach(0..<min(max(spieler, 1), 4), id: \.self) { _ in
                        Image(systemName: "person").font(.footnote.weight(.semibold))
                    }
                }
                .foregroundStyle(gewaehlt ? Farbe.blueInk : Farbe.ink2)
                .accessibilityHidden(true)
                Text(name).font(.headline).foregroundStyle(gewaehlt ? Farbe.blueInk : Farbe.ink)
                Text("\(spieler) Spieler").font(.subheadline).foregroundStyle(gewaehlt ? Farbe.blueInk : Farbe.ink2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(gewaehlt ? Farbe.blueSoft : Farbe.bg, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(gewaehlt ? Farbe.blue : Farbe.line2, lineWidth: gewaehlt ? 2 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(spieler) Spieler")
        .accessibilityAddTraits(gewaehlt ? [.isSelected] : [])
    }
}

private struct Feldname: View {
    let text: String
    var zusatz: String?

    var body: some View {
        (Text(text.uppercased()).font(Schrift.display(.fett, Tokens.Schrift.kicker, relativeTo: .caption))
            + Text(zusatz.map { " · \($0)" } ?? "").font(Schrift.text(.mittel, 13)))
            .tracking(0.6)
            .foregroundStyle(Farbe.muted)
            .padding(.bottom, 10)
            .accessibilityLabel(text + (zusatz.map { ", \($0)" } ?? ""))
    }
}

/// Rueckmeldung der Datenbank, steht ueber dem Hauptknopf.
private struct FehlerText: View {
    let text: String?

    var body: some View {
        if let text {
            Text(text)
                .font(Schrift.text(.mittel, 14))
                .foregroundStyle(Farbe.redInk)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
        }
    }
}

/// Ein Eingabefeld: surf2 mit feiner Linie, Radius des Felds.
private struct Eingabe: View {
    let platzhalter: String
    let bedienName: String
    @Binding var text: String

    var body: some View {
        TextField("", text: $text, prompt: Text(platzhalter).foregroundColor(Farbe.muted))
            .font(Schrift.text(.normal, 16))
            .foregroundStyle(Farbe.ink)
            .padding(.horizontal, 20)
            .frame(minHeight: 52)
            .background(Farbe.surf2, in: RoundedRectangle(cornerRadius: Tokens.Radius.feld))
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.feld).strokeBorder(Farbe.line2, lineWidth: 1))
            .accessibilityLabel(bedienName)
    }
}

/**
 * Optionen als gleich breite Pillen im Raster ("17:00 | 17:30"): gewaehlt
 * hellblau mit blauer Linie, sonst weiss mit Linie, nicht waehlbar grau.
 */
private struct Segmente<Wert: Hashable>: View {
    let beschriftung: String
    let optionen: [(wert: Wert, label: String, aus: Bool)]
    @Binding var wert: Wert
    private let hoehe: CGFloat = 40

    var body: some View {
        // Alle nebeneinander, hoechstens vier.
        let n = max(1, min(optionen.count, 4))
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: n), spacing: 8) {
            ForEach(optionen, id: \.wert) { o in
                let aktiv = o.wert == wert
                Button { wert = o.wert } label: {
                    let text = Text(o.label)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                    if o.aus {
                        text
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Farbe.muted.opacity(0.7))
                            .padding(.horizontal, 6)
                            .frame(minHeight: hoehe)
                            .background(Farbe.surf2, in: Capsule())
                            .overlay(Capsule().strokeBorder(Farbe.line, lineWidth: 1))
                    } else {
                        text.auswahlPille(aktiv, hoehe: hoehe, rand: 6)
                    }
                }
                .buttonStyle(.plain)
                .disabled(o.aus)
                .accessibilityAddTraits(aktiv ? [.isSelected] : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(beschriftung)
    }
}

/**
 * "Nur für …": Alle/Damen/Herren und der LK-Bereich von/bis. Minus und Plus
 * gehen in ganzen LK, die Zahl dazwischen oeffnet die Liste in 0,1-Schritten.
 */
private struct NurFuer: View {
    @Binding var filter: Suchfilter

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Nur für …").font(.headline).foregroundStyle(Farbe.ink)
                Spacer(minLength: 8)
                Text(filter.zusammenfassung)
                    .font(.subheadline)
                    .foregroundStyle(filter.istEingeschraenkt ? Farbe.blueInk : Farbe.muted)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Nur für, \(filter.vorleseText)")
            Segmente(
                beschriftung: "Für wen",
                optionen: SucheFuer.allCases.map { ($0, $0.label, false) },
                wert: $filter.fuer
            )
            HStack(alignment: .top, spacing: 12) {
                lkWahl("LK von", wert: filter.vonZehntel) { filter = filter.mitVon($0) }
                lkWahl("LK bis", wert: filter.bisZehntel) { filter = filter.mitBis($0) }
            }
            Text("1 ist die beste LK, 25 die schwächste. Wer keine LK eingetragen hat, sieht die Suche nur, wenn „bis“ auf 25 steht.")
                .font(.footnote)
                .foregroundStyle(Farbe.muted)
                .fixedSize(horizontal: false, vertical: true)
            if filter.istEingeschraenkt {
                Button("Für alle öffnen") { filter = .offen }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Farbe.blueInk)
                    .buttonStyle(.borderless)
            }
        }
        .padding(14)
        .background(Farbe.surf2, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
    }

    private func lkWahl(_ name: String, wert: Int, setze: @escaping (Int) -> Void) -> some View {
        let (unten, oben) = (Suchfilter.stufen.first ?? wert, Suchfilter.stufen.last ?? wert)
        return VStack(alignment: .leading, spacing: 6) {
            Text(name).font(.footnote.weight(.semibold)).foregroundStyle(Farbe.ink2).accessibilityHidden(true)
            HStack(spacing: 2) {
                schritt("minus", aus: wert <= unten, label: "\(name) verringern") { setze(max(unten, wert - 10)) }
                Menu {
                    Picker(name, selection: Binding(get: { wert }, set: setze)) {
                        ForEach(Suchfilter.stufen, id: \.self) { z in Text("\(z / 10),\(z % 10)").tag(z) }
                    }
                } label: {
                    Text(wert % 10 == 0 ? "\(wert / 10)" : "\(wert / 10),\(wert % 10)")
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(Farbe.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(name)
                .accessibilityValue("\(wert / 10),\(wert % 10)")
                schritt("plus", aus: wert >= oben, label: "\(name) erhöhen") { setze(min(oben, wert + 10)) }
            }
            .padding(4)
            .background(Farbe.surf, in: Capsule())
            .overlay(Capsule().strokeBorder(Farbe.line2, lineWidth: 1))
        }
        .frame(maxWidth: .infinity)
    }

    private func schritt(_ symbol: String, aus: Bool, label: String, aktion: @escaping () -> Void) -> some View {
        Button(action: aktion) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Farbe.ink)
                .frame(width: 40, height: 40)
                .background(Farbe.surf, in: Circle())
                .overlay(Circle().strokeBorder(Farbe.line2, lineWidth: 1))
        }
        .buttonStyle(.eintauchend(auf: Farbe.surf, klein: true, haptik: false))
        .disabled(aus)
        .opacity(aus ? 0.4 : 1)
        .accessibilityLabel(label)
    }
}

/// Ein Mitspieler als Chip mit X zum Entfernen (Buchen).
private struct Chip: View {
    let name: String
    var weg: (() -> Void)?
    var wegLabel: String?

    var body: some View {
        HStack(spacing: 2) {
            Text(name)
                .font(Schrift.text(.halbfett, 15))
                .foregroundStyle(Farbe.ink)
                .lineLimit(1)
            if let weg {
                Button(action: weg) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Farbe.muted)
                        .frame(width: 34, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(wegLabel ?? "Entfernen")
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, weg == nil ? 16 : 4)
        .frame(minHeight: 40)
        .background(Farbe.surf2, in: Capsule())
        .overlay(Capsule().strokeBorder(Farbe.line2, lineWidth: 1))
    }
}

/// Ein Mitspieler als Zeile (bestehendes Spiel): Initialen im Kreis, Name, optional ein X. `leer` ist ein freier Platz.
private struct SpielerZeile: View {
    let kuerzel: String
    let name: String
    var leer = false
    var weg: (() -> Void)?
    var wegLabel: String?

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if leer {
                    Image(systemName: "person.badge.plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Farbe.muted)
                        .frame(width: 36, height: 36)
                        .overlay(Circle().strokeBorder(Farbe.line2, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                } else {
                    Text(kuerzel)
                        .font(Schrift.display(.fett, Tokens.Schrift.kicker))
                        .dynamicTypeSize(...DynamicTypeSize.xLarge)
                        .foregroundStyle(Farbe.blueInk)
                        .frame(width: 36, height: 36)
                        .background(Farbe.blueSoft, in: Circle())
                }
            }
            .accessibilityHidden(true)
            Text(name)
                .font(leer ? Schrift.text(.normal, 16).italic() : Schrift.display(.halbfett, 16))
                .foregroundStyle(leer ? Farbe.muted : Farbe.ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let weg {
                Button(action: weg) {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Farbe.muted)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(wegLabel ?? "Entfernen")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, weg == nil ? 16 : 4)
        .frame(minHeight: 56)
        .background(leer ? Color.clear : Farbe.surf2, in: Capsule())
        .overlay {
            if leer {
                Capsule().strokeBorder(Farbe.line2, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            } else {
                Capsule().strokeBorder(Farbe.line, lineWidth: 1)
            }
        }
    }
}

// MARK: - Wer spielt mit?

/**
 * Mitspieler durch Tippen finden - rund 300 Mitglieder sind als Auswahlliste
 * am Telefon unbenutzbar. Das Suchfeld steht immer da; Gaeste kommen ueber
 * einen eigenen Verweis: sie kosten Geld, und das soll eine bewusste Handlung
 * sein. Beim Buchen stehen die Gewaehlten als Chips, am bestehenden Spiel als
 * Zeilen mit dem Bucher voran.
 */
private struct Mitspieler: View {
    /// Der Bucher als erste Zeile; ohne ihn (Buchen) stehen Chips.
    var kopf: (kuerzel: String, name: String)?
    let verzeichnis: [Mitglied]
    @Binding var mitglieder: [String]
    @Binding var gaeste: [String]
    let maxWeitere: Int
    /// Wie viele mitspielen, aus der Buchungsart: "1 weitere Person".
    let umfang: String
    let gastgebuehrCents: Int
    /// Von aussen gesetzt holt es den Fokus ins Suchfeld (gesperrter Buchen-Knopf).
    @Binding var suchen: Bool

    @State private var suche = ""
    @FocusState private var fokus: Bool

    private var voll: Bool { mitglieder.count + gaeste.count >= maxWeitere }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Feldname(text: "Wer spielt mit?", zusatz: umfang.isEmpty ? nil : umfang)
            if let kopf {
                VStack(spacing: 8) {
                    SpielerZeile(kuerzel: kopf.kuerzel, name: kopf.name)
                    ForEach(mitglieder, id: \.self) { id in
                        if let m = verzeichnis.first(where: { $0.id == id }) {
                            SpielerZeile(
                                kuerzel: PlaetzeLogik.initialen(m.vorname, m.nachname), name: m.name,
                                weg: { mitglieder.removeAll { $0 == id } }, wegLabel: "\(m.name) entfernen"
                            )
                        }
                    }
                    ForEach(Array(gaeste.enumerated()), id: \.offset) { i, g in
                        SpielerZeile(kuerzel: "G", name: g, weg: { gaeste.remove(at: i) }, wegLabel: "Gast \(i + 1) entfernen")
                    }
                }
                .padding(.bottom, 10)
            } else if !mitglieder.isEmpty || !gaeste.isEmpty {
                UmbruchStapel(abstand: 8, zeilenabstand: 8) {
                    ForEach(mitglieder, id: \.self) { id in
                        if let m = verzeichnis.first(where: { $0.id == id }) {
                            Chip(name: m.name, weg: { mitglieder.removeAll { $0 == id } }, wegLabel: "\(m.name) entfernen")
                        }
                    }
                    ForEach(Array(gaeste.enumerated()), id: \.offset) { i, g in
                        Chip(name: g, weg: { gaeste.remove(at: i) }, wegLabel: "Gast \(i + 1) entfernen")
                    }
                }
                .padding(.bottom, 10)
            }

            if voll {
                Text("Für diese Spielform sind alle Plätze besetzt.").leise()
            } else {
                suchfeld
                treffer
                Button { gaeste.append(gast) } label: {
                    Label(PlaetzeLogik.gastText(gebuehrCents: gastgebuehrCents), systemImage: "plus")
                        .font(Schrift.display(.halbfett, 15))
                        .foregroundStyle(Farbe.blueInk)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
                .accessibilityLabel(gastgebuehrCents > 0 ? "Gast hinzufügen, \(Geld.formatCents(gastgebuehrCents))" : "Gast hinzufügen")
            }

            if !gaeste.isEmpty && gastgebuehrCents > 0 {
                Text(PlaetzeLogik.gastHinweis(gebuehrCents: gastgebuehrCents)).leise()
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        .onChange(of: suchen) { _, neu in
            if neu {
                fokus = true
                suchen = false
            }
        }
    }

    private var suchfeld: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(Farbe.muted)
                .accessibilityHidden(true)
            TextField("", text: $suche, prompt: Text("Namen tippen …").foregroundColor(Farbe.muted))
                .font(Schrift.text(.normal, 16))
                .foregroundStyle(Farbe.ink)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .focused($fokus)
                .accessibilityLabel("Mitspieler suchen")
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 52)
        .background(Farbe.surf2, in: RoundedRectangle(cornerRadius: Tokens.Radius.feld))
        .overlay(
            RoundedRectangle(cornerRadius: Tokens.Radius.feld)
                .strokeBorder(fokus ? Farbe.blue : Farbe.line2, lineWidth: fokus ? 1.5 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { fokus = true }
    }

    @ViewBuilder private var treffer: some View {
        if !suche.trimmingCharacters(in: .whitespaces).isEmpty {
            let gefunden = PlaetzeLogik.treffer(suche, in: verzeichnis, ohne: mitglieder)
            if gefunden.isEmpty {
                Text("Niemand gefunden.").leise().padding(.top, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(gefunden.enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Farbe.line.frame(height: 1) }
                        Button {
                            mitglieder.append(m.id)
                            suche = ""
                        } label: {
                            Text("\(m.nachname ?? ""), \(m.vorname ?? "")")
                                .font(Schrift.text(.normal, 16))
                                .foregroundStyle(Farbe.ink)
                                .padding(.horizontal, 18)
                                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Farbe.line2, lineWidth: 1))
                .padding(.top, 8)
            }
        }
    }
}

// MARK: - Buchen

private struct BuchenInhalt: View {
    let modell: PlaetzeModell
    let courtId: String
    let platzName: String
    let tag: String
    let stunde: Int
    let kicker: String

    @State private var start: Int
    @State private var art: String
    @State private var mitglieder: [String] = []
    @State private var gaeste: [Gast] = []
    @State private var sucht = false
    @State private var filter = Suchfilter.offen
    @State private var suchen = false
    @State private var sperrenOffen = false
    @State private var suche = ""
    @State private var vorgang = Vorgang()
    @FocusState private var suchfokus: Bool
    @Environment(\.blattSchliessen) private var schliessen

    init(modell: PlaetzeModell, courtId: String, platzName: String, tag: String, stunde: Int, vorgabe: Int, kicker: String) {
        self.modell = modell
        self.courtId = courtId
        self.platzName = platzName
        self.tag = tag
        self.stunde = stunde
        self.kicker = kicker
        _start = State(initialValue: vorgabe)
        _art = State(initialValue: modell.arten.first?.schluessel ?? "einzel")
    }

    var body: some View {
        if let g = modell.gebucht {
            GebuchtAnsicht(gebucht: g, fertig: { schliessen() }, mitspieler: { modell.gebuchtOeffnen() })
                .transition(.opacity)
        } else {
            TimelineView(.periodic(from: .now, by: 60)) { buchen(jetzt: $0.date) }
        }
    }

    /**
     * Buchen als natives Formular (Apple HIG): Titel "Platz buchen" mit
     * "Abbrechen" in der Leiste, oben gross die Zeit, darunter gruppierte
     * Abschnitte. Unten fest die eine Hauptaktion.
     */
    private func buchen(jetzt: Date) -> some View {
        let m = modell
        let gewaehlt = m.arten.first { $0.schluessel == art }
        let info = gewaehlt?.info
        let dauer = gewaehlt?.dauerMinuten ?? 60
        let maxWeitere = max((gewaehlt?.maxSpieler ?? 2) - 1, 0)
        let frei = maxWeitere - mitglieder.count - gaeste.count
        let nochPlatz = frei > 0
        // Sind inzwischen alle Plaetze besetzt, ist der Schalter weg: Dann sucht auch die Buchung niemanden mehr.
        let sucht = sucht && nochPlatz
        let startzeiten = PlaetzeLogik.startzeiten(
            tag: tag, courtId: courtId, stunde: stunde, anzeige: m.anzeige, raster: m.raster, dauer: dauer,
            schluss: m.schluss, belegung: m.belegung, vorlauf: m.vorlauf, jetzt: jetzt
        )
        let verfuegbar = startzeiten.contains(start)
        let hinweis = !verfuegbar ? PlaetzeModell.nichtFrei : PlaetzeLogik.buchenHinweis(art: info, mitglieder: mitglieder.count, gaeste: gaeste.count, sucht: sucht)
        let haelften = Array(stride(from: stunde, to: stunde + m.anzeige, by: max(m.raster, 1)))
        let artWahl = Binding(get: { art }, set: { (neu: String) in
            art = neu
            let k = PlaetzeLogik.kuerze(
                mitglieder: mitglieder, gaeste: gaeste, maxPlayers: m.arten.first { $0.schluessel == neu }?.maxSpieler ?? 2
            )
            mitglieder = k.mitglieder
            gaeste = k.gaeste
        })

        let buchen = {
            let bestaetigung = Gebucht(
                titel: "\(Platzplan.nichtLeer(platzName) ?? "Der Platz") ist gebucht",
                zeile: [PlaetzeLogik.tagLang(tag), "\(Zeit.minutesToTime(start)) – \(Zeit.minutesToTime(start + dauer))"]
                    .compactMap { $0 }.joined(separator: " · "),
                art: [gewaehlt?.name, frei > 0 ? (frei == 1 ? "1 Platz ist noch frei" : "\(frei) Plätze sind noch frei") : nil]
                    .compactMap { $0 }.joined(separator: " · "),
                frei: frei > 0
            )
            m.buchen(
                vorgang, courtId: courtId, tag: tag, start: start, dauer: dauer, typ: art, mitglieder: mitglieder,
                gaeste: gaeste.map(\.name), suche: sucht ? filter : nil, bestaetigung: bestaetigung
            )
        }
        // Die Hauptaktion fest unten: "Platz 5 buchen", darunter die Regel zum Stornieren.
        let fuss = VStack(spacing: 8) {
            GrossKnopf(
                titel: PlaetzeLogik.buchenKnopf(platzName, sucht: sucht, frei: frei),
                gesperrt: !vorgang.gesperrt && (m.laeuft || hinweis != nil), vorgang: vorgang, aktion: buchen
            )
            .accessibilityHint(vorgang.fehler == nil ? hinweis ?? "" : "")
            Text("Stornieren geht bis Spielbeginn").font(.footnote).foregroundStyle(Farbe.muted)
        }

        return NavigationStack {
            VorgangSeite(vorgang: vorgang, alsListe: true, fuss: fuss) {

                // Kopf wie im Entwurf: blauer Kicker, die Zeit gross, darunter Platz und Tag; rechts rund ✕.
                Section {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Neue Buchung")
                                .font(.system(size: 13, weight: .bold))
                                .tracking(0.6)
                                .textCase(.uppercase)
                                .foregroundStyle(Farbe.blueInk)
                            Text("\(Zeit.minutesToTime(start)) – \(Zeit.minutesToTime(start + dauer))")
                                .font(.system(size: 40, weight: .heavy))
                                .monospacedDigit()
                                .foregroundStyle(Farbe.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .accessibilityAddTraits(.isHeader)
                            Text(PlaetzeLogik.blattUnterzeile(platzName, tag: tag)).font(.system(size: 17)).foregroundStyle(Farbe.ink2)
                        }
                        Spacer(minLength: 8)
                        RunderKnopf(symbol: "xmark", label: "Abbrechen", groesse: 34) {
                            schliessen()
                            vorgang.verlassen()
                        }
                        .environment(\.isEnabled, true)
                    }
                    .padding(.top, 8)
                    .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 4, trailing: Entwurf.rand))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }

                Section {
                    Segmente(
                        beschriftung: "Beginn",
                        optionen: haelften.map { ($0, Zeit.minutesToTime($0), !startzeiten.contains($0)) },
                        wert: $start
                    )
                    .padding(.vertical, 4)
                    .listRowSeparator(.hidden)
                    .gruppenZeile()
                } header: {
                    GruppenKopf(titel: "Beginn")
                } footer: {
                    // Der Grund am Knopf sagt mehr: Vielleicht steht dort die eigene Buchung.
                    if !verfuegbar && !m.laeuft && vorgang.fehler == nil { Text(PlaetzeModell.nichtFrei).foregroundStyle(Farbe.redInk) }
                }

                Section {
                    if m.arten.count <= 3 {
                        // Je Spielform eine Karte mit so vielen Personen, wie mitspielen duerfen.
                        HStack(spacing: 10) {
                            ForEach(m.arten, id: \.schluessel) { a in
                                SpielformKarte(
                                    name: a.name ?? a.schluessel,
                                    spieler: a.maxSpieler ?? 2,
                                    gewaehlt: a.schluessel == art
                                ) { artWahl.wrappedValue = a.schluessel }
                            }
                        }
                        // Platz fuer den Rand der Karten, sonst schneidet die Liste ihn ab.
                        .padding(2)
                        .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand - 2, bottom: 0, trailing: Entwurf.rand - 2))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    } else {
                        Picker("Spielform", selection: artWahl) {
                            ForEach(m.arten, id: \.schluessel) { Text($0.name ?? $0.schluessel).tag($0.schluessel) }
                        }
                        .pickerStyle(.menu)
                        .gruppenZeile()
                    }
                } header: {
                    GruppenKopf(titel: "Spielform")
                }

                mitspielerAbschnitt(
                    m, maxWeitere: maxWeitere, umfang: info.map(Platzplan.otherPlayersLabel) ?? "",
                    hinweis: m.laeuft || !verfuegbar ? nil : hinweis
                )

                if nochPlatz {
                    Section {
                        // Schalter gleitet an, die Einstellungen "Nur für …" klappen weich auf.
                        SuchKarte(sucht: $sucht.animation(Bewegung.weich))
                            .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 0, trailing: Entwurf.rand))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    if sucht {
                        Section {
                            NurFuer(filter: $filter)
                                .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 0, trailing: Entwurf.rand))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                        }
                    }
                }

                // Sperren ist die Ausnahme, nicht der Regelfall: abgesetzt am Ende.
                if m.darfPlaetze {
                    Section {
                        Button {
                            m.fensterFehler = nil
                            sperrenOffen = true
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "lock")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Farbe.ink2)
                                    .frame(width: 36, height: 36)
                                    .background(Farbe.chip, in: Circle())
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Stattdessen sperren").font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink)
                                    Text("Nur mit Platzrechten").font(.system(size: 14)).foregroundStyle(Farbe.ink2)
                                }
                                Spacer()
                                ZeilenPfeil()
                            }
                            .padding(14)
                            .overlay(RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 0, trailing: Entwurf.rand))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    } header: {
                        GruppenKopf(titel: "Platzwart")
                    }
                }
            }
            .listSectionSpacing(20)
            .scrollDismissesKeyboard(.interactively)
            .modifier(SucheImBild(fokus: suchfokus, text: suche))
            .onChange(of: [start, art, mitglieder, gaeste.map(\.id), sucht, filter] as [AnyHashable]) { vorgang.eingabeGeaendert() }
            // Ein Fehler beim Sperren, der erst nach "Zurück" kommt.
            .bestaetigung(Binding(get: { m.fensterFehler }, set: { m.fensterFehler = $0 }), ok: false)
            .navigationTitle("Neue Buchung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .navigationBar)
            // Sperren als Unterseite mit "‹ Zurück", wie Umsetzen in der Buchungskarte.
            .navigationDestination(isPresented: $sperrenOffen) {
                SperrAnsicht(modell: m, courtId: courtId, platzName: platzName, tag: tag, stunde: stunde, kicker: kicker)
            }
            .zurueckWischen()
        }
    }

    /// "Wer spielt mit?": Gewaehlte als Zeilen (wischen oder X entfernt), darunter das Suchfeld und "Gast hinzufügen".
    private func mitspielerAbschnitt(_ m: PlaetzeModell, maxWeitere: Int, umfang: String, hinweis: String?) -> some View {
        let verzeichnis = m.verzeichnis.filter { $0.id != m.meineId }
        let voll = mitglieder.count + gaeste.count >= maxWeitere
        let gefunden = suche.trimmingCharacters(in: .whitespaces).isEmpty
            ? [] : PlaetzeLogik.treffer(suche, in: verzeichnis, ohne: mitglieder)
        let frei = max(maxWeitere - mitglieder.count - gaeste.count, 0)
        return Section {
            // Wie im Entwurf: alle Plaetze als Kreise nebeneinander, "Du" gelb, freie gestrichelt mit +.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    SpielerKreis(art: .du, name: "bucht")
                    ForEach(mitglieder, id: \.self) { id in
                        if let mg = verzeichnis.first(where: { $0.id == id }) {
                            SpielerKreis(text: PlaetzeLogik.initialen(mg.vorname, mg.nachname), name: mg.vorname ?? mg.name,
                                         wegLabel: "\(mg.name) entfernen") { mitglieder.removeAll { $0 == id } }
                        }
                    }
                    ForEach(Array(gaeste.enumerated()), id: \.element.id) { i, g in
                        SpielerKreis(text: "G", name: "Gast", wegLabel: "Gast \(i + 1) entfernen") { gaeste.removeAll { $0.id == g.id } }
                    }
                    ForEach(0..<frei, id: \.self) { _ in
                        SpielerKreis(art: .frei, name: "frei") { suchfokus = true }
                    }
                }
                .padding(.vertical, 2)
            }
            .listRowInsets(EdgeInsets(top: 4, leading: Entwurf.rand, bottom: 8, trailing: Entwurf.rand))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .id(SucheImBild.marke)
            if maxWeitere > 0 && !voll {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Farbe.muted).accessibilityHidden(true)
                    SuchEingabe(text: $suche, platzhalter: "Name suchen …", bedienName: "Mitspieler suchen")
                        .textInputAutocapitalization(.words)
                        .focused($suchfokus)
                }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .feldRand(aktiv: suchfokus)
                .listRowInsets(EdgeInsets(top: 4, leading: Entwurf.rand, bottom: 4, trailing: Entwurf.rand))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                if !suche.trimmingCharacters(in: .whitespaces).isEmpty && gefunden.isEmpty {
                    Text("Niemand gefunden.").foregroundStyle(Farbe.muted).gruppenZeile()
                }
                ForEach(gefunden, id: \.id) { mg in
                    Button {
                        mitglieder.append(mg.id)
                        suche = ""
                    } label: {
                        HStack {
                            Text("\(mg.nachname ?? ""), \(mg.vorname ?? "")").foregroundStyle(Farbe.ink)
                            Spacer()
                            Image(systemName: "plus.circle.fill").foregroundStyle(Farbe.blue).accessibilityHidden(true)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .gruppenZeile()
                }
                Button { gaeste.append(Gast()) } label: {
                    Label(PlaetzeLogik.gastMitbringen(gebuehrCents: m.gastgebuehr), systemImage: "plus")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Farbe.blueInk)
                }
                .buttonStyle(.eintauchend(auf: nil, klein: true, haptik: false))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .accessibilityLabel(m.gastgebuehr > 0 ? "Gast hinzufügen, \(Geld.formatCents(m.gastgebuehr))" : "Gast hinzufügen")
            }
        } header: {
            GruppenKopf(titel: "Spieler", zusatz: frei == 0 ? nil : (frei == 1 ? "noch 1 frei" : "noch \(frei) frei"))
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                // Was zum Buchen noch fehlt - neutral, es ist kein Fehler; solange ist ✓ gesperrt.
                if let hinweis { Text(hinweis).foregroundStyle(Farbe.ink2) }
                if !gaeste.isEmpty && m.gastgebuehr > 0 {
                    Text(PlaetzeLogik.gastHinweis(gebuehrCents: m.gastgebuehr)).foregroundStyle(Farbe.muted)
                }
            }
        }
    }

    private func personZeile(_ kuerzel: String, _ name: String, label: String, weg: @escaping () -> Void) -> some View {
        PersonZeile(kuerzel: kuerzel, name: name, weg: weg, wegLabel: label)
    }
}

/// Beim Suchen rueckt die Zeile mit der Marke nach oben: Feld und Treffer stehen dann ueber Knopf und Tastatur.
private struct SucheImBild: ViewModifier {
    static let marke = "mitspielersuche"

    @Environment(\.accessibilityReduceMotion) private var ruhig
    let fokus: Bool
    let text: String

    func body(content: Content) -> some View {
        ScrollViewReader { leser in
            content.task(id: [fokus ? "an" : "aus", text]) {
                guard fokus else { return }
                // Erst wenn die Tastatur steht und die Treffer in der Liste sind, stimmt der Platz.
                try? await Task.sleep(for: .milliseconds(text.isEmpty ? 400 : 50))
                guard !Task.isCancelled else { return }
                withAnimation(ruhig ? nil : .snappy) { leser.scrollTo(Self.marke, anchor: .top) }
            }
        }
    }
}

/// Eine Person: Initialen im Kreis, Name; zum Entfernen links ein rotes ⊖ wie in Kontakte.
private struct PersonZeile: View {
    let kuerzel: String
    let name: String
    var neu = false
    var zusatz: String?
    var weg: (() -> Void)?
    var wegLabel: String?

    var body: some View {
        HStack(spacing: 12) {
            if let weg {
                Button(action: weg) {
                    Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Farbe.red)
                }
                .buttonStyle(.eintauchend(auf: nil, klein: true, haptik: false))
                .accessibilityLabel(wegLabel ?? "\(name) entfernen")
            }
            NamensKreis(text: kuerzel, art: kuerzel == "Du" ? .du : .andere, groesse: 38)
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            Text(name).font(.system(size: 17)).foregroundStyle(Farbe.ink).lineLimit(1)
                // Die Linie beginnt beim Namen, nicht an den Initialen.
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            if neu { ZeichnenderHaken(farbe: Farbe.greenInk, groesse: 18, dauer: 0.22, verzug: 0) }
            Spacer(minLength: 0)
            if let zusatz { Text(zusatz).font(.system(size: 15)).foregroundStyle(Farbe.ink2) }
        }
        .padding(.vertical, 2)
        .gruppenZeile()
    }
}

/**
 * Sperren statt buchen: eine Unterseite des Buchungsfensters. Gesperrt wird
 * der ganze Anzeigeblock; Kategorie als Menue, Grund als Feld. ✓ sperrt;
 * liegen Buchungen im Weg, fragt ein Action Sheet, ob sie verdraengt werden.
 */
private struct SperrAnsicht: View {
    let modell: PlaetzeModell
    let courtId: String
    let platzName: String
    let tag: String
    let stunde: Int
    let kicker: String

    @State private var grund = ""
    @State private var art: String
    @State private var kollisionen: Int?

    init(modell: PlaetzeModell, courtId: String, platzName: String, tag: String, stunde: Int, kicker: String) {
        self.modell = modell
        self.courtId = courtId
        self.platzName = platzName
        self.tag = tag
        self.stunde = stunde
        self.kicker = kicker
        // Vorgabe bleibt die Platzpflege; sonst die erste Kategorie.
        _art = State(initialValue: modell.blockungsarten.first { $0.schluessel == "platzpflege" }?.schluessel
            ?? modell.blockungsarten.first?.schluessel ?? "platzpflege")
    }

    var body: some View {
        let m = modell
        let bis = stunde + m.anzeige
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Zeit.minutesToTime(stunde)) – \(Zeit.minutesToTime(bis))")
                        .font(.largeTitle.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Farbe.ink)
                    Text(kicker).font(.subheadline).foregroundStyle(Farbe.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            .listRowBackground(Color.clear)
            Section {
                Picker("Kategorie", selection: Binding(get: { art }, set: { art = $0; kollisionen = nil })) {
                    ForEach(m.blockungsarten, id: \.schluessel) { Text($0.name ?? $0.schluessel).tag($0.schluessel) }
                }
                .pickerStyle(.menu)
                .gruppenZeile()
                RahmenFeld(label: "Grund", text: $grund, bedienName: "Grund der Sperrung", hinweis: "Freiwillig, z. B. nach Regen")
                    .feldZeile()
            } footer: {
                Text("Gesperrt wird \(Zeit.minutesToTime(stunde))–\(Zeit.minutesToTime(bis)) Uhr auf \(platzName).")
                    .foregroundStyle(Farbe.muted)
            }
        }
        .gruppenListe()
        .listSectionSpacing(20)
        .scrollDismissesKeyboard(.interactively)
        .platzUnterFeld()
        // Fehler unten statt oben in der Liste: die Aktion sitzt oben im ✓, gerollt ist oft weit nach unten.
        .bestaetigung(Binding(get: { m.fensterFehler }, set: { m.fensterFehler = $0 }), ok: false)
        .navigationTitle("Platz sperren")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if m.laeuft {
                    ProgressView()
                } else {
                    Button { sperren(verdraengen: false) } label: { Image(systemName: "checkmark") }
                        .accessibilityLabel("Sperren")
                }
            }
        }
        .confirmationDialog(
            kollisionen.map(PlaetzeLogik.imWegText) ?? "",
            isPresented: Binding(get: { kollisionen != nil }, set: { if !$0 { kollisionen = nil } }),
            titleVisibility: .visible
        ) {
            if let n = kollisionen {
                Button(PlaetzeLogik.verdraengenText(n), role: .destructive) { sperren(verdraengen: true) }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .onDisappear { m.fensterFehler = nil }
    }

    private func sperren(verdraengen: Bool) {
        let bis = stunde + modell.anzeige
        Task {
            kollisionen = await modell.sperren(
                courtId: courtId, tag: tag, von: stunde, bis: bis, typ: art, grund: grund, verdraengen: verdraengen
            )
        }
    }
}

// MARK: - Bearbeiten, Mitspielen, Stornieren

/**
 * Eine bestehende Buchung, Sperrung oder ein Training als Karte - nach dem
 * Vorbild der Karten-App (Blatt mit halber und ganzer Hoehe, Aktionsreihe)
 * und der Kontakte-App (Bearbeiten in derselben Ansicht: ✕ verwirft, ✓
 * speichert). Stornieren fragt per Action Sheet, mit Grund per Alert.
 */
private struct VerwaltenInhalt: View {
    @State private var absage = Vorgang()
    @State private var beitritt = Vorgang()
    /// Der ✓ im Kopf, beim Bearbeiten und beim Umsetzen.
    @State private var speichern = Vorgang()
    /// Womit die Eingaben verglichen werden. Weicht er von `b` ab, zeigt die Karte noch den alten Stand.
    @State private var stand: Kartenstand
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @Environment(\.blattSchliessen) private var schliessen
    let modell: PlaetzeModell
    let b: TagesBelegung
    let tag: String
    let kicker: String

    @State private var mitglieder: [String]
    @State private var gaeste: [Gast]
    @State private var sucht: Bool
    /// "Nur für …" der Suche, beim Oeffnen aus tagesplan
    @State private var filter: Suchfilter
    @State private var bearbeiten = false
    @State private var umsetzOffen = false
    @State private var sperreOffen = false
    @State private var stornoFragen = false
    @State private var austragenFragen = false
    @State private var grundFragen = false
    @State private var verwerfenFragen = false
    @State private var grund = ""
    @State private var suche = ""
    @State private var hoehe: PresentationDetent = .medium
    @FocusState private var suchfokus: Bool
    /// Einmal beim Oeffnen: die Uhr soll nicht unter dem Finger Knoepfe wegnehmen.
    @State private var jetzt = Date()

    init(modell: PlaetzeModell, b: TagesBelegung, tag: String, kicker: String) {
        self.modell = modell
        self.b = b
        self.tag = tag
        self.kicker = kicker
        _stand = State(initialValue: Kartenstand(b))
        _mitglieder = State(initialValue: (b.spielerIds ?? []).compactMap { $0 })
        _gaeste = State(initialValue: (b.gaeste ?? []).compactMap { $0 }.map { Gast(name: $0) })
        _sucht = State(initialValue: b.suchtMitspieler == true)
        _filter = State(initialValue: b.suchfilter)
    }

    private var zeit: String {
        "\(Zeit.minutesToTime(Zeit.minutesOf(b.beginn))) – \(Zeit.minutesToTime(Zeit.minutesOf(b.ende)))"
    }

    var body: some View {
        let v = Verwalten(b, darfPlaetze: modell.darfPlaetze, jetzt: jetzt)
        karte(v)
        .presentationDetents(umsetzOffen || sperreOffen ? [.large] : [.medium, .large], selection: $hoehe)
        // Beim Bearbeiten nicht versehentlich wegwischen; ✕ fragt nach, wenn etwas geaendert ist.
        .interactiveDismissDisabled(bearbeiten)
        .onChange(of: umsetzOffen || sperreOffen || bearbeiten) { _, gross in
            if gross { hoehe = .large }
        }
        #if DEBUG
        // Fuer Bildschirmfotos per simctl: `-TCMBearbeiten` oeffnet die Karte gleich zum Bearbeiten.
        // `-TCMUmsetzen` und `-TCMSperre` oeffnen die Unterseiten (nur mit Platzrechten).
        .onAppear {
            let argumente = ProcessInfo.processInfo.arguments
            if argumente.contains("-TCMBearbeiten") { bearbeiten = true }
            if argumente.contains("-TCMUmsetzen") { umsetzOffen = true }
            if argumente.contains("-TCMSperre") { sperreOffen = true }
        }
        #endif
    }

    // MARK: Ableitungen

    private func vorher() -> (mitglieder: [String], gaeste: [String]) {
        ((b.spielerIds ?? []).compactMap { $0 }, (b.gaeste ?? []).compactMap { $0 })
    }

    private var eingaben: Kartenstand {
        Kartenstand(besetzung: Besetzung(mitglieder, gaeste.map(\.name)), suche: sucht ? filter : nil)
    }

    private func verwerfen() {
        guard stand == Kartenstand(b) else { return schliessen() }
        let (m, g) = vorher()
        mitglieder = m
        gaeste = g.map { Gast(name: $0) }
        sucht = b.suchtMitspieler == true
        filter = b.suchfilter
        suche = ""
        bearbeiten = false
        speichern.vergiss()
    }

    private func titel(_ v: Verwalten) -> String {
        v.serientermin ? "Training" : v.nurStorno ? "Sperrung" : "Buchung"
    }

    // MARK: Karte

    private func karte(_ v: Verwalten) -> some View {
        let m = modell
        let eigen = b.istEigene == true
        // Ohne Namen keine Spieler und kein Bearbeiten: Speichern ersetzt die ganze Besetzung, auch die nicht gezeigte.
        let kannBearbeiten = !v.nurStorno && v.darfVerwalten && !v.namenVerborgen
        let gesuchtZeile = kannBearbeiten && ((b.frei ?? 0) > 0 || b.suchtMitspieler == true)
        let mitspielen = v.kannMitspielen && !bearbeiten
        let fuss = !mitspielen ? nil : VStack(spacing: 8) {
            GrossKnopf(titel: "Mitspielen", gesperrt: !beitritt.gesperrt && ruht, vorgang: beitritt) {
                speichern.vergiss()
                m.beitreten(beitritt, b.belegungId)
            }
            Text("Hier fehlt noch jemand. Ein Tipp genügt.").font(.footnote).foregroundStyle(Farbe.muted)
        }

        return NavigationStack {
            VorgangSeite(vorgang: beitritt, imInhalt: absage, imKopf: speichern, alsListe: true, fuss: fuss) {
                kopf(v, eigen: eigen)
                if !bearbeiten { aktionen(v) }
                if !v.nurStorno && !v.namenVerborgen { spieler(v, kannBearbeiten: kannBearbeiten) }
                if !v.nurStorno { details(v, gesuchtZeile: gesuchtZeile) }
                if (v.darfVerwalten || v.kannAustragen) && !bearbeiten {
                    let austragen = SpieleLogik.rueckfrage(.austragen)
                    Section {
                        MitGrund(vorgang: absage) {
                            // Rot getoent wie im Entwurf: die Gefahr sieht man, bevor man liest.
                            VorgangKnopf(
                                titel: v.kannAustragen ? SpieleLogik.aktionText(.austragen) : v.stornoText(bestaetigen: false),
                                vorne: Farbe.redInk, hinten: Farbe.red.opacity(0.1), getoent: true,
                                gesperrt: !absage.gesperrt && ruht, federt: false, vorgang: absage
                            ) {
                                m.fensterFehler = nil
                                speichern.vergiss()
                                if v.kannAustragen { austragenFragen = true } else if v.grundNoetig || v.serientermin { grundFragen = true } else { stornoFragen = true }
                            }
                            // Am Knopf: Unter iOS 26 erscheint die Rueckfrage dort, wo der Modifier haengt.
                            .confirmationDialog(
                                "\(v.stornoText(bestaetigen: false))?", isPresented: $stornoFragen, titleVisibility: .visible
                            ) {
                                Button(v.stornoText(bestaetigen: false), role: .destructive) { ausfuehren(v) }
                            }
                            .confirmationDialog(austragen.titel, isPresented: $austragenFragen, titleVisibility: .visible) {
                                Button(austragen.knopf, role: .destructive) { m.austragen(absage, b.belegungId) }
                            } message: {
                                Text(austragen.text)
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 0, trailing: Entwurf.rand))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    } footer: {
                        if v.kannAustragen {
                            Text("Austragen geht bis Spielbeginn").foregroundStyle(Farbe.muted).frame(maxWidth: .infinity)
                        } else if eigen && !v.nurStorno && !v.laeuftSchon {
                            Text("Stornieren geht bis Spielbeginn").foregroundStyle(Farbe.muted).frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .listSectionSpacing(20)
            .scrollDismissesKeyboard(.interactively)
            .modifier(SucheImBild(fokus: suchfokus, text: suche))
            // Wie im Entwurf ohne Titel in der Leiste; die Zeit steht gross darunter.
            .navigationTitle(bearbeiten ? "Bearbeiten" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { leiste(v, kannBearbeiten: kannBearbeiten) }
            // Umsetzen und Sperrung bearbeiten als Unterseiten der Karte, mit "‹ Zurück" wie in Einstellungen.
            .navigationDestination(isPresented: Binding(get: { umsetzOffen && v.kannUmsetzen }, set: { umsetzOffen = $0 })) {
                UmsetzAnsicht(modell: modell, umsetzen: speichern, b: b, planTag: tag, jetzt: jetzt, bisher: "\(kicker), \(zeit)")
            }
            .navigationDestination(isPresented: Binding(get: { sperreOffen && v.kannSperreAendern }, set: { sperreOffen = $0 })) {
                SperreBearbeiten(modell: modell, sperre: b, tag: tag)
            }
            // Eine Sperrung speichert der Haken auf ihrer Unterseite. Wer schon zurueck ist, sieht den Fehler hier.
            .safeAreaInset(edge: .bottom) {
                if let fehler = m.fensterFehler {
                    FehlerText(text: fehler).padding(.horizontal, Entwurf.rand).padding(.top, 12).padding(.bottom, 6).background(Farbe.bg)
                }
            }
            .zurueckWischen()
        }
        .vorgangImKopf(speichern)
        .onChange(of: eingaben) { if !speichern.gesperrt { speichern.eingabeGeaendert() } }
        .alert(v.stornoText(bestaetigen: false), isPresented: $grundFragen) {
            TextField(v.grundNoetig ? "Grund" : "Grund (freiwillig)", text: $grund)
            Button(v.stornoText(bestaetigen: false), role: .destructive) {
                if v.grundNoetig && grund.trimmingCharacters(in: .whitespaces).isEmpty {
                    guard let lauf = absage.starte() else { return }
                    absage.gescheitert(lauf, Fehlschlag(text: "Bitte gib einen Grund an – er steht in der Nachricht an die Betroffenen."))
                } else {
                    ausfuehren(v)
                }
            }
            Button("Abbrechen", role: .cancel) { grund = "" }
        } message: {
            Text(v.serientermin ? "z. B. Ferien" : "Der Grund steht in der Nachricht an die Betroffenen.")
        }
    }

    private func ausfuehren(_ v: Verwalten) {
        let m = modell
        if v.serientermin {
            m.terminAbsagen(absage, b.belegungId, grund: grund)
        } else if v.nurStorno {
            m.sperreAufheben(absage, b.belegungId)
        } else {
            m.stornieren(absage, b.belegungId, grund: grund)
        }
    }

    /// Eins nach dem anderen: Laeuft etwas oder ist es gerade gelungen, ruht der Rest der Karte.
    private var ruht: Bool { modell.laeuft || absage.gesperrt || beitritt.gesperrt || speichern.gesperrt }

    // MARK: Leiste: ✕ links, rechts "Bearbeiten" bzw. ✓

    @ToolbarContentBuilder
    private func leiste(_ v: Verwalten, kannBearbeiten: Bool) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button {
                // Schon abgeschickt: Zu verwerfen gibt es dann nichts mehr.
                if !bearbeiten || speichern.gesperrt {
                    schliessen()
                    absage.verlassen()
                    beitritt.verlassen()
                    speichern.verlassen()
                } else if eingaben != stand {
                    verwerfenFragen = true
                } else {
                    verwerfen()
                }
            } label: {
                Image(systemName: "xmark")
            }
            .accessibilityLabel(bearbeiten && !speichern.gesperrt ? "Abbrechen" : "Schließen")
            .confirmationDialog("Änderungen verwerfen?", isPresented: $verwerfenFragen, titleVisibility: .visible) {
                Button("Änderungen verwerfen", role: .destructive) { verwerfen() }
                Button("Weiter bearbeiten", role: .cancel) {}
            }
        }
        if bearbeiten {
            ToolbarItem(placement: .confirmationAction) {
                if ruht {
                    ProgressView()
                } else {
                    Button {
                        if eingaben == stand { return verwerfen() }
                        modell.bearbeitungSpeichern(speichern, b, alt: stand, neu: eingaben) { stand = $0 }
                    } label: {
                        Image(systemName: "checkmark")
                    }
                    .tint(Farbe.blue)
                    .disabled(speichern.knopfZu)
                    .accessibilityLabel("Fertig")
                }
            }
        } else if kannBearbeiten || v.kannSperreAendern {
            ToolbarItem(placement: .primaryAction) {
                Button("Bearbeiten") {
                    modell.fensterFehler = nil
                    absage.vergiss()
                    beitritt.vergiss()
                    speichern.vergiss()
                    if v.kannSperreAendern { sperreOffen = true } else { bearbeiten = true }
                }
                .disabled(ruht)
            }
        }
    }

    // MARK: Kopf

    private func kopf(_ v: Verwalten, eigen: Bool) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                // Gelb heisst "deins"; hellblau: hier wird noch jemand gesucht. Wie im Entwurf ueber der Zeit.
                Group {
                    if eigen && !v.nurStorno {
                        DeinMarker("Dein Spiel")
                    } else if b.binDabei == true {
                        DeinMarker("Du bist dabei")
                    } else if Verwalten.suchtText(b) != nil {
                        // Nach dem Einschalten gleitet die Marke in die Karte.
                        BlaueMarke("Mitspieler gesucht")
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                }
                .animation(Bewegung.feder, value: Verwalten.suchtText(b) != nil)
                let storniert = absage.bestaetigt
                Text(zeit)
                    .font(.system(size: 40, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(storniert ? Farbe.muted : Farbe.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    // Nach dem Stornieren zieht sich ein Strich durch die Uhrzeit.
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(Farbe.muted)
                                .frame(width: storniert ? g.size.width : 0, height: 3)
                                .position(x: (storniert ? g.size.width : 0) / 2, y: g.size.height / 2)
                        }
                        .animation(ruhig ? nil : .easeOut(duration: 0.25), value: storniert)
                        .accessibilityHidden(true)
                    }
                    .accessibilityAddTraits(.isHeader)
                Text(PlaetzeLogik.blattUnterzeile(kicker.components(separatedBy: " · ").first ?? "", tag: tag)).font(.system(size: 17)).foregroundStyle(Farbe.ink2)
                Label(v.untertitel, systemImage: v.nurStorno && !v.serientermin ? "lock.fill" : v.serientermin ? "repeat" : "tennis.racket")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                if v.nurStorno && !v.serientermin, let g = Platzplan.blockingLabel(titel: b.titel, artName: b.artName).grund {
                    Text(g).font(.footnote).foregroundStyle(Farbe.muted)
                }
                if v.nurStorno && !v.serientermin && b.artSchluessel == "platzpflege" {
                    Vereinsbild(motiv: .pflege, format: 3.5)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .padding(.top, 8)
                }
                if modell.darfPlaetze && !eigen && !v.nurStorno {
                    Text("Du bearbeitest eine fremde Buchung mit Platzrechten.").font(.footnote).foregroundStyle(Farbe.muted)
                }
                if v.laeuftSchon && !v.nurStorno {
                    Text("Die Spielzeit läuft bereits – Änderungen nur mit Platzrechten.").font(.footnote).foregroundStyle(Farbe.muted)
                }
            }
            .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 4, trailing: Entwurf.rand))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    // MARK: Aktionsreihe wie in Karten

    @ViewBuilder private func aktionen(_ v: Verwalten) -> some View {
        let teilen = !v.nurStorno
        if teilen || v.kannUmsetzen {
            Section {
                HStack(spacing: 10) {
                    if teilen {
                        ShareLink(item: "Tennis: \(kicker), \(zeit) Uhr") {
                            aktionsKnopf("Teilen", symbol: "square.and.arrow.up")
                        }
                    }
                    if v.kannUmsetzen {
                        Button {
                            modell.fensterFehler = nil
                            speichern.vergiss()
                            umsetzOffen = true
                        } label: {
                            aktionsKnopf("Umsetzen", symbol: "arrow.left.arrow.right")
                        }
                        .disabled(ruht)
                    }
                }
                .buttonStyle(Eintauchend(form: aktionsForm, grund: Farbe.blueSoft))
                .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 0, trailing: Entwurf.rand))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
    }

    private let aktionsForm = RoundedRectangle(cornerRadius: 16, style: .continuous)

    private func aktionsKnopf(_ text: String, symbol: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol).font(.body.weight(.semibold))
            Text(text).font(.footnote.weight(.semibold)).lineLimit(1)
        }
        .foregroundStyle(Farbe.blueInk)
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Farbe.blueSoft, in: aktionsForm)
    }

    // MARK: Spieler

    private func spieler(_ v: Verwalten, kannBearbeiten: Bool) -> some View {
        let m = modell
        let eigen = b.istEigene == true
        let art = m.arten.first { $0.schluessel == b.artSchluessel }
        let maxWeitere = max((art?.maxSpieler ?? 4) - 1, 0)
        let verzeichnis = m.verzeichnis.filter { $0.id != b.bucherId }
        let voll = mitglieder.count + gaeste.count >= maxWeitere
        let gefunden = suche.trimmingCharacters(in: .whitespaces).isEmpty
            ? [] : PlaetzeLogik.treffer(suche, in: verzeichnis, ohne: mitglieder)
        let umfang = art.map { Platzplan.otherPlayersLabel($0.info) }

        let fremd = !eigen && b.binDabei != true && !bearbeiten
        let leute = ([b.bucherName ?? ""] + (b.spieler ?? []).compactMap { $0 }).filter { !$0.isEmpty }
            .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return Section {
            if fremd {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(leute, id: \.self) { n in
                            SpielerKreis(text: PlaetzeLogik.initialen(name: n), name: n.split(separator: " ").first.map(String.init) ?? n)
                        }
                        ForEach(0..<max(b.frei ?? 0, 0), id: \.self) { _ in SpielerKreis(art: .frei, name: "frei") }
                    }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: Entwurf.rand, bottom: 4, trailing: Entwurf.rand))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            } else {
            personZeile(
                eigen ? "Du" : PlaetzeLogik.initialen(name: b.bucherName),
                eigen ? "Du" : (b.bucherName ?? "Bucher"),
                zusatz: "hat gebucht"
            )
            if bearbeiten {
                ForEach(mitglieder, id: \.self) { id in
                    let name = verzeichnis.first(where: { $0.id == id })?.name ?? "Mitglied"
                    PersonZeile(kuerzel: PlaetzeLogik.initialen(name: name), name: name, neu: !vorher().mitglieder.contains(id), weg: { mitglieder.removeAll { $0 == id } })
                }
                ForEach(Array(gaeste.enumerated()), id: \.element.id) { i, g in
                    PersonZeile(kuerzel: "G", name: g.name, neu: i >= vorher().gaeste.count, weg: { gaeste.removeAll { $0.id == g.id } })
                }
                if !voll {
                    HStack(spacing: 10) {
                        Image(systemName: "magnifyingglass").foregroundStyle(Farbe.muted).accessibilityHidden(true)
                        SuchEingabe(text: $suche, platzhalter: "Mitspieler hinzufügen …", bedienName: "Mitspieler suchen")
                            .textInputAutocapitalization(.words)
                            .focused($suchfokus)
                    }
                    .gruppenZeile()
                    .id(SucheImBild.marke)
                    if !suche.trimmingCharacters(in: .whitespaces).isEmpty && gefunden.isEmpty {
                        Text("Niemand gefunden.").foregroundStyle(Farbe.muted).gruppenZeile()
                    }
                    ForEach(gefunden, id: \.id) { mg in
                        Button {
                            mitglieder.append(mg.id)
                            suche = ""
                        } label: {
                            HStack {
                                Text("\(mg.nachname ?? ""), \(mg.vorname ?? "")").foregroundStyle(Farbe.ink)
                                Spacer()
                                Image(systemName: "plus.circle.fill").foregroundStyle(Farbe.blue).accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .gruppenZeile()
                    }
                    Button { gaeste.append(Gast()) } label: {
                        Label(PlaetzeLogik.gastText(gebuehrCents: m.gastgebuehr), systemImage: "plus.circle.fill")
                            .foregroundStyle(Farbe.blueInk)
                    }
                    .buttonStyle(.eintauchend(auf: nil, klein: true, haptik: false))
                    .gruppenZeile()
                }
            } else if !eigen && b.binDabei != true {
                // Fremdes Spiel wie im Entwurf: alle als Kreise nebeneinander, freie gestrichelt.
                EmptyView()
            } else {
                ForEach(Array((b.spieler ?? []).compactMap { $0 }.enumerated()), id: \.offset) { _, p in
                    personZeile(PlaetzeLogik.initialen(name: p), p)
                }
                ForEach(0..<max(b.frei ?? 0, 0), id: \.self) { _ in
                    HStack(spacing: 12) {
                        Image(systemName: "person.badge.plus")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Farbe.muted)
                            .frame(width: 38, height: 38)
                            .overlay(Circle().strokeBorder(Farbe.line2, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                            .accessibilityHidden(true)
                        Text("frei").font(.system(size: 17)).foregroundStyle(Farbe.muted)
                            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
                    }
                    .padding(.vertical, 2)
                    .gruppenZeile()
                }
            }
            }
        } header: {
            GruppenKopf(titel: "Spieler", zusatz: bearbeiten ? umfang : (fremd ? SpieleLogik.besetzungKurz(dabei: leute.count, frei: b.frei ?? 0) : nil))
        } footer: {
            if bearbeiten && !gaeste.isEmpty && m.gastgebuehr > 0 {
                Text(PlaetzeLogik.gastHinweis(gebuehrCents: m.gastgebuehr)).foregroundStyle(Farbe.muted)
            }
        }
    }

    private func personZeile(_ kuerzel: String, _ name: String, zusatz: String? = nil, weg: (() -> Void)? = nil) -> some View {
        PersonZeile(kuerzel: kuerzel, name: name, zusatz: zusatz, weg: weg)
    }

    // MARK: Details

    @ViewBuilder private func details(_ v: Verwalten, gesuchtZeile: Bool) -> some View {
        let sucheText = Verwalten.suchtText(b)
        if b.istEigene != true && b.binDabei != true && !bearbeiten {
            // Fremdes Spiel wie im Entwurf: die Spielform steht im Kopf, hier nur, wer gesucht wird.
            if b.suchtMitspieler == true {
                Section {
                    FlussLayout(abstand: 8) {
                        ForEach(PlaetzeLogik.gesuchtKapseln(b.suchfilter), id: \.self) { t in
                            Text(t)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Farbe.blueInk)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 34)
                                .background(Farbe.blueSoft, in: Capsule())
                        }
                    }
                    .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 0, trailing: Entwurf.rand))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } header: {
                    GruppenKopf(titel: "Gesucht")
                }
            }
        } else {
        Section {
            HStack {
                Text("Spielform").foregroundStyle(Farbe.ink)
                Spacer()
                Text(b.artName ?? "–").foregroundStyle(Farbe.muted)
            }
            .gruppenZeile()
            if bearbeiten && gesuchtZeile {
                Toggle("Mitspieler gesucht", isOn: $sucht.animation(Bewegung.weich))
                    .tint(Farbe.blue)
                    .gruppenZeile()
            } else if gesuchtZeile || b.suchtMitspieler == true {
                HStack {
                    Text("Mitspieler gesucht").foregroundStyle(Farbe.ink)
                    Spacer()
                    Text(b.suchtMitspieler == true ? (b.suchfilter.kurztext ?? "Ja") : "Nein").foregroundStyle(Farbe.muted)
                }
                .gruppenZeile()
            }
        } header: {
            GruppenKopf(titel: "Details")
        } footer: {
            if bearbeiten && gesuchtZeile {
                Text("Dein Spiel erscheint unter „Offene Spiele“. Wer mag, trägt sich selbst ein.").foregroundStyle(Farbe.muted)
            } else if let sucheText {
                Text(sucheText).foregroundStyle(Farbe.muted)
            }
        }
        }
        if bearbeiten && gesuchtZeile && sucht {
            Section {
                NurFuer(filter: $filter)
                    .listRowInsets(EdgeInsets(top: 0, leading: Entwurf.rand, bottom: 0, trailing: Entwurf.rand))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
    }
}

// MARK: - Sperrung bearbeiten

/**
 * Zeit, Plaetze, Kategorie und Grund einer Sperrung - eine Unterseite der
 * Karte wie in Einstellungen: Plaetze mit Haken, Zeiten und Kategorie als
 * Menue. ✓ speichert; liegen Buchungen im Weg, fragt ein Action Sheet, ob
 * sie verdraengt werden sollen. Der Tag bleibt der des Plans.
 */
private struct SperreBearbeiten: View {
    let modell: PlaetzeModell
    let sperre: TagesBelegung
    let tag: String

    @State private var plaetze: [String]
    @State private var von: Int
    @State private var bis: Int
    @State private var art: String
    @State private var grund: String
    @State private var kollisionen: Int?

    init(modell: PlaetzeModell, sperre: TagesBelegung, tag: String) {
        self.modell = modell
        self.sperre = sperre
        self.tag = tag
        let zeit = Platzplan.sperrZeit(sperre)
        _plaetze = State(initialValue: [sperre.platzId])
        _von = State(initialValue: zeit.von)
        _bis = State(initialValue: zeit.bis)
        // Eine abgeschaltete Kategorie bleibt waehlbar, solange die Sperrung sie traegt.
        _art = State(initialValue: sperre.artSchluessel ?? modell.blockungsarten.first?.schluessel ?? "platzpflege")
        _grund = State(initialValue: Platzplan.nichtLeer(sperre.titel) ?? "")
    }

    var body: some View {
        let m = modell
        let schritt = max(m.raster, 1)
        var arten = m.blockungsarten.map { (wert: $0.schluessel, label: $0.name ?? $0.schluessel) }
        if let code = sperre.artSchluessel, !arten.contains(where: { $0.wert == code }) {
            arten.insert((code, sperre.artName ?? code), at: 0)
        }
        return List {
            Section {
                ForEach(m.plaetze) { p in
                    let aktiv = plaetze.contains(p.id)
                    Button {
                        if aktiv { plaetze.removeAll { $0 == p.id } } else { plaetze.append(p.id) }
                        kollisionen = nil
                    } label: {
                        HStack {
                            Text(p.name ?? p.kurzname ?? "").foregroundStyle(Farbe.ink)
                            Spacer()
                            if aktiv { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Farbe.blue) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .gruppenZeile()
                    .accessibilityAddTraits(aktiv ? [.isSelected] : [])
                }
            } header: {
                GruppenKopf(titel: "Plätze")
            } footer: {
                if plaetze.isEmpty { Text("Mindestens einen Platz wählen.").foregroundStyle(Farbe.redInk) }
            }
            Section {
                Picker("Von", selection: Binding(get: { von }, set: { von = $0; kollisionen = nil })) {
                    ForEach(Array(stride(from: 0, through: bis - schritt, by: schritt)), id: \.self) {
                        Text(Zeit.minutesToTime($0)).tag($0)
                    }
                }
                .gruppenZeile()
                Picker("Bis", selection: Binding(get: { bis }, set: { bis = $0; kollisionen = nil })) {
                    ForEach(Array(stride(from: von + schritt, through: 24 * 60, by: schritt)), id: \.self) {
                        Text(Zeit.minutesToTime($0)).tag($0)
                    }
                }
                .gruppenZeile()
            } header: {
                GruppenKopf(titel: "Zeit")
            }
            .pickerStyle(.menu)
            Section {
                Picker("Kategorie", selection: Binding(get: { art }, set: { art = $0; kollisionen = nil })) {
                    ForEach(arten, id: \.wert) { Text($0.label).tag($0.wert) }
                }
                .pickerStyle(.menu)
                .gruppenZeile()
                RahmenFeld(label: "Grund", text: $grund, bedienName: "Grund der Sperrung", hinweis: "Freiwillig, z. B. nach Regen")
                    .feldZeile()
            } header: {
                GruppenKopf(titel: "Art")
            }
        }
        .gruppenListe()
        .listSectionSpacing(20)
        .scrollDismissesKeyboard(.interactively)
        .platzUnterFeld()
        // Fehler unten statt oben in der Liste: die Aktion sitzt oben im ✓, gerollt ist oft weit nach unten.
        .bestaetigung(Binding(get: { m.fensterFehler }, set: { m.fensterFehler = $0 }), ok: false)
        .navigationTitle("Sperrung bearbeiten")
        .navigationBarTitleDisplayMode(.inline)
        .titelUnterzeile(PlaetzeLogik.tagText(tag))
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if m.laeuft {
                    ProgressView()
                } else {
                    Button { speichern(verdraengen: false) } label: { Image(systemName: "checkmark") }
                        .disabled(plaetze.isEmpty)
                        .accessibilityLabel("Änderungen speichern")
                }
            }
        }
        // Buchungen im Weg: verdraengen ist destruktiv, also als Action Sheet mit rotem Knopf oben.
        .confirmationDialog(
            kollisionen.map(PlaetzeLogik.imWegText) ?? "",
            isPresented: Binding(get: { kollisionen != nil }, set: { if !$0 { kollisionen = nil } }),
            titleVisibility: .visible
        ) {
            if let n = kollisionen {
                Button(PlaetzeLogik.verdraengenText(n), role: .destructive) { speichern(verdraengen: true) }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .onDisappear { m.fensterFehler = nil }
    }

    private func speichern(verdraengen: Bool) {
        Task {
            kollisionen = await modell.sperreAendern(
                sperre.belegungId, platzIds: plaetze, tag: tag, von: von, bis: bis, typ: art, grund: grund, verdraengen: verdraengen
            )
        }
    }
}

// MARK: - Umsetzen

/**
 * Wohin mit der Buchung? Tag, Platz und Beginn - eine Unterseite der Karte.
 * Was waehlbar ist, rechnet umsetzZiele aus der Belegung des Zieltags; fuer
 * einen anderen Tag wird tagesplan nachgeladen. Eine laufende Buchung
 * wechselt nur den Platz. Belegte Plaetze stehen grau mit "belegt" da.
 * Vorgewaehlt wird einmal: Ist das Ziel nach einem neuen Plan vergeben, ist
 * nichts gewaehlt, statt dass die App still ein anderes nimmt.
 */
private struct UmsetzAnsicht: View {
    let modell: PlaetzeModell
    let umsetzen: Vorgang
    let b: TagesBelegung
    let planTag: String
    let jetzt: Date
    /// "Platz 3 · Montag, 16.11., 18:00 – 19:00"
    let bisher: String

    @State private var tag: String
    @State private var andererTag: (tag: String, belegung: [TagesBelegung])?
    @State private var ladeFehler: String?
    /// Was ausdruecklich angetippt ist. Es gilt weiter, wenn man danach den Tag oder den Platz wechselt.
    @State private var platzWahl: String?
    @State private var minuteWahl: Int?
    @State private var wahl: UmsetzZiel?
    /// Fuer welchen Tag schon vorgewaehlt ist.
    @State private var vorgewaehlt: String?
    @State private var anfrage = 0
    @State private var grund = ""
    @State private var liefNoch = false
    @FocusState private var grundFokus: Bool

    init(modell: PlaetzeModell, umsetzen: Vorgang, b: TagesBelegung, planTag: String, jetzt: Date, bisher: String) {
        self.modell = modell
        self.umsetzen = umsetzen
        self.b = b
        self.planTag = planTag
        self.jetzt = jetzt
        self.bisher = bisher
        _tag = State(initialValue: planTag)
    }

    var body: some View {
        let m = modell
        let laeuftSchon = (Zeit.datum(b.beginn) ?? .distantPast) <= jetzt
        let belegung: [TagesBelegung]? = tag == planTag ? m.belegung : andererTag?.tag == tag ? andererTag?.belegung : nil
        let ziele: [UmsetzZiel]? = belegung.map {
            Platzplan.umsetzZiele(
                booking: b, day: tag, courtIds: m.plaetze.map(\.id), openingMinutes: m.oeffnung,
                closingMinutes: m.schluss, slotMinutes: m.raster, occupied: $0, now: jetzt
            )
        }
        let ziel = wahl.flatMap { vorgewaehlt == tag && ziele?.contains($0) == true ? $0 : nil }
        let platz = m.plaetze.first { $0.id == ziel?.courtId }
        let dauer = Zeit.minutesOf(b.ende) - Zeit.minutesOf(b.beginn)
        let grundNoetig = b.istEigene != true
        let bereit = ziel != nil && !(grundNoetig && Platzplan.nichtLeer(grund) == nil)
        // Der Tag der Buchung steht immer zur Wahl.
        let tage = Array(Set([planTag] + m.tage)).filter { $0 >= Zeit.berlinDay(jetzt) }.sorted()

        let inhalt = Group {
            Section {
                LabeledContent("Bisher") { Text(bisher).foregroundStyle(Farbe.ink2).multilineTextAlignment(.trailing) }
                    .gruppenZeile()
                if let ziel {
                    LabeledContent("Neu") {
                        Text("\(platz?.name ?? "") · \(PlaetzeLogik.tagText(tag)), \(Zeit.minutesToTime(ziel.minute)) – \(Zeit.minutesToTime(ziel.minute + dauer))")
                            .fontWeight(.semibold)
                            .foregroundStyle(Farbe.blueInk)
                            .multilineTextAlignment(.trailing)
                    }
                    .gruppenZeile()
                } else if vorgewaehlt == tag {
                    Text(PlaetzeModell.nichtFrei).foregroundStyle(Farbe.ink2).gruppenZeile()
                }
            } footer: {
                Text("Bucher und Mitspieler werden benachrichtigt.").foregroundStyle(Farbe.muted)
            }

            if laeuftSchon {
                Section {
                    Label("Die Buchung läuft schon – sie kann nur noch den Platz wechseln.", systemImage: "clock")
                        .foregroundStyle(Farbe.ink2)
                        .gruppenZeile()
                }
            } else {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(tage, id: \.self) { t in
                                TagKachel(tag: t, heute: Zeit.berlinDay(jetzt), aktiv: t == tag) { waehle(t) }
                            }
                        }
                        .padding(.horizontal, 4)
                    }
                } header: {
                    GruppenKopf(titel: "Tag")
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            // Neben der Liste nicht, wenn auch das Umsetzen ohne Antwort blieb: Das steht schon unten.
            if let ladeFehler, ziele == nil || umsetzen.fehler?.ohneAntwort != true {
                Section { Text(ladeFehler).foregroundStyle(Farbe.redInk).gruppenZeile() }
            }
            if ziele == nil, ladeFehler == nil {
                Section { ProgressView().frame(maxWidth: .infinity).gruppenZeile() }
            } else if let ziele, ziele.isEmpty {
                Section {
                    Text("An diesem Tag ist kein Platz frei, auf den die Buchung passt.").foregroundStyle(Farbe.muted).gruppenZeile()
                }
            } else if let ziele {
                Section {
                    ForEach(m.plaetze) { p in
                        let frei = ziele.contains { $0.courtId == p.id }
                        let aktiv = p.id == ziel?.courtId
                        Button {
                            platzWahl = p.id
                            (wahl, vorgewaehlt) = (vorschlag(ziele), tag)
                            umsetzen.eingabeGeaendert()
                        } label: {
                            HStack {
                                Text(p.name ?? p.kurzname ?? "").foregroundStyle(frei ? Farbe.ink : Farbe.muted)
                                if p.id == b.platzId {
                                    Text("bisher").font(.footnote).foregroundStyle(Farbe.muted)
                                }
                                Spacer()
                                if !frei {
                                    Text("belegt").font(.subheadline).foregroundStyle(Farbe.muted)
                                } else if aktiv {
                                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(Farbe.blue)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!frei)
                        .gruppenZeile()
                        .accessibilityAddTraits(aktiv ? [.isSelected] : [])
                    }
                } header: {
                    GruppenKopf(titel: "Platz")
                }
                if let ziel {
                    Section {
                        Picker("Beginn", selection: Binding(get: { ziel.minute }, set: { neu in
                            minuteWahl = neu
                            wahl = UmsetzZiel(courtId: ziel.courtId, minute: neu)
                            umsetzen.eingabeGeaendert()
                        })) {
                            ForEach(ziele.filter { $0.courtId == ziel.courtId }.map(\.minute), id: \.self) { Text(Zeit.minutesToTime($0)).tag($0) }
                        }
                        .pickerStyle(.menu)
                        .gruppenZeile()
                    } footer: {
                        Text("Die Dauer bleibt: \(dauer) Minuten.").foregroundStyle(Farbe.muted)
                    }
                }
            }

            Section {
                RahmenFeld(
                    label: grundNoetig ? "Grund" : "Grund (freiwillig)", text: $grund, zeilen: 1...3,
                    bedienName: grundNoetig ? "Grund fürs Umsetzen" : "Grund fürs Umsetzen, freiwillig",
                    hinweis: "z. B. Platz 3 steht unter Wasser"
                )
                .focused($grundFokus)
                .feldZeile()
                .id("grund")
            } footer: {
                if grundNoetig { Text("Bei fremden Buchungen erfährt der Bucher den Grund.").foregroundStyle(Farbe.muted) }
            }
        }
        List { inhalt.eingabenStehen(umsetzen.gesperrt) }
        .gruppenListe()
        .listSectionSpacing(20)
        .scrollDismissesKeyboard(.interactively)
        .aktivesFeldZeigen(grundFokus ? "grund" : nil)
        // Fehler unten statt oben in der Liste: die Aktion sitzt oben im ✓, gerollt ist oft weit nach unten.
        .grundUnten(umsetzen)
        .onChange(of: ziele.map { [tag: $0] }, initial: true) {
            guard let ziele else { return }
            if vorgewaehlt != tag {
                wahl = vorschlag(ziele)
                vorgewaehlt = wahl == nil ? nil : tag
            } else if let wahl, !ziele.contains(wahl) {
                self.wahl = nil
            }
        }
        // Die Autokorrektur aendert ihn vielleicht erst, wenn beim Absenden die Tastatur zugeht: Das Nein gilt trotzdem.
        .onChange(of: grund) { if !umsetzen.gesperrt { umsetzen.eingabeGeaendert() } }
        // Auch der Plan eines anderen Tags zeigt nach einem Fehler, was gilt.
        .onChange(of: umsetzen.laeuft) { if !umsetzen.laeuft, umsetzen.fehler != nil { ladeTag() } }
        .navigationTitle("Umsetzen")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                if m.laeuft || umsetzen.gesperrt {
                    ProgressView()
                } else {
                    Button {
                        guard let ziel else { return }
                        grundFokus = false
                        m.umsetzen(umsetzen, b.belegungId, courtId: ziel.courtId, tag: tag, minute: ziel.minute, dauer: dauer, grund: grund)
                    } label: { Image(systemName: "checkmark") }
                    .disabled(!bereit || umsetzen.knopfZu)
                    .accessibilityLabel("Hierhin umsetzen")
                }
            }
        }
        // Laeuft es beim Zurueckgehen noch, meldet die Karte den Ausgang.
        .beimSeitenwechsel { geht, _ in if geht { liefNoch = umsetzen.gesperrt } }
        .onDisappear { if !liefNoch { umsetzen.vergiss() } }
    }

    /// Der gewuenschte Platz, sonst ein anderer als bisher, und dort die gewuenschte, sonst dieselbe Zeit.
    private func vorschlag(_ ziele: [UmsetzZiel]) -> UmsetzZiel? {
        let plaetze = modell.plaetze.map(\.id).filter { id in ziele.contains { $0.courtId == id } }
        let platz = plaetze.first { $0 == platzWahl } ?? plaetze.first { $0 != b.platzId } ?? plaetze.first
        let dort = ziele.filter { $0.courtId == platz }
        return dort.first { $0.minute == minuteWahl } ?? dort.first { $0.minute == Zeit.minutesOf(b.beginn) } ?? dort.first
    }

    private func waehle(_ neu: String) {
        if neu != tag { vorgewaehlt = nil }
        tag = neu
        ladeFehler = nil
        umsetzen.eingabeGeaendert()
        ladeTag()
    }

    /// Nur die letzte Anfrage zaehlt, wenn schnell durch die Tage getippt wird.
    private func ladeTag() {
        anfrage += 1
        let (gefragt, meine) = (tag, anfrage)
        guard gefragt != planTag else { return }
        modell.tagesplan(gefragt) { plan in
            guard anfrage == meine else { return }
            if let belegung = plan.wert {
                (andererTag, ladeFehler) = ((gefragt, belegung), nil)
            } else {
                ladeFehler = plan.fehler
            }
        }
    }
}

// MARK: - Bausteine des Entwurfs

/// Ein Platz im Spiel als Kreis mit Namen darunter; "frei" gestrichelt mit +, antippbar zum Suchen.
private struct SpielerKreis: View {
    enum Art { case du, andere, frei }
    var art: Art = .andere
    var text: String = ""
    let name: String
    var wegLabel: String?
    var aktion: (() -> Void)?
    /// Der Haken bestaetigt kurz die Wahl, danach zeigt das Minus, dass ein Tipp entfernt.
    @State private var hakenVorbei = false
    @Environment(\.accessibilityReduceMotion) private var ruhig

    var body: some View {
        let kreis = Group {
            switch art {
            case .du: NamensKreis(art: .du, groesse: 46)
            case .andere:
                NamensKreis(text: text, groesse: 46)
                    .overlay(alignment: .bottomTrailing) {
                        if wegLabel != nil {
                            Group {
                                if hakenVorbei || ruhig {
                                    Image(systemName: "minus.circle.fill")
                                        .font(.system(size: 17))
                                        .symbolRenderingMode(.palette)
                                        .foregroundStyle(.white, Farbe.red)
                                } else {
                                    ZeichnenderHaken(farbe: Farbe.greenInk, groesse: 18, dauer: 0.22, verzug: 0)
                                }
                            }
                            .padding(1.5)
                            .background(Farbe.surf, in: Circle())
                            .offset(x: 4, y: 3)
                            .task {
                                try? await Task.sleep(for: .seconds(1))
                                withAnimation(.easeOut(duration: 0.18)) { hakenVorbei = true }
                            }
                        }
                    }
            case .frei:
                Image(systemName: "plus")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Farbe.blueInk)
                    .frame(width: 46, height: 46)
                    .overlay(Circle().strokeBorder(Farbe.blue.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
            }
        }
        VStack(spacing: 6) {
            if let aktion {
                Button(action: aktion) { kreis }
                    .buttonStyle(.eintauchend(
                        auf: art == .frei ? Farbe.surf : Farbe.blueSoft, rand: art == .frei ? 1.5 : 0, klein: true, haptik: false
                    ))
                    .accessibilityLabel(wegLabel ?? (art == .frei ? "Freier Platz, Mitspieler suchen" : name))
            } else {
                kreis
            }
            Text(name)
                .font(.system(size: 13, weight: art == .frei ? .semibold : .regular))
                .foregroundStyle(art == .frei ? Farbe.blueInk : Farbe.ink2)
                .lineLimit(1)
        }
        .frame(minWidth: 50)
        .accessibilityElement(children: aktion == nil ? .combine : .contain)
    }
}

/// "Mitspieler gesucht" als Karte mit Schalter; eingeschaltet hellblau mit blauem Rand.
private struct SuchKarte: View {
    @Binding var sucht: Bool

    var body: some View {
        Toggle(isOn: $sucht) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Mitspieler gesucht").font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink)
                Text("Dein Spiel erscheint unter „Offene Spiele“. Wer mag, trägt sich selbst ein.")
                    .font(.system(size: 14))
                    .foregroundStyle(Farbe.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(Farbe.blue)
        .padding(14)
        .background(sucht ? Farbe.blueSoft : Farbe.surf, in: RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Entwurf.karte, style: .continuous)
                .strokeBorder(sucht ? Farbe.blue : Farbe.line, lineWidth: sucht ? 2 : 1)
        )
    }
}
