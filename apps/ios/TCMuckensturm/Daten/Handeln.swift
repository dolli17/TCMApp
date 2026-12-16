/**
 * Fuer wen handle ich? Der Umschalter der App (docs/umbau/20-apps.md, Abschnitt 3)
 *
 * Wie daten/Handeln.kt der Android-App: Ein Elternteil handelt fuer sein
 * Kind, ein Zahler sieht die Abrechnung der Personen, fuer die er zahlt.
 * Welche Personen erlaubt sind und welcher Kopf zu welchem Aufruf gehoert,
 * entscheidet der Kern (Kern/Ich.swift) aus der Antwort von ich(); die
 * Datenbank prueft den Kopf noch einmal. Wie apps/web/src/lib/person.ts.
 *
 * Gemerkt wird die gewaehlte Kennung je Geraet in UserDefaults, nicht in
 * der Keychain. Beim Abmelden wird sie geloescht. Eine Kennung, die nicht
 * (mehr) erlaubt ist, wirkt nie: die Koepfe fallen dann auf die eigene
 * Person zurueck.
 *
 * Welche RPC welchen Kopf nimmt, steht in `kopfRpcs` und `abrechnungRpcs`,
 * geprueft gegen docs/native/app-api.json (KopfTests). Widgets und Push
 * rufen ohne Wahl auf: sie zeigen immer die angemeldete Person.
 */

import Foundation
import Observation

/// Wo die gewaehlte Kennung liegt; in Tests ein eigener Speicher.
protocol HandelnSpeicher: Sendable {
    func lesen() -> String?
    func schreiben(_ id: String?)
}

struct HandelnUserDefaults: HandelnSpeicher, @unchecked Sendable {
    static let schluessel = "handeln_fuer"
    let defaults: UserDefaults

    init(_ defaults: UserDefaults = .standard) { self.defaults = defaults }

    func lesen() -> String? { defaults.string(forKey: Self.schluessel) }

    func schreiben(_ id: String?) {
        if let id { defaults.set(id, forKey: Self.schluessel) } else { defaults.removeObject(forKey: Self.schluessel) }
    }
}

/// Die Wahl zur Zeit eines Aufrufs, fuer Rpc (Sendable, ohne Hauptthread).
struct HandelnStand: Sendable {
    let ich: Ich?
    let gewaehlt: String?
    /**
     * Kopf an jedem Aufruf, nicht nur an denen aus kopfRpcs: fuer eine
     * ausdruecklich gewaehlte Person (fest). Wie im Web, dessen Client den
     * Kopf immer mitschickt. Noetig, weil auch plaetze_aktiv, buchungsregeln,
     * belegungsarten_aktiv und verzeichnis die Mitgliedschaft der handelnden
     * Person pruefen: ein Elternteil ohne Mitgliedschaft liest sie nur mit dem
     * Kopf seines Kindes.
     */
    var ueberall = false
    /// Die Datenbank hat den Kopf abgelehnt: zurueck zu mir, ich() neu, Satz zeigen.
    let abgelehnt: @Sendable (String) async -> Void

    init(ich: Ich?, gewaehlt: String?, ueberall: Bool = false, abgelehnt: @escaping @Sendable (String) async -> Void) {
        self.ich = ich
        self.gewaehlt = gewaehlt
        self.ueberall = ueberall
        self.abgelehnt = abgelehnt
    }

    /**
     * Fest fuer eine Person, ohne Speicher und ohne Rueckfall auf die Wahl
     * im Umschalter ("Buchen fuer", Entscheidung 13.12.2026). Lehnt die
     * Datenbank den Kopf ab, bleibt nur ihr Satz: es gibt keine Wahl, die
     * zurueckgesetzt werden muesste.
     */
    static func fest(_ ich: Ich, _ personId: String) -> HandelnStand {
        HandelnStand(ich: ich, gewaehlt: personId, ueberall: true) { _ in }
    }

