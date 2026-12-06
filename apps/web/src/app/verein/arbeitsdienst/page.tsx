import Link from "next/link";
import {
  berlinDay, eventKartenZeit, eventMonatsGruppen, eventSchluss, eventSchlussVorbei, eventTagKurz, stundenText,
  translateDbError,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { alsMitgliedEvent } from "@/lib/veranstaltungen";
import { dienstStand } from "@/lib/konto";
import { DienstBalken } from "@/components/DienstBalken";
import { DatumsKachel } from "@/components/EventZeile";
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
export default async function ArbeitsdienstSeite() {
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
  // Wie im Board: kommende als Karten, vergangene als Liste darunter
  const kommende = eventMonatsGruppen(einsaetze, jetzt, false).flatMap((g) => g.events);
  const vergangene = eventMonatsGruppen(einsaetze, jetzt, true).flatMap((g) => g.events);
  const eintraege = eintraegeRes.data ?? [];
  const fehlt = stand ? Math.max(0, stand.soll - stand.ist) : 0;

  return (
    <div className="verein-arbeitsdienst verein neu">
      <VereinSegmente aktiv="arbeitsdienst" unter={`Dein Stand ${jahr}`} />

      <div className="ad-oben">
        {/* --- Dein Stand -------------------------------------------------- */}
        {standRes.error ? (
          <section className="ad-karte" aria-labelledby="h-stand">
            <h2 id="h-stand" className="ad-kicker">Dein Stand</h2>
            <Fehlerzustand kompakt titel="Dein Arbeitsdienst ließ sich nicht laden." text={translateDbError(standRes.error)} />
          </section>
        ) : stand && dienst ? (
          <section className="ad-karte ad-stand" aria-labelledby="h-stand">
            <h2 id="h-stand" className="ad-kicker">Dein Stand {dienst.year}</h2>
            <p className="ad-zahl tnum">
              <b>{stundenText(stand.ist)}</b>
              {stand.soll > 0 && <span> / {stundenText(stand.soll)} h</span>}
              {stand.soll === 0 && <span> h</span>}
              {stand.erledigt && <span className="erledigt"><HakenKreis /> Erledigt</span>}
            </p>
            {stand.soll > 0 && <DienstBalken ist={stand.ist} soll={stand.soll} />}
            <p className="ad-text">
              {stand.soll > 0 && !stand.erledigt
                ? `Noch ${stundenText(fehlt)} ${fehlt === 1 ? "Stunde" : "Stunden"} bis zum Jahresende. `
                : ""}
              <span className="leise">{stand.text}</span>
            </p>
          </section>
        ) : null}

        {/* --- Geleistet --------------------------------------------------- */}
        <section className="ad-karte ad-geleistet" aria-labelledby="h-geleistet">
          <h2 id="h-geleistet">Geleistet {jahr}</h2>
          {eintraegeRes.error ? (
            <Fehlerzustand kompakt titel="Deine Einsätze ließen sich nicht laden." text={translateDbError(eintraegeRes.error)} />
          ) : eintraege.length === 0 ? (
            <p className="ad-leer">Noch keine Stunden eingetragen.</p>
          ) : (
            <ul>
              {eintraege.map((e) => (
                <li key={e.id} className={e.bestaetigt ? undefined : "offen"}>
                  <span className="titel">
                    <b>{e.description?.trim() || "Arbeitsdienst"}</b>
                    <small>{geleistetZeile(e)}</small>
                  </span>
                  <span className="stunden tnum">{stundenText(Number(e.hours))} h</span>
                </li>
              ))}
            </ul>
          )}
        </section>
      </div>

      {/* --- Kommende Einsätze --------------------------------------------- */}
      <section className="ad-abschnitt" aria-labelledby="h-kommend">
        <h2 id="h-kommend">Kommende Einsätze</h2>
        {eventsRes.error ? (
          <Fehlerzustand kompakt titel="Die Einsätze ließen sich nicht laden." text={translateDbError(eventsRes.error)} />
        ) : kommende.length === 0 ? (
          <p className="ad-leer karte">Gerade ist kein Arbeitsdienst geplant.</p>
        ) : (
          <ul className="ad-einsaetze">
            {kommende.map((e) => {
              const angemeldet = e.mein_status === "registered";
              const zu = e.status === "cancelled" || eventSchlussVorbei(e, jetzt);
              return (
                <li key={e.id} className={angemeldet ? "deins" : undefined}>
                  <Link href={`/verein/veranstaltungen/${e.id}`} className="ad-einsatz-kopf">
                    <DatumsKachel startsAt={e.starts_at} />
                    <span className="titel"><b>{e.title}</b><small>{eventKartenZeit(e)}</small></span>
                    {e.work_hours ? <span className="stunden-marke">+{stundenText(e.work_hours)} h</span> : null}
                  </Link>
                  <div className="ad-einsatz-fuss">
                    <small>
                      {e.personen} angemeldet
                      {e.registration_enabled ? ` · Anmeldeschluss ${eventTagKurz(eventSchluss(e))}` : ""}
                    </small>
                    {angemeldet ? (
                      <span className="dein-marker">Angemeldet</span>
                    ) : e.status === "cancelled" ? (
                      <span className="neben-marke rot">Abgesagt</span>
                    ) : e.registration_enabled && !zu ? (
                      <Link href={`/verein/veranstaltungen/${e.id}#anmeldung`} className="knopf haupt klein" aria-label={`Für ${e.title} anmelden`}>
                        Anmelden
                      </Link>
                    ) : null}
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </section>

      {/* --- Vergangene Einsätze ------------------------------------------- */}
      {vergangene.length > 0 && (
        <section className="ad-abschnitt" aria-labelledby="h-vergangen">
          <h2 id="h-vergangen">Vergangene Einsätze</h2>
          <ul className="ad-vergangen">
            {vergangene.map((e) => (
              <li key={e.id}>
                <Link href={`/verein/veranstaltungen/${e.id}`}>
                  <DatumsKachel startsAt={e.starts_at} leise />
                  <span className="titel">
                    <b>{e.title}</b>
                    <small>{eventKartenZeit(e)}{e.work_hours ? ` · ${stundenText(e.work_hours)} Stunden` : ""}</small>
                  </span>
                  <span className="vorbei">{e.status === "cancelled" ? "Abgesagt" : "Vorbei"}</span>
                </Link>
              </li>
            ))}
          </ul>
        </section>
      )}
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
