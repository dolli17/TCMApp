import Link from "next/link";
import { EVENT_KIND_LABEL, eventReiter, eventStatusMarke, type EventKind } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { alsEvent } from "@/lib/veranstaltungen";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

type Reiter = "kommend" | "entwuerfe" | "vergangen" | "abgesagt";
const REITER: { wert: Reiter; label: string }[] = [
  { wert: "kommend", label: "Kommend" },
  { wert: "entwuerfe", label: "Entwürfe" },
  { wert: "vergangen", label: "Vergangen" },
  { wert: "abgesagt", label: "Abgesagt" },
];
const ARTEN: { wert: EventKind | ""; label: string }[] = [
  { wert: "", label: "Alle Arten" },
  { wert: "fest", label: "Feste" },
  { wert: "termin", label: "Termine" },
  { wert: "arbeitsdienst", label: "Arbeitsdienst" },
];
const ART_MARKE: Record<EventKind, string> = { fest: "gelb", termin: "blau", arbeitsdienst: "gruen" };

const BERLIN = "Europe/Berlin";
const MONAT = new Intl.DateTimeFormat("de-DE", { month: "short", timeZone: BERLIN });
const TAG = new Intl.DateTimeFormat("de-DE", { day: "2-digit", timeZone: BERLIN });
const WANN = new Intl.DateTimeFormat("de-DE", { weekday: "short", day: "2-digit", month: "2-digit", timeZone: BERLIN });
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: BERLIN });

/**
 * Veranstaltungen in der Verwaltung (Board VwVeranstaltungen): Reiter nach
 * Stand, rechts die Art, darunter eine Zeile je Veranstaltung mit Anmeldungen
 * als Balken und Status. Was zu tun ist (einziehen, Stunden), steht im Eingang.
 */
export default async function VeranstaltungenSeite({
  searchParams,
}: {
  searchParams: Promise<{ reiter?: string; art?: string }>;
}) {
  const p = await searchParams;
  const reiter: Reiter = REITER.some((r) => r.wert === p.reiter) ? (p.reiter as Reiter) : "kommend";
  const art = ARTEN.some((a) => a.wert === p.art) ? (p.art as EventKind | "") : "";

  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("event_verwaltung");
  const jetzt = new Date();
  const alle = (data ?? []).map(alsEvent);
  const reiterVon = (e: (typeof alle)[number]): Reiter =>
    e.status === "cancelled" ? "abgesagt" : eventReiter(e, jetzt);

  const sichtbar = alle.filter((e) => reiterVon(e) === reiter && (art === "" || e.kind === art));
  if (reiter === "vergangen" || reiter === "abgesagt") sichtbar.reverse();
  const anzahl = (r: Reiter) => alle.filter((e) => reiterVon(e) === r && (art === "" || e.kind === art)).length;
  const link = (r: Reiter, a: string) => {
    const q = new URLSearchParams();
    if (r !== "kommend") q.set("reiter", r);
    if (a) q.set("art", a);
    const s = q.toString();
    return `/admin/veranstaltungen${s ? `?${s}` : ""}`;
  };

  return (
    <div className="verwaltung veranstaltungen-liste">
      <header className="verwaltung-kopf">
        <div>
          <h1 className="pagetitle">Veranstaltungen</h1>
          <p className="unterzeile">Feste, Termine und Arbeitseinsätze des Vereins</p>
        </div>
        <div className="aktionen">
          <Link className="knopf haupt" href="/admin/veranstaltungen/neu">
            <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" focusable="false">
              <path d="M12 5v14M5 12h14" fill="none" stroke="currentColor" strokeWidth="2.4" strokeLinecap="round" />
            </svg>
            Neue Veranstaltung
          </Link>
        </div>
      </header>

      {error && <div className="hinweis fehler">Die Veranstaltungen ließen sich nicht laden.</div>}

      <div className="va-leiste">
        <nav className="serien-reiter" aria-label="Stand">
          {REITER.map((r) => (
            <Link key={r.wert} href={link(r.wert, art)} aria-current={reiter === r.wert ? "page" : undefined}>
              {r.label} <span>{anzahl(r.wert)}</span>
            </Link>
          ))}
        </nav>
        <nav className="va-arten" aria-label="Art">
          {ARTEN.map((a) => (
            <Link key={a.wert} href={link(reiter, a.wert)} aria-current={art === a.wert ? "page" : undefined}>{a.label}</Link>
          ))}
        </nav>
      </div>

      {sichtbar.length === 0 ? (
        <Leerzustand
          text={reiter === "entwuerfe" ? "Keine Entwürfe." : reiter === "vergangen" ? "Noch keine vergangenen Veranstaltungen." : reiter === "abgesagt" ? "Nichts abgesagt." : "Nichts geplant."}
          aktion={reiter === "kommend" ? { href: "/admin/veranstaltungen/neu", label: "Neue Veranstaltung" } : undefined}
        />
      ) : (
        <ul className="va-tabelle" aria-label="Veranstaltungen">
          {sichtbar.map((e) => {
            const d = new Date(e.starts_at);
            const marke = eventStatusMarke(e, jetzt);
            const voll = e.max_participants !== null && e.personen >= e.max_participants;
            const status = e.status === "published" && !voll && marke.text !== "Abgeschlossen" && marke.text !== "Läuft"
              ? { text: "veröffentlicht", ton: "gruen" }
              : voll && e.status === "published"
                ? { text: e.warteliste > 0 ? `voll · ${e.warteliste} warten` : "voll", ton: "gelb" }
                : marke;
            const anteil = e.max_participants ? Math.min(1, e.personen / e.max_participants) : 0;
            return (
              <li key={e.id}>
                <Link href={`/admin/veranstaltungen/${e.id}`}>
                  <span className="va-kachel" aria-hidden="true">
                    <small>{MONAT.format(d).replace(".", "").toUpperCase()}</small>
                    <b>{TAG.format(d)}</b>
                  </span>
                  <span className="va-text">
                    <b>{e.title}</b>
                    <small>{WANN.format(d).replace("., ", ", ")} · {UHR.format(d)}{e.location ? ` · ${e.location}` : ""}</small>
                  </span>
                  <span className={`art-marke ${ART_MARKE[e.kind]}`}>{EVENT_KIND_LABEL[e.kind]}</span>
                  <span className="va-anmeldung">
                    {e.registration_enabled ? (
                      <>
                        <span className="tnum"><b>{e.personen}{e.max_participants ? ` / ${e.max_participants}` : ""}</b> angemeldet</span>
                        {e.max_participants ? (
                          <span className="balken" aria-hidden="true"><i style={{ width: `${anteil * 100}%` }} /></span>
                        ) : null}
                      </>
                    ) : (
                      <span className="leise">ohne Anmeldung</span>
                    )}
                  </span>
                  <span className={`statusmarke ${status.ton}`}>{status.text}</span>
                  <svg className="pfeil" viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m9 6 6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
                </Link>
              </li>
            );
          })}
        </ul>
      )}
    </div>
  );
}
