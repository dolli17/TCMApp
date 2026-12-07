import Link from "next/link";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { notFound } from "next/navigation";
import {
  EVENT_KIND_LABEL, einzugGruppeSchluessel, eventBegonnen, eventStatusMarke, eventSchluss, eventSchlussVorbei, eventTagKurz,
  formatCents, stundenText, type EventRegistrationStatus,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { alsEvent } from "@/lib/veranstaltungen";
import { TeilnehmerVerwaltung, type TeilnehmerZeileVoll } from "@/components/TeilnehmerVerwaltung";
import { VeranstaltungsAktionen } from "@/components/VeranstaltungsAktionen";

export const dynamic = "force-dynamic";

const BERLIN = "Europe/Berlin";
const TAG_LANG = new Intl.DateTimeFormat("de-DE", { weekday: "short", day: "numeric", month: "long", timeZone: BERLIN });
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: BERLIN });

/**
 * Eine Veranstaltung in der Verwaltung (Board VwVeranstaltung): Kopf mit
 * Status, Reiter Teilnehmer/Bearbeiten, „Auf einen Blick“ mit Balken, rechts
 * die häufigen Aktionen, darunter die Teilnehmer. Die Zahlen kommen aus
 * event_verwaltung, die Namen aus event_teilnehmer – beides nur für den Vorstand.
 */
