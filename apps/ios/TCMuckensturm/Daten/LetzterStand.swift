/**
 * Der letzte bekannte Stand: damit steht der Start sofort da, das Neue kommt still nach
 *
 * Wie daten/LetzterStand.kt der Android-App. Eine Datei mit der Kennung des Kontos, in einem eigenen Ordner ohne
 * Backup, geschuetzt wie der Schnappschuss der Widgets. Die Sitzung zeigt sie erst, wenn die gespeicherte Anmeldung zum
 * selben Konto gehoert, und loescht sie mit jedem Abmelden (App/Sitzung.swift).
 *
 * Darin steht nur, was der Start auch alt zeigen darf (docs/native/app-api.md, "Letzter Stand"): der eigene Name, ob
 * man Mitglied ist, die eigenen Termine, offene Spiele und Veranstaltungen. Keine Rollen, denn Rechte koennen
 * inzwischen entzogen sein, und kein Tagesplan, denn "Jetzt frei" waere falsch.
 */

import Foundation

struct LetzterStand: Codable, Equatable, Sendable {
    /// Steigt, wenn aeltere Dateien nicht mehr passen; die gelten dann nicht.
    static let aktuelleVersion = 1
    /// Aelteres hilft niemandem mehr: Gebucht wird nur wenige Tage im Voraus.
    static let hoechstalter: TimeInterval = 7 * 86_400

    var version = Self.aktuelleVersion
    /// Die Kennung der Anmeldung (nicht die der Person).
    let nutzer: UUID
    let geladen: Date
    let personId: String
    let vorname: String
    let nachname: String
    let mitglied: Bool
    let termine: [MeineBuchung]
    let offen: [OffenesSpiel]
    let events: [MitgliedEvent]

    /// nil, wenn sich dieses Konto nichts merken laesst.
    init?(nutzer: UUID, ich: Ich, termine: [MeineBuchung], offen: [OffenesSpiel], events: [MitgliedEvent], geladen: Date) {
        guard Self.merkbar(ich), let person = ich.person else { return nil }
        self.nutzer = nutzer
        self.geladen = geladen
        (personId, vorname, nachname) = (person.id, person.vorname, person.nachname)
        mitglied = ich.mitglied
        self.termine = termine
        // Wer schon mitspielt, zeigt der Start nicht.
        self.offen = offen.map {
            var o = $0
            (o.bucherId, o.spieler) = (nil, nil)
            return o
        }
        self.events = events
    }

    /// Ohne Rollen: Was nur die Verwaltung darf, erscheint erst mit der frischen Antwort.
    var ich: Ich {
        Ich(zugang: true, person: IchKurz(id: personId, vorname: vorname, nachname: nachname), mitglied: mitglied)
    }

    /// Aus der Zukunft kommt nur eine verstellte Uhr.
    func brauchbar(_ jetzt: Date) -> Bool {
        version == Self.aktuelleVersion && geladen > jetzt - Self.hoechstalter && geladen < jetzt + 300
    }

    /// Nur wer beim naechsten Start auch ohne Rueckfrage in die Tabs kaeme. Die Theke bleibt aussen vor.
    static func merkbar(_ ich: Ich) -> Bool {
        ich.zugang && !ich.onboardingOffen && !ich.theke && ich.person != nil
    }
}

/// Die Datei. Wirft nie: Ohne sie laedt der Start wie beim ersten Mal.
struct StandAblage: Sendable {
    let ordner: URL
    var datei: URL { ordner.appending(path: "letzter-stand.json") }

    init(ordner: URL = .applicationSupportDirectory.appending(path: "LetzterStand")) { self.ordner = ordner }

    func lesen(jetzt: Date = Date()) -> LetzterStand? {
        // Nicht lesbar heisst nicht kaputt: Vor dem ersten Entsperren kommt niemand an die Datei. Sie bleibt liegen.
        guard let daten = try? Data(contentsOf: datei) else { return nil }
        guard let stand = try? JSONDecoder().decode(LetzterStand.self, from: daten), stand.brauchbar(jetzt) else {
            loeschen()
            return nil
        }
        return stand
    }

    func schreiben(_ stand: LetzterStand) {
        guard let daten = try? JSONEncoder().encode(stand) else { return }
        try? FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        // Am Ordner, denn jedes Schreiben legt eine neue Datei an.
        var ordner = ordner
        var ohneBackup = URLResourceValues()
        ohneBackup.isExcludedFromBackup = true
        guard (try? ordner.setResourceValues(ohneBackup)) != nil else { return }
        try? daten.write(to: datei, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func loeschen() {
        try? FileManager.default.removeItem(at: datei)
    }
}
