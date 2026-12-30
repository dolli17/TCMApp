/**
 * Verwaltung: Plaetze & Serien (apps/mobile/app/(tabs)/verwaltung/)
 *
 * Verwaltet wird am Rechner (Web unter /admin). Am Handy bleibt, was
 * kurzfristig an den Plaetzen passiert: Plaetze sperren und Serien pflegen,
 * fuer alle mit Platzrechten gleich. Zwei Segmente; der Knopf oben rechts in
 * der Leiste passt zum Segment (Plaetze sperren / Serie anlegen). Die Plaetze
 * stehen nur zum Lesen da, mit dem, was gerade auf ihnen liegt - eine
 * Sperrung fuehrt in den Tab Plaetze, wo sie bearbeitet und aufgehoben wird.
 * Unten steht, was es nur im Web gibt.
 *
 * Den Tab gibt es nur mit Platzrechten (VerwaltungZugang, HauptTabs). Das
 * ist wie im Web nur die Oberflaeche: die RPCs pruefen selbst.
 */

import SwiftUI
import Supabase

// MARK: - Zugang

/**
 * Ob der Tab sichtbar ist und ob mit vollen Rechten. HauptTabs fragt beim
 * Start ich(); ein Fehler zaehlt als "keine Rechte", der Tab bleibt dann weg.
 */
@MainActor @Observable
final class VerwaltungZugang {
    var sichtbar = false
    /// nil, solange es nicht feststeht - dann bleibt der Web-Hinweis weg.
    var admin: Bool?

    func pruefen(_ client: SupabaseClient) async {
        let ich = try? await Verwaltungsdaten(client: client).ich()
        sichtbar = VerwaltungLogik.sichtbar(ich)
        admin = ich.map { $0.volleRechte }
    }
}

// MARK: - Modell

enum VerwaltungAnsicht: String, CaseIterable, Hashable {
    case plaetze, serien

    var label: String {
        switch self {
        case .plaetze: "Plätze"
        case .serien: "Serien"
        }
    }
}

enum VerwaltungBlatt: Identifiable, Equatable {
    case sperren, serieAnlegen
    case serie(Serie)

    var id: String {
        switch self {
        case .sperren: "sperren"
        case .serieAnlegen: "serie-anlegen"
        case let .serie(s): "serie-\(s.id)"
        }
    }
}

@MainActor @Observable
final class VerwaltungModell {
    let daten: Verwaltungsdaten
    private let sitzung: Sitzung

    var ansicht: VerwaltungAnsicht = .plaetze {
        didSet { if ansicht != oldValue { meldungen = [] } }
    }
    var stand: VerwaltungsStand?
    var laedt = true
    var aktualisiert = false
    var fehler: String?
    var blatt: VerwaltungBlatt? {
        didSet { if oldValue == nil, blatt != nil { meldungen = [] } }
    }
    /// Was seit dem letzten Oeffnen eines Blatts herauskam. Zwei sind es, wenn die Antwort erst hinter dem naechsten ankam.
    private(set) var meldungen: [PlatzErgebnis] = []
    var meinName: MeinName?
    /// Ein Blatt sendet, vielleicht auch nach dem Schliessen noch: eins nach dem anderen.
    private(set) var laeuft = false
    /// Seit `stand` hat sich vielleicht etwas geaendert. Eine Serie, die man damit oeffnete, schriebe den alten zurueck.
    private(set) var veraltet = false
    /// Nur das juengste Laden zaehlt: Bei einer Aktion ist vielleicht noch ein aelteres unterwegs.
    @ObservationIgnored private var ladeNummer = 0

    init(_ sitzung: Sitzung) {
        self.sitzung = sitzung
        daten = Verwaltungsdaten(client: sitzung.client)
    }

    func laden(nachladen: Bool = false) async {
        ladeNummer += 1
        let nr = ladeNummer
        if nachladen { aktualisiert = true }
        do {
            let neu = try await daten.laden()
            guard nr == ladeNummer else { return }
            (stand, veraltet, fehler) = (neu, false, nil)
        } catch {
            guard nr == ladeNummer else { return }
            fehler = Meldung.aus(error).text
        }
        laedt = false
        aktualisiert = false
    }

    func ladeName() async {
        meinName = (try? await daten.ich())?.name
    }

