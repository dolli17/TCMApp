"use client";

import { useRef, useState } from "react";
import { formatCents, parseAmountToCents, staffelLesen, staffelText, type Database } from "@tcm/core";
import {
  beitragsartSpeichern, beitragsartUmschalten, beitragspreisSetzen, beitragsstaffelSetzen,
} from "@/app/admin/finanzen/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { HinweisFeld } from "@/components/HinweisFeld";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { SperrGrund } from "@/components/SperrGrund";
import { StaffelEditor, staffelInhalt } from "@/components/StaffelEditor";
import { mitAntwort, Rueckmeldung, toast, toastWeg, type Ergebnis } from "@/components/Rueckmeldung";
import { useAbschluss, useGehalten } from "@/lib/abschluss";
import { istAlt, neuLaden, useStand } from "@/lib/finanzen";

type Uebersicht = Database["public"]["Functions"]["beitragsarten_uebersicht"]["Returns"][number];

/**
 * Eine Zeile von beitragsarten_uebersicht(p_jahr). Ohne gültigen Preis,
 * ohne geplante Änderung und ohne Regel zum Arbeitsdienst sind die Felder
 * leer, auch wenn der erzeugte Typ das nicht weiß.
 */
export type BeitragsartZeile = Pick<Uebersicht, "id" | "code" | "name" | "aktiv" | "zuordnungen" | "staffel"> & {
  beschreibung: string | null;
  preis_cent: number | null;
  preis_ab_jahr: number | null;
  naechster_preis_cent: number | null;
  naechster_preis_ab_jahr: number | null;
  pflichtstunden: number | null;
};

const LEER = { id: null as string | null, code: "", name: "", beschreibung: "" };

type Abschnitt = "stamm" | "preis" | "staffel" | "aktiv";

const KEIN_BETRAG = { ok: false, text: "Das ist kein gültiger Betrag, z. B. 120,00." };

function inCents(eingabe: string): number | null {
  try {
    return parseAmountToCents(eingabe);
  } catch {
    return null;
  }
}

/**
 * Beitragsarten und ihre Preise.
 *
 * Ohne Preis bricht der Beitragslauf ab. Der Preis des
 * Folgejahrs steht mit in der Tabelle: eine beschlossene Erhöhung wäre sonst
 * bis zum Jahreswechsel unsichtbar und würde ein zweites Mal eingetragen.
 */
