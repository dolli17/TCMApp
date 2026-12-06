import { berlinDay, eventMonatsGruppen, stundenText, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { alsMitgliedEvent } from "@/lib/veranstaltungen";
import { dienstStand } from "@/lib/konto";
import { DienstBalken } from "@/components/DienstBalken";
import { EventZeile } from "@/components/EventZeile";
import { Gruppe, GruppenZeile } from "@/components/Gruppe";
import { VereinSegmente } from "@/components/VereinSegmente";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Arbeitsdienst, der dritte Reiter von „Verein“ (docs/design/ios-stil.md,
 * Abschnitt 4; Gegenstück zu `ArbeitsdienstAnsicht` in iOS)
 *
 * Oben der eigene Stand des Jahres mit Balken, darunter die kommenden
 * Einsätze - Veranstaltungen der Art „arbeitsdienst“ mit den Stunden, die es
 * dafür gibt -, ganz unten, was schon gutgeschrieben ist. Ein Einsatz führt
 * ins Detail der Veranstaltung, dort meldet man sich an.
 *
 * Jede Quelle lädt für sich: schlägt eine fehl, steht dort der Fehler.
 */
export default async function ArbeitsdienstSeite({
  searchParams,
}: {
  searchParams: Promise<{ vergangen?: string }>;
}) {
  const vergangen = (await searchParams).vergangen === "1";
  const supabase = await createServerSupabase();
  const jahr = Number(berlinDay(new Date()).slice(0, 4));

  const [standRes, eventsRes, eintraegeRes] = await Promise.all([
    supabase.rpc("my_work_duty", {}),
    supabase.rpc("events_fuer_mitglied"),
    supabase.rpc("my_work_duty_entries", { p_year: jahr }),
  ]);

  const jetzt = new Date();
  const dienst = standRes.data?.[0];
  const stand = dienst ? dienstStand(dienst) : null;
  const einsaetze = (eventsRes.data ?? []).map(alsMitgliedEvent).filter((e) => e.kind === "arbeitsdienst");
  const gruppen = eventMonatsGruppen(einsaetze, jetzt, vergangen);
  const eintraege = eintraegeRes.data ?? [];
  const einsaetzeKopf = vergangen ? "Vergangene Einsätze" : "Kommende Einsätze";

  return (
    <div className="verein-arbeitsdienst verein neu">
      <VereinSegmente aktiv="arbeitsdienst" unter={`Einsätze und Stunden ${jahr}`} />

      {/* Am Rechner (Board Arbeitsdienst): Stand und Geleistet nebeneinander,
          die Einsätze darunter. Die Reihenfolge im Dokument bleibt wie in iOS. */}
      <div className="dienst-raster">
      <div className="dienst-stand-ort">
      {/* --- Dein Stand ---------------------------------------------------- */}
      {standRes.error ? (
        <Gruppe kopf="Dein Stand" id="h-stand" als="div">
          <Fehlerzustand kompakt titel="Dein Arbeitsdienst ließ sich nicht laden." text={translateDbError(standRes.error)} />
        </Gruppe>
      ) : stand && dienst ? (
        <Gruppe kopf={`Dein Stand ${dienst.year}`} id="h-stand" als="div" fuss={stand.text}>
          <div className="dienst-stand">
            <div className="dienst-stand-kopf">
              <span className="grosse-zahl tnum">{stand.wert}</span>
              {stand.erledigt && (
                <span className="erledigt">
                  <HakenKreis /> Erledigt
                </span>
              )}
            </div>
            {stand.soll > 0 && <DienstBalken ist={stand.ist} soll={stand.soll} />}
          </div>
        </Gruppe>
      ) : null}
      </div>

      <div className="dienst-einsaetze">
      {/* --- Einsätze ------------------------------------------------------ */}
      {eventsRes.error ? (
        <Gruppe kopf="Einsätze" id="h-einsaetze" als="div">
          <Fehlerzustand kompakt titel="Die Einsätze ließen sich nicht laden." text={translateDbError(eventsRes.error)} />
        </Gruppe>
      ) : gruppen.length === 0 ? (
        <Gruppe kopf={einsaetzeKopf} id="h-einsaetze">
          <li className="gruppen-zeile leer-zeile">
            {vergangen ? "Noch keine vergangenen Einsätze." : "Gerade ist kein Arbeitsdienst geplant."}
          </li>
        </Gruppe>
      ) : (
        gruppen.map((g, i) => (
          <Gruppe
            key={g.schluessel}
            kopf={i === 0 ? `${einsaetzeKopf} · ${g.titel}` : g.titel}
            id={`h-${g.schluessel}`}
          >
            {g.events.map((e) => (
              <li key={e.id}><EventZeile e={e} jetzt={jetzt} /></li>
            ))}
          </Gruppe>
        ))
      )}
      <Gruppe als="nav" label="Zeitraum der Einsätze">
        <GruppenZeile
          href={vergangen ? "/verein/arbeitsdienst" : "/verein/arbeitsdienst?vergangen=1"}
          titel={<span className="link-text">{vergangen ? "Kommende Einsätze" : "Vergangene Einsätze"}</span>}
        />
      </Gruppe>
      </div>

      {/* --- Geleistet ----------------------------------------------------- */}
      <div className="dienst-geleistet">
      <Gruppe kopf={`Geleistet ${jahr}`} id="h-geleistet">
        {eintraegeRes.error ? (
          <li>
            <Fehlerzustand kompakt titel="Deine Einsätze ließen sich nicht laden." text={translateDbError(eintraegeRes.error)} />
          </li>
        ) : eintraege.length === 0 ? (
          <li className="gruppen-zeile leer-zeile">Noch keine Stunden eingetragen.</li>
        ) : (
          eintraege.map((e) => (
            <li key={e.id} className={`gruppen-zeile geleistet-zeile${e.bestaetigt ? "" : " offen"}`}>
              <span className="geleistet-symbol" aria-hidden="true">
                {e.bestaetigt ? <HakenKreis /> : <Uhr />}
              </span>
              <span className="titel">
                {e.description?.trim() || "Arbeitsdienst"}
                <small>{geleistetZeile(e)}</small>
              </span>
              <span className="stunden tnum">{stundenText(Number(e.hours))} h</span>
            </li>
          ))
        )}
      </Gruppe>
      </div>
      </div>
    </div>
  );
}

/** "15.03. · bestätigt von Uwe Engel" bzw. "15.03. · noch nicht bestätigt" (wie ArbeitsdienstLogik.zeile in iOS) */
function geleistetZeile(e: { worked_on: string; bestaetigt: boolean; erfasst_von: string | null }): string {
  const [, monat, tag] = e.worked_on.split("-");
  const datum = tag && monat ? `${tag}.${monat}.` : e.worked_on;
  const stand = e.bestaetigt
    ? (e.erfasst_von?.trim() ? `bestätigt von ${e.erfasst_von.trim()}` : "bestätigt")
    : "noch nicht bestätigt";
  return `${datum} · ${stand}`;
}

function HakenKreis() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="10" fill="currentColor" />
      <path d="m7.5 12.5 3 3 6-6.5" fill="none" stroke="var(--surf)" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

function Uhr() {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" strokeWidth="1.8" />
      <path d="M12 7v5l3 2" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" />
    </svg>
  );
}
