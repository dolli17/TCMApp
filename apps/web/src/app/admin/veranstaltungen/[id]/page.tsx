import { ansicht, listeMit, veranstaltungsLink, type Ansicht } from "../ansicht";
import Link from "next/link";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { notFound } from "next/navigation";
import {
  EVENT_KIND_LABEL, eventBegonnen, eventStatusMarke, eventSchluss, eventSchlussVorbei, eventTagKurz,
  formatCents, stundenText, type TeilnehmerZeile, type VerwaltungEvent,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { TeilnehmerVerwaltung } from "@/components/TeilnehmerVerwaltung";
import { VeranstaltungsAktionen } from "@/components/VeranstaltungsAktionen";

export const dynamic = "force-dynamic";

const BERLIN = "Europe/Berlin";
const TAG_LANG = new Intl.DateTimeFormat("de-DE", { weekday: "short", day: "numeric", month: "long", timeZone: BERLIN });
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: BERLIN });

/**
 * Eine Veranstaltung in der Verwaltung (Board VwVeranstaltung): Kopf mit
 * Status, Reiter Teilnehmer/Bearbeiten, „Auf einen Blick“ mit Balken, rechts
 * die häufigen Aktionen, darunter die Teilnehmer. Die Zahlen kommen aus
 * veranstaltungen_uebersicht, die Namen aus veranstaltung_teilnehmer, wer sich
 * nachtragen lässt aus personen_uebersicht – alles nur mit vollen Rechten.
 */