    /// Gehandelt wird fuer eine andere als die eigene Person (dann ein Kopf); fuer Saetze wie "Angemeldet." statt "Du bist angemeldet.".
    var fuerAndere: Bool {
        guard let ich else { return false }
        return !IchLogik.handelnKopf(ich, gewaehlt).isEmpty
    }

    func kopf(_ rpc: String) -> [String: String] {
        guard let ich else { return [:] }
        if Handeln.abrechnungRpcs.contains(rpc) { return IchLogik.abrechnungKopf(ich, gewaehlt) }
        if ueberall && !Handeln.nieKopf.contains(rpc) { return IchLogik.handelnKopf(ich, gewaehlt) }
        if Handeln.kopfRpcs.contains(rpc) { return IchLogik.handelnKopf(ich, gewaehlt) }
        return [:]
    }
}

@MainActor
@Observable
final class Handeln {
    /// Die letzte Antwort von ich(); nil vor dem ersten Laden.
    private(set) var ich: Ich?
    /// Die gewaehlte Kennung, ungeprueft; erst der Kern entscheidet.
    private(set) var gewaehlt: String?
    /// Zaehlt jeden Wechsel der Person; die Bildschirme laden danach neu (.task(id:)).
    private(set) var wechsel = 0
    /// Der Satz der Datenbank, wenn sie den Kopf abgelehnt hat; der Bildschirm zeigt ihn einmal.
    private(set) var abgelehntSatz: String?

    @ObservationIgnored private let speicher: (any HandelnSpeicher)?
    /// Kopf an jedem Aufruf ausser nieKopf (HandelnStand.ueberall): fuer eine Wahl in der Aktion wie „Für“ im Verein.
    @ObservationIgnored private let ueberall: Bool
    /// Laedt ich() neu; setzt die Sitzung.
    @ObservationIgnored var ichNeuLaden: @MainActor () async -> Void = {}

    init(speicher: (any HandelnSpeicher)? = nil, ueberall: Bool = false) {
        self.speicher = speicher
        self.ueberall = ueberall
    }

    /**
     * Fest fuer eine Person, ohne Speicher (Konto „Familie“): der Kopf geht an
     * jeden Aufruf, die Abrechnung mit abrechnungKopf, auch fuer eine Person,
     * fuer die man nur zahlt. Wie Handeln.fest in Android.
     */
    static func fest(_ ich: Ich, _ personId: String) -> Handeln {
        let h = Handeln(ueberall: true)
        h.ichSetzen(ich)
        h.waehlen(personId)
        return h
    }

    /// Nach dem Laden von ich(): die gemerkte Wahl dazuholen.
    func ichSetzen(_ neu: Ich?) {
        ich = neu
        if gewaehlt == nil { gewaehlt = speicher?.lesen() }
    }

    /// Fuer wen gehandelt wird: die gewaehlte Person, wenn sie erlaubt ist, sonst die eigene.
    var handelndePerson: IchPerson? { ich.flatMap { IchLogik.gewaehltePerson($0, gewaehlt) } }

    /// Wessen Abrechnung gezeigt wird: auch eine Person, fuer die man nur zahlt.
    var abrechnungsPerson: IchPerson? {
        guard let ich else { return nil }
        let erlaubt = IchLogik.abrechnungsPersonen(ich)
        return erlaubt.first { $0.id == gewaehlt } ?? erlaubt.first
    }

    /// Eine andere als die eigene Person ist zum Handeln gewaehlt: dann der Hinweis "Du handelst für …".
    var fuerAndere: IchPerson? {
        guard let p = handelndePerson, let eigene = ich?.person?.id, p.id != eigene else { return nil }
        return p
    }

    /// Die Wahl fuer einen Aufruf, ohne Hauptthread.
    var stand: HandelnStand {
        HandelnStand(ich: ich, gewaehlt: gewaehlt, ueberall: ueberall) { [weak self] satz in
            await self?.kopfAbgelehnt(satz)
        }
    }

    /// Der Kopf fuer einen Aufruf: abrechnungKopf, handelnKopf oder keiner.
    func kopf(_ rpc: String) -> [String: String] { stand.kopf(rpc) }