    /**
     * Sendet aus einem Blatt. Klappt es, kommt erst der Haken am Knopf, dann schliesst es. Die Meldung sagt mehr als der Haken
     * (wie viele Plaetze, wer verdraengt ist) und steht deshalb immer auf der Seite. `frage` bekommt, wie viele Buchungen im
     * Weg liegen.
     */
    func sende(_ v: Vorgang, _ vielleicht: String, frage: ((Int) -> Void)? = nil, _ tun: @escaping () async -> PlatzErgebnis) {
        guard !laeuft, let lauf = v.starte() else { return }
        let offen = blatt
        laeuft = true
        sitzung.imKonto { [self] in
            var r = await tun()
            laeuft = false
            if Task.isCancelled { return }
            if let n = r.kollisionen {
                // Weder Erfolg noch Fehler, und der Grund von davor ist ueberholt.
                if v.gilt(lauf), v.nochOffen, let frage {
                    v.vergiss()
                    return frage(n)
                }
                r = PlatzErgebnis(ok: false, meldung: PlaetzeLogik.imWegNein(n))
            }
            // Auch nach einem Nein: Vielleicht kam es, weil die Liste einen alten Stand zeigt.
            veraltet = true
            if r.ok {
                v.gelungen(lauf) { [self] haken in
                    if haken.schliesst, blatt == offen { blatt = nil }
                    melde(PlatzErgebnis(ok: true, meldung: r.meldung))
                }
            } else {
                func text(imBlatt: Bool) -> String { r.ohneAntwort ? Fehlschlag.ohneAntwort(vielleicht, imBlatt: imBlatt) : r.meldung }
                let grund = Fehlschlag(text: text(imBlatt: true), feld: ort(v), ohneAntwort: r.ohneAntwort)
                if !v.gescheitert(lauf, grund, dahinter: true) {
                    ErgebnisHaptik.senden(.error)
                    melde(PlatzErgebnis(ok: false, meldung: text(imBlatt: false)))
                }
            }
            await laden()
        }
    }

    /// Wer weggerollt hat, saehe den Grund am Knopf nicht.
    private func ort(_ v: Vorgang) -> String? { v.knopfImBild ? nil : Fehlschlag.unten }

    private func melde(_ e: PlatzErgebnis) {
        meldungen.append(e)
        FehlerAnsage.beimWechsel(e.meldung)
    }

    /// Aendert nichts und darf beliebig oft kommen. Statt des Hakens stehen die Termine da, und der Knopf heisst danach anders.
    /// `gilt`: Die Eingabe ist noch dieselbe.
    func vorschau(_ v: Vorgang, _ f: SerienEingabe, gilt: @escaping () -> Bool, da: @escaping ([SerienTermin]) -> Void) {
        guard !laeuft, let lauf = v.starte() else { return }
        sitzung.imKonto { [self] in
            let r = await daten.vorschau(f)
            if Task.isCancelled { return }
            guard gilt() else { return v.vergiss() }
            switch r {
            case let .success(termine): if v.umbenannt(lauf) { da(termine) }
            case let .failure(m): v.gescheitert(lauf, Fehlschlag(text: m.text, feld: ort(v), wiederholbar: m.ohneAntwort, ohneAntwort: m.ohneAntwort))
            }
        }
    }
}

// MARK: - Bildschirm

struct VerwaltungBildschirm: View {
    @Environment(Sitzung.self) private var sitzung
    /// Das Segment beim Oeffnen (Tests und Bildschirmfotos).
    var start: VerwaltungAnsicht = .plaetze

    var body: some View {
        NavigationStack {
            VerwaltungInhalt(modell: {
                let m = VerwaltungModell(sitzung)
                m.ansicht = start
                return m
            }())
            .zurueckWischen()
        }
    }
}

private struct VerwaltungInhalt: View {
    @Environment(VerwaltungZugang.self) private var zugang
    @Environment(\.scenePhase) private var phase
    @State var modell: VerwaltungModell

