/**
 * Plaetze - der Belegungsplan (apps/mobile/app/(tabs)/plaetze/index.tsx)
 *
 * Eine einzige Uebersicht (docs/design/stitch, "Plaetze (Belegungsplan
 * Final)"): oben die Tagesleiste, dann der Umschalter, darunter das Raster - Plaetze als Spalten,
 * Uhrzeiten als Zeilen -, in dem eine freie Flaeche Platz und Beginn
 * auswaehlt; gebucht wird ueber die Leiste unten.
 *
 * Ob gebucht werden kann, entscheidet canStartAt (Kern); durchgesetzt wird
 * es ausschliesslich in buchung_anlegen. Der Plan haelt sich ueber Realtime
 * aktuell und laedt beim Zurueckkehren in den Vordergrund nach.
 *
 * Oben unter dem Titel der Umschalter Belegung | Meine & offene Spiele
 * (Bereichsreiter.tsx). Die Sicht liegt im PlaetzeZustand, den HauptTabs
 * haelt - so fuehren Home, Push und Widgets ueber `zuPlaetze` gezielt hin.
 */

import SwiftUI

@MainActor @Observable
final class PlaetzeZustand {
    var sicht: PlaetzeSicht = .belegung
    /// Die offenen Spiele oben (U75) - wer ueber "Mitspielen" kommt, sucht sie.
    var offeneZuerst = false
    var spiel: String?
    var wunsch: Platzwunsch?
    /// "8 Plätze · 08 bis 21 Uhr" aus der Belegung - steht auch ueber den Spielen.
    var kopfzeile: String?
    /// "Mitspielen" aus der Liste: ob es gerade hinausgeht und bei welchen Spielen die Antwort fehlte. Steht hier, weil
    /// die Liste mit jedem Reiterwechsel neu entsteht.
    var beitrittUnterwegs = false
    var beitrittUnbeantwortet: Set<String> = []
    /// Aus einem Blatt geht gerade etwas hinaus. Hier gilt es fuer beide Ansichten: Dieselbe Buchung oeffnet sich auch aus
    /// "Deine Termine", und die Karte davor ist dann vielleicht noch nicht fertig.
    var laeuft = false
    /// Buchungen, deren Mitspieler ohne Antwort hinausgingen.
    @ObservationIgnored var besetzungOffen: Set<String> = []

    func oeffne(_ ziel: PlaetzeZiel) {
        wunsch = nil
        spiel = nil
        switch ziel {
        case .belegung:
            sicht = .belegung
        case let .plan(plan):
            wunsch = plan
            sicht = .belegung
        case let .spiele(offen, id):
            spiel = id
            offeneZuerst = offen
            sicht = .spiele
        }
    }

    /// Der erste Ladeversuch kann fehlschlagen. Erst ein lesbarer Plan entscheidet über die gewählte Zeit.
    func wunschEinloesen(_ m: PlaetzeModell) {
        guard let wunsch, m.ladeFehler == nil, wunsch.tag == m.datum, m.allesGilt else { return }
        self.wunsch = nil
        guard m.auswahl == nil, m.fenster == nil else { return }
        m.wunschOeffnen(wunsch)
    }

    /// Wer gleich bei den Spielen landet, sieht dieselbe Unterzeile, ohne vorher auf der Belegung gewesen zu sein.
    func ladeKopfzeile(_ start: Startdaten) async {
        guard kopfzeile == nil, let plaetze = try? await start.plaetze(), let regeln = try? await start.buchungsregeln() else { return }
        kopfzeile = PlaetzeLogik.kopfzeile(
            plaetze: plaetze.count, oeffnung: Zeit.timeToMinutes(regeln.oeffnung ?? "08:00"), schluss: Zeit.timeToMinutes(regeln.schluss ?? "21:00")
        )
    }

    /// Per Umschalter: die Spiele wieder in der gewohnten Reihenfolge.
    func wechsle(zu neu: PlaetzeSicht) {
        wunsch = nil
        spiel = nil
        if neu == .spiele { offeneZuerst = false }
        sicht = neu
    }
}

extension View {
    /// Haengt die Plaetze an die Tabs (HauptTabs): stellt den Zustand und `zuPlaetze` bereit.
    func plaetzeTab(_ zustand: PlaetzeZustand, tab: Binding<HauptTab>) -> some View {
        environment(zustand)
            .environment(\.zuPlaetze) { ziel in
                zustand.oeffne(ziel)
                tab.wrappedValue = .plaetze
            }
    }
}

