"use client";

import { startTransition, useState, type MouseEvent, type TransitionStartFunction } from "react";
import { MONATSNAMEN, staffelFehler, type StaffelZeile } from "@tcm/core";
import { beitragsstaffelSetzen } from "@/app/admin/finanzen/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { mitAntwort } from "@/components/Rueckmeldung";

/** Eine Zeile im Formular: der Anteil ist Text, solange getippt wird. */
interface Eingabe { schluessel: number; von: number; bis: number; anteil: string }

const alsEingaben = (staffel: StaffelZeile[]): Eingabe[] =>
  staffel.map((z, i) => ({ schluessel: i, von: z.monat_von, bis: z.monat_bis, anteil: String(z.anteil_prozent) }));

const inhalt = (zeilen: Eingabe[]) => JSON.stringify(zeilen.map((z) => [z.von, z.bis, z.anteil.trim()]));

/**
 * „Anteil im Eintrittsjahr“ einer Beitragsart (TCM-134). Die Liste geht als
 * Ganzes an beitragsstaffel_setzen; ohne Zeile gilt der volle Beitrag.
 */
export function StaffelEditor({ beitragsartId, staffel, laeuft, starte, onGeaendert, onFertig }: {
  beitragsartId: string;
  staffel: StaffelZeile[];
  /** Das ganze Blatt speichert gemeinsam: Solange etwas läuft, ist überall die Eingabe zu. */
  laeuft: boolean;
  starte: TransitionStartFunction;
  /** Ob hier etwas Ungespeichertes steht. */
  onGeaendert: (ja: boolean) => void;
  onFertig: (e: { ok: boolean; meldung: string }) => void;
}) {
  const [zeilen, setZeilen] = useState<Eingabe[]>(() => alsEingaben(staffel));
  const [fehler, setFehler] = useState<string | null>(null);
  const [speichert, setSpeichert] = useState(false);

  function uebernehmen(neu: Eingabe[]) {
    setFehler(null);
    setZeilen(neu);
    onGeaendert(inhalt(neu) !== inhalt(alsEingaben(staffel)));
  }

  function aendern(schluessel: number, neu: Partial<Eingabe>) {
    uebernehmen(zeilen.map((z) => (z.schluessel === schluessel ? { ...z, ...neu } : z)));
  }

  /** Ein Knopf löst kein input aus; ohne das schlösse Escape das Blatt ohne Rückfrage (useVerwerfenFrage). */
  function alsEingabe(e: MouseEvent<HTMLButtonElement>) {
    e.currentTarget.dispatchEvent(new Event("input", { bubbles: true }));
  }

  function hinzufuegen(e: MouseEvent<HTMLButtonElement>) {
    alsEingabe(e);
    // Die neue Zeile schließt an die letzte an.
    const von = Math.min(12, Math.max(0, ...zeilen.map((z) => z.bis)) + 1);
    uebernehmen([...zeilen, { schluessel: Math.max(-1, ...zeilen.map((z) => z.schluessel)) + 1, von, bis: 12, anteil: "" }]);
  }

  function speichern() {
    const neu: StaffelZeile[] = zeilen.map((z) => ({
      monat_von: z.von, monat_bis: z.bis,
      // Leer ist kein Anteil von 0 %: Number("") wäre 0.
      anteil_prozent: z.anteil.trim() === "" ? NaN : Number(z.anteil.trim().replace(",", ".")),
    }));
    const falsch = staffelFehler(neu);
    if (falsch) return setFehler(falsch);
    setSpeichert(true);
    starte(async () => {
      const e = await mitAntwort(beitragsstaffelSetzen(beitragsartId, neu));
      startTransition(() => setSpeichert(false)); // endet zusammen mit `laeuft`, sonst wäre der Knopf dazwischen gesperrt und der Fokus weg
      if (e.ok) onGeaendert(false);
      onFertig(e);
    });
  }

  return (
    <section aria-labelledby="h-staffel">
      <h3 className="dpl" id="h-staffel">Anteil im Eintrittsjahr</h3>
      <p className="blatt-erklaerung">
        Wer im Laufe des Jahres eintritt, zahlt im ersten Jahr nur diesen Anteil, gerundet auf volle Euro. Monate
        ohne Zeile zahlen den vollen Beitrag.
      </p>
      {zeilen.map((z, i) => (
        <div key={z.schluessel} className="formraster staffel-zeile" role="group" aria-label={`Zeile ${i + 1}`}>
          <label>
            <span>von Monat</span>
            <select value={z.von} disabled={laeuft} onChange={(e) => aendern(z.schluessel, { von: Number(e.target.value) })}>
              {MONATSNAMEN.map((m, j) => <option key={m} value={j + 1}>{m}</option>)}
            </select>
          </label>
          <label>
            <span>bis Monat</span>
            <select value={z.bis} disabled={laeuft} onChange={(e) => aendern(z.schluessel, { bis: Number(e.target.value) })}>
              {MONATSNAMEN.map((m, j) => <option key={m} value={j + 1}>{m}</option>)}
            </select>
          </label>
          <label>
            <span>Anteil in %</span>
            <input
              type="text" inputMode="numeric" value={z.anteil} placeholder=" " disabled={laeuft}
              onChange={(e) => aendern(z.schluessel, { anteil: e.target.value })}
            />
          </label>
          <button
            type="button" className="zeilen-stift" aria-label={`Zeile ${i + 1} entfernen`} disabled={laeuft}
            onClick={(e) => { alsEingabe(e); uebernehmen(zeilen.filter((x) => x.schluessel !== z.schluessel)); }}
          >
            <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
              <path d="M6 6l12 12M18 6 6 18" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
            </svg>
          </button>
        </div>
      ))}
      {fehler && <div className="hinweis fehler" role="alert">{fehler}</div>}
      <div className="staffel-knoepfe">
        <button type="button" className="knopf leise" disabled={laeuft || zeilen.length >= 12} onClick={hinzufuegen}>
          Zeile hinzufügen
        </button>
        {(zeilen.length > 0 || staffel.length > 0) && (
          <button type="button" className="knopf" disabled={laeuft} onClick={speichern}>
            <KnopfInhalt laedt={speichert} ladetext="Wird gespeichert…">Anteil speichern</KnopfInhalt>
          </button>
        )}
      </div>
    </section>
  );
}
