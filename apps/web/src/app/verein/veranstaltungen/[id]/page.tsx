import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { notFound } from "next/navigation";
import {
  EVENT_KIND_LABEL, EVENT_KIND_TON, eventBelegungAnteil, eventBelegungText, eventSchluss,
  eventStatusMarke, eventTagKurz, eventZeitText, formatCents, stundenText, type MitgliedEvent,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { vereinPerson } from "@/app/verein/mitglied";
import { FuerZeile, fuerParameter } from "@/components/FuerZeile";
import { EventAnmeldung } from "@/components/EventAnmeldung";
import { VereinSegmente } from "@/components/VereinSegmente";

/** Ein Symbol links an der Zeile der Eckdaten (Board Veranstaltung). */
function Zeichen({ d }: { d: string }) {
  return (
    <svg className="eck-symbol" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
      <path d={d} fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

export const dynamic = "force-dynamic";

/**
 * Eine Veranstaltung für Mitglieder (Entwurf Detail)
 *
 * Eigene Anmeldung, Eckdaten, Belegung als Zahl und Beschreibung. Die eigene Gebühr und ihr Stand kommen mit der Zeile aus
 * veranstaltungen_fuer_mich (meine_gebuehr_cent, meine_forderung_stand) - so
 * steht da, was auch im Konto steht. Gelesen für die Person unter „Für“
 * (?fuer=, vorgewählt man selbst); an- und abgemeldet wird genau sie.
 */
export default async function VeranstaltungSeite({
  params, searchParams,
}: { params: Promise<{ id: string }>; searchParams: Promise<{ fuer?: string }> }) {
  const { id } = await params;
  const wahl = await vereinPerson((await searchParams).fuer);
  const supabase = wahl?.supabase ?? (await createServerSupabase());
  const frage = wahl ? fuerParameter(wahl.personen, wahl.person.id) : "";

  const [eventRes, platzRes] = await Promise.all([
    supabase.rpc("veranstaltungen_fuer_mich").eq("id", id).maybeSingle(),
    supabase.rpc("mein_wartelistenplatz", { p_veranstaltung: id }),
  ]);

  if (!eventRes.data) notFound();
  const e: MitgliedEvent = eventRes.data;
  const jetzt = new Date();
  const marke = eventStatusMarke(e, jetzt);
  const anteil = eventBelegungAnteil(e);
  const dienst = e.art === "arbeitseinsatz" && e.stunden != null;

  const zurueck = `${e.art === "arbeitseinsatz" ? "/verein/arbeitsdienst" : "/verein/veranstaltungen"}${frage ? `?${frage}` : ""}`;

  return (
    <div className="veranstaltung-mitglied neu verein">
      <div className="nur-rechner">
        <VereinSegmente aktiv={e.art === "arbeitseinsatz" ? "arbeitsdienst" : "veranstaltungen"} unter={e.art === "arbeitseinsatz" ? "Arbeitsdienst" : "Veranstaltung"} />
      </div>
      <header className="event-kopf">
        <ZurueckKnopf
          href={zurueck}
          label={e.art === "arbeitseinsatz" ? "Zurück zum Arbeitsdienst" : "Zurück zu den Veranstaltungen"}
          className="event-zurueck"
        />
        <div className="event-titelzeile">
          <div className="event-marken">
            <span className={`marke-klein ${EVENT_KIND_TON[e.art]}`}>{EVENT_KIND_LABEL[e.art]}</span>
            {(e.stand === "abgesagt" || marke.text === "Abgeschlossen") && (
              <span className={`marke-klein ${marke.ton}`}>{marke.text}</span>
            )}
          </div>
          <h1 className="pagetitle">{e.titel}</h1>
          <p>{eventZeitText(e.beginn, e.ende)}</p>
        </div>
      </header>

      <div className="event-raster">
        <div className="event-seite" id="anmeldung">
          {wahl && (
            <FuerZeile titel="Anmelden für" personen={wahl.personen} aktiv={wahl.person.id} pfad={`/verein/veranstaltungen/${e.id}`} />
          )}
          <EventAnmeldung
            key={wahl?.person.id ?? "ich"}
            e={e}
            jetztIso={jetzt.toISOString()}
            wartePlatz={platzRes.data ?? null}
            fuer={wahl?.andere ? wahl.person.id : null}
            fuerName={wahl?.andere ?? null}
          />
        </div>
        <div className="event-haupt">
          {(e.ort || e.gebuehr_cent || dienst || e.mit_anmeldung) ? (
            <section className="eck-liste" aria-label="Eckdaten">
              <dl>
                {e.ort && (
                  <div>
                    <Zeichen d="M12 21s-7-6.5-7-12a7 7 0 0 1 14 0c0 5.5-7 12-7 12zM12 11.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z" />
                    <dt className="sr-only">Ort</dt>
                    <dd>
                      <b>{e.ort}</b>
                      <a href={`https://www.openstreetmap.org/search?query=${encodeURIComponent(e.ort)}`} target="_blank" rel="noreferrer">In Karten öffnen</a>
                    </dd>
                  </div>
                )}
                {e.gebuehr_cent ? (
                  <div>
                    <Zeichen d="M17 6.5A6 6 0 1 0 17 17.5M4 10h9M4 14h9" />
                    <dt className="sr-only">Preis</dt>
                    <dd>
                      <b>{formatCents(e.gebuehr_cent)} pro Person</b>
                      <small>
                        {e.begleitpersonen_erlaubt ? "Auch für Begleitpersonen. " : ""}
                        Die Gebühr wird nach dem Anmeldeschluss fällig und per Lastschrift eingezogen.
                      </small>
                    </dd>
                  </div>
                ) : null}
                {dienst && (
                  <div>
                    <Zeichen d="M14 6l4 4M4 20l9-9M12 4l8 8-3 3-8-8z" />
                    <dt className="sr-only">Stunden</dt>
                    <dd>
                      <b>{stundenText(e.stunden!)} Std. Arbeitsdienst</b>
                      <small>Werden gutgeschrieben, sobald der Vorstand {wahl?.andere ? `die Teilnahme von ${wahl.andere}` : "deine Teilnahme"} bestätigt.</small>
                    </dd>
                  </div>
                )}
                {e.mit_anmeldung && (
                  <div>
                    <Zeichen d="M7 3h10M7 21h10M8 3c0 5 8 5 8 9s-8 4-8 9M16 3c0 5-8 5-8 9" />
                    <dt className="sr-only">Anmeldeschluss</dt>
                    <dd>
                      <b>Anmeldeschluss {eventTagKurz(eventSchluss(e))}</b>
                      {e.gebuehr_cent ? <small>Wer sich danach abmeldet, zahlt trotzdem.</small> : null}
                    </dd>
                  </div>
                )}
                {e.mit_anmeldung && (
                  <div className="belegung">
                    <Zeichen d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z" />
                    <dt className="sr-only">Belegung</dt>
                    <dd>
                      <span className="beleg-kopf"><b>Belegung</b><span className="tnum">{e.plaetze ? `${e.personen} von ${e.plaetze}` : `${e.personen}`}</span></span>
                      {anteil != null && (
                        <span className="balken" aria-hidden="true"><i style={{ width: `${Math.round(anteil * 100)}%` }} /></span>
                      )}
                      <small>{eventBelegungText(e)}</small>
                    </dd>
                  </div>
                )}
              </dl>
            </section>
          ) : null}

          {e.beschreibung && (
            <section className="beschreibung event-text" aria-labelledby="h-beschreibung">
              <h2 id="h-beschreibung">Beschreibung</h2>
              <p>{e.beschreibung}</p>
            </section>
          )}
          {e.mit_anmeldung && (
            <section className="wer-kommt" aria-labelledby="h-wer">
              <h2 id="h-wer">Wer kommt</h2>
              <p>
                {!wahl?.andere && e.mein_stand === "angemeldet" && <span className="du-kreis" aria-hidden="true">Du</span>}
                {e.personen} angemeldet
              </p>
            </section>
          )}
        </div>

      </div>
    </div>
  );
}
