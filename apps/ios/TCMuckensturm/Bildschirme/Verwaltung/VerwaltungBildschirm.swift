/**
 * Verwaltung: Plaetze & Serien (apps/mobile/app/(tabs)/verwaltung/)
 *
 * Verwaltet wird am PC (Web unter /admin). Am Handy bleibt, was kurzfristig
 * an den Plaetzen passiert: Plaetze sperren und Serien pflegen. Zwei
 * Segmente; der Knopf oben rechts in der Leiste passt zum Segment (Plaetze
 * sperren / Serie anlegen). Die Plaetze stehen nur zum Lesen da, mit dem, was gerade auf
 * ihnen liegt - eine Sperrung fuehrt in den Tab Plaetze, wo sie bearbeitet
 * und aufgehoben wird. Unten verweist eine Karte ins Web: Admins auf
 * /admin, den Platzwart auf /admin/plaetze.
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
    /// Nur mit vollen Rechten (TCM-134): Hinweise, Mitglieder, Beitragsarten, Rechtstexte.
    case mitglieder

    var label: String {
        switch self {
        case .plaetze: "Plätze"
        case .serien: "Serien"
        case .mitglieder: "Mitglieder"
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

    var ansicht: VerwaltungAnsicht = .plaetze {
        didSet { if ansicht != oldValue { meldung = nil } }
    }
    var stand: VerwaltungsStand?
    var laedt = true
    var aktualisiert = false
    var fehler: String?
    var blatt: VerwaltungBlatt?
    /// Ergebnis der letzten Aktion, steht unter dem gelben Knopf.
    var meldung: PlatzErgebnis?
    var meinName: MeinName?
    /// Zaehlt hoch, wenn das Segment "Mitglieder" neu laden soll (Herunterziehen).
    var mitgliederNeu = 0

    init(client: SupabaseClient) {
        daten = Verwaltungsdaten(client: client)
    }

    func laden(nachladen: Bool = false) async {
        if nachladen { aktualisiert = true }
        do {
            stand = try await daten.laden()
            fehler = nil
        } catch {
            fehler = Meldung.aus(error).text
        }
        laedt = false
        aktualisiert = false
    }

    /// Herunterziehen: das Segment "Mitglieder" laedt selbst, die anderen ueber `laden`.
    func auffrischen() async {
        if ansicht == .mitglieder { mitgliederNeu += 1 } else { await laden(nachladen: true) }
    }

    func ladeName() async {
        meinName = (try? await daten.ich())?.name
    }

    /// Nach einer Aktion im Blatt: Meldung zeigen, Blatt zu, neu laden.
    func erledigt(_ e: PlatzErgebnis) async {
        blatt = nil
        meldung = e
        await laden()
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
                let m = VerwaltungModell(client: sitzung.client)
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
        let mitglieder = m.ansicht == .mitglieder && zugang.admin == true
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 18) {
                    SeitenKopf(titel: "Verwaltung") {
                        HStack(spacing: 10) {
                            Glocke()
                            if m.stand != nil && !mitglieder {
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
                        optionen: MitgliederLogik.ansichten(volleRechte: zugang.admin).map { ($0, $0.label) },
                        auswahl: Binding(get: { m.ansicht }, set: { m.ansicht = $0 })
                    )
                }
                .padding(.top, 2)
                .padding(.bottom, 22)
                if mitglieder {
                    MitgliederAnsicht(neu: m.mitgliederNeu)
                } else if let f = m.fehler {
                    FehlerZeile(text: f, erneut: Erneut(laeuft: m.aktualisiert) { Task { await m.laden(nachladen: true) } })
                        .padding(.bottom, 16)
                }
                if mitglieder {
                    EmptyView()
                } else if m.laedt && m.stand == nil {
                    ProgressView().tint(Farbe.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                } else if let s = m.stand {
                    if let e = m.meldung {
                        Label(e.meldung, systemImage: e.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(e.ok ? Farbe.greenInk : Farbe.redInk)
                            .padding(.bottom, 14)
                    }
                    if serien {
                        SerienListe(serien: s.serien) { m.blatt = .serie($0) }
                    } else {
                        PlatzListe(plaetze: s.plaetze, zustand: s.zustand)
                    }
                    if let admin = zugang.admin {
                        WebHinweis(admin: admin).padding(.top, 18)
                    }
                }
            }
            .padding(.horizontal, Entwurf.rand)
            .padding(.bottom, 24)
        }
        .entwurfSeite()
        .navigationTitle("Verwaltung")
        .toolbar(.hidden, for: .navigationBar)
        .tennisAktualisieren { await m.auffrischen() }
        .sensoryFeedback(trigger: m.meldung?.meldung) { _, neu in neu == nil ? nil : .success }
        .sheet(item: Binding(get: { m.blatt }, set: { m.blatt = $0 })) { b in
            VerwaltungBlattInhalt(modell: m, blatt: b)
        }
        .navigationDestination(for: VerwaltungZiel.self) { ziel in
            VerwaltungZielSeite(ziel: ziel)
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
                case "mitglieder": m.ansicht = .mitglieder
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

// MARK: - Web

/**
 * Mitglieder, Kasse, Getraenke und die Plaetze selbst gibt es nur im Web.
 * Ohne Webadresse (lokal) steht nur der Satz da.
 */
struct WebHinweis: View {
    @Environment(Sitzung.self) private var sitzung
    @Environment(\.openURL) private var oeffnen
    let admin: Bool

    var body: some View {
        let link = sitzung.umgebung.webLink(VerwaltungLogik.webPfad(admin: admin))
        VStack(alignment: .leading, spacing: 8) {
            Karte {
                Button { if let link { oeffnen(link) } } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Farbe.blueInk)
                            .frame(width: 34, height: 34)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(VerwaltungLogik.webTitel(admin: admin)).font(.system(size: 17, weight: .semibold)).foregroundStyle(Farbe.ink)
                            Text(VerwaltungLogik.webText(admin: admin)).font(.system(size: 14)).foregroundStyle(Farbe.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        if link != nil { ZeilenPfeil() }
                    }
                    .padding(14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(link == nil)
                .accessibilityAddTraits(.isLink)
                .accessibilityHint(link == nil ? "" : "Öffnet die Verwaltung im Browser")
            }
        }
    }
}
