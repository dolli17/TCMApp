/**
 * Die Blaetter der Verwaltung (apps/mobile/src/components/verwaltung/plaetze)
 *
 * Plaetze sperren, Serie anlegen und eine Serie aendern oder beenden. Alle
 * drei zweistufig wie im Web: erst zaehlen bzw. die Vorschau, dann fragen,
 * dann verdraengen. Wer danach etwas aendert, muss neu pruefen - sonst
 * gaelte eine alte Zahl. Scheitert eine Aktion, bleibt das Blatt offen und
 * der Grund der Datenbank steht im Formular; klappt sie, schliesst es und
 * die Meldung steht auf der Seite. Gestaltet als native Formulare: ✕ links,
 * ✓ rechts, Datum und Uhrzeit ueber die System-Picker, Rueckfragen als
 * Action Sheet.
 */

import SwiftUI

struct VerwaltungBlattInhalt: View {
    let modell: VerwaltungModell
    let blatt: VerwaltungBlatt

    var body: some View {
        Group {
            if let s = modell.stand {
                switch blatt {
                case .sperren: SperrenBlatt(modell: modell, stand: s)
                case .serieAnlegen: SerieAnlegenBlatt(modell: modell, stand: s)
                case let .serie(serie): SerieBlatt(modell: modell, serie: serie)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }
}

// MARK: - Bausteine

/// Datum und Uhrzeit liegen als Text vor (TT.MM.JJJJ, HH:MM); die Picker arbeiten mit Date.
enum VerwaltungZeitwahl {
    private static func format(_ muster: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.timeZone = TimeZone(identifier: "Europe/Berlin")
        f.dateFormat = muster
        return f
    }
    private static let tagFormat = format("dd.MM.yyyy")
    private static let zeitFormat = format("HH:mm")

    static func tag(_ text: Binding<String>) -> Binding<Date> {
        Binding(
            get: { tagFormat.date(from: text.wrappedValue) ?? Date() },
            set: { text.wrappedValue = tagFormat.string(from: $0) }
        )
    }

    static func zeit(_ text: Binding<String>) -> Binding<Date> {
        Binding(
            get: { zeitFormat.date(from: VerwaltungLogik.normZeit(text.wrappedValue) ?? text.wrappedValue) ?? zeitFormat.date(from: "08:00")! },
            set: { text.wrappedValue = zeitFormat.string(from: $0) }
        )
    }
}

/// Fehler der Datenbank als rote Zeile im Formular.
private struct BlattFehler: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Farbe.redInk)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Farbe.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

/// Graues Feld wie im Entwurf: klein das Etikett, darunter der Wert; ein Tipp zeigt den System-Picker.
private struct ZeitFeld: View {
    let label: String
    let wert: String
    @Binding var datum: Date
    var komponenten: DatePickerComponents = .hourAndMinute

    var body: some View {
        WaehlerFeld(label: label, wert: wert, datum: $datum, art: komponenten == .date ? .kalender : .uhrzeit) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(Farbe.ink2)
                Text(wert).font(.system(size: 17)).monospacedDigit().foregroundStyle(Farbe.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .padding(.horizontal, 14)
            .background(Farbe.chip, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }
}

/// Zeit von/bis als zwei graue Felder nebeneinander.
private struct VonBis: View {
    @Binding var von: String
    @Binding var bis: String

    var body: some View {
        HStack(spacing: 10) {
            ZeitFeld(label: "Von", wert: VerwaltungLogik.normZeit(von) ?? von, datum: VerwaltungZeitwahl.zeit($von))
            ZeitFeld(label: "Bis", wert: VerwaltungLogik.normZeit(bis) ?? bis, datum: VerwaltungZeitwahl.zeit($bis))
        }
    }
}

/// Runde Knoepfe wie im Entwurf ("1 2 3 …", "Mo Di …"): gewaehlt blau gefuellt.
private struct KreisWahl<Wert: Hashable>: View {
    let optionen: [(wert: Wert, text: String, bedienName: String)]
    let gewaehlt: (Wert) -> Bool
    var zweiReihen = false
    let tippen: (Wert) -> Void

    var body: some View {
        if zweiReihen {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                kreise
            }
        } else {
            FlussLayout(abstand: 8) { kreise }
        }
    }

    private var kreise: some View {
        ForEach(optionen, id: \.wert) { o in
            let an = gewaehlt(o.wert)
            Button { tippen(o.wert) } label: {
                Text(o.text)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(an ? Farbe.onBrand : Farbe.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: 40, height: 40)
                    .background(an ? Farbe.blue : Farbe.surf, in: Circle())
                    .overlay(Circle().strokeBorder(an ? Farbe.blue : Farbe.line2, lineWidth: 1))
                    .frame(minWidth: zweiReihen ? 44 : 40, minHeight: zweiReihen ? 44 : 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(o.bedienName)
            .accessibilityAddTraits(an ? .isSelected : [])
        }
    }
}

/// Ueberschrift eines Abschnitts im Blatt, rechts optional ein blauer Verweis.
private struct AbschnittTitel: View {
    let titel: String
    var verweis: String?
    var verweisName: String?
    var aktion: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titel).font(.system(size: 21, weight: .bold)).foregroundStyle(Farbe.ink).accessibilityAddTraits(.isHeader)
            Spacer()
            if let verweis, let aktion {
                Button(verweis, action: aktion)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Farbe.blueInk)
                    .buttonStyle(.plain)
                    .accessibilityLabel(verweisName ?? verweis)
            }
        }
        .padding(.top, 10)
    }
}

/// Grauer Satz unter einem Abschnitt.
private struct BlattNotiz: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 14)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Plaetze sperren

