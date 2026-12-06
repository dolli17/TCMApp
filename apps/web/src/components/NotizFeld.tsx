"use client";

import { useRef, useState, useTransition } from "react";
import { notizAnhaengen } from "@/app/admin/mitglieder/[id]/aktionen";

/** „Notiz für den Vorstand schreiben“ über dem Verlauf (Board VwMitglied). */
export function NotizFeld({ mitglied }: { mitglied: string }) {
  const feld = useRef<HTMLInputElement>(null);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  return (
    <form
      className="notiz-feld"
      onSubmit={(e) => {
        e.preventDefault();
        const text = feld.current?.value ?? "";
        starte(async () => {
          const r = await notizAnhaengen(mitglied, text);
          setMeldung({ ok: r.ok, text: r.meldung });
          if (r.ok && feld.current) feld.current.value = "";
        });
      }}
    >
      <input
        ref={feld}
        id="notiz"
        name="notiz"
        aria-label="Notiz für den Vorstand"
        placeholder="Notiz für den Vorstand schreiben …"
        maxLength={500}
        autoComplete="off"
      />
      <button type="submit" className="knopf klein" disabled={laeuft}>{laeuft ? "Speichert …" : "Speichern"}</button>
      {meldung && (
        <p className={`notiz-meldung${meldung.ok ? "" : " fehler"}`} role={meldung.ok ? "status" : "alert"}>{meldung.text}</p>
      )}
    </form>
  );
}
