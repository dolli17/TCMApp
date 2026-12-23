"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { kontoLoeschen } from "@/app/admin/mitglieder/[id]/aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";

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
export function GefahrenzoneKarte(props: Props) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();
  const [offen, setOffen] = useState(false);
  const [grund, setGrund] = useState("");
  const [tippName, setTippName] = useState("");

  if (props.geloescht) {
    return (
      <section className="karte einstellungen gefahrenzone" aria-label="Konto löschen">
        <h2 className="dpl">Konto gelöscht</h2>
        {meldung && <Rueckmeldung bleibt meldung={meldung} />}
        <p className="unterzeile">Die Personendaten sind unkenntlich gemacht. Buchungen und Forderungen bleiben ohne Namen.</p>
      </section>
    );
  }

  function loeschen() {
    starte(async () => {
      const e = await kontoLoeschen(props.mitgliedId, grund);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) {
        setOffen(false);
        router.refresh();
      }
    });
  }

  return (
    <section className="karte einstellungen gefahrenzone" aria-label="Konto löschen">
      <h2 className="dpl">Konto löschen</h2>
      <p className="unterzeile">
        Nur auf Wunsch der Person. Für einen Austritt reicht das Ende der Mitgliedschaft oben; die Person bleibt
        dann im Verein bekannt.
      </p>

      {meldung && <Rueckmeldung bleibt meldung={meldung} rolle={meldung.ok ? "status" : "alert"} />}

      {props.selbst ? (
        <p className="beschreibung">Das eigene Konto löschst du unter Konto.</p>
      ) : offen ? (
        <Rueckfrage name="Konto löschen" gefahr onAbbrechen={() => setOffen(false)}>
          <span>
            Gelöscht wird das Konto von <b>{props.name}</b>. Name, Adresse, Kontakt und Bankdaten werden unkenntlich gemacht, die Anmeldung gelöscht. Das lässt sich
            nicht rückgängig machen. Spricht etwas dagegen, sagt es die Meldung, und es passiert nichts.
          </span>
          <label>
            <span>Grund (für das Protokoll)</span>
            <input type="text" value={grund} onChange={(e) => setGrund(e.target.value)} placeholder="z. B. Wunsch per E-Mail" />
          </label>
          <label>
            <span>Zur Bestätigung den Nachnamen tippen: {props.nachname}</span>
            <input type="text" value={tippName} autoComplete="off" onChange={(e) => setTippName(e.target.value)} />
          </label>
          <span className="knopfreihe">
            <button className="knopf leise klein" disabled={laeuft} onClick={() => setOffen(false)} autoFocus>
              Abbrechen
            </button>
            <button
              className="knopf gefahr klein"
              disabled={laeuft || tippName.trim() !== props.nachname.trim()}
              onClick={loeschen}
            >
              <KnopfInhalt laedt={laeuft} ladetext="Wird gelöscht…">Endgültig löschen</KnopfInhalt>
            </button>
          </span>
        </Rueckfrage>
      ) : (
        <button
          className="knopf gefahr"
          disabled={laeuft}
          onClick={() => {
            setMeldung(null);
            setTippName("");
            setOffen(true);
          }}
        >
          Konto löschen …
        </button>
      )}
    </section>
  );
}