private struct SperrenBlatt: View {
    let modell: VerwaltungModell
    let stand: VerwaltungsStand

    @State private var gewaehlt: [String] = []
    @State private var tag = VerwaltungLogik.isoZuDeutsch(Zeit.berlinDay(Date()))
    @State private var von = ""
    @State private var bis = ""
    @State private var art = ""
    @State private var grund = ""
    @State private var kollisionen: Int?
    @State private var fehler: String?
    @State private var laeuft = false

    var body: some View {
        let plaetze = stand.aktivePlaetze
        let alleGewaehlt = !plaetze.isEmpty && gewaehlt.count == plaetze.count
        FormBlatt(
            titel: "Plätze sperren",
            art: .blatt,
            geaendert: !gewaehlt.isEmpty || !grund.isEmpty,
            laeuft: laeuft,
            speichern: { absenden(verdraengen: false) },
            speichernLabel: VerwaltungLogik.sperrenKnopf(plaetze.filter { gewaehlt.contains($0.id) }.map { VerwaltungLogik.platzChip($0.kurzname) }),
            speichernGesperrt: gewaehlt.isEmpty,
            zu: { modell.blatt = nil }
        ) {
            if let fehler { BlattFehler(text: fehler) }
            AbschnittTitel(
                titel: "Plätze", verweis: alleGewaehlt ? "Keinen" : "Alle",
                verweisName: alleGewaehlt ? "Keinen Platz wählen" : "Alle Plätze wählen"
            ) {
                kollisionen = nil
                gewaehlt = alleGewaehlt ? [] : plaetze.map(\.id)
            }
            KreisWahl(
                optionen: plaetze.map { ($0.id, VerwaltungLogik.platzChip($0.kurzname), "Plätze \(VerwaltungLogik.platzChip($0.kurzname))") },
                gewaehlt: { gewaehlt.contains($0) },
                zweiReihen: plaetze.count == 8
            ) { id in
                kollisionen = nil
                if gewaehlt.contains(id) { gewaehlt.removeAll { $0 == id } } else { gewaehlt.append(id) }
            }
            AbschnittTitel(titel: "Zeit")
            ZeitFeld(
                label: "Tag", wert: VerwaltungLogik.deutschZuIso(tag).flatMap(PlaetzeLogik.tagLang) ?? tag,
                datum: VerwaltungZeitwahl.tag(geaendert($tag)), komponenten: .date
            )
            VonBis(von: geaendert($von), bis: geaendert($bis))
            AbschnittTitel(titel: "Art")
            WahlKapseln(
                optionen: stand.blockungsarten.map { ($0.schluessel, $0.name ?? $0.schluessel) },
                auswahl: geaendert($art)
            )
            RahmenFeld(label: "Grund", text: $grund, platzhalter: "Freiwillig", stil: .grau)
            BlattNotiz(text: "Regen, Turnier, Platzpflege. Bestehende Buchungen werden erst nach Rückfrage verdrängt.")
        }
        .confirmationDialog(
            kollisionen.map { PlaetzeLogik.imWegText($0) } ?? "",
            isPresented: Binding(get: { kollisionen != nil }, set: { if !$0 { kollisionen = nil } }),
            titleVisibility: .visible
        ) {
            if let k = kollisionen {
                Button(PlaetzeLogik.verdraengenText(k), role: .destructive) { absenden(verdraengen: true) }
            }
            Button("Doch nicht", role: .cancel) { kollisionen = nil }
        }
        .onAppear {
            // Vorgabe aus den Einstellungen, nicht fest eingetippt.
            if von.isEmpty { von = stand.oeffnung }
            if bis.isEmpty { bis = stand.schluss }
            if art.isEmpty { art = stand.blockungsarten.first?.schluessel ?? "platzpflege" }
        }
    }