    /// Waehlt eine Person aus abrechnungsPersonen; eine fremde wird ignoriert.
    func waehlen(_ id: String) {
        guard let ich, IchLogik.abrechnungsPersonen(ich).contains(where: { $0.id == id }) else { return }
        guard id != gewaehlt else { return }
        gewaehlt = id
        speicher?.schreiben(id == ich.person?.id ? nil : id)
        wechsel += 1
    }

    /// "Zurück zu mir".
    func zurueckZuMir() {
        guard let eigene = ich?.person?.id else { return zuruecksetzen() }
        waehlen(eigene)
    }

    /// Die Wahl vergessen (abgelehnter Kopf).
    func zuruecksetzen() {
        let vorher = gewaehlt
        gewaehlt = ich?.person?.id
        speicher?.schreiben(nil)
        if vorher != gewaehlt { wechsel += 1 }
    }

    /// Beim Abmelden: alles vergessen.
    func abmelden() {
        speicher?.schreiben(nil)
        gewaehlt = nil
        ich = nil
        abgelehntSatz = nil
    }

    /**
     * Die Datenbank hat den Kopf abgelehnt (istHandelnAbgelehnt): zurueck auf
     * die eigene Person, ich() neu laden, den Satz der Datenbank zeigen.
     */
    func kopfAbgelehnt(_ satz: String) async {
        zuruecksetzen()
        abgelehntSatz = satz
        await ichNeuLaden()
    }

    func abgelehntGezeigt() { abgelehntSatz = nil }

    /**
     * Die RPCs mit "Kopf: ja" in docs/native/app-api.md (app-api.json,
     * kopf.wirkt), ohne die beiden der Abrechnung. Seit Teil 21 (S13)
     * stehen auch kuendigen, kuendigung_zuruecknehmen und
     * meine_zustimmungen im Vertrag.
     */
    nonisolated static let kopfRpcs: Set<String> = [
        "anmeldung_aendern", "buchung_anlegen", "buchung_austragen", "buchung_mitspielen",
        "buchung_mitspieler_setzen", "buchung_stornieren", "buchung_suche_setzen", "entnahme_buchen",
        "entnahme_stornieren", "konto_loeschen", "konto_loeschen_pruefen", "mein_arbeitsdienst",
        "mein_kontingent", "mein_onboarding", "mein_profil", "mein_wartelistenplatz",
        "meine_arbeitsstunden", "meine_buchungen", "meine_entnahmen", "meine_getraenke_summe",
        "meine_merkmale", "merkmal_entfernen", "merkmal_setzen", "offene_spiele",
        "onboarding_abschliessen", "onboarding_stammdaten_speichern", "person_aendern",
        "rechtstexte_zustimmen", "tagesplan", "veranstaltung_abmelden", "veranstaltung_anmelden",
        "veranstaltungen_fuer_mich",
        "kuendigen", "kuendigung_zuruecknehmen", "meine_zustimmungen",
        // TCM-97: pruefen die Mitgliedschaft der betroffenen Person (private.ist_mitglied()).
        "belegungsarten_aktiv", "buchungsregeln", "getraenkekarte", "plaetze_aktiv", "verzeichnis",
    ]

    /// Kopf aus abrechnungKopf: auch fuer Personen, fuer die man zahlt.
    nonisolated static let abrechnungRpcs: Set<String> = ["mein_beitrag", "meine_forderungen"]

    /// Nie mit Kopf, auch nicht bei fester Person: ich() und was ihn ablehnt (app-api.json, kopf.ohne).
    nonisolated static let nieKopf: Set<String> = ["ich", "mandat_erteilen", "kinderzugang_pausieren"]

    /**
     * Ruft die App auf, stehen aber (noch) nicht in app-api.json. Alle ohne
     * Kopf. Seit Teil 23 (Z-e) leer: kinderzugang_pausieren steht im Vertrag,
     * ohne Kopf, mit der Person als Parameter.
     */
    nonisolated static let nichtImVertrag: Set<String> = []
}
