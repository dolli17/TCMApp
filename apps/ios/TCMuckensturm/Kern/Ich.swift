/**
 * Wer bin ich, und fuer wen handle ich?
 *
 * Portierung aus packages/core/src/ich.ts, wie kern/Ich.kt der Android-App.
 * public.ich() liefert Zugang und Grund, Rollen, volle Rechte, ob die Person
 * Mitglied ist und die Personen im Umschalter. Die Datenbank liest aus dem
 * Kopf x-tcm-person, fuer wen gehandelt wird; erlaubt sind die eigene Person
 * und Personen mit art = vertretung. Fuer art = zahler darf man nicht
 * handeln, man sieht nur ihre Abrechnung (abrechnungKopf: mein_beitrag,
 * meine_forderungen). Gepruefte Faelle: packages/core/golden/umschalter.json.
 */

import Foundation

/// Eine Person im Umschalter. Unbekannte Werte von art bleiben als Text stehen.
struct IchPerson: Equatable, Sendable, Identifiable {
    let id: String
    let vorname: String
    let nachname: String
    var minderjaehrig = false
    var mitglied = false
    /// "selbst", "vertretung" oder "zahler"
    let art: String
    var onboardingOffen = false
}

struct IchKurz: Equatable, Sendable {
    let id: String
    let vorname: String
    let nachname: String
}

/// Antwort von public.ich().
struct Ich: Equatable, Sendable {
    var zugang = false
    var grund: String?
    var theke = false
    var person: IchKurz?
    var rollen: [String] = []
    var volleRechte = false
    var mitglied = false
    var onboardingOffen = false
    var brauchtMandat = false
    var hatMandat = false
    var personen: [IchPerson] = []

    /// Platzrechte: Platzwart oder volle Rechte (hatPlatzRechte in rollen.ts).
    var platzRechte: Bool { IchLogik.hatPlatzRechte(rollen) || volleRechte }
}

enum IchLogik {
    /// Name des Kopfs, aus dem die Datenbank liest, fuer wen gehandelt wird.
    static let handelnKopfName = "x-tcm-person"

    private static func personLesen(_ o: [String: JSONWert]) -> IchPerson {
        IchPerson(
            id: Leser.text(o["id"]),
            vorname: Leser.text(o["vorname"]),
            nachname: Leser.text(o["nachname"]),
            minderjaehrig: Leser.wahr(o["minderjaehrig"]),
            mitglied: Leser.wahr(o["mitglied"]),
            art: Leser.text(o["art"]),
            onboardingOffen: Leser.wahr(o["onboarding_offen"])
        )
    }

    /// Liest die Antwort von ich(). Wirft nie; Fehlendes bekommt die Vorgabe.
    static func ichLesen(_ json: JSONWert?) -> Ich {
        let o = Leser.objekt(json)
        let p = Leser.objektOderNil(o["person"])
        return Ich(
            zugang: Leser.wahr(o["zugang"]),
            grund: Leser.textOderNil(o["grund"]),
            theke: Leser.wahr(o["theke"]),
            person: p.map { IchKurz(id: Leser.text($0["id"]), vorname: Leser.text($0["vorname"]), nachname: Leser.text($0["nachname"])) },
            rollen: Leser.textListe(o["rollen"]),
            volleRechte: Leser.wahr(o["volle_rechte"]),
            mitglied: Leser.wahr(o["mitglied"]),
            onboardingOffen: Leser.wahr(o["onboarding_offen"]),
            brauchtMandat: Leser.wahr(o["braucht_mandat"]),
            hatMandat: Leser.wahr(o["hat_mandat"]),
            personen: Leser.objektListe(o["personen"], personLesen)
        )
    }

    private static let vollRollen: Set<String> = ["vorstand", "app_admin"]
    private static let platzRollen: Set<String> = ["vorstand", "app_admin", "platzwart"]