    /// Jede Aenderung macht eine alte Kollisionszahl ungueltig.
    private func geaendert(_ wert: Binding<String>) -> Binding<String> {
        Binding(get: { wert.wrappedValue }, set: {
            wert.wrappedValue = $0
            kollisionen = nil
        })
    }

    private func absenden(verdraengen: Bool) {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let e = await modell.daten.sperre(
                platzIds: gewaehlt, tag: tag, von: von, bis: bis, artCode: art, grund: grund, verdraengen: verdraengen
            )
            laeuft = false
            if e.ok {
                await modell.erledigt(e)
            } else {
                kollisionen = e.kollisionen
                fehler = e.kollisionen == nil ? e.meldung : nil
            }
        }
    }
}

// MARK: - Serie anlegen

private struct SerieAnlegenBlatt: View {
    let modell: VerwaltungModell
    let stand: VerwaltungsStand

    @State private var form = SerienEingabe(
        courtId: "", bookingTypeCode: "", weekday: 2, startTime: "18:30", endTime: "20:00",
        validFrom: "", validTo: "", title: ""
    )
    @State private var vorschau: [SerienTermin]?
    @State private var fehler: String?
    @State private var laeuft = false
    @State private var nachfragen = false

    var body: some View {
        ScrollViewReader { leser in
            formular
                .onChange(of: vorschau) { _, neu in
                    if neu != nil { leser.scrollTo("vorschau", anchor: .top) }
                }
        }
    }

