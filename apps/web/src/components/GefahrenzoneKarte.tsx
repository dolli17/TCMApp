"use client";

import { useState } from "react";
import { kontoLoeschen } from "@/app/admin/mitglieder/[id]/aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { mitAntwort, Rueckmeldung } from "@/components/Rueckmeldung";
import { gesperrt, useAbschluss, useGehalten } from "@/lib/abschluss";

interface Props {
  mitgliedId: string;
  /** Vor- und Nachname, damit die Rückfrage sagt, wen es trifft. */
  name: string;
  nachname: string;
  selbst: boolean;
  /** Schon gelöscht (personen.geloescht_am)? */
  geloescht: boolean;
}

/**
 * Konto löschen.
 *
 * Archivieren gibt es im neuen Modell nicht mehr: Wer austritt, hat eine
 * beendete Mitgliedschaft und bleibt als Person bestehen. Gelöscht wird nur
 * auf Wunsch der Person (DSGVO). Was dagegen spricht – laufende
 * Mitgliedschaft, offene Forderungen – prüft
 * konto_loeschen_verwaltung und meldet es; dann passiert nichts. Sonst
 * werden die Personendaten unkenntlich gemacht, Buchungen und Forderungen
 * bleiben ohne Namen für die Buchhaltung erhalten.
 *
 * Als Rückfrage tippt man den Nachnamen, wie bei GitHub den Repo-Namen.
 */
export function GefahrenzoneKarte(stand: Props) {
  const { meldung, setMeldung, laeuft, abschicken } = useAbschluss();
  // Mit der Antwort ist auch der Name schon unkenntlich. Bis zum Haken bleibt die Rückfrage, wie sie war.
  const props = useGehalten(stand, meldung);
  const [offen, setOffen] = useState(false);
  const [grund, setGrund] = useState("");
  const [tippName, setTippName] = useState("");

  if (props.geloescht) {
    return (
      <section className="karte einstellungen gefahrenzone" aria-label="Konto löschen">
        <h2 className="dpl">Konto gelöscht</h2>
        <p className="unterzeile">Die Personendaten sind unkenntlich gemacht. Buchungen und Forderungen bleiben ohne Namen.</p>
      </section>
    );
  }

  const zu = () => setOffen(false);
  // Beide mit Namen: Wer derweil eine andere Akte öffnet, liest es dort.
  const loeschen = () => abschicken(() => mitAntwort(
    kontoLoeschen(props.mitgliedId, grund).then((e) => (e.ok ? { ...e, meldung: `Das Konto von ${props.name} ist gelöscht.` } : e)),
    `Sieh in der Akte von ${props.name} nach: Steht dort „Konto gelöscht“, ist es schon passiert.`,
  ), zu);

  return (
    <section className="karte einstellungen gefahrenzone" aria-label="Konto löschen">
      <h2 className="dpl">Konto löschen</h2>
      <p className="unterzeile">
        Nur auf Wunsch der Person. Für einen Austritt reicht das Ende der Mitgliedschaft oben; die Person bleibt
        dann im Verein bekannt.
      </p>

      {props.selbst ? (
        <p className="beschreibung">Das eigene Konto löschst du unter Konto.</p>
      ) : (
        <button
          className="knopf gefahr"
          onClick={() => {
            setMeldung(null);
            setTippName("");
            setOffen(true);
          }}
          {...gesperrt(laeuft)}
        >
          Konto löschen …
        </button>
      )}

      {offen && (
        <Rueckfrage name="Konto löschen" gefahr onAbbrechen={zu}>
          <span>
            Gelöscht wird das Konto von <b>{props.name}</b>. Name, Adresse, Kontakt und Bankdaten werden unkenntlich gemacht, die Anmeldung gelöscht. Das lässt sich
            nicht rückgängig machen. Spricht etwas dagegen, sagt es die Meldung, und es passiert nichts.
          </span>
          <label>
            <span>Grund (für das Protokoll)</span>
            <input type="text" value={grund} onChange={(e) => setGrund(e.target.value)} />
          </label>
          <label>
            <span>Zur Bestätigung den Nachnamen tippen: {props.nachname}</span>
            <input type="text" value={tippName} autoComplete="off" onChange={(e) => setTippName(e.target.value)} />
          </label>
          {/* Hier und nicht in der Karte: Die Rückfrage bleibt mit den Eingaben offen und läge darüber. */}
          {meldung && <Rueckmeldung meldung={meldung} rolle="alert" />}
          <span className="knopfreihe">
            <button className="knopf leise klein" onClick={zu} autoFocus {...gesperrt(laeuft, meldung)}>
              Abbrechen
            </button>
            <button
              className="knopf gefahr klein"
              disabled={laeuft || tippName.trim() !== props.nachname.trim()}
              onClick={loeschen}
            >
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gelöscht…">Endgültig löschen</KnopfInhalt>
            </button>
          </span>
        </Rueckfrage>
      )}
    </section>
  );
}
