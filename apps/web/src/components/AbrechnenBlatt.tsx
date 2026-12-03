"use client";

import { useRouter } from "next/navigation";
import { useEffect, useState, useTransition } from "react";
import { formatCents, type AbrechnungsQuelle } from "@tcm/core";
import { beitragslaufStarten, monatAbrechnen } from "@/app/admin/finanzen/aktionen";
import { jahrAbrechnen } from "@/app/admin/arbeitsdienst/aktionen";
import { FensterKnopf } from "@/components/FensterKnopf";
import { ForderungAnlegen, type MitgliedWahl } from "@/components/ForderungAnlegen";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";

/** Schritt 1 („auswahl“), „hand“ für eine einzelne Forderung, sonst der Schlüssel einer Quelle (Schritt 2). */
type Schritt = "auswahl" | "hand" | string;

/** Wohin `?abrechnen=…` führt: eine bekannte Quelle direkt in Schritt 2, alles andere in Schritt 1. */
function schrittAus(start: string | null, quellen: readonly AbrechnungsQuelle[]): Schritt | null {
  if (start === null) return null;
  return quellen.some((q) => q.key === start) ? start : "auswahl";
}

/** Was danach anders ist, je Quelle ein Satz. */
function folge(q: AbrechnungsQuelle): string | null {
  if (q.art === "drinks") return `Danach nimmt die Theke für ${q.titel.replace(/^Getränke /, "")} nichts mehr an.`;
  if (q.art === "work_duty") return `Danach lässt sich für ${q.jahr} keine Stunde mehr nachtragen.`;
  return null;
}

function vorschau(q: AbrechnungsQuelle): string {
  if (q.mitglieder === 0) {
    return q.art === "drinks"
      ? "In diesem Monat gab es keine Entnahmen, es entsteht keine Forderung."
      : "Niemand hat Stunden offen, es entsteht keine Forderung.";
  }
  return `${q.mitglieder} ${q.mitglieder === 1 ? "Mitglied bekommt eine Forderung" : "Mitglieder bekommen je eine Forderung"}, zusammen ${formatCents(q.summeCents)}.`;
}

/**
 * Das Blatt „Abrechnen“ der Finanzen (TCM-69): alle Quellen von Forderungen
 * an einer Stelle.
 *
 * Schritt 1 fragt, was abgerechnet wird; Schritt 2 zeigt Anzahl und Summe und
 * rechnet mit der RPC der Quelle ab (close_and_charge_billing_period,
 * fee_run_execute, work_duty_settle_year). Geöffnet wird das Blatt über die
 * Adresse (`?abrechnen=auswahl` oder `?abrechnen=<Quelle>`), damit der gelbe
 * Knopf im Kopf und die Karten der Übersicht ein Link sein können.
 */
export function AbrechnenBlatt({
  quellen,
  start,
  mitglieder,
}: {
  quellen: AbrechnungsQuelle[];
  start: string | null;
  mitglieder: MitgliedWahl[];
}) {
  const router = useRouter();
  const [schritt, setSchritt] = useState<Schritt | null>(() => schrittAus(start, quellen));
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [laeuft, starte] = useTransition();

  // Ein Klick auf einen Link der Seite ändert nur die Adresse; das Blatt folgt ihr.
  useEffect(() => {
    const neu = schrittAus(start, quellen);
    if (neu !== null) setSchritt(neu);
    // Nur der Start zählt; geänderte Quellen nach dem Abrechnen öffnen nichts.
  }, [start]);

  function schliessen() {
    setSchritt(null);
    // Sonst öffnet ein Neuladen das Blatt wieder
    if (start !== null) router.replace("/admin/finanzen?abschnitt=uebersicht", { scroll: false });
  }

  function abrechnen(q: AbrechnungsQuelle) {
    starte(async () => {
      const e =
        q.art === "drinks" ? await monatAbrechnen(q.jahr, q.monat!, null)
        : q.art === "fee" ? await beitragslaufStarten({ jahr: q.jahr, faelligAm: null })
        : await jahrAbrechnen(q.jahr, null);
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) schliessen();
    });
  }

  const quelle = quellen.find((q) => q.key === schritt);
  // Ist die gewählte Quelle inzwischen weg (etwa gleichzeitig abgerechnet), zurück zu Schritt 1
  // statt eines leeren Blatts.
  useEffect(() => {
    if (schritt !== null && schritt !== "auswahl" && schritt !== "hand" && !quelle) setSchritt("auswahl");
  }, [schritt, quelle]);

  return (
    <>
      {meldung?.ok && (
        <div className="hinweis erfolg" role="status">{meldung.text}</div>
      )}

      {schritt !== null && (
        <FensterKnopf
          titel={quelle ? quelle.titel : schritt === "hand" ? "Einzelne Forderung" : "Abrechnen"}
          offen
          onSchliessen={schliessen}
        >
          {meldung && !meldung.ok && (
            <div className="hinweis fehler" role="alert">{meldung.text}</div>
          )}

          {schritt === "auswahl" && (
            <>
              <p className="unterzeile">Was soll abgerechnet werden? Danach steht es bereit zum Einzug.</p>
              {quellen.length === 0 ? (
                <p className="leer-klein">Nichts abzurechnen.</p>
              ) : (
                <ul className="liste-gruppe" aria-label="Quellen">
                  {quellen.map((q) => (
                    <li key={q.key}>
                      <Listenzeile
                        titel={
                          <>
                            <span className={`marke-klein ${q.marke.ton}`}>{q.marke.text}</span> {q.titel}
                          </>
                        }
                        kontext={q.umfang}
                        label={`${q.titel}, ${q.umfang}`}
                        onClick={() => { setMeldung(null); setSchritt(q.key); }}
                      />
                    </li>
                  ))}
                </ul>
              )}
              <section className="liste-abschnitt" aria-labelledby="h-von-hand">
                <Gruppenkopf titel="Von Hand" id="h-von-hand" />
                <ul className="liste-gruppe" aria-label="Von Hand">
                  <li>
                    <Listenzeile
                      titel="Einzelne Forderung"
                      kontext="Pfand, Schlüssel, Sonstiges"
                      onClick={() => setSchritt("hand")}
                    />
                  </li>
                </ul>
              </section>
            </>
          )}

          {schritt === "hand" && (
            <>
              <ForderungAnlegen mitglieder={mitglieder} />
              <div className="fenster-fuss">
                <button type="button" className="knopf leise" onClick={() => setSchritt("auswahl")}>
                  Zurück
                </button>
              </div>
            </>
          )}

          {quelle && (
            <>
              <p className="abrechnen-vorschau">
                {vorschau(quelle)} {folge(quelle)}
              </p>
              <div className="hinweis">
                Noch wird nichts abgebucht. Abbuchen kommt erst mit dem Einzug, mit Ankündigung an die Mitglieder.
              </div>
              <div className="fenster-fuss">
                <button
                  type="button"
                  className="knopf leise"
                  disabled={laeuft}
                  onClick={() => { setMeldung(null); setSchritt("auswahl"); }}
                >
                  Zurück
                </button>
                <button type="button" className="knopf haupt" disabled={laeuft} onClick={() => abrechnen(quelle)}>
                  {laeuft ? "Wird abgerechnet…" : quelle.knopf}
                </button>
              </div>
            </>
          )}
        </FensterKnopf>
      )}
    </>
  );
}
