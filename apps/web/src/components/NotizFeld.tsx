"use client";

import { useRef, useState, useTransition } from "react";
import { notizAnhaengen, notizLoeschen } from "@/app/admin/mitglieder/[id]/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { meldungZeigen, Rueckmeldung, type Meldung } from "@/components/Rueckmeldung";

/** „Notiz für den Vorstand schreiben“ über dem Verlauf (Board VwMitglied). */
export function NotizFeld({ mitglied }: { mitglied: string }) {
  const feld = useRef<HTMLInputElement>(null);
  const [meldung, setMeldung] = useState<Meldung | null>(null);
  const [laeuft, starte] = useTransition();

  return (
    <form
      className="notiz-feld"
      onSubmit={(e) => {
        e.preventDefault();
        const text = feld.current?.value ?? "";
        starte(async () => {
          const r = await notizAnhaengen(mitglied, text);
          setMeldung({ ok: r.ok, text: r.meldung, amKnopf: r.ok });
          if (r.ok && feld.current) feld.current.value = "";
        });
      }}
    >
      <label>
        <span>Notiz für den Vorstand</span>
        <input ref={feld} id="notiz" name="notiz" placeholder=" " maxLength={2000} autoComplete="off" />
      </label>
      <button type="submit" className="knopf klein" disabled={laeuft}><KnopfInhalt laedt={laeuft} ladetext="Speichert …" erfolg={meldung?.amKnopf} verdeckt={() => setMeldung({ ...meldung!, amKnopf: false })}>Speichern</KnopfInhalt></button>
      {meldung && !meldung.ok && <p className="notiz-meldung fehler einblenden" role="alert">{meldung.text}</p>}
      <Rueckmeldung meldung={meldung?.ok ? meldung : null} />
    </form>
  );
}

/**
 * „Löschen“ an einer Notiz im Verlauf. Erst der zweite Klick löscht; ein
 * Browser-Dialog bliebe auf dem Handy leicht hängen.
 */
export function NotizLoeschen({ mitglied, notiz, text }: { mitglied: string; notiz: string; text: string }) {
  const [gefragt, setGefragt] = useState(false);
  const [fehler, setFehler] = useState<string | null>(null);
  const [laeuft, starte] = useTransition();

  return (
    <span className="notiz-loeschen">
      {gefragt ? (
        <>
          <button type="button" className="notiz-knopf" onClick={() => setGefragt(false)}>Behalten</button>
          <button data-laden
            type="button"
            className="notiz-knopf gefahr"
            disabled={laeuft}
            onClick={() => starte(async () => {
              const r = await notizLoeschen(mitglied, notiz);
              if (!r.ok) setFehler(r.meldung);
              // „Rückgängig“ legt die Notiz mit demselben Text wieder an
              else meldungZeigen({ ok: true, text: r.meldung }, text ? {
                label: "Rückgängig",
                ausfuehren: async () => {
                  const n = await notizAnhaengen(mitglied, text);
                  return { ok: n.ok, text: n.ok ? "Notiz wiederhergestellt." : n.meldung };
                },
              } : undefined);
              setGefragt(false);
            })}
          >
            Wirklich löschen
          </button>
        </>
      ) : (
        <button type="button" className="notiz-knopf" aria-label="Notiz löschen" onClick={() => { setFehler(null); setGefragt(true); }}>
          Löschen
        </button>
      )}
      {fehler && <span className="notiz-meldung fehler" role="alert">{fehler}</span>}
    </span>
  );
}
