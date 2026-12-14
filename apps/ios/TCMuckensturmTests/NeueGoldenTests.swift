import XCTest
@testable import TCMuckensturm

/**
 * Die Golden Files, die mit dem Umbau dazukamen (docs/umbau/20-apps.md,
 * Abschnitt 4), dieselben Faelle wie KontoGoldenTest, VersandGoldenTest und
 * KernGoldenTest in apps/android. Eingabe und Sollwert werden als JSONWert
 * gelesen, so braucht kein Typ der App Decodable zu sein.
 */
final class NeueGoldenTests: XCTestCase {
    private struct Fall {
        let name: String
        let input: [String: JSONWert]
        let output: JSONWert
    }

    private func faelle(_ datei: String) throws -> [Fall] {
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: datei, withExtension: "json", subdirectory: "golden"),
            "\(datei).json fehlt im Testbundle"
        )
        let liste = Leser.objektListe(Leser.parse(try Data(contentsOf: url))) { o in
            Fall(name: Leser.text(o["name"]), input: Leser.objekt(o["input"]), output: o["output"] ?? .null)
        }
        XCTAssertFalse(liste.isEmpty, datei)
        return liste
    }

    private func pruefe(_ datei: String, _ rechne: ([String: JSONWert]) -> JSONWert) throws {
        for f in try faelle(datei) {
            XCTAssertEqual(rechne(f.input), f.output, "\(datei): \(f.name)")
        }
    }

    private func t(_ s: String?) -> JSONWert { s.map(JSONWert.text) ?? .null }
    private func kopf(_ k: [String: String]) -> JSONWert { .objekt(k.mapValues(JSONWert.text)) }

    // MARK: - Konto

    func testUmschalter() throws {
        try pruefe("umschalter") { input in
            let ich = IchLogik.ichLesen(input["ich"])
            let id = Leser.textOderNil(input["personId"])
            let handelbar = IchLogik.handelbarePersonen(ich)
            return .objekt([
                "handelbarePersonen": .liste(handelbar.map { .text($0.id) }),
                "gewaehltePerson": t(IchLogik.gewaehltePerson(ich, id)?.id),
                "handelnKopf": kopf(IchLogik.handelnKopf(ich, id)),
                "umschalterText": .liste(handelbar.map { .text(IchLogik.umschalterText(ich, $0)) }),
                "abrechnungsPersonen": .liste(IchLogik.abrechnungsPersonen(ich).map { .text($0.id) }),
                "abrechnungKopf": kopf(IchLogik.abrechnungKopf(ich, id)),
            ])
        }
    }

    /// Buchen fuer, ohne Umschalter: packages/core/golden/buchenFuer.json.
    func testBuchenFuer() throws {
        try pruefe("buchenFuer") { input in
            let ich = IchLogik.ichLesen(input["ich"])
            let id = Leser.textOderNil(input["personId"])
            let bucher = Leser.textOderNil(input["bucherId"])
            var spieler: [String]?
            if case .liste = input["spielerIds"] { spieler = Leser.textListe(input["spielerIds"]) }
            let buchbar = IchLogik.buchbarePersonen(ich)
            let bezug = IchLogik.kreisBezug(ich, bucher, spieler)
            let sicht = IchLogik.kreisSicht(ich, bucher, spieler)
            return .objekt([
                "buchbarePersonen": .liste(buchbar.map { .text($0.id) }),
                "vorbelegtePerson": t(IchLogik.vorbelegtePerson(ich)?.id),
                "kopfFuer": IchLogik.kopfFuer(ich, id).map(kopf) ?? .null,
                "fuerText": .liste(buchbar.map { .text(IchLogik.fuerText(ich, $0)) }),
                "kreisBezug": bezug.map { JSONWert.objekt(["personId": .text($0.personId), "vorname": .text($0.vorname), "rolle": .text($0.rolle)]) } ?? .null,
                "kreisSicht": .objekt([
                    "istEigene": .wahr(sicht.istEigene),
                    "binDabei": .wahr(sicht.binDabei),
                    "fuer": sicht.fuer.map { JSONWert.objekt(["personId": .text($0.personId), "vorname": .text($0.vorname)]) } ?? .null,
                ]),
            ])
        }
    }

    func testOnboardingSchritte() throws {
        try pruefe("onboardingSchritte") { input in
            .liste(Onboarding.meinOnboardingLesen(input["onboarding"]).schritte.map { s in
                .objekt(["schluessel": .text(s.schluessel), "pflicht": .wahr(s.pflicht), "erledigt": .wahr(s.erledigt), "titel": .text(s.titel)])
            })
        }
    }

    func testArbeitsdienstText() throws {
        try pruefe("arbeitsdienstText") { input in
            let z = Leser.objekt(input["zeile"])
            let a = Arbeitsstunden.arbeitsdienstText(ArbeitsdienstStand(
                jahr: Leser.ganz(z["jahr"]), soll: Leser.zahl(z["soll"]), ist: Leser.zahl(z["ist"]),
                fehlend: Leser.zahl(z["fehlend"]), betragCent: Leser.ganz(z["betrag_cent"]), abgerechnet: Leser.wahr(z["abgerechnet"])
            ))
            return .objekt(["fall": .text(a.fall.rawValue), "kurz": .text(a.kurz), "satz": .text(a.satz)])
        }
    }

    // MARK: - Startseite: Termine des Kreises (Teil 21, W13; Teil 22, N-i)

    /// Ein Termin, wie das Golden File ihn hat: nur id, beginn, ende.
    private struct GoldenTermin: Zeitraum {
        let id: String
        let beginn: String
        let ende: String
    }

    private func terminPerson(_ w: JSONWert?) -> TerminPerson {
        let o = Leser.objekt(w)
        return TerminPerson(id: Leser.text(o["id"]), vorname: Leser.text(o["vorname"]), selbst: Leser.wahr(o["selbst"]))
    }

    private func json(_ p: TerminPerson) -> JSONWert {
        .objekt(["id": .text(p.id), "vorname": .text(p.vorname), "selbst": .wahr(p.selbst)])
    }

    func testTermineImKreis() throws {
        try pruefe("termineImKreis") { input in
            let listen = Leser.objektListe(input["listen"]) { l in
                (person: terminPerson(l["person"]), termine: Leser.objektListe(l["termine"]) { t in
                    GoldenTermin(id: Leser.text(t["id"]), beginn: Leser.text(t["beginn"]), ende: Leser.text(t["ende"]))
                })
            }
            let jetzt = try! XCTUnwrap(Zeit.datum(Leser.text(input["now"])))
            return .liste(Startseite.termineImKreis(listen, schluessel: \.id, now: jetzt).map { t in
                .objekt([
                    "id": .text(t.termin.id), "beginn": .text(t.termin.beginn), "ende": .text(t.termin.ende),
                    "person": json(t.person), "auch": .liste(t.auch.map(json)),
                ])
            })
        }
    }

    func testTerminNamen() throws {
        try pruefe("terminNamen") { input in
            let t = Leser.objekt(input["t"])
            let auch = Leser.objektListe(t["auch"]) { terminPerson(.objekt($0)) }
            return Startseite.terminNamen(person: terminPerson(t["person"]), auch: auch).map(JSONWert.text) ?? .null
        }
    }

    // MARK: - Benachrichtigungen und Push

    func testNotificationSymbol() throws {
        try pruefe("notificationSymbol") { input in
            let n = Leser.objekt(input["n"])
            return .text(Benachrichtigungen.notificationSymbol(art: Leser.text(n["art"]), gruppe: Leser.textOderNil(n["gruppe"])).rawValue)
        }
    }

    func testNotificationZiel() throws {
        try pruefe("notificationZiel") { input in
            let n = Leser.objekt(input["n"])
            guard let z = Benachrichtigungen.notificationZiel(veranstaltungId: Leser.textOderNil(n["veranstaltung_id"])) else { return .null }
            return .objekt(["web": .text(z.web), "app": .text(z.app)])
        }
    }

    func testBenachrichtigungTitel() throws {
        try pruefe("benachrichtigungTitel") { input in
            let n = Leser.objekt(input["n"])
            return .text(Benachrichtigungen.benachrichtigungTitel(
                Leser.text(n["titel"]), betrifftName: Leser.textOderNil(n["betrifft_name"]), betrifftVorname: Leser.textOderNil(n["betrifft_vorname"])
            ))
        }
    }

    func testPushMeldung() throws {
        try pruefe("pushMeldung") { input in
            let items = Leser.objektListe(input["items"]) { o in
                PushPosten(
                    art: Leser.text(o["art"]), gruppe: Leser.text(o["gruppe"]), titel: Leser.text(o["titel"]), text: Leser.text(o["text"]),
                    betrifftName: Leser.textOderNil(o["betrifft_name"]), betrifftVorname: Leser.textOderNil(o["betrifft_vorname"]),
                    veranstaltungId: Leser.textOderNil(o["veranstaltung_id"]), belegungId: Leser.textOderNil(o["belegung_id"])
                )
            }
            let m = Benachrichtigungen.pushMeldung(items)
            return .objekt(["titel": .text(m.titel), "text": .text(m.text), "ziel": .text(m.ziel)])
        }
    }

    // MARK: - Start

    func testZugangsGrund() throws {
        try pruefe("zugangsGrund") { input in .text(ZugangsGrund(wert: Leser.textOderNil(input["wert"])).rawValue) }
    }

    func testSichererWeiterPfad() throws {
        try pruefe("sichererWeiterPfad") { input in
            // Nur Zeichenketten zaehlen; eine Zahl oder null fuehrt zum Rueckfall.
            var wert: String?
            if case let .text(s) = input["wert"] { wert = s }
            if let fallback = Leser.textOderNil(input["fallback"]) {
                return .text(PushZiel.sichererWeiterPfad(wert, fallback: fallback))
            }
            return .text(PushZiel.sichererWeiterPfad(wert))
        }
    }
}