    /// Vorstand, App Admin oder Platzwart (rollen.ts, hatPlatzRechte).
    static func hatPlatzRechte(_ rollen: [String]) -> Bool { rollen.contains { platzRollen.contains($0) } }

    /// Vorstand oder App Admin (rollen.ts, hatVolleRechte); fuer die eigene Person gilt volleRechte.
    static func hatVolleRechte(_ rollen: [String]) -> Bool { rollen.contains { vollRollen.contains($0) } }

    private static func eigenePerson(_ ich: Ich) -> IchPerson? {
        guard let id = ich.person?.id else { return nil }
        return ich.personen.first { $0.id == id && $0.art == "selbst" } ?? ich.personen.first { $0.id == id }
    }

    /// Fuer wen die Person handeln kann: sie selbst zuerst, dann die Vertretenen.
    static func handelbarePersonen(_ ich: Ich) -> [IchPerson] {
        guard let selbst = eigenePerson(ich) else { return [] }
        return [selbst] + ich.personen.filter { $0.art == "vertretung" && $0.id != selbst.id }
    }

    /// Die Vertretenen ohne die eigene Person (fuer die Termine der Startseite).
    static func vertretenePersonen(_ ich: Ich) -> [IchPerson] {
        Array(handelbarePersonen(ich).dropFirst())
    }

    /// Personen, deren Abrechnung man als Zahler sieht, ohne fuer sie zu handeln.
    static func zahlerPersonen(_ ich: Ich) -> [IchPerson] { ich.personen.filter { $0.art == "zahler" } }

    /// Eigene Person, Vertretene, dann Zahler-Personen; jede nur einmal.
    static func abrechnungsPersonen(_ ich: Ich) -> [IchPerson] {
        let handelbar = handelbarePersonen(ich)
        guard !handelbar.isEmpty else { return [] }
        var gesehen = Set(handelbar.map(\.id))
        return handelbar + zahlerPersonen(ich).filter { gesehen.insert($0.id).inserted }
    }

    /// Die gewaehlte Person, wenn sie erlaubt ist, sonst die eigene. Nie eine fremde.
    static func gewaehltePerson(_ ich: Ich, _ personId: String?) -> IchPerson? {
        let erlaubt = handelbarePersonen(ich)
        return erlaubt.first { $0.id == personId } ?? erlaubt.first
    }

    /// Kopfzeilen fuer Aufrufe, die fuer die gewaehlte Person handeln; leer fuer die eigene.
    static func handelnKopf(_ ich: Ich, _ personId: String?) -> [String: String] {
        guard let selbst = eigenePerson(ich),
              let gewaehlt = handelbarePersonen(ich).first(where: { $0.id == personId }),
              gewaehlt.id != selbst.id
        else { return [:] }
        return [handelnKopfName: gewaehlt.id]
    }

    /// Kopfzeilen fuer mein_beitrag und meine_forderungen (auch Zahler-Personen).
    static func abrechnungKopf(_ ich: Ich, _ personId: String?) -> [String: String] {
        guard let selbst = eigenePerson(ich),
              let gewaehlt = abrechnungsPersonen(ich).first(where: { $0.id == personId }),
              gewaehlt.id != selbst.id
        else { return [:] }
        return [handelnKopfName: gewaehlt.id]
    }

    /// "Vorname Nachname", bei der eigenen Person "Ich (Vorname)".
    static func umschalterText(_ ich: Ich, _ person: IchPerson) -> String {
        if let eigene = ich.person, person.id == eigene.id { return "Ich (\(person.vorname))" }
        return "\(person.vorname) \(person.nachname)".trimmingCharacters(in: .whitespaces)
    }

    /// Gibt es mehr als die eigene Person? Dann zeigt das Konto den Umschalter.
    static func zeigtUmschalter(_ ich: Ich) -> Bool { handelbarePersonen(ich).count > 1 }

    // MARK: - Buchen fuer (ohne Umschalter, Entscheidung 13.12.2026)