struct PlaetzeBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(PlaetzeZustand.self) private var zustand

    var body: some View {
        // Ohne die feste Huelle haengt der ganze Tab an der Sicht: Fuehrte ein Kaltstart zu den Spielen und kam dann der
        // Tab "Verwaltung" dazu, blieb "Plätze" leer.
        ZStack { sicht.transition(.identity) }
    }

    @ViewBuilder private var sicht: some View {
        // Ohne Mitgliedschaft statt Belegung und Spielen der Weg zum Antrag (wie Android und Web).
        if sitzung.ich?.mitglied == false {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        // Ohne Reiter, sie fuehrten hier nirgendwohin.
                        SeitenKopf(titel: "Plätze") { Glocke() }.padding(.top, 2)
                        NurFuerMitglieder(text: NurMitglieder.buchen)
                    }
                    .padding(.horizontal, Entwurf.rand)
                }
                .plaetzeTitel()
            }
        } else {
            switch zustand.sicht {
            case .belegung: PlaetzeInhalt(modell: PlaetzeModell(sitzung, zustand))
            case .spiele: SpieleBildschirm()
            }
        }
    }
}

/// Oben in beiden Sichten wie im Entwurf: gross "Plätze" mit Unterzeile und Glocke, die Reiter als Kapseln, in der Belegung die Tage.
struct PlaetzeKopf<Tage: View>: View {
    @Environment(PlaetzeZustand.self) private var zustand
    /// "8 Plätze · 08 bis 21 Uhr" - steht als Unterzeile unter dem Titel.
    var unterzeile: String?
    @ViewBuilder var tage: Tage

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SeitenKopf(titel: "Plätze", unterzeile: unterzeile) { Glocke() }
            ReiterWahl(
                optionen: PlaetzeSicht.allCases.map { ($0, $0.label) },
                auswahl: Binding(get: { zustand.sicht }, set: { zustand.wechsle(zu: $0) })
            )
            tage
        }
        .padding(.top, 2)
    }
}

extension View {
    /// Beide Sichten ohne Leiste: Titel und Glocke stehen im eigenen Kopf.
    func plaetzeTitel(_ unterzeile: String? = nil) -> some View {
        navigationTitle("Plätze").entwurfSeite()
    }
}

private struct PlaetzeInhalt: View {
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var ruhig
    @Environment(PlaetzeZustand.self) private var zustand
    @State var modell: PlaetzeModell
    /// Breite des Rasters, gemessen - Kopf und Raster rechnen damit dieselben Spalten.
    @State private var breite: CGFloat = 0
    /// Fuer welchen Tag schon zur Uhrzeit gerollt wurde
    @State private var gerolltFuer: String?
    @State private var jetztSichtbar = false
    /// Womit dieser Bildschirm kam, bis es eingeloest ist. Ohne das naehme einer, der gerade geht, den Wunsch des naechsten.
    @State private var eigenerWunsch: Platzwunsch?

