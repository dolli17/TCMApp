/**
 * Die Blaetter der Verwaltung (apps/mobile/src/components/verwaltung/plaetze)
 *
 * Plaetze sperren, Serie anlegen und eine Serie aendern oder beenden. Alle
 * drei zweistufig wie im Web: erst zaehlen bzw. die Vorschau, dann fragen,
 * dann verdraengen. Wer danach etwas aendert, muss neu pruefen - sonst
 * gaelte eine alte Zahl. Der Knopf unten zeigt Laden, Haken und Grund
 * (KnopfVorgang); klappt es, schliesst das Blatt und die Meldung steht auf
 * der Seite. Gestaltet als native Formulare: ✕ links, Datum und Uhrzeit ueber die System-Picker, Rueckfragen als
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
    @State private var vorgang = Vorgang()

    var body: some View {
        let plaetze = stand.aktivePlaetze
        let alleGewaehlt = !plaetze.isEmpty && gewaehlt.count == plaetze.count
        FormBlatt(
            titel: "Plätze sperren",
            art: .blatt,
            geaendert: !gewaehlt.isEmpty || !grund.isEmpty,
            vorgang: vorgang,
            speichern: { absenden(verdraengen: false) },
            speichernLabel: VerwaltungLogik.sperrenKnopf(plaetze.filter { gewaehlt.contains($0.id) }.map { VerwaltungLogik.platzChip($0.kurzname) }),
            speichernGesperrt: gewaehlt.isEmpty || modell.laeuft && !vorgang.gesperrt,
            zu: { modell.blatt = nil }
        ) {
            AbschnittTitel(
                titel: "Plätze", verweis: alleGewaehlt ? "Keinen" : "Alle",
                verweisName: alleGewaehlt ? "Keinen Platz wählen" : "Alle Plätze wählen"
            ) {
                gewaehlt = alleGewaehlt ? [] : plaetze.map(\.id)
            }
            KreisWahl(
                optionen: plaetze.map { ($0.id, VerwaltungLogik.platzChip($0.kurzname), "Plätze \(VerwaltungLogik.platzChip($0.kurzname))") },
                gewaehlt: { gewaehlt.contains($0) },
                zweiReihen: plaetze.count == 8
            ) { id in
                if gewaehlt.contains(id) { gewaehlt.removeAll { $0 == id } } else { gewaehlt.append(id) }
            }
            AbschnittTitel(titel: "Zeit")
            ZeitFeld(
                label: "Tag", wert: VerwaltungLogik.deutschZuIso(tag).flatMap(PlaetzeLogik.tagLang) ?? tag,
                datum: VerwaltungZeitwahl.tag($tag), komponenten: .date
            )
            VonBis(von: $von, bis: $bis)
            AbschnittTitel(titel: "Art")
            WahlKapseln(
                optionen: stand.blockungsarten.map { ($0.schluessel, $0.name ?? $0.schluessel) },
                auswahl: $art
            )
            RahmenFeld(label: "Grund", text: $grund, stil: .grau, hinweis: "Freiwillig")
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
        .onChange(of: [gewaehlt, tag, von, bis, art, grund] as [AnyHashable]) { if !vorgang.gesperrt { vorgang.eingabeGeaendert() } }
        .onAppear {
            // Vorgabe aus den Einstellungen, nicht fest eingetippt.
            if von.isEmpty { von = stand.oeffnung }
            if bis.isEmpty { bis = stand.schluss }
            if art.isEmpty { art = stand.blockungsarten.first?.schluessel ?? "platzpflege" }
        }
    }

    /// Das Ja gilt fuer genau einen Versuch: Der Knopf fragt immer neu.
    private func absenden(verdraengen: Bool) {
        let (daten, gewaehlt, tag, von, bis, art, grund) = (modell.daten, gewaehlt, tag, von, bis, art, grund)
        modell.sende(vorgang, "Die Plätze sind vielleicht schon gesperrt.", frage: { kollisionen = $0 }) {
            await daten.sperre(platzIds: gewaehlt, tag: tag, von: von, bis: bis, artCode: art, grund: grund, verdraengen: verdraengen)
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
    @State private var vorgang = Vorgang()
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
            vorgang: vorgang,
            speichern: {
                switch aktion {
                case .pruefen:
                    let eingabe = form
                    modell.vorschau(vorgang, eingabe, gilt: { eingabe == form }) { vorschau = $0 }
                case .leer: break
                case .nachfragen: nachfragen = true
                case .anlegen: anlegen(verdraengen: false)
                }
            },
            speichernLabel: aktion == .pruefen || aktion == .leer ? "Vorschau" : "Anlegen",
            speichernGesperrt: aktion == .leer || form.title.trimmingCharacters(in: .whitespaces).isEmpty
                || modell.laeuft && !vorgang.gesperrt,
            fussHinweis: vorschau == nil ? "Erst die Vorschau zeigt, was im Weg liegt." : nil,
            zu: { modell.blatt = nil }
        ) {
            RahmenFeld(label: "Titel", text: feld(\.title), stil: .grau, hinweis: "z. B. Jugendtraining")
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
        if !vorgang.gesperrt { vorgang.eingabeGeaendert() }
    }

    private func feld<T>(_ pfad: WritableKeyPath<SerienEingabe, T>) -> Binding<T> {
        Binding(get: { form[keyPath: pfad] }, set: { setze(pfad, $0) })
    }

    private func anlegen(verdraengen: Bool) {
        let (daten, eingabe) = (modell.daten, form)
        modell.sende(vorgang, "Die Serie ist vielleicht schon angelegt.") {
            let e = await daten.legeSerieAn(eingabe, verdraengen: verdraengen)
            // Der naechste Versuch beginnt mit einer neuen Vorschau. Kam die Serie doch an, liegt sie dort im Weg.
            if !e.ok { vorschau = nil }
            return e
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
    @State private var vorgang = Vorgang()
    @State private var beenden = Vorgang()
    /// Enden, die ohne Antwort hinausgingen: Eines davon gilt vielleicht schon. Leer hiess, es bleibt, wie es ist.
    @State private var unbeantwortet: Set<String> = []
    /// Beim Beenden fehlte die Antwort: Wer jetzt noch speichert, legte die abgesagten Termine vielleicht wieder an.
    @State private var vielleichtZuEnde = false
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
            vorgang: vorgang,
            imInhalt: beenden,
            speichern: { speichern(verdraengen: false) },
            speichernLabel: "Änderung speichern",
            speichernGesperrt: !geaendert && unbeantwortet.isEmpty || titel.trimmingCharacters(in: .whitespaces).isEmpty
                || vielleichtZuEnde || beenden.gesperrt || modell.laeuft && !vorgang.gesperrt,
            zu: { modell.blatt = nil }
        ) {
            VStack(alignment: .leading, spacing: 4) {
                Text(serie.titel ?? "Serie").font(.system(size: 30, weight: .heavy)).foregroundStyle(Farbe.ink)
                Text([serie.platzName, tag, serie.artName].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 16))
                    .foregroundStyle(Farbe.ink2)
            }
            .accessibilityElement(children: .combine)
            RahmenFeld(label: "Titel", text: $titel, stil: .grau)
            VonBis(von: $von, bis: $bis)
            ZeitFeld(label: "Läuft bis", wert: ende, datum: VerwaltungZeitwahl.tag($ende), komponenten: .date)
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
            MitGrund(vorgang: beenden) {
                VorgangKnopf(
                    titel: "Serie beenden", vorne: Farbe.redInk, hinten: Farbe.red.opacity(0.1), getoent: true,
                    gesperrt: modell.laeuft && !beenden.gesperrt && !vorgang.gesperrt, federt: false, vorgang: beenden
                ) { beendenFrage = true }
                .confirmationDialog(
                    "Serie beenden?",
                    isPresented: $beendenFrage,
                    titleVisibility: .visible
                ) {
                    Button("Serie beenden", role: .destructive, action: beende)
                    Button("Doch nicht", role: .cancel) {}
                } message: {
                    if let anzahl = serie.kuenftige, anzahl > 0 {
                        Text(anzahl == 1 ? "Ein künftiger Termin wird abgesagt." : "\(anzahl) künftige Termine werden abgesagt.")
                    } else {
                        Text("Es gibt keine weiteren Termine. Vergangene Termine bleiben stehen.")
                    }
                }
            }
        }
        // Zu "Serie beenden" gehoert keine Eingabe: Dessen Grund bleibt stehen.
        .onChange(of: [von, bis, titel, ende]) { if !vorgang.gesperrt { vorgang.eingabeGeaendert() } }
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

    private func speichern(verdraengen: Bool) {
        beenden.vergiss()
        let (daten, von, bis, titel, ende, vorher) = (modell.daten, von, bis, titel, ende, anfang[3])
        // Unveraendert geht das Ende nicht mit: Hat jemand anderes die Serie beendet, legte das alte ihre Termine neu an.
        // Ging schon ein neues ohne Antwort hinaus, kommt das alte nur ausdruecklich zurueck. Auch verdraengt wird nur bis
        // dorthin: Hat jemand die Serie verlaengert, standen die Buchungen danach nicht in der Rueckfrage.
        let (neue, offen) = (unbeantwortet.subtracting([""]), !unbeantwortet.isEmpty)
        let ausdruecklich = ende == vorher && (verdraengen || !neue.isEmpty)
        let gueltigBis = ende == vorher && !ausdruecklich ? "" : ende
        modell.sende(vorgang, "Die Änderung ist vielleicht schon gespeichert.", frage: { kollisionen = $0 }) {
            if ausdruecklich, let nein = await fremdesEnde(neue.union([vorher]), offen: offen) { return nein }
            let e = await daten.aendereSerie(
                id: serie.id, startTime: von, endTime: bis, titel: titel, validTo: gueltigBis, verdraengen: verdraengen
            )
            if e.ohneAntwort { unbeantwortet.insert(gueltigBis) }
            return e
        }
    }

    /// Gilt eines aus `eigene`, darf das alte Ende zurueckkommen (nil). Sonst geht nichts hinaus. `offen`: Einem Versuch
    /// davor fehlt noch die Antwort.
    private func fremdesEnde(_ eigene: Set<String>, offen: Bool) async -> PlatzErgebnis? {
        do {
            let ende = try await modell.daten.serien().first { $0.id == serie.id }?.gueltigBis
            return eigene.contains(VerwaltungLogik.isoZuDeutsch(ende)) ? nil : PlatzErgebnis(ok: false, meldung: VerwaltungLogik.serieAnderesEnde)
        } catch {
            return PlatzErgebnis(ok: false, meldung: Meldung.aus(error).text, ohneAntwort: offen)
        }
    }

    private func beende() {
        vorgang.vergiss()
        let daten = modell.daten
        modell.sende(beenden, "Die Serie ist vielleicht schon beendet.") {
            let e = await daten.beendeSerie(serie.id)
            if e.ohneAntwort { vielleichtZuEnde = true }
            return e
        }
    }
}
