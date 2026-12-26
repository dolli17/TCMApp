"use client";

import { useState, useTransition } from "react";
import { formatCents, parseAmountToCents, staffelLesen, staffelText, type Database } from "@tcm/core";
import {
  beitragsartSpeichern, beitragsartUmschalten, beitragspreisSetzen,
} from "@/app/admin/finanzen/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { HinweisFeld } from "@/components/HinweisFeld";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { SperrGrund } from "@/components/SperrGrund";
import { StaffelEditor } from "@/components/StaffelEditor";
import { meldungZeigen, Rueckmeldung, useNochOffen } from "@/components/Rueckmeldung";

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

const KEIN_BETRAG = { ok: false, meldung: "Das ist kein gültiger Betrag, z. B. 120,00." };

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
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  // Bei offenem Blatt steht die Meldung dort, unter dem Abschnitt, den sie betrifft.
  const [imBlatt, setImBlatt] = useState<{ ok: boolean; text: string; abschnitt: Abschnitt } | null>(null);
  const [form, setForm] = useState(LEER);
  const [preisFuer, setPreisFuer] = useState<string | null>(null);
  const [preis, setPreis] = useState("");
  const [preisJahr, setPreisJahr] = useState(jahr + 1);
  const [staffelGeaendert, setStaffelGeaendert] = useState(false);
  const [blattOffen, setBlattOffen] = useState(false);
  // Der Stand, wenn die Antwort kommt: Das Blatt kann inzwischen zu sein.
  const nochOffen = useNochOffen();
  const [laeuft, starte] = useTransition();

  const blattMeldung = (abschnitt: Abschnitt) =>
    imBlatt?.abschnitt === abschnitt ? <Rueckmeldung bleibt meldung={imBlatt} /> : null;

  const neu = form.id === null;
  const bearbeitet = arten.find((a) => a.id === form.id) ?? null;

  function blattSetzen(offen: boolean) {
    nochOffen.current = offen;
    setBlattOffen(offen);
  }

  function oeffnen(a: BeitragsartZeile | null) {
    // Die Antwort des vorigen Blatts schlösse sonst dieses.
    if (laeuft) return;
    setForm(a ? { id: a.id, code: a.code, name: a.name, beschreibung: a.beschreibung ?? "" } : LEER);
    setPreisFuer(a?.id ?? null);
    setPreis("");
    setStaffelGeaendert(false);
    setMeldung(null);
    setImBlatt(null);
    blattSetzen(true);
  }

  /**
   * Ein Abschnitt ist gespeichert. Das Blatt schließt nur, wenn in den
   * anderen nichts Ungespeichertes steht; sonst ginge es still verloren.
   */
  function gespeichert(e: { ok: boolean; meldung: string }, abschnitt: Abschnitt) {
    if (!nochOffen.current) return meldungZeigen({ ok: e.ok, text: e.meldung });
    if (!e.ok) return setImBlatt({ ok: false, text: e.meldung, abschnitt });
    const stammGeaendert = bearbeitet !== null
      && (form.name.trim() !== bearbeitet.name || form.beschreibung.trim() !== (bearbeitet.beschreibung ?? ""));
    const offen = (abschnitt !== "stamm" && stammGeaendert)
      || (abschnitt !== "preis" && preis.trim() !== "")
      || (abschnitt !== "staffel" && staffelGeaendert);
    if (!offen) {
      setMeldung({ ok: true, text: e.meldung });
      blattSetzen(false);
      return;
    }
    if (abschnitt === "preis") setPreis("");
    setImBlatt({ ok: true, text: e.meldung, abschnitt });
  }

  return (
    <section className="liste-abschnitt" aria-labelledby="h-beitragsarten">
      <Gruppenkopf titel="Arten und Preise" id="h-beitragsarten" />
      <p className="unterzeile">
        Der Code bleibt nach dem Anlegen fest – er steht in den Zuordnungen der Mitglieder. Ein
        Preis lässt sich nur für Jahre setzen, für die noch keine Forderungen erzeugt wurden.
      </p>

      {meldung && (
        <Rueckmeldung bleibt meldung={meldung} />
      )}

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
            />
          </li>
        ))}
        <li>
          <Listenzeile titel="Neue Beitragsart" onClick={() => oeffnen(null)} />
        </li>
      </ul>

      {/* Name, Preis und Stilllegen stehen im Blatt (Regeln 4 und 5) */}
      {blattOffen && (
        <FensterKnopf
          titel={bearbeitet ? bearbeitet.name : "Neue Beitragsart"}
          unterzeile={bearbeitet ? `Code ${bearbeitet.code}` : undefined}
          offen
          onSchliessen={() => blattSetzen(false)}
        >
          <div className="formraster">
            <HinweisFeld name="Code" hinweis={neu && "z. B. erwachsene. Bleibt unveränderlich."}>
              {(angaben) => (
                <input
                  {...angaben}
                  type="text"
                  value={form.code}
                  disabled={!neu || laeuft}
                  onChange={(e) => setForm({ ...form, code: e.target.value })}
                />
              )}
            </HinweisFeld>
            <label>
              <span>Name</span>
              <input
                type="text"
                value={form.name}
                disabled={laeuft}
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
                disabled={laeuft}
                onChange={(e) => setForm({ ...form, beschreibung: e.target.value })}
              />
            </label>
          </div>
          <button data-laden
            type="button"
            className="knopf haupt block gross"
            disabled={laeuft || form.name.trim() === "" || (neu && form.code.trim() === "")}
            onClick={() =>
              starte(async () => {
                gespeichert(await beitragsartSpeichern(form), "stamm");
              })
            }
          >
            {neu ? "Beitragsart anlegen" : "Änderungen speichern"}
          </button>
          {!laeuft && (
            <SperrGrund
              grund={neu && form.code.trim() === "" ? "Erst einen Code eingeben." : form.name.trim() === "" ? "Erst einen Namen eingeben." : null}
            />
          )}
          {blattMeldung("stamm")}

          {preisFuer && (
            <>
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
                    disabled={laeuft}
                    onChange={(e) => setPreisJahr(Number(e.target.value))}
                  />
                </label>
                <label>
                  <span>Jahresbeitrag in Euro</span>
                  <input
                    type="text"
                    inputMode="decimal"
                    value={preis}
                    disabled={laeuft}
                    placeholder=" "
                    onChange={(e) => setPreis(e.target.value)}
                  />
                </label>
              </div>
              <button data-laden
                type="button"
                className="knopf leise block"
                disabled={laeuft || preis.trim() === ""}
                onClick={() => {
                  const cents = inCents(preis);
                  if (cents === null) {
                    gespeichert(KEIN_BETRAG, "preis");
                    return;
                  }
                  starte(async () => {
                    gespeichert(await beitragspreisSetzen({
                      artId: preisFuer,
                      jahr: preisJahr,
                      betragCents: cents,
                    }), "preis");
                  });
                }}
              >
                Preis setzen
              </button>
              {blattMeldung("preis")}
            </>
          )}

          {bearbeitet && bearbeitet.code !== "schluesselpfand" && (
            <StaffelEditor
              beitragsartId={bearbeitet.id}
              staffel={staffelLesen(bearbeitet.staffel)}
              laeuft={laeuft}
              starte={starte}
              onGeaendert={(ja) => { setStaffelGeaendert(ja); setImBlatt(null); }}
              onFertig={(e) => gespeichert(e, "staffel")}
            />
          )}
          {blattMeldung("staffel")}

          {bearbeitet && (
            <div className="liste-gruppe">
              <Listenzeile
                titel={bearbeitet.aktiv ? "Stilllegen" : "Wieder anbieten"}
                gefahr={bearbeitet.aktiv}
                pfeil={false}
                onClick={laeuft ? undefined : () =>
                  starte(async () => {
                    gespeichert(await beitragsartUmschalten(bearbeitet.id, !bearbeitet.aktiv), "aktiv");
                  })
                }
              />
            </div>
          )}
          {blattMeldung("aktiv")}
        </FensterKnopf>
      )}
    </section>
  );
}