    var body: some View {
        let m = modell
        NavigationStack {
            ScrollViewReader { leser in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Tokens.Abstand.m, pinnedViews: [.sectionHeaders]) {
                    PlaetzeKopf(
                        unterzeile: PlaetzeLogik.kopfzeile(plaetze: m.plaetze.count, oeffnung: m.oeffnung, schluss: m.schluss)
                            ?? zustand.kopfzeile ?? " "
                    ) { Tagesleiste(modell: m) }
                    if let f = m.ladeFehler {
                        Fehlerzeile(text: f, laeuft: m.aktualisiert) { Task { await m.vonHand() } }
                    }
                    if m.laedt && m.geladenFuer != m.datum {
                        ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.top, 40)
                    } else if m.geladenFuer == m.datum {
                        if let text = PlaetzeLogik.kontingentText(m.kontingent) {
                            Text(text).leise().fixedSize(horizontal: false, vertical: true)
                        }
                        ZeitenKnopf(text: "Nur freie Zeiten", aktiv: m.nurFrei) {
                            m.auswahl = nil
                            m.nurFrei.toggle()
                        }
                        if m.nurFrei {
                            FreieZeiten(modell: m)
                        } else {
                            RasterLegende()
                            Section {
                                PlatzRaster(modell: m, breite: breite) { jetztSichtbar = $0 }
                                    .padding(.top, PlatzRaster.kopfFest(breite: breite, anzahl: m.plaetze.count) ? -Tokens.Abstand.m : 0)
                                    // Je Tag ein eigenes Raster, sonst blendeten die Belegungen des alten Tages in die des neuen ueber.
                                    .id(m.datum)
                            } header: {
                                if PlatzRaster.kopfFest(breite: breite, anzahl: m.plaetze.count) {
                                    PlatzRasterKopf(modell: m, breite: breite)
                                }
                            }
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { breite = $0 }
                .padding(.horizontal, Entwurf.rand)
                .padding(.bottom, Tokens.Abstand.abschnitt * 2)
            }
            // Die Buchungsleiste verkleinert die sichtbare Höhe der Liste.
            // Ohne festen Anker rückt nur eine verdeckte Zeile nach.
            .onChange(of: m.auswahl) { _, neu in
                guard m.nurFrei, let neu else { return }
                withAnimation(ruhig ? nil : .easeOut(duration: 0.18)) { leser.scrollTo(neu.minute) }
            }
            // Heute beim ersten Laden zur Uhrzeit rollen, wenn sie sonst nicht im Bild waere. Sonst bleiben Titel, Reiter und Tage stehen.
            .task(id: m.geladenFuer) {
                guard !m.nurFrei, let tag = m.geladenFuer, tag != gerolltFuer, tag == Zeit.berlinDay(Date()) else { return }
                // Erst wenn das Raster steht, gibt es die Sprungmarke.
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled, !m.nurFrei, m.fenster == nil else { return }
                gerolltFuer = tag
                guard !jetztSichtbar else { return }
                withAnimation(ruhig ? nil : .snappy) { leser.scrollTo(PlatzRaster.jetztMarke, anchor: .top) }
            }
            }
            .tennisAktualisieren { await m.vonHand() }
            .plaetzeTitel(PlaetzeLogik.kopfzeile(plaetze: m.plaetze.count, oeffnung: m.oeffnung, schluss: m.schluss))
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let t = m.meldung { Toast(meldung: t) { m.meldung = nil } }
                    if let a = m.auswahl, let p = m.platz(a.courtId), m.fenster == nil {
                        BuchenLeiste(platz: p, auswahl: a, dauer: m.dauer, tag: m.datum) { m.buchenAuf(p, minute: a.minute) }
                    }
                }
                .padding(.horizontal, Tokens.Abstand.m)
                .padding(.bottom, 8)
                .animation(ruhig ? nil : .snappy, value: m.meldung)
                .animation(ruhig ? nil : .easeOut(duration: 0.18), value: m.auswahl)
            }
            .zurueckWischen()
        }
        .sheet(item: Binding(get: { m.fenster }, set: { if $0 == nil { m.schliesseFenster() } })) { f in
            Buchungsblatt(modell: m, fenster: f)
        }
        // Erstes Laden, Rueckkehr auf den Tab und jeder Tageswechsel.
        .task(id: m.datum) {
            if let wunsch = zustand.wunsch, wunsch.tag != m.datum {
                m.waehleTag(wunsch.tag)
                return
            }
            if zustand.wunsch != nil { m.auswahl = nil }
            eigenerWunsch = zustand.wunsch
            await m.tagLaden()
            guard !Task.isCancelled else { return }
            zustand.wunschEinloesen(m)
            eigenerWunsch = zustand.wunsch
            zustand.kopfzeile = PlaetzeLogik.kopfzeile(plaetze: m.plaetze.count, oeffnung: m.oeffnung, schluss: m.schluss)
            #if DEBUG
            // Fuer Bildschirmfotos per simctl: `-TCMBuchen 17:00` oeffnet das Buchungsblatt auf dem zweiten Platz.
            let argumente = ProcessInfo.processInfo.arguments
            if let i = argumente.firstIndex(of: "-TCMBuchen"), i + 1 < argumente.count, m.fenster == nil,
               let p = m.plaetze.dropFirst().first ?? m.plaetze.first {
                let t = argumente[i + 1].split(separator: ":").compactMap { Int($0) }
                if t.count == 2 { m.buchenAuf(p, minute: t[0] * 60 + t[1]) }
            }
            // `-TCMBuchung eigen|fremd` oeffnet die eigene bzw. eine fremde Buchung des Tages.
            if let i = argumente.firstIndex(of: "-TCMBuchung"), i + 1 < argumente.count, m.fenster == nil,
               let b = m.belegung.first(where: {
                   argumente[i + 1] == "sperre" ? $0.sorte == "sperrung"
                       : $0.sorte == "buchung" && ($0.istEigene == true) == (argumente[i + 1] == "eigen")
                       && (argumente[i + 1] != "fremd" || (Zeit.datum($0.ende) ?? .distantPast) > Date())
               }) {
                m.oeffne(b)
            }
            #endif
        }
        // Nach einem Fehler erst, wenn auch Spielformen und Rechte da sind.
        .onChange(of: m.vollstaendig) { _, neu in
            guard neu, eigenerWunsch != nil, eigenerWunsch == zustand.wunsch else { return }
            zustand.wunschEinloesen(m)
            eigenerWunsch = zustand.wunsch
        }
        .task { await m.beobachte() }
        // Nicht am Ende von beobachte: Bis dahin kann der Tab schon wieder da sein.
        .onDisappear { m.verpasst() }
        // Und noch einmal: Ein eigener Vorgang von davor lud inzwischen vielleicht neu, ohne dass danach jemand hinhoerte.
        .onAppear { m.verpasst() }
        // Was waehrend des Schlafs passiert ist, hat der Kanal nicht gesehen.
        .onChange(of: phase) { _, neu in
            if neu == .active { Task { await m.laden() } }
        }
        // Die Hervorhebung nach einer Aktion bleibt fuenf Sekunden.
        .task(id: m.markiert) {
            guard m.markiert != nil else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { m.markiert = nil }
        }
        // Hinter einem Blatt sieht sie niemand: Die Frist laeuft erst, wenn es zu ist.
        .task(id: m.fenster == nil ? m.meldung : nil) {
            guard m.fenster == nil, m.meldung != nil else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { m.meldung = nil }
        }
    }
}