    var body: some View {
        let m = modell
        let serien = m.ansicht == .serien
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    SeitenKopf(titel: "Verwaltung") {
                        HStack(spacing: 10) {
                            Glocke()
                            if m.stand != nil {
                                // Wie im Entwurf: blau und rund; auf "Plätze" sperrt er, auf "Serien" legt er an.
                                Button { m.blatt = serien ? .serieAnlegen : .sperren } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 20, weight: .semibold))
                                        .foregroundStyle(Farbe.onBrand)
                                        .frame(width: 44, height: 44)
                                        .background(Farbe.blue, in: Circle())
                                }
                                .buttonStyle(.eintauchend(auf: Farbe.blue, klein: true, haptik: false))
                                .accessibilityLabel(serien ? "Serie anlegen" : "Plätze sperren")
                            }
                        }
                    }
                    ReiterWahl(
                        optionen: VerwaltungAnsicht.allCases.map { ($0, $0.label) },
                        auswahl: Binding(get: { m.ansicht }, set: { m.ansicht = $0 })
                    )
                }
                .padding(.top, 2)
                .padding(.bottom, 22)
                if let f = m.fehler {
                    FehlerZeile(text: f, erneut: Erneut(laeuft: m.aktualisiert) { Task { await m.laden(nachladen: true) } })
                        .padding(.bottom, 16)
                }
                if m.laedt && m.stand == nil {
                    ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                } else if let s = m.stand {
                    ForEach(Array(m.meldungen.enumerated()), id: \.offset) { _, e in
                        Label(e.meldung, systemImage: e.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(e.ok ? Farbe.greenInk : Farbe.redInk)
                            .padding(.bottom, 14)
                    }
                    if serien {
                        let ruht = m.laeuft || m.veraltet
                        SerienListe(serien: s.serien) { m.blatt = .serie($0) }.disabled(ruht)
                    } else {
                        PlatzListe(plaetze: s.plaetze, zustand: s.zustand)
                    }
                    if let admin = zugang.admin {
                        Text(VerwaltungLogik.webHinweis(volleRechte: admin))
                            .font(.footnote)
                            .foregroundStyle(Farbe.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 18)
                    }
                }
            }
            .padding(.horizontal, Entwurf.rand)
            .padding(.bottom, 24)
        }
        .entwurfSeite()
        .navigationTitle("Verwaltung")
        .toolbar(.hidden, for: .navigationBar)
        .tennisAktualisieren { await m.laden(nachladen: true) }
        .sheet(item: Binding(get: { m.blatt }, set: { m.blatt = $0 })) { b in
            VerwaltungBlattInhalt(modell: m, blatt: b)
        }
        .task {
            async let name: Void = m.ladeName()
            await m.laden()
            await name
            #if DEBUG
            // Fuer Bildschirmfotos per simctl (README): `-TCMVerwaltung serien|sperren|serie-anlegen|serie`.
            let argumente = ProcessInfo.processInfo.arguments
            if let i = argumente.firstIndex(of: "-TCMVerwaltung"), i + 1 < argumente.count {
                switch argumente[i + 1] {
                case "serien": m.ansicht = .serien
                case "sperren": m.blatt = .sperren
                case "serie-anlegen":
                    m.ansicht = .serien
                    m.blatt = .serieAnlegen
                case "serie":
                    m.ansicht = .serien
                    if let s = m.stand?.serien.first { m.blatt = .serie(s) }
                default: break
                }
            }
            #endif
        }
        .onChange(of: phase) { _, neu in
            if neu == .active { Task { await m.laden() } }
        }
    }
}

// MARK: - Listen

/// Die Plaetze mit dem, was jetzt auf ihnen liegt; nur eine Sperrung ist tippbar.
private struct PlatzListe: View {
    @Environment(\.zuPlaetze) private var zuPlaetze
    let plaetze: [VerwalteterPlatz]
    let zustand: [String: PlatzJetzt]?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            KleinKopf(titel: "Jetzt", zusatz: "\(plaetze.filter(\.aktiv).count) Plätze aktiv")
            Karte {
                ForEach(Array(plaetze.enumerated()), id: \.element.id) { i, p in
                    let jetzt = p.aktiv ? zustand?[p.id] : nil
                    let hinweis = VerwaltungLogik.platzHinweis(aktiv: p.aktiv, bekannt: zustand != nil, jetzt: jetzt)
                    let fuehrt = VerwaltungLogik.fuehrtZuPlaetzen(jetzt)
                    let zeile = VerwaltungZeile(
                        symbol: .platz(p.kurzname ?? p.name ?? "", gesperrt: hinweis.ton == .rot, aktiv: p.aktiv),
                        titel: p.name ?? "",
                        kontext: p.zusatz,
                        hinweis: hinweis.text,
                        ton: hinweis.ton,
                        pfeil: fuehrt
                    )
                    if i > 0 { Trenner(einzug: 64) }
                    Group {
                        if fuehrt, let id = jetzt?.sperreId {
                            // Bearbeitet und aufgehoben wird eine Sperrung im Platzplan.
                            Button {
                                zuPlaetze(.plan(Platzwunsch(tag: Zeit.berlinDay(Date()), sperreId: id)))
                            } label: { zeile }
                                .buttonStyle(.plain)
                                .accessibilityHint("Öffnet den Platzplan")
                        } else {
                            zeile.accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
            }
        }
    }
}

/// Die angelegten Serien; ein Tippen oeffnet das Blatt zum Aendern.
private struct SerienListe: View {
    let serien: [Serie]
    let oeffnen: (Serie) -> Void