    private var formular: some View {
        let aktion = VerwaltungLogik.serienAktion(vorschau)
        let kollisionen = (vorschau ?? []).filter { $0.belegungId != nil }
        return FormBlatt(
            titel: "Serie anlegen",
            art: .blatt,
            geaendert: !form.title.isEmpty,
            laeuft: laeuft,
            speichern: {
                switch aktion {
                case .pruefen: pruefen()
                case .leer: break
                case .nachfragen: nachfragen = true
                case .anlegen: anlegen(verdraengen: false)
                }
            },
            speichernLabel: aktion == .pruefen || aktion == .leer ? "Vorschau" : "Anlegen",
            speichernGesperrt: aktion == .leer || form.title.trimmingCharacters(in: .whitespaces).isEmpty,
            fussHinweis: vorschau == nil ? "Erst die Vorschau zeigt, was im Weg liegt." : nil,
            zu: { modell.blatt = nil }
        ) {
            if let fehler { BlattFehler(text: fehler) }
            RahmenFeld(label: "Titel", text: feld(\.title), platzhalter: "etwa Jugendtraining", stil: .grau)
            AbschnittTitel(titel: "Art")
            WahlKapseln(optionen: stand.blockungsarten.map { ($0.schluessel, $0.name ?? $0.schluessel) }, auswahl: feld(\.bookingTypeCode))
            AbschnittTitel(titel: "Platz")
            KreisWahl(
                optionen: stand.aktivePlaetze.map { ($0.id, VerwaltungLogik.platzChip($0.kurzname), $0.name ?? VerwaltungLogik.platzChip($0.kurzname)) },
                gewaehlt: { $0 == form.courtId },
                zweiReihen: stand.aktivePlaetze.count == 8
            ) { setze(\.courtId, $0) }
            AbschnittTitel(titel: "Wann")
            KreisWahl(
                optionen: VerwaltungLogik.wochentagWahl.map { ($0.wert, $0.label, Zeit.wochentageLang[$0.wert % 7]) },
                gewaehlt: { $0 == form.weekday }
            ) { setze(\.weekday, $0) }
            VonBis(von: feld(\.startTime), bis: feld(\.endTime))
            AbschnittTitel(titel: "Zeitraum")
            HStack(spacing: 10) {
                ZeitFeld(label: "Ab", wert: form.validFrom, datum: VerwaltungZeitwahl.tag(feld(\.validFrom)), komponenten: .date)
                ZeitFeld(label: "Bis", wert: form.validTo, datum: VerwaltungZeitwahl.tag(feld(\.validTo)), komponenten: .date)
            }
            if let vorschau {
                AbschnittTitel(titel: "Vorschau").id("vorschau")
                Label(
                    VerwaltungLogik.vorschauText(termine: vorschau.count, kollisionen: kollisionen.count),
                    systemImage: aktion == .anlegen ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                )
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(aktion == .anlegen ? Farbe.greenInk : Farbe.redInk)
                ForEach(Array(kollisionen.enumerated()), id: \.offset) { _, k in
                    Text(VerwaltungLogik.kollisionsZeile(startsAt: k.beginn, mitglied: k.belegtVon, art: k.sorte))
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Farbe.ink)
                }
            } else {
                // Wie im Entwurf: in einem Satz, was angelegt wird.
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "calendar").foregroundStyle(Farbe.blueInk).accessibilityHidden(true)
                    Text(VerwaltungLogik.serienSatz(form, plaetze: stand.aktivePlaetze))
                        .font(.system(size: 15))
                        .foregroundStyle(Farbe.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .confirmationDialog(PlaetzeLogik.imWegText(kollisionen.count), isPresented: $nachfragen, titleVisibility: .visible) {
            Button(PlaetzeLogik.verdraengenText(kollisionen.count), role: .destructive) {
                if aktion == .nachfragen { anlegen(verdraengen: true) }
            }
            Button("Doch nicht", role: .cancel) {}
        }
        .onAppear {
            guard form.courtId.isEmpty else { return }
            let heute = Date()
            form.weekday = Zeit.berlin.component(.weekday, from: heute) - 1
            form.courtId = stand.aktivePlaetze.first?.id ?? ""
            form.bookingTypeCode = stand.blockungsarten.first?.schluessel ?? "training"
            form.validFrom = VerwaltungLogik.isoZuDeutsch(Zeit.berlinDay(heute))
            form.validTo = VerwaltungLogik.isoZuDeutsch(PlaetzeLogik.verschiebe(Zeit.berlinDay(heute), um: 7))
        }
    }

    /// Jede Aenderung macht die Vorschau ungueltig.
    private func setze<T>(_ pfad: WritableKeyPath<SerienEingabe, T>, _ wert: T) {
        form[keyPath: pfad] = wert
        vorschau = nil
        nachfragen = false
        fehler = nil
    }

    private func feld<T>(_ pfad: WritableKeyPath<SerienEingabe, T>) -> Binding<T> {
        Binding(get: { form[keyPath: pfad] }, set: { setze(pfad, $0) })
    }

    private func pruefen() {
        guard !laeuft else { return }
        laeuft = true
        let eingabe = form
        Task {
            let ergebnis = await modell.daten.vorschau(eingabe)
            laeuft = false
            guard eingabe == form else { return }
            switch ergebnis {
            case let .success(termine):
                vorschau = termine
                fehler = nil
            case let .failure(m):
                fehler = m.text
            }
        }
    }

    private func anlegen(verdraengen: Bool) {
        guard !laeuft else { return }
        laeuft = true
        let eingabe = form
        Task {
            let e = await modell.daten.legeSerieAn(eingabe, verdraengen: verdraengen)
            laeuft = false
            if e.ok {
                await modell.erledigt(e)
            } else {
                vorschau = nil
                fehler = e.meldung
            }
        }
    }
}

// MARK: - Serie aendern oder beenden

/**
 * Platz und Wochentag lassen sich nicht aendern: wer die aendert, meint
 * eine andere Serie und legt sie besser neu an.
 */
private struct SerieBlatt: View {
    let modell: VerwaltungModell
    let serie: Serie

    @State private var von: String
    @State private var bis: String
    @State private var titel: String
    @State private var ende: String
    @State private var kollisionen: Int?
    @State private var beendenFrage = false
    @State private var fehler: String?
    @State private var laeuft = false
    private let anfang: [String]

    init(modell: VerwaltungModell, serie: Serie) {
        self.modell = modell
        self.serie = serie
        let von = String((serie.beginn ?? "").prefix(5))
        let bis = String((serie.ende ?? "").prefix(5))
        let ende = VerwaltungLogik.isoZuDeutsch(serie.gueltigBis)
        _von = State(initialValue: von)
        _bis = State(initialValue: bis)
        _titel = State(initialValue: serie.titel ?? "")
        _ende = State(initialValue: ende)
        anfang = [von, bis, serie.titel ?? "", ende]
    }