private struct ZeitenKnopf: View {
    @Environment(\.accessibilityReduceMotion) private var ruhig
    let text: String
    let aktiv: Bool
    let aktion: () -> Void

    var body: some View {
        Button(action: aktion) {
            HStack(spacing: 6) {
                if aktiv { Image(systemName: "checkmark").accessibilityHidden(true) }
                Text(text)
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .foregroundStyle(aktiv ? Farbe.onBrand : Farbe.blueInk)
            .background(aktiv ? Farbe.blue : Farbe.surf, in: Capsule())
            .overlay(Capsule().strokeBorder(aktiv ? Farbe.blue : Farbe.line2))
            .animation(ruhig ? nil : .easeOut(duration: 0.18), value: aktiv)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(aktiv ? .isSelected : [])
    }
}

/// Alle buchbaren Anfänge einschließlich der halben Stunden, nach Beginn gruppiert.
private struct FreieZeiten: View {
    let modell: PlaetzeModell

    var body: some View {
        let m = modell
        TimelineView(.periodic(from: .now, by: 60)) { kontext in
            let zeiten = m.freieZeiten(kontext.date)
            VStack(alignment: .leading, spacing: Tokens.Abstand.m) {
                if zeiten.isEmpty && !PlaetzeLogik.kontingentAus(m.kontingent) {
                    Text("An diesem Tag ist keine Zeit mehr frei.").leise()
                }
                ForEach(zeiten, id: \.minute) { zeile in
                    let von = Zeit.minutesToTime(zeile.minute)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("\(von) – \(Zeit.minutesToTime(zeile.minute + m.dauer))")
                            .font(.headline).monospacedDigit().accessibilityAddTraits(.isHeader)
                        UmbruchStapel(abstand: 8, zeilenabstand: 8) {
                            ForEach(zeile.plaetze, id: \.courtId) { p in
                                let name = m.platz(p.courtId)?.name ?? "Platz"
                                let aktiv = m.auswahl?.courtId == p.courtId && m.auswahl?.minute == zeile.minute
                                ZeitenKnopf(text: name, aktiv: aktiv) {
                                    m.auswahl = aktiv ? nil : Auswahl(courtId: p.courtId, minute: zeile.minute, bis: p.until)
                                }
                                .accessibilityLabel("\(name) um \(von) wählen")
                            }
                        }
                        Divider()
                    }
                    .padding(.bottom, 8)
                    .id(zeile.minute)
                }
            }
        }
    }
}

// MARK: - Tagesleiste

/// Die buchbaren Tage als Pillen - nur so viele, wie vorlauf_tage erlaubt. Der gewaehlte Tag ist blau.
private struct Tagesleiste: View {
    @Environment(PlaetzeZustand.self) private var zustand
    @Environment(\.accessibilityReduceMotion) private var ruhig
    let modell: PlaetzeModell

