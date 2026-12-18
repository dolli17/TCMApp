"use client";

import { useState } from "react";
import { MANDAT_INHABER_KIND_HINWEIS, isValidIban, normalizeIban, type MandatVorschau } from "@tcm/core";
import type { MandatEingabe } from "@/lib/mandat-erteilen";

/**
 * Das Mandat, wie es gerade im Formular steht; `bereit`, wenn es sich
 * abschicken lässt. Den Kontoinhaber schlägt mandat_vorschau vor; bei
 * Minderjährigen schlägt die Datenbank keinen vor (TCM-129), dann bleibt das
 * Pflichtfeld leer.
 */
export function useMandatEingabe(vorschau: Pick<MandatVorschau, "inhaber"> | null) {
  const [iban, setIban] = useState("");
  const [inhaber, setInhaber] = useState(vorschau?.inhaber ?? "");
  const [zustimmung, setZustimmung] = useState(false);
  const eingabe: MandatEingabe = { iban: normalizeIban(iban), inhaber, zustimmung };
  return {
    iban, setIban, inhaber, setInhaber, zustimmung, setZustimmung, eingabe,
    ohneVorschlag: !vorschau?.inhaber,
    bereit: isValidIban(iban) && zustimmung && inhaber.trim() !== "",
  };
}

/**
 * Kontoinhaber, IBAN, Mandatstext und Zustimmung: dieselben Felder im
 * Onboarding und unter „Bankverbindung & Mandat“ (TCM-123).
 */
export function MandatFelder({ mandatstext, form }: { mandatstext: string; form: ReturnType<typeof useMandatEingabe> }) {
  const [geprueft, setGeprueft] = useState(false);
  const falsch = geprueft && form.iban !== "" && !isValidIban(form.iban);
  return (
    <>
      <div className="formraster">
        <label>
          <span>Kontoinhaber</span>
          <input
            required
            maxLength={70}
            // Ohne Vorschlag (Minderjährige) auch kein Autofill: Es schlüge den eigenen Namen vor.
            autoComplete={form.ohneVorschlag ? "off" : "name"}
            value={form.inhaber}
            onChange={(e) => form.setInhaber(e.target.value)}
          />
          <span className="beschreibung">
            So, wie er bei der Bank steht.{form.ohneVorschlag && ` ${MANDAT_INHABER_KIND_HINWEIS}`}
          </span>
        </label>
        <label>
          <span>IBAN</span>
          <input
            required
            value={form.iban}
            onChange={(e) => form.setIban(e.target.value)}
            onBlur={() => setGeprueft(true)}
            autoComplete="off"
            spellCheck={false}
            placeholder="DE00 0000 0000 0000 0000 00"
            aria-invalid={falsch}
          />
          {falsch && <span className="beschreibung fehlertext">Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.</span>}
        </label>
      </div>
      <pre className="mandatstext" aria-label="Mandatstext">
        {mandatstext}
      </pre>
      <div className="formraster">
        <label className="schalter">
          <input type="checkbox" checked={form.zustimmung} onChange={(e) => form.setZustimmung(e.target.checked)} />
          <span>Ich erteile dieses SEPA-Lastschriftmandat.</span>
        </label>
      </div>
    </>
  );
}