    var body: some View {
        if serien.isEmpty {
            LeerKarte(symbol: "repeat", titel: "Noch keine Serien angelegt.")
        } else {
            VStack(alignment: .leading, spacing: 22) {
                gruppe("Laufend", serien.filter { ($0.kuenftige ?? 0) > 0 })
                gruppe("Keine weiteren Termine", serien.filter { ($0.kuenftige ?? 0) == 0 })
            }
        }
    }

    @ViewBuilder
    private func gruppe(_ titel: String, _ serien: [Serie]) -> some View {
        if !serien.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                KleinKopf(titel: titel, zusatz: serien.count == 1 ? "1 Serie" : "\(serien.count) Serien")
                Karte {
                    ForEach(Array(serien.enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Trenner(einzug: 64) }
                        Button { oeffnen(s) } label: {
                            VerwaltungZeile(
                                symbol: .tag(VerwaltungLogik.kurzeWochentage[(s.wochentag ?? 0) % 7]),
                                titel: s.titel ?? "",
                                zeit: VerwaltungLogik.serienZeit(weekday: s.wochentag, start: s.beginn, ende: s.ende),
                                kontext: VerwaltungLogik.serienKontext(typ: s.artName, platz: s.platzName, bis: s.gueltigBis),
                                hinweis: s.kuenftige.flatMap { $0 > 0 ? "\($0) offen" : nil },
                                ton: .leise,
                                pfeil: true
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }
}

/// Eine Zeile der Verwaltung: Kachel, Titel, Kontext, rechts der Stand.
struct VerwaltungZeile: View {
    enum Kachel {
        /// Platz-Kuerzel; rot, wenn gerade gesperrt
        case platz(String, gesperrt: Bool, aktiv: Bool)
        /// Wochentag einer Serie
        case tag(String)
    }

    let symbol: Kachel
    let titel: String
    var zeit: String?
    var kontext: String?
    var hinweis: String?
    var ton: HinweisTon = .leise
    var pfeil = false

    var body: some View {
        HStack(spacing: 12) {
            kachel
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    beschriftung.fixedSize(horizontal: true, vertical: true)
                    Spacer(minLength: 0)
                    marke
                }
                VStack(alignment: .leading, spacing: 6) {
                    beschriftung
                    marke
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if pfeil { ZeilenPfeil() }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private var beschriftung: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titel).font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
            if let zeit {
                Text(zeit).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Farbe.ink).fixedSize(horizontal: false, vertical: true)
            }
            if let kontext, !kontext.isEmpty {
                Text(kontext).font(.system(size: 14)).foregroundStyle(Farbe.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var marke: some View {
        // Der Stand als Pille wie im Entwurf: frei gruen, Serie blau, gesperrt rot, sonst grau.
        if let hinweis {
            Text(hinweis)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(farbe)
                .fixedSize()
                .padding(.horizontal, 10)
                .frame(minHeight: 26)
                .background(grund, in: Capsule())
        }
    }

    @ViewBuilder private var kachel: some View {
        switch symbol {
        case let .platz(kurz, gesperrt, aktiv):
            Text(VerwaltungLogik.platzChip(kurz))
                .font(.subheadline.weight(.bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(gesperrt ? Farbe.red : aktiv ? Farbe.blue : Farbe.muted, in: Circle())
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .accessibilityHidden(true)
        case let .tag(kurz):
            Text(kurz)
                .font(.caption.weight(.bold))
                .foregroundStyle(Farbe.blueInk)
                .frame(width: 38, height: 38)
                .background(Farbe.blueSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .accessibilityHidden(true)
        }
    }

    private var farbe: Color {
        switch ton {
        case .leise: Farbe.ink2
        case .rot: Farbe.redInk
        // "gold" im Kern meint einen Stand, kein "deins": blau.
        case .gold: Farbe.blueInk
        case .gruen: Farbe.greenInk
        }
    }

    private var grund: Color {
        switch ton {
        case .leise: Farbe.surf3.opacity(0.6)
        case .rot: Farbe.red.opacity(0.12)
        case .gold: Farbe.blueSoft
        case .gruen: Farbe.green.opacity(0.14)
        }
    }
}