    /// Wer buchen kann: handelbare Personen mit Mitgliedschaft, die eigene zuerst.
    static func buchbarePersonen(_ ich: Ich) -> [IchPerson] { handelbarePersonen(ich).filter(\.mitglied) }

    /// Unter "Buchen fuer" vorgewaehlt: die eigene Person, wenn sie buchen kann, sonst die erste buchbare.
    static func vorbelegtePerson(_ ich: Ich) -> IchPerson? { buchbarePersonen(ich).first }

    /// Kopf fuer einen Aufruf ausdruecklich fuer personId: leer fuer die eigene
    /// Person, der Kopf fuer eine vertretene, nil fuer jede andere (kein Rueckfall).
    static func kopfFuer(_ ich: Ich, _ personId: String?) -> [String: String]? {
        guard let selbst = eigenePerson(ich),
              let gewaehlt = handelbarePersonen(ich).first(where: { $0.id == personId })
        else { return nil }
        return gewaehlt.id == selbst.id ? [:] : [handelnKopfName: gewaehlt.id]
    }

    /// "Ich" fuer die eigene Person, sonst der Vorname.
    static func fuerText(_ ich: Ich, _ person: IchPerson) -> String {
        if let eigene = ich.person, person.id == eigene.id { return "Ich" }
        return person.vorname
    }

    /// Wie eine vertretene Person an einer Belegung beteiligt ist; rolle "bucht" oder "spielt".
    struct KreisBezug: Equatable, Sendable {
        let personId: String
        let vorname: String
        let rolle: String
    }

    /// Fuer wen man an einer Belegung handelt, wenn nicht fuer sich selbst.
    struct FuerPerson: Equatable, Sendable {
        let personId: String
        let vorname: String
    }

    /// Wie eine Belegung im Plan eines Elternteils erscheint; fuer == nil heisst: die eigene Person.
    struct KreisSicht: Equatable, Sendable {
        let istEigene: Bool
        let binDabei: Bool
        let fuer: FuerPerson?
    }

    /// Ist eine vertretene Person beteiligt? Zuerst als Bucher, sonst als Mitspieler.
    static func kreisBezug(_ ich: Ich, _ bucherId: String?, _ spielerIds: [String]?) -> KreisBezug? {
        let selbst = eigenePerson(ich)
        let andere = handelbarePersonen(ich).filter { $0.id != selbst?.id }
        if let b = andere.first(where: { $0.id == bucherId }) {
            return KreisBezug(personId: b.id, vorname: b.vorname, rolle: "bucht")
        }
        let ids = spielerIds ?? []
        if let s = andere.first(where: { ids.contains($0.id) }) {
            return KreisBezug(personId: s.id, vorname: s.vorname, rolle: "spielt")
        }
        return nil
    }

    /// Die Sicht auf eine Belegung ohne Umschalter (kreisSicht in ich.ts); die eigene Rolle geht vor.
    static func kreisSicht(_ ich: Ich, _ bucherId: String?, _ spielerIds: [String]?) -> KreisSicht {
        let selbst = ich.person?.id
        let selbstBucht = selbst != nil && bucherId == selbst
        let selbstDabei = selbst.map { (spielerIds ?? []).contains($0) } ?? false
        let bezug = kreisBezug(ich, bucherId, spielerIds)
        let kindBucht = bezug?.rolle == "bucht"
        let kindSpielt = bezug?.rolle == "spielt"
        let fuer: KreisBezug?
        if selbstBucht { fuer = nil } else if kindBucht { fuer = bezug } else if selbstDabei { fuer = nil } else if kindSpielt { fuer = bezug } else { fuer = nil }
        return KreisSicht(
            istEigene: selbstBucht || kindBucht,
            binDabei: selbstDabei || (!selbstBucht && !kindBucht && kindSpielt),
            fuer: fuer.map { FuerPerson(personId: $0.personId, vorname: $0.vorname) }
        )
    }
}

