"use client";

import { useId, useState } from "react";
import { MANDAT_INHABER_HINWEIS, isValidIban, normalizeIban } from "@tcm/core";
import type { MandatEingabe } from "@/lib/mandat-erteilen";

/**
 * Das Mandat, wie es gerade im Formular steht; `bereit`, wenn es sich
 * abschicken lässt. Der Kontoinhaber ist Pflicht und beginnt leer, für jede
 * Person (Entscheidung Lucas, 19.12.2026).
 */
export function useMandatEingabe() {
  const [iban, setIban] = useState("");
  const [inhaber, setInhaber] = useState("");
  const [zustimmung, setZustimmung] = useState(false);
  const eingabe: MandatEingabe = { iban: normalizeIban(iban), inhaber, zustimmung };
  return {
    iban, setIban, inhaber, setInhaber, zustimmung, setZustimmung, eingabe,
    bereit: isValidIban(iban) && zustimmung && inhaber.trim() !== "",
  };
}

/**
 * Kontoinhaber, IBAN, Mandatstext und Zustimmung: dieselben Felder im
 * Onboarding und unter „Bankverbindung & Mandat“ (TCM-123).
 */
export function MandatFelder({ mandatstext, form }: { mandatstext: string; form: ReturnType<typeof useMandatEingabe> }) {
  const hinweis = useId();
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
            // Kein Autofill: Es schlüge den eigenen Namen vor, das Konto kann aber jemand anderem gehören.
            autoComplete="off"
            value={form.inhaber}
            onChange={(e) => form.setInhaber(e.target.value)}
          />
          <span className="beschreibung">{MANDAT_INHABER_HINWEIS}</span>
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
            aria-describedby={falsch ? hinweis : undefined}
          />
          {falsch && <span id={hinweis} className="beschreibung fehlertext">Diese IBAN ist nicht gültig. Bitte die Ziffern prüfen.</span>}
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
