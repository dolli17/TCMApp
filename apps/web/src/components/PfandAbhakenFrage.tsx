"use client";

import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckfrage } from "@/components/Rueckfrage";
import type { Meldung } from "@/components/Rueckmeldung";
import { gesperrt } from "@/lib/abschluss";

/** Die Rückfrage vor dem Abhaken eines Pfandhinweises: beim Mitglied und in der Liste gleich. */
export function PfandAbhakenFrage({ name, hinweis, laeuft, erfolg, onAbbrechen, onAbhaken }: {
  /** In der Liste: um wen es geht. */
  name?: string;
  hinweis: string;
  laeuft: boolean;
  erfolg: Meldung | null;
  onAbbrechen: () => void;
  onAbhaken: () => void;
}) {
  return (
    <Rueckfrage name="Hinweis abhaken?" onAbbrechen={onAbbrechen}>
      <span>
        <strong>Hinweis abhaken?</strong> {name ? `${name}, ` : ""}{hinweis}: Bitte erst abhaken, wenn das erledigt ist.
      </span>
      <span className="knopfreihe">
        <button type="button" className="knopf haupt klein" disabled={laeuft} onClick={onAbhaken}>
          <KnopfInhalt laedt={laeuft} erfolg={erfolg} ladetext="Wird abgehakt…">Abhaken</KnopfInhalt>
        </button>
        <button type="button" className="knopf leise klein" onClick={onAbbrechen} {...gesperrt(laeuft, erfolg)}>
          Abbrechen
        </button>
      </span>
    </Rueckfrage>
  );
}
