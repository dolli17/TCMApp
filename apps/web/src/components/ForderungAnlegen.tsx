"use client";

import { useState } from "react";
import { CHARGE_KINDS, CHARGE_KIND_LABEL, formatCents, parseAmountToCents, type Forderungsart } from "@tcm/core";
import { forderungAnlegen } from "@/app/admin/finanzen/aktionen";
import { SperrGrund } from "@/components/SperrGrund";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { mitAntwort, Rueckmeldung } from "@/components/Rueckmeldung";
import type { useAbschluss } from "@/lib/abschluss";

/**
 * Von Hand nicht: das Schlüsselpfand entsteht nur über den Schlüssel an der
 * Mitgliedschaft (die Datenbank lehnt es ab), Veranstaltungsgebühren nur mit
 * der Anmeldung.
 */
type HandArt = Exclude<Forderungsart, "schluesselpfand" | "veranstaltung">;
const HAND_ARTEN = CHARGE_KINDS.filter((k): k is HandArt => k !== "schluesselpfand" && k !== "veranstaltung");

/** Eine Person zur Auswahl (personen_uebersicht). */
export interface PersonWahl {
  id: string;
  name: string;
}

/**
 * Eine Forderung von Hand anlegen - für alles, was keine eigene Abrechnung
 * hat: ein verlorener Schlüssel, eine Nachberechnung, eine Bankgebühr.
 *
 * Die Forderung entsteht offen; eingezogen wird sie wie jede andere mit dem
 * nächsten Einzug, wenn die Person ein Mandat hat. Forderungen gehören einer
 * Person, nicht der Mitgliedschaft: auch wer ausgetreten ist, kann noch etwas
 * schulden.
 */
export function ForderungAnlegen({ personen, vorwahl, abschluss: { meldung, setMeldung, laeuft, abschicken }, onFertig }: {
  personen: PersonWahl[];
  vorwahl?: string;
  abschluss: ReturnType<typeof useAbschluss>;
  onFertig: () => void;
}) {
  const [name, setName] = useState(() => personen.find((p) => p.id === vorwahl)?.name ?? "");
  const [art, setArt] = useState<HandArt>("sonstiges");
  const [betrag, setBetrag] = useState("");
  const [bezeichnung, setBezeichnung] = useState("");

  const person = personen.find((p) => p.name === name.trim());

  function anlegen() {
    let cents = 0;
    try {
      cents = parseAmountToCents(betrag);
    } catch {
      setMeldung({ ok: false, text: "Bitte einen Betrag in Euro angeben, etwa 25,00." });
      return;
    }
    if (!person) {
      setMeldung({ ok: false, text: "Bitte eine Person aus der Liste wählen." });
      return;
    }
    // Ein zweiter Versuch legte eine zweite Forderung an.
    const welche = `Die Forderung über ${formatCents(cents)} für ${person.name}`;
    abschicken(async () => {
      const e = await mitAntwort(
        forderungAnlegen({ personId: person.id, art, betragCents: cents, bezeichnung }),
        `${welche} kann trotzdem schon angelegt sein: Sieh in einem neuen Tab in der Liste nach, bevor du sie noch einmal anlegst.`,
      );
      return e.ok ? { ...e, meldung: `${welche} ist angelegt.`, mehr: true } : e;
    }, onFertig);
  }

  return (
    <section className="karte">
      <h2 className="dpl">Forderung von Hand</h2>
      <p className="unterzeile">
        Für alles ohne eigene Abrechnung. Die Forderung ist danach offen und geht mit dem nächsten
        Einzug mit.
      </p>

      <div className="formraster">
        <label>
          {/* „Person“: Forderungen gehen an jede Person, auch ohne Mitgliedschaft (Teil 21, W6). */}
          <span>Person</span>
          <input placeholder=" " list="forderung-personen" value={name} onChange={(e) => setName(e.target.value)} />
          <datalist id="forderung-personen">
            {personen.map((p) => (
              <option key={p.id} value={p.name} />
            ))}
          </datalist>
        </label>
        <label>
          <span>Art</span>
          <select value={art} onChange={(e) => setArt(e.target.value as HandArt)}>
            {HAND_ARTEN.map((k) => (
              <option key={k} value={k}>{CHARGE_KIND_LABEL[k]}</option>
            ))}
          </select>
        </label>
        <label>
          <span>Betrag in Euro</span>
          <input inputMode="decimal" value={betrag} placeholder=" " onChange={(e) => setBetrag(e.target.value)} />
        </label>
        <label>
          <span>Beschreibung</span>
          <input value={bezeichnung} placeholder=" " onChange={(e) => setBezeichnung(e.target.value)} />
        </label>
      </div>

      {meldung && <Rueckmeldung meldung={meldung} />}
      <div className="fenster-fuss">
        <button
          type="button"
          className="knopf haupt"
          disabled={laeuft || name.trim() === "" || betrag.trim() === "" || bezeichnung.trim() === ""}
          onClick={anlegen}
        >
          <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird angelegt…">Forderung anlegen</KnopfInhalt>
        </button>
        {!laeuft && (
          <SperrGrund
            grund={
              name.trim() === ""
                ? "Erst eine Person wählen."
                : betrag.trim() === ""
                  ? "Erst einen Betrag eingeben."
                  : bezeichnung.trim() === ""
                    ? "Erst eine Beschreibung eingeben."
                    : null
            }
          />
        )}
      </div>
    </section>
  );
}
