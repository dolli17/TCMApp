import Link from "next/link";
import { notFound } from "next/navigation";
import {
  EVENT_KIND_LABEL, EVENT_KIND_TON, eventBelegungAnteil, eventBelegungText, eventLangeZeit, eventSchluss,
  eventStatusMarke, eventTagKurz, eventZeitText, formatCents, stundenText,
} from "@tcm/core";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { alsMitgliedEvent } from "@/lib/veranstaltungen";
import { EventAnmeldung } from "@/components/EventAnmeldung";
import { VereinSegmente } from "@/components/VereinSegmente";

const TAG = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long", timeZone: "Europe/Berlin" });
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: "Europe/Berlin" });
const MON = new Intl.DateTimeFormat("de-DE", { month: "short", timeZone: "Europe/Berlin" });
const TAGZAHL = new Intl.DateTimeFormat("de-DE", { day: "2-digit", timeZone: "Europe/Berlin" });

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
 * Eckdaten, Belegung als Zahl (keine Namen), Beschreibung und darunter die
 * eigene Anmeldung. Der Betrag kommt aus der eigenen Forderung, nicht aus
 * einer Rechnung hier - so steht da, was auch im Konto steht.
 */
export default async function VeranstaltungSeite({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const angemeldet = await getCurrentMember();
  const supabase = await createServerSupabase();

  const [eventRes, platzRes, forderungRes] = await Promise.all([
    supabase.rpc("events_fuer_mitglied").eq("id", id).maybeSingle(),
    supabase.rpc("event_mein_wartelistenplatz", { p_event_id: id }),
    // Ausdrücklich die eigene: ein Admin sähe über RLS auch alle anderen.
    supabase
      .from("charges")
      .select("amount_cents, status")
      .eq("event_id", id)
      .eq("member_id", angemeldet?.member?.id ?? "")
      .neq("status", "waived")
      .maybeSingle(),
  ]);

  if (!eventRes.data) notFound();
  const e = alsMitgliedEvent(eventRes.data);
  const jetzt = new Date();
  const marke = eventStatusMarke(e, jetzt);
  const anteil = eventBelegungAnteil(e);
  const dienst = e.kind === "arbeitsdienst" && e.work_hours != null;

  const start = new Date(e.starts_at);
  const ende = e.ends_at ? new Date(e.ends_at) : null;
  const uhr = `${UHR.format(start)}${ende ? `–${UHR.format(ende)}` : ""} Uhr`;
  const zurueck = e.kind === "arbeitsdienst" ? "/verein/arbeitsdienst" : "/verein/veranstaltungen";

  return (
    <div className="veranstaltung-mitglied neu verein">
      <div className="nur-rechner">
        <VereinSegmente aktiv={e.kind === "arbeitsdienst" ? "arbeitsdienst" : "veranstaltungen"} unter={e.kind === "arbeitsdienst" ? "Arbeitsdienst" : "Veranstaltung"} />
      </div>
      <header className="event-kopf">
        <Link
          href={zurueck}
          className="rueck-kreis nur-telefon"
          aria-label={e.kind === "arbeitsdienst" ? "Zurück zum Arbeitsdienst" : "Zurück zu den Veranstaltungen"}
        >
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="m14.5 6-6 6 6 6" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" />
          </svg>
        </Link>
        <Link href={zurueck} className="rueck-text nur-rechner">
          ‹ {e.kind === "arbeitsdienst" ? "Zurück zum Arbeitsdienst" : "Zurück zu den Veranstaltungen"}
        </Link>
        <div className="event-titelzeile">
          <span className={`va-datum-kachel${e.mein_status === "registered" ? " deins" : ""}`} aria-hidden="true">
            <small>{MON.format(start).replace(".", "").toUpperCase()}</small>
            <b>{TAGZAHL.format(start)}</b>
          </span>
          <div>
            <div className="event-marken">
              <span className={`marke-klein ${EVENT_KIND_TON[e.kind]}`}>{EVENT_KIND_LABEL[e.kind]}</span>
              {(e.status === "cancelled" || marke.text === "Abgeschlossen") && (
                <span className={`marke-klein ${marke.ton}`}>{marke.text}</span>
              )}
            </div>
            <h1 className="pagetitle">{e.title}</h1>
            <p className="nur-telefon">{eventLangeZeit(e.starts_at, e.ends_at)}</p>
          </div>
        </div>
      </header>

      <div className="event-raster">
        <div className="event-haupt">
          <section className="eck-liste" aria-label="Eckdaten">
            <dl>
              <div>
                <Zeichen d="M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM12 7v5l3 2" />
                <dt className="sr-only">Wann</dt>
                <dd><b>{TAG.format(start)}</b><small>{uhr}</small><span className="sr-only">{eventZeitText(e.starts_at, e.ends_at)}</span></dd>
              </div>
              {e.location && (
                <div>
                  <Zeichen d="M12 21s-7-6.5-7-12a7 7 0 0 1 14 0c0 5.5-7 12-7 12zM12 11.5a2.5 2.5 0 1 0 0-5 2.5 2.5 0 0 0 0 5z" />
                  <dt className="sr-only">Ort</dt>
                  <dd>
                    <b>{e.location}</b>
                    <a href={`https://www.openstreetmap.org/search?query=${encodeURIComponent(e.location)}`} target="_blank" rel="noreferrer">In Karten öffnen</a>
                  </dd>
                </div>
              )}
              {e.fee_cents ? (
                <div>
                  <Zeichen d="M17 6.5A6 6 0 1 0 17 17.5M4 10h9M4 14h9" />
                  <dt className="sr-only">Preis</dt>
                  <dd>
                    <b>{formatCents(e.fee_cents)} pro Person</b>
                    <small>
                      {e.companions_allowed ? "Auch für Begleitpersonen. " : ""}
                      Mit der Anmeldung steht der Betrag in deinem Konto und wird per Lastschrift eingezogen.
                    </small>
                  </dd>
                </div>
              ) : null}
              {dienst && (
                <div>
                  <Zeichen d="M14 6l4 4M4 20l9-9M12 4l8 8-3 3-8-8z" />
                  <dt className="sr-only">Stunden</dt>
                  <dd>
                    <b>{stundenText(e.work_hours!)} Std. Arbeitsdienst</b>
                    <small>Werden nach dem Termin für alle Anwesenden gutgeschrieben.</small>
                  </dd>
                </div>
              )}
              {e.registration_enabled && (
                <div>
                  <Zeichen d="M7 3h10M7 21h10M8 3c0 5 8 5 8 9s-8 4-8 9M16 3c0 5-8 5-8 9" />
                  <dt className="sr-only">Anmeldeschluss</dt>
                  <dd>
                    <b>Anmeldeschluss {eventTagKurz(eventSchluss(e))}</b>
                    {e.fee_cents ? <small>Wer sich danach abmeldet, zahlt trotzdem.</small> : null}
                  </dd>
                </div>
              )}
              {e.registration_enabled && (
                <div className="belegung">
                  <Zeichen d="M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z" />
                  <dt className="sr-only">Belegung</dt>
                  <dd>
                    <span className="beleg-kopf"><b>Belegung</b><span className="tnum">{e.max_participants ? `${e.personen} von ${e.max_participants}` : `${e.personen}`}</span></span>
                    {anteil != null && (
                      <span className="balken" aria-hidden="true"><i style={{ width: `${Math.round(anteil * 100)}%` }} /></span>
                    )}
                    <small>{eventBelegungText(e)}</small>
                  </dd>
                </div>
              )}
            </dl>
          </section>

          {e.description && (
            <section className="beschreibung event-text" aria-labelledby="h-beschreibung">
              <h2 id="h-beschreibung">Beschreibung</h2>
              <p>{e.description}</p>
            </section>
          )}
          {e.registration_enabled && (
            <section className="wer-kommt" aria-labelledby="h-wer">
              <h2 id="h-wer">Wer kommt</h2>
              <p>
                {e.mein_status === "registered" && <span className="du-kreis" aria-hidden="true">Du</span>}
                {e.personen} angemeldet
              </p>
            </section>
          )}
        </div>

        <div className="event-seite" id="anmeldung">
          <EventAnmeldung
            e={e}
            jetztIso={jetzt.toISOString()}
            wartePlatz={platzRes.data ?? null}
            forderung={forderungRes.data ?? null}
          />
        </div>
      </div>
    </div>
  );
}
