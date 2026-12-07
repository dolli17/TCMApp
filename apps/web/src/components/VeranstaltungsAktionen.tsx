"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  veranstaltungAbsagen, veranstaltungLoeschen, veranstaltungVeroeffentlichen,
} from "@/app/admin/veranstaltungen/aktionen";
import { Rueckfrage } from "./Rueckfrage";
import { Rueckmeldung } from "@/components/Rueckmeldung";

/**
 * Die Knöpfe im Kopf einer Veranstaltung: Bearbeiten, Liste exportieren,
 * Veröffentlichen, Absagen, Löschen. Absagen und Löschen fragen einmal nach -
 * im Knopf selbst, nicht in einem Browser-Dialog.
 */
export function VeranstaltungsAktionen({
  id, status, loeschbar,
}: {
  id: string;
  status: "draft" | "published" | "cancelled";
  /** Entwurf ohne Anmeldungen */
  loeschbar: boolean;
  /** Früher für „Liste exportieren“ im Kopf; die steht jetzt bei den Aktionen. */
  mitAnmeldung?: boolean;
}) {
  const router = useRouter();
  const [frage, setFrage] = useState<"absagen" | "loeschen" | null>(null);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [benachrichtigen, setBenachrichtigen] = useState(true);
  const [laeuft, starte] = useTransition();

  function tue(was: "veroeffentlichen" | "absagen" | "loeschen") {
    starte(async () => {
      const e = was === "veroeffentlichen"
        ? await veranstaltungVeroeffentlichen(id, benachrichtigen)
        : was === "absagen" ? await veranstaltungAbsagen(id) : await veranstaltungLoeschen(id);
      setFrage(null);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok && was === "loeschen") router.push("/admin/veranstaltungen");
      else router.refresh();
    });
  }

  return (
    <div className="veranstaltung-aktionen">
      <div className="knopfreihe">
        <span className={`statusmarke ${status === "published" ? "gruen" : status === "draft" ? "grau" : "rot"}`}>
          {status === "published" ? "Veröffentlicht" : status === "draft" ? "Entwurf" : "Abgesagt"}
        </span>
        {status !== "draft" && (
          <Link className="knopf leise" href={`/verein/veranstaltungen/${id}`}>Seite ansehen</Link>
        )}
        {status === "draft" && (
          <>
            <label className="schalter">
              <input type="checkbox" role="switch" className="schalter-feld" checked={benachrichtigen} onChange={(e) => setBenachrichtigen(e.target.checked)} />
              <span>Mitglieder benachrichtigen</span>
            </label>
            <button data-laden type="button" className="knopf haupt" disabled={laeuft} onClick={() => tue("veroeffentlichen")}>
              Veröffentlichen
            </button>
          </>
        )}
        {status === "published" && frage !== "absagen" && (
          <button data-laden type="button" className="knopf leise" disabled={laeuft} onClick={() => setFrage("absagen")}>
            Absagen
          </button>
        )}
        {loeschbar && frage !== "loeschen" && (
          <button data-laden type="button" className="knopf gefahr-leise" disabled={laeuft} onClick={() => setFrage("loeschen")}>
            Löschen
          </button>
        )}
      </div>
      {frage && (
        <Rueckfrage name="Rückfrage" onAbbrechen={() => setFrage(null)}>
          <span>
            {frage === "absagen"
              ? "Absagen? Offene Forderungen werden gelöscht; was schon in einem Einzug steckt, bleibt stehen. Angemeldete und Wartende bekommen eine Nachricht."
              : "Den Entwurf endgültig löschen?"}
          </span>
          <span className="knopfreihe">
            <button data-laden type="button" className="knopf gefahr klein" disabled={laeuft} onClick={() => tue(frage)}>
              {frage === "absagen" ? "Ja, absagen" : "Ja, löschen"}
            </button>
            <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setFrage(null)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}
      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}
    </div>
  );
}