export default async function VeranstaltungSeite({ params, searchParams }: {
  params: Promise<{ id: string }>;
  searchParams: Promise<Ansicht>;
}) {
  const { id } = await params;
  const filter = ansicht(await searchParams);
  const detail = veranstaltungsLink(filter, id);
  const supabase = await createServerSupabase();

  const [eventRes, teilnehmerRes, mitgliederRes] = await Promise.all([
    supabase.rpc("veranstaltungen_uebersicht").eq("id", id).maybeSingle(),
    supabase.rpc("veranstaltung_teilnehmer", { p_veranstaltung: id }),
    supabase.rpc("personen_uebersicht", { p_filter: "mitglieder", p_limit: 1000 }),
  ]);

  if (!eventRes.data) notFound();
  const e: VerwaltungEvent = eventRes.data;
  const jetzt = new Date();
  const schlussVorbei = eventSchlussVorbei(e, jetzt);
  const dienst = e.art === "arbeitseinsatz" && e.stunden != null;

  const teilnehmer: TeilnehmerZeile[] = teilnehmerRes.data ?? [];
  // Wie die Teilnehmer als "Nachname, Vorname", alphabetisch.
  const mitglieder = (mitgliederRes.data ?? [])
    .map((m) => ({ id: m.id, name: `${m.nachname}, ${m.vorname}`.replace(/^, |, $/g, "") }))
    .sort((a, b) => a.name.localeCompare(b.name, "de"));

  const marke = eventStatusMarke(e, jetzt);
  const start = new Date(e.beginn);
  const ende = e.ende ? new Date(e.ende) : null;
  const unter = [
    EVENT_KIND_LABEL[e.art],
    `${TAG_LANG.format(start).replace(".,", ",")}, ${UHR.format(start)}${ende ? `–${UHR.format(ende)}` : ""}`,
    e.ort,
  ].filter(Boolean).join(" · ");
  const anteil = e.plaetze ? Math.min(1, e.personen / e.plaetze) : 0;
  const offeneGelder = e.offen;

  return (
    <div className="verwaltung veranstaltung-detail va-detail">
      <header className="verwaltung-kopf">
        <div>
          <div className="titel-mit-zurueck">
            <ZurueckKnopf href={listeMit(e, filter, jetzt)} label="Zurück zu den Veranstaltungen" />
            <h1 className="pagetitle">{e.titel}</h1>
          </div>
          <p className="unterzeile">
            {/* Entwurf, Veröffentlicht und Abgesagt zeigen die Aktionen rechts;
                hier steht nur, wie es um die Anmeldung steht. */}
            {e.stand === "veroeffentlicht" && <span className={`statusmarke ${marke.ton}`}>{marke.text}</span>} {unter}
          </p>
        </div>
        <VeranstaltungsAktionen liste={veranstaltungsLink(filter)} id={id} titel={e.titel} status={e.stand} loeschbar={e.stand === "entwurf" && teilnehmer.length === 0} />
      </header>

      <nav className="va-reiter" aria-label="Ansicht">
        <Link href={detail} aria-current="page">Teilnehmer</Link>
        {e.stand !== "abgesagt" && <Link href={veranstaltungsLink(filter, id, true)}>Bearbeiten</Link>}
      </nav>

      <div className="va-oben">
        <section className="va-karte blick" aria-labelledby="h-blick">
          <h2 id="h-blick">Auf einen Blick</h2>
          {e.mit_anmeldung ? (
            <>
              <p className="blick-zahl tnum">
                <b>{e.personen}</b>
                <span>{e.plaetze ? `von ${e.plaetze} Plätzen` : e.personen === 1 ? "Person angemeldet" : "Personen angemeldet"}</span>
              </p>
              {e.plaetze ? <span className="blick-balken" aria-hidden="true"><i style={{ width: `${anteil * 100}%` }} /></span> : null}
              <ul className="blick-punkte">
                <li className="gelb">{e.warteliste} auf der Warteliste</li>
                {e.gebuehr_cent ? <li className="blau">{offeneGelder} {offeneGelder === 1 ? "Startgeld" : "Startgelder"} offen</li> : null}
                {dienst ? <li className="blau">{e.bestaetigt} bestätigt · {stundenText(e.stunden!)} Std. je Teilnahme</li> : null}
                <li className="grau">Anmeldeschluss {eventTagKurz(eventSchluss(e))}{schlussVorbei ? " (vorbei)" : ""}</li>
              </ul>
            </>
          ) : (
            <p className="unterzeile">Ohne Anmeldung. {e.beschreibung ?? ""}</p>
          )}
        </section>

        <div className="va-aktionen">
          {e.mit_anmeldung && e.stand !== "abgesagt" && (
            <a className="va-aktion" href="#nachtragen">
              <span className="symbol blau"><Svg d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0" /></span>
              <span><b>Mitglied anmelden</b><small>Geht vor die Warteliste</small></span>
            </a>
          )}
          {/* Offene Gebühren gehen mit dem nächsten Einzug; ?art= wählt die Art dort vor. */}
          {e.gebuehren_am && e.offen > 0 && (
            <Link className="va-aktion" href="/admin/finanzen/einzuege/neu?art=veranstaltung">
              <span className="symbol gelb"><Svg d="M12 3v18M17 7H9.5a3 3 0 0 0 0 6h5a3 3 0 0 1 0 6H6" /></span>
              <span><b>Einzug vorbereiten</b><small>{e.offen} {e.offen === 1 ? "Gebühr" : "Gebühren"} über {formatCents(e.offen_cent)} offen</small></span>
            </Link>
          )}
          {e.gebuehr_cent && e.offen === 0 && e.forderungen > 0 ? (
            <Link className="va-aktion" href="/admin/finanzen?abschnitt=forderungen">
              <span className="symbol gelb"><Svg d="M12 3v18M17 7H9.5a3 3 0 0 0 0 6h5a3 3 0 0 1 0 6H6" /></span>
              <span><b>In den Finanzen ansehen</b><small>{e.forderungen} {e.forderungen === 1 ? "Forderung" : "Forderungen"} über {formatCents(e.forderungen_cent)}</small></span>
            </Link>
          ) : null}
          {e.mit_anmeldung && (
            <a className="va-aktion" href={`/admin/veranstaltungen/${id}/export`} download>
              <span className="symbol grau"><Svg d="M12 4v11M7 10l5 5 5-5M5 20h14" /></span>
              <span><b>Liste exportieren</b><small>Als CSV, mit Notizen</small></span>
            </a>
          )}
        </div>
      </div>

      {teilnehmerRes.error && <div className="hinweis fehler">Die Teilnehmer ließen sich nicht laden.</div>}

      {(e.mit_anmeldung || teilnehmer.length > 0) && (
        <TeilnehmerVerwaltung
          veranstaltungId={id}
          zeilen={teilnehmer}
          mitglieder={mitglieder}
          begonnen={eventBegonnen(e, jetzt)}
          abgesagt={e.stand === "abgesagt"}
          mitBegleitung={e.begleitpersonen_erlaubt}
          mitGebuehr={Boolean(e.gebuehr_cent)}
          arbeitseinsatz={dienst}
          stunden={dienst ? e.stunden : null}
        />
      )}
    </div>
  );
}

function Svg({ d }: { d: string }) {
  return (
    <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" focusable="false">
      <path d={d} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