export default async function VeranstaltungSeite({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const supabase = await createServerSupabase();

  const [listeRes, teilnehmerRes, mitgliederRes] = await Promise.all([
    supabase.rpc("event_verwaltung"),
    supabase.rpc("event_teilnehmer", { p_event_id: id }),
    supabase.from("members").select("id, first_name, last_name").eq("status", "active").order("last_name").order("first_name"),
  ]);

  const zeile = (listeRes.data ?? []).find((z) => z.id === id);
  if (!zeile) notFound();
  const e = alsEvent(zeile);
  const jetzt = new Date();
  const schlussVorbei = eventSchlussVorbei(e, jetzt);
  const dienst = e.kind === "arbeitsdienst" && e.work_hours != null;

  const teilnehmer: TeilnehmerZeileVoll[] = (teilnehmerRes.data ?? []).map((t) => ({
    ...t,
    status: t.status as EventRegistrationStatus,
  }));
  const mitglieder = (mitgliederRes.data ?? []).map((m) => ({
    id: m.id,
    name: `${m.last_name ?? ""}, ${m.first_name ?? ""}`.replace(/^, |, $/g, ""),
  }));

  const marke = eventStatusMarke(e, jetzt);
  const start = new Date(e.starts_at);
  const ende = e.ends_at ? new Date(e.ends_at) : null;
  const unter = [
    EVENT_KIND_LABEL[e.kind],
    `${TAG_LANG.format(start).replace(".,", ",")}, ${UHR.format(start)}${ende ? `–${UHR.format(ende)}` : ""}`,
    e.location,
  ].filter(Boolean).join(" · ");
  const anteil = e.max_participants ? Math.min(1, e.personen / e.max_participants) : 0;
  const offeneGelder = Math.max(0, e.forderungen - teilnehmer.filter((t) => t.charge_status === "settled").length);
  const einzugHref = `/admin/finanzen/einzuege/neu?gruppe=${encodeURIComponent(einzugGruppeSchluessel({ kind: "event", period_label: null, ruecklaeufer: false, event_id: id }))}`;

  return (
    <div className="verwaltung veranstaltung-detail va-detail">
      <header className="verwaltung-kopf">
        <div>
          <div className="titel-mit-zurueck">
            <ZurueckKnopf href="/admin/veranstaltungen" label="Zurück zu den Veranstaltungen" />
            <h1 className="pagetitle">{e.title}</h1>
          </div>
          <p className="unterzeile">
            {/* Entwurf, Veröffentlicht und Abgesagt zeigen die Aktionen rechts;
                hier steht nur, wie es um die Anmeldung steht. */}
            {e.status === "published" && <span className={`statusmarke ${marke.ton}`}>{marke.text}</span>} {unter}
          </p>
        </div>
        <VeranstaltungsAktionen id={id} status={e.status} loeschbar={e.status === "draft" && teilnehmer.length === 0} />
      </header>

      <nav className="va-reiter" aria-label="Ansicht">
        <Link href={`/admin/veranstaltungen/${id}`} aria-current="page">Teilnehmer</Link>
        {e.status !== "cancelled" && <Link href={`/admin/veranstaltungen/${id}/bearbeiten`}>Bearbeiten</Link>}
      </nav>

      <div className="va-oben">
        <section className="va-karte blick" aria-labelledby="h-blick">
          <h2 id="h-blick">Auf einen Blick</h2>
          {e.registration_enabled ? (
            <>
              <p className="blick-zahl tnum">
                <b>{e.personen}</b>
                <span>{e.max_participants ? `von ${e.max_participants} Plätzen` : e.personen === 1 ? "Person angemeldet" : "Personen angemeldet"}</span>
              </p>
              {e.max_participants ? <span className="blick-balken" aria-hidden="true"><i style={{ width: `${anteil * 100}%` }} /></span> : null}
              <ul className="blick-punkte">
                <li className="gelb">{e.warteliste} auf der Warteliste</li>
                {e.fee_cents ? <li className="blau">{offeneGelder} {offeneGelder === 1 ? "Startgeld" : "Startgelder"} offen</li> : null}
                {dienst ? <li className="blau">{e.anwesend} anwesend · {stundenText(e.work_hours!)} Std. je Teilnahme</li> : null}
                <li className="grau">Anmeldeschluss {eventTagKurz(eventSchluss(e))}{schlussVorbei ? " (vorbei)" : ""}</li>
              </ul>
            </>
          ) : (
            <p className="unterzeile">Ohne Anmeldung. {zeile.description ?? ""}</p>
          )}
        </section>

        <div className="va-aktionen">
          {e.registration_enabled && e.status !== "cancelled" && (
            <a className="va-aktion" href="#nachtragen">
              <span className="symbol blau"><Svg d="M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0" /></span>
              <span><b>Mitglied anmelden</b><small>Geht vor die Warteliste</small></span>
            </a>
          )}
          {e.einziehbar > 0 && (
            <Link className="va-aktion" href={einzugHref}>
              <span className="symbol gelb"><Svg d="M12 3v18M17 7H9.5a3 3 0 0 0 0 6h5a3 3 0 0 1 0 6H6" /></span>
              <span><b>Einzug vorbereiten</b><small>{e.einziehbar} {e.einziehbar === 1 ? "Forderung" : "Forderungen"} über {formatCents(e.einziehbar_cents)}</small></span>
            </Link>
          )}
          {e.fee_cents && e.einziehbar === 0 ? (
            <Link className="va-aktion" href="/admin/finanzen?abschnitt=forderungen">
              <span className="symbol gelb"><Svg d="M12 3v18M17 7H9.5a3 3 0 0 0 0 6h5a3 3 0 0 1 0 6H6" /></span>
              <span><b>In den Finanzen ansehen</b><small>{e.forderungen} {e.forderungen === 1 ? "Forderung" : "Forderungen"} über {formatCents(e.forderungen_cents)}</small></span>
            </Link>
          ) : null}
          {e.registration_enabled && (
            <a className="va-aktion" href={`/admin/veranstaltungen/${id}/export`} download>
              <span className="symbol grau"><Svg d="M12 4v11M7 10l5 5 5-5M5 20h14" /></span>
              <span><b>Liste exportieren</b><small>Als CSV, mit Notizen</small></span>
            </a>
          )}
        </div>
      </div>

      {teilnehmerRes.error && <div className="hinweis fehler">Die Teilnehmer ließen sich nicht laden.</div>}

      {(e.registration_enabled || teilnehmer.length > 0) && (
        <TeilnehmerVerwaltung
          eventId={id}
          zeilen={teilnehmer}
          mitglieder={mitglieder}
          begonnen={eventBegonnen(e, jetzt)}
          abgesagt={e.status === "cancelled"}
          mitBegleitung={zeile.companions_allowed}
          mitGebuehr={Boolean(e.fee_cents)}
          stunden={dienst ? e.work_hours : null}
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
