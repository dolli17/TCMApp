"use client";

import { Rueckfrage } from "@/components/Rueckfrage";

/** Die Rückfrage vor dem Abhaken eines Pfandhinweises: beim Mitglied und in der Liste gleich. */
export function PfandAbhakenFrage({ name, hinweis, laeuft, onAbbrechen, onAbhaken }: {
  /** In der Liste: um wen es geht. */
  name?: string;
  hinweis: string;
  laeuft: boolean;
  onAbbrechen: () => void;
  onAbhaken: () => void;
}) {
  return (
    <Rueckfrage name="Hinweis abhaken?" onAbbrechen={onAbbrechen}>
      <span>
        <strong>Hinweis abhaken?</strong> {name ? `${name}, ` : ""}{hinweis}: Bitte erst abhaken, wenn das erledigt ist.
      </span>
      <span className="knopfreihe">
        <button data-laden type="button" className="knopf haupt klein" disabled={laeuft} onClick={onAbhaken}>
          Abhaken
        </button>
        <button type="button" className="knopf leise klein" disabled={laeuft} onClick={onAbbrechen}>
          Abbrechen
        </button>
      </span>
    </Rueckfrage>
  );
}