    var body: some View {
        let m = modell
        ScrollViewReader { leser in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(m.tage, id: \.self) { t in
                        TagKachel(tag: t, heute: m.heute, aktiv: t == m.datum) {
                            zustand.wunsch = nil
                            m.waehleTag(t)
                        }
                        .id(t)
                    }
                }
                .padding(.horizontal, Tokens.Abstand.rand)
                .padding(.vertical, 2)
            }
            .padding(.horizontal, -Tokens.Abstand.rand)
            .onChange(of: m.datum) { _, neu in withAnimation(ruhig ? nil : .snappy) { leser.scrollTo(neu, anchor: .center) } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tag wählen")
    }
}

/// Ein Tag wie in der Kalender-App: oben der Wochentag, darunter die Zahl im Kreis. Gewaehlt blau gefuellt, heute blaue Zahl.
struct TagKachel: View {
    let tag: String
    var heute: String?
    let aktiv: Bool
    let aktion: () -> Void

    var body: some View {
        let k = PlaetzeLogik.kachel(tag)
        let istHeute = tag == heute
        Button(action: aktion) {
            VStack(spacing: 8) {
                Text(k.wochentag)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(istHeute ? Farbe.blueInk : Farbe.ink2)
                    .lineLimit(1)
                Text("\(k.tag)")
                    .font(.system(size: 24, weight: aktiv || istHeute ? .semibold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(aktiv ? Farbe.onBrand : istHeute ? Farbe.blueInk : Farbe.ink)
                    .frame(width: 46, height: 46)
                    .background(aktiv ? Farbe.blue : Color.clear, in: Circle())
            }
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .frame(width: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(PlaetzeLogik.lesbar(tag) + (istHeute ? ", heute" : ""))
        .accessibilityAddTraits(aktiv ? [.isSelected] : [])
    }
}

// MARK: - Leiste und Toast

/// Unten ueber dem Inhalt: Platz und Zeit der Auswahl, daneben "Buchen".
private struct BuchenLeiste: View {
    let platz: AktiverPlatz
    let auswahl: Auswahl
    let dauer: Int
    var tag: String?
    let aktion: () -> Void

    var body: some View {
        // Wie im Entwurf: weisse Karte mit Schatten, links Platz und Zeit, rechts gross "Buchen".
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("\(platz.name ?? "") · \(Zeit.minutesToTime(auswahl.minute)) – \(Zeit.minutesToTime(auswahl.minute + dauer))")
                    .font(.system(size: 19, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Farbe.ink)
                    .minimumScaleFactor(0.8)
                Text([tag.map(PlaetzeLogik.wochentagLang), "frei bis \(Zeit.minutesToTime(auswahl.bis))"].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(Farbe.ink2)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: aktion) {
                Text("Buchen")
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(Farbe.onBrand)
                    .padding(.horizontal, 24)
                    .frame(minHeight: 50)
                    .background(Farbe.blue, in: Capsule())
            }
            .buttonStyle(.eintauchend(auf: Farbe.blue))
            .accessibilityLabel("\(platz.name ?? "") um \(Zeit.minutesToTime(auswahl.minute)) Uhr buchen")
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 10)
        .background(Farbe.surf, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Farbe.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

/// Rueckmeldung nach einer Aktion, unten ueber der Leiste (Toast.tsx).
struct Toast: View {
    let meldung: ToastMeldung
    let schliessen: () -> Void

    var body: some View {
        Button(action: schliessen) {
            HStack(spacing: 10) {
                Image(systemName: meldung.ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(meldung.ok ? Farbe.green : Farbe.red)
                Text(meldung.text)
                    .font(Schrift.text(.halbfett, 15))
                    .foregroundStyle(Farbe.bg)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(Farbe.ink, in: RoundedRectangle(cornerRadius: 22))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(meldung.text)
        .accessibilityHint("Schließt die Meldung")
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .onAppear { UIAccessibility.post(notification: .announcement, argument: meldung.text) }
    }
}

extension PlaetzeKopf where Tage == EmptyView {
    init(unterzeile: String? = nil) {
        self.init(unterzeile: unterzeile) { EmptyView() }
    }
}
