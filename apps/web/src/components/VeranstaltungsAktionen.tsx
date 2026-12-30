"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState, type ReactNode } from "react";
import type { EventStatus } from "@tcm/core";
import {
  veranstaltungAbsagen, veranstaltungLoeschen, veranstaltungNeuLaden, veranstaltungVeroeffentlichen,
} from "@/app/admin/veranstaltungen/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckfrage } from "./Rueckfrage";
import { Rueckmeldung, type Ergebnis, type Meldung } from "@/components/Rueckmeldung";
import { weitergegangen } from "@/instrumentation-client";
import { gesperrt, undToast, useAbschluss, useGehalten } from "@/lib/abschluss";
import { mitNeuemStand, useNachladen } from "@/lib/finanzen";

/**
 * Der Kopf einer Veranstaltung mit seinen Knöpfen: Bearbeiten, Liste exportieren,
 * Veröffentlichen, Absagen, Löschen. Absagen und Löschen fragen einmal nach -
 * im Knopf selbst, nicht in einem Browser-Dialog. Jede Meldung nennt den Titel: Wer schon weiter ist, liest sie woanders.
 */
export function VeranstaltungsAktionen({ id, titel, liste, ...neu }: {
  id: string;
  titel: string;
  liste: string;
  status: EventStatus;
  /** Entwurf ohne Anmeldungen */
  loeschbar: boolean;
  /** Titel und Eckdaten links. Auch sie wechseln erst nach dem Haken: Kommt „Anmeldung offen“ dazu, brächen die Knöpfe sonst um. */
  children: ReactNode;
}) {
  const router = useRouter();
  const [frage, setFrage] = useState<"absagen" | "loeschen" | null>(null);
  const [benachrichtigen, setBenachrichtigen] = useState(true);
  const { meldung, laeuft, abschicken } = useAbschluss("Veranstaltungen");
  const { status, loeschbar, children } = useGehalten(neu, meldung);
  const zu = () => setFrage(null);

  const tue = (aktion: () => Promise<Ergebnis>, pruefen: string, sonst?: (fehler: Meldung) => number) => abschicken(async () => {
    const e = await mitNeuemStand(aktion(), pruefen, true, () => veranstaltungNeuLaden(id));
    return { ...e, meldung: `${titel}: ${e.meldung}` };
  }, zu, sonst);

  // Gelöscht gibt es diese Seite nicht mehr: Ist die Rückfrage zu, geht es zur Liste, außer jemand ging schon selbst weiter.
  const [geloescht, setGeloescht] = useState<number | null>(null);
  const nachladen = useNachladen(); // ging er: In der Liste stünde der Entwurf sonst noch
  useEffect(() => {
    if (frage || geloescht !== weitergegangen) return;
    nachladen.current = false;
    router.push(liste);
    router.refresh();
  }, [frage, geloescht]);
  function loeschen() {
    const vorher = weitergegangen;
    tue(async () => {
      const e = await veranstaltungLoeschen(id);
      if (e.ok) { nachladen.current = true; setGeloescht(vorher); }
      return e;
    }, "Steht der Entwurf nicht mehr in der Liste, ist er gelöscht.", undToast(zu));
  }
  const ruht = laeuft || geloescht !== null;

  const knoepfe = (
    <section className="veranstaltung-aktionen">
      <div className="knopfreihe">
        <span className={`statusmarke ${status === "veroeffentlicht" ? "gruen" : status === "entwurf" ? "grau" : "rot"}`}>
          {status === "veroeffentlicht" ? "Veröffentlicht" : status === "entwurf" ? "Entwurf" : "Abgesagt"}
        </span>
        {status !== "entwurf" && (
          <Link className="knopf leise" href={`/verein/veranstaltungen/${id}`}>Seite ansehen</Link>
        )}
        {status === "entwurf" && (
          <>
            <label className="schalter">
              <input type="checkbox" role="switch" className="schalter-feld" checked={benachrichtigen} onChange={(e) => setBenachrichtigen(e.target.checked)} />
              <span>Mitglieder benachrichtigen</span>
            </label>
            <button
              type="button" className="knopf haupt" disabled={ruht}
              onClick={() => tue(
                () => veranstaltungVeroeffentlichen(id, benachrichtigen),
                `Steht dort „Veröffentlicht“, hat es geklappt${benachrichtigen ? ", nur die Nachricht an die Mitglieder ging vielleicht nicht hinaus" : ""}.`,
              )}
            >
              <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird veröffentlicht…">Veröffentlichen</KnopfInhalt>
            </button>
          </>
        )}
        {status === "veroeffentlicht" && frage !== "absagen" && (
          <button type="button" className="knopf leise" onClick={() => setFrage("absagen")} {...gesperrt(ruht)}>
            Absagen
          </button>
        )}
        {loeschbar && frage !== "loeschen" && (
          <button type="button" className="knopf gefahr-leise" onClick={() => setFrage("loeschen")} {...gesperrt(ruht)}>
            Löschen
          </button>
        )}
      </div>
      {frage && (
        <Rueckfrage name="Rückfrage" onAbbrechen={zu}>
          <span>
            {frage === "absagen"
              ? "Absagen? Offene Gebühren werden storniert; was schon bezahlt oder im Einzug ist, bleibt stehen. Angemeldete und Wartende bekommen eine Nachricht."
              : "Den Entwurf endgültig löschen?"}
          </span>
          <span className="knopfreihe">
            {frage === "absagen" ? (
              <button
                type="button" className="knopf gefahr klein" disabled={laeuft}
                onClick={() => tue(
                  () => veranstaltungAbsagen(id),
                  "Steht dort „Abgesagt“, hat es geklappt. Sieh dann in den Finanzen nach, ob noch Gebühren zu erstatten sind.",
                  undToast(zu),
                )}
              >
                <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird abgesagt…">Ja, absagen</KnopfInhalt>
              </button>
            ) : (
              <button type="button" className="knopf gefahr klein" disabled={laeuft} onClick={loeschen}>
                <KnopfInhalt laedt={laeuft} erfolg={meldung} ladetext="Wird gelöscht…">Ja, löschen</KnopfInhalt>
              </button>
            )}
            <button type="button" className="knopf leise klein" onClick={zu} {...gesperrt(laeuft, meldung)}>
              Abbrechen
            </button>
          </span>
        </Rueckfrage>
      )}
      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}
    </section>
  );
  return <header className="verwaltung-kopf">{children}{knoepfe}</header>;
}