export function BeitragsartenPflege({
  arten, jahr,
}: {
  arten: BeitragsartZeile[];
  jahr: number;
}) {
  const { meldung, setMeldung, laeuft, starte, abschicken } = useAbschluss();
  // Im Blatt steht die Meldung in dem Abschnitt, den sie betrifft, über dem Knopf: Darunter läge sie oft außerhalb des Bilds.
  const [wo, setWo] = useState<Abschnitt>("stamm");
  const [form, setForm] = useState(LEER);
  const [preis, setPreis] = useState("");
  const [preisJahr, setPreisJahr] = useState(jahr + 1);
  const [staffelEntwurf, setStaffelEntwurf] = useState<string | null>(null);
  const [blattOffen, setBlattOffen] = useState(false);
  const abgeschickt = useRef(false);
  useStand(arten);

  const blattMeldung = (abschnitt: Abschnitt) => meldung && wo === abschnitt && <Rueckmeldung bleibt meldung={meldung} />;

  const neu = form.id === null;
  const bearbeitet = useGehalten(arten.find((a) => a.id === form.id) ?? null, meldung);

  function oeffnen(a: BeitragsartZeile | null) {
    if (istAlt()) return;
    setForm(a ? { id: a.id, code: a.code, name: a.name, beschreibung: a.beschreibung ?? "" } : LEER);
    setPreis("");
    setStaffelEntwurf(null);
    setMeldung(null);
    toastWeg(toast({ ok: true, text: "" })); // auch die vorige: Sonst stünde der alte Preis noch neben dem nächsten
    abgeschickt.current = false;
    setBlattOffen(true);
  }

  function schliessen() {
    setBlattOffen(false);
    // Auch nach einem Fehler kann es gespeichert sein. Bis der neue Stand da ist, geht kein Blatt mehr auf.
    if (abgeschickt.current) starte(neuLaden);
    setMeldung(null);
  }

  /**
   * Speichert einen Abschnitt. Das Blatt schließt danach nur, wenn in den
   * anderen nichts Ungespeichertes steht; sonst ginge es still verloren.
   */
  function speichern(abschnitt: Abschnitt, aktion: () => Promise<Ergebnis>, pruefen?: string) {
    const stammGeaendert = bearbeitet !== null
      && (form.name.trim() !== bearbeitet.name || form.beschreibung.trim() !== (bearbeitet.beschreibung ?? ""));
    const staffelGeaendert = bearbeitet !== null && staffelEntwurf !== null
      && staffelEntwurf !== staffelInhalt(staffelLesen(bearbeitet.staffel));
    const bleibt = (abschnitt !== "stamm" && stammGeaendert)
      || (abschnitt !== "preis" && preis.trim() !== "")
      || (abschnitt !== "staffel" && staffelGeaendert);
    const name = abschnitt === "stamm" ? form.name.trim() : bearbeitet?.name;
    if (wo !== abschnitt) setMeldung(null);
    setWo(abschnitt);
    abgeschickt.current = true;
    abschicken(async () => {
      const e = await mitAntwort(aktion(), pruefen);
      // „Stilllegen“ ist eine Zeile und kein Knopf, der den Haken zeigen könnte.
      return { ...e, meldung: `${name}: ${e.meldung}`, sofort: bleibt || abschnitt === "aktiv" };
    }, () => {
      if (!bleibt) return setBlattOffen(false);
      if (abschnitt === "preis") setPreis("");
      if (abschnitt === "staffel") setStaffelEntwurf(null);
    }, (fehler) => {
      if (bleibt || abschnitt !== "aktiv") return setMeldung(fehler);
      // Ohne Entwurf gleich zu: Die Zeile hieße sonst vielleicht noch nach dem alten Stand.
      schliessen();
      return toast(fehler);
    });
  }

  return (
    <section className="liste-abschnitt" aria-labelledby="h-beitragsarten">
      <Gruppenkopf titel="Arten und Preise" id="h-beitragsarten" />
      <p className="unterzeile">
        Der Code bleibt nach dem Anlegen fest – er steht in den Zuordnungen der Mitglieder. Ein
        Preis lässt sich nur für Jahre setzen, für die noch keine Forderungen erzeugt wurden.
      </p>

      {meldung && !blattOffen && <Rueckmeldung meldung={meldung} />}

      <ul className="liste-gruppe" aria-label="Beitragsarten">
        {arten.map((a) => (
          <li key={a.id}>
            <Listenzeile
              titel={a.name}
              kontext={[
                a.code,
                `${a.zuordnungen} Mitglieder`,
                a.pflichtstunden !== null ? `${String(a.pflichtstunden).replace(".", ",")} h Arbeitsdienst` : null,
                a.naechster_preis_cent !== null
                  ? `${formatCents(a.naechster_preis_cent)} ab ${a.naechster_preis_ab_jahr}`
                  : null,
                staffelLesen(a.staffel).length > 0 ? staffelText(staffelLesen(a.staffel)) : null,
              ].filter(Boolean).join(" · ")}
              neben={
                <span className="neben">
                  <span className="betrag tnum">{a.preis_cent === null ? "—" : formatCents(a.preis_cent)}</span>
                  {!a.aktiv && <span className="statusmarke">still</span>}
                </span>
              }
              onClick={() => oeffnen(a)}
              gesperrt={laeuft}
            />
          </li>
        ))}
        <li>
          <Listenzeile titel="Neue Beitragsart" onClick={() => oeffnen(null)} gesperrt={laeuft} />
        </li>
      </ul>

      {/* Name, Preis und Stilllegen stehen im Blatt (Regeln 4 und 5) */}
      {blattOffen && (
        <FensterKnopf
          titel={bearbeitet ? bearbeitet.name : "Neue Beitragsart"}
          unterzeile={bearbeitet ? `Code ${bearbeitet.code}` : undefined}
          offen
          onSchliessen={schliessen}
        >
          <div className="formraster">
            <HinweisFeld name="Code" hinweis={neu && "z. B. erwachsene. Bleibt unveränderlich."}>
              {(angaben) => (
                <input
                  {...angaben}
                  type="text"
                  value={form.code}
                  disabled={!neu}
                  onChange={(e) => setForm({ ...form, code: e.target.value })}
                />
              )}
            </HinweisFeld>
            <label>
              <span>Name</span>
              <input
                type="text"
                value={form.name}
                placeholder=" "
                onChange={(e) => setForm({ ...form, name: e.target.value })}
              />
            </label>
            <label className="breit">
              <span>Beschreibung</span>
              <input
                placeholder=" "
                type="text"
                value={form.beschreibung}
                onChange={(e) => setForm({ ...form, beschreibung: e.target.value })}
              />
            </label>
          </div>
          {blattMeldung("stamm")}
          <button
            type="button"
            className="knopf haupt block gross"
            disabled={laeuft || form.name.trim() === "" || (neu && form.code.trim() === "")}
            onClick={() => speichern("stamm", () => beitragsartSpeichern(form), neu
              ? "Die Beitragsart kann trotzdem schon angelegt sein: Sieh in einem neuen Tab in der Liste nach, bevor du sie noch einmal anlegst."
              : undefined)}
          >
            <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext={neu ? "Wird angelegt…" : "Wird gespeichert…"}>
              {neu ? "Beitragsart anlegen" : "Änderungen speichern"}
            </KnopfInhalt>
          </button>
          {!laeuft && (
            <SperrGrund
              grund={neu && form.code.trim() === "" ? "Erst einen Code eingeben." : form.name.trim() === "" ? "Erst einen Namen eingeben." : null}
            />
          )}

          {/* Ein eigener Teil des Blatts: „Änderungen speichern“ schickt den Preis nicht mit (VerwerfenFrage). */}
          {form.id && (
            <section style={{ display: "contents" }}>
              <h3 className="dpl">Preis</h3>
              <div className="formraster">
                <label>
                  <span>Gilt ab Jahr</span>
                  <input
                    placeholder=" "
                    type="number"
                    min={jahr}
                    max={jahr + 5}
                    value={preisJahr}
                    onChange={(e) => setPreisJahr(Number(e.target.value))}
                  />
                </label>
                <label>
                  <span>Jahresbeitrag in Euro</span>
                  <input
                    type="text"
                    inputMode="decimal"
                    value={preis}
                    placeholder=" "
                    onChange={(e) => setPreis(e.target.value)}
                  />
                </label>
              </div>
              {blattMeldung("preis")}
              <button
                type="button"
                className="knopf leise block"
                disabled={laeuft || preis.trim() === ""}
                onClick={() => {
                  const cents = inCents(preis);
                  if (cents === null) {
                    setWo("preis");
                    return setMeldung(KEIN_BETRAG);
                  }
                  speichern("preis", () => beitragspreisSetzen({ artId: form.id!, jahr: preisJahr, betragCents: cents }));
                }}
              >
                <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gesetzt…">Preis setzen</KnopfInhalt>
              </button>
            </section>
          )}

          {bearbeitet && bearbeitet.code !== "schluesselpfand" && (
            <StaffelEditor
              staffel={staffelLesen(bearbeitet.staffel)}
              laeuft={laeuft}
              meldung={meldung}
              onGeaendert={(neu) => { setStaffelEntwurf(neu); setMeldung(null); }}
              onSpeichern={(staffel) => speichern("staffel", () => beitragsstaffelSetzen(bearbeitet.id, staffel))}
            >
              {blattMeldung("staffel")}
            </StaffelEditor>
          )}

          {blattMeldung("aktiv")}
          {bearbeitet && (
            <div className="liste-gruppe">
              <Listenzeile
                titel={bearbeitet.aktiv ? "Stilllegen" : "Wieder anbieten"}
                gefahr={bearbeitet.aktiv}
                pfeil={false}
                onClick={() => speichern("aktiv", () => beitragsartUmschalten(bearbeitet.id, !bearbeitet.aktiv))}
                gesperrt={laeuft}
              />
            </div>
          )}
        </FensterKnopf>
      )}
    </section>
  );
}