    var body: some View {
        let tag = (0...6).contains(serie.wochentag ?? -1) ? Zeit.wochentageLang[serie.wochentag!] : ""
        let geaendert = [von, bis, titel, ende] != anfang
        FormBlatt(
            titel: "Serie",
            art: .blatt,
            geaendert: geaendert,
            laeuft: laeuft,
            speichern: { speichern(verdraengen: false) },
            speichernLabel: "Änderung speichern",
            speichernGesperrt: !geaendert || titel.trimmingCharacters(in: .whitespaces).isEmpty,
            zu: { modell.blatt = nil }
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Text(serie.titel ?? "Serie").font(.system(size: 30, weight: .heavy)).foregroundStyle(Farbe.ink)
                Text([serie.platzName, tag, serie.artName].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 16))
                    .foregroundStyle(Farbe.ink2)
            }
            .accessibilityElement(children: .combine)
            if let fehler { BlattFehler(text: fehler) }
            RahmenFeld(label: "Titel", text: $titel, stil: .grau)
            VonBis(von: zuruecksetzend($von), bis: zuruecksetzend($bis))
            ZeitFeld(label: "Läuft bis", wert: ende, datum: VerwaltungZeitwahl.tag(zuruecksetzend($ende)), komponenten: .date)
            BlattNotiz(text: "Vergangene Termine bleiben stehen. Geändert wird ab heute: die künftigen werden abgesagt und in der neuen Lage neu angelegt.")
            Karte {
                HStack {
                    Text("Offene Termine").foregroundStyle(Farbe.ink)
                    Spacer()
                    Text("\(serie.kuenftige ?? 0)").foregroundStyle(Farbe.ink2)
                }
                .padding(14)
            }
            .accessibilityElement(children: .combine)
            Button(role: .destructive) { beendenFrage = true } label: {
                Text("Serie beenden")
                    .font(.headline)
                    .foregroundStyle(Farbe.redInk)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Farbe.red.opacity(0.1), in: Capsule())
            }
            .buttonStyle(.eintauchend(auf: Farbe.red.opacity(0.1)))
            .disabled(laeuft)
            .confirmationDialog(
                "Serie beenden?",
                isPresented: $beendenFrage,
                titleVisibility: .visible
            ) {
                Button("Serie beenden", role: .destructive) { beenden() }
                Button("Doch nicht", role: .cancel) {}
            } message: {
                if let anzahl = serie.kuenftige, anzahl > 0 {
                    Text(anzahl == 1 ? "Ein künftiger Termin wird abgesagt." : "\(anzahl) künftige Termine werden abgesagt.")
                } else {
                    Text("Es gibt keine weiteren Termine. Vergangene Termine bleiben stehen.")
                }
            }
        }
        .confirmationDialog(
            kollisionen.map { PlaetzeLogik.imWegText($0) } ?? "",
            isPresented: Binding(get: { kollisionen != nil }, set: { if !$0 { kollisionen = nil } }),
            titleVisibility: .visible
        ) {
            if let k = kollisionen {
                Button(PlaetzeLogik.verdraengenText(k), role: .destructive) { speichern(verdraengen: true) }
            }
            Button("Doch nicht", role: .cancel) { kollisionen = nil }
        }
    }

    private func zuruecksetzend(_ wert: Binding<String>) -> Binding<String> {
        Binding(get: { wert.wrappedValue }, set: {
            wert.wrappedValue = $0
            kollisionen = nil
        })
    }

    private func speichern(verdraengen: Bool) {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let e = await modell.daten.aendereSerie(
                id: serie.id, startTime: von, endTime: bis, titel: titel, validTo: ende, verdraengen: verdraengen
            )
            laeuft = false
            if e.ok {
                await modell.erledigt(e)
            } else {
                kollisionen = e.kollisionen
                fehler = e.kollisionen == nil ? e.meldung : nil
            }
        }
    }

    private func beenden() {
        guard !laeuft else { return }
        laeuft = true
        Task {
            let e = await modell.daten.beendeSerie(serie.id)
            laeuft = false
            if e.ok {
                await modell.erledigt(e)
            } else {
                fehler = e.meldung
            }
        }
    }
}
