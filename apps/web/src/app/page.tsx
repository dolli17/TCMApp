import Link from "next/link";
import { redirect } from "next/navigation";
import {
  bookingKicker, dayTag, eventDemnaechst, freeCourtsNow, minutesOf, minutesToTime,
  partnerFilterAusZeile, partnerFilterText, timeToMinutes, upcomingBookings,
} from "@tcm/core";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { alsMitgliedEvent } from "@/lib/veranstaltungen";
import { Leerzustand } from "@/components/Leerzustand";
import { IconKachel, ZeilenPfeil } from "@/components/Gruppe";

export const dynamic = "force-dynamic";

const BERLIN = "Europe/Berlin";
const HEUTE_LANG = new Intl.DateTimeFormat("de-DE", {
  weekday: "long", day: "numeric", month: "long", timeZone: BERLIN,
});

function heuteInBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: BERLIN }).format(new Date());
}

const uhr = (iso: string) => minutesToTime(minutesOf(iso));

/**
 * Home - die Startseite im iOS-Stil (docs/design/ios-stil.md, Abschnitt 4;
 * TCM-40), Vorlage HomeBildschirm.swift
 *
 * Bewusst ausgeduennt: der naechste eigene Termin, zwei Aktionen, freie
 * Plaetze, offene Spiele und ein Streifen zur naechsten Veranstaltung. Der
 * laufende Monat steht im Konto, Neuigkeiten hinter der Glocke.
 *
 * Nur Lesen. Jede Quelle wird fuer sich geladen; schlaegt eine fehl, zeigt
 * nur ihr Abschnitt den Fehler.
 */
export default async function Start() {
  const angemeldet = await getCurrentMember();

  if (!angemeldet) redirect("/login");
  // Kiosk-Geraete haben keinen Mitgliedsdatensatz und landen direkt an der Theke.
  if (!angemeldet.member) redirect("/kiosk");

  const heute = heuteInBerlin();
  const supabase = await createServerSupabase();
  const [meineRes, plaetzeRes, planRes, einstellungRes, artenRes, offenRes, eventsRes] =
    await Promise.all([
      supabase.rpc("my_bookings", {}),
      supabase.from("courts").select("id, name, short_name").eq("active", true).order("position"),
      supabase.rpc("day_schedule", { p_date: heute }),
      supabase.rpc("booking_settings"),
      supabase
        .from("booking_types")
        .select("duration_minutes")
        .eq("active", true)
        .eq("applies_to", "booking")
        .order("sort_order")
        .limit(1),
      supabase.rpc("open_matches", {}),
      supabase.rpc("events_fuer_mitglied"),
    ]);

  const jetzt = new Date();
  const termine = upcomingBookings(meineRes.data ?? [], jetzt);
  const [erster, ...weitere] = termine;

  // Jetzt frei: dieselbe Regel wie im Belegungsplan (@tcm/core)
  const einstellungen = einstellungRes.data?.[0];
  const freiFehler = plaetzeRes.error ?? planRes.error ?? einstellungRes.error ?? artenRes.error;
  const auf = timeToMinutes(String(einstellungen?.opening_time ?? "08:00"));
  const zu = timeToMinutes(String(einstellungen?.closing_time ?? "21:00"));
  const belegung = planRes.data ?? [];
  const plaetze = plaetzeRes.data ?? [];
  const frei = freiFehler
    ? []
    : freeCourtsNow({
        day: heute,
        courtIds: plaetze.map((p) => p.id),
        openingMinutes: auf,
        closingMinutes: zu,
        slotMinutes: einstellungen?.slot_minutes ?? 30,
        durationMinutes: artenRes.data?.[0]?.duration_minutes ?? 60,
        occupied: belegung,
        leadDays: einstellungen?.lead_days,
        now: jetzt,
      });

  const offen = (offenRes.data ?? []).slice(0, 3);
  const eigene = new Set((meineRes.data ?? []).filter((b) => b.bin_bucher).map((b) => b.booking_id));
  const demnaechst = eventDemnaechst((eventsRes.data ?? []).map(alsMitgliedEvent), jetzt, 1);

  const [kickerTag, kickerWann] = erster ? bookingKicker(erster.starts_at, erster.ends_at, jetzt).split(" · ") : [];
  const naechstesEvent = demnaechst[0];
  const freiSichtbar = frei.slice(0, 3);

  return (
    <div className="home">
      <header className="home-kopf">
        <h1 className="pagetitle">Hallo, {angemeldet.member.first_name}</h1>
        <p className="unterzeile">{HEUTE_LANG.format(jetzt)} · TC Muckensturm</p>
      </header>

      {/* Am Schreibtisch zwei Spalten: links das Eigene, rechts der Verein. */}
      <div className="home-spalten">
        <div className="home-spalte">
          {/* --- Als Naechstes ------------------------------------------- */}
          <section className="gruppen-abschnitt" aria-labelledby="h-naechstes">
            <div className="gruppen-kopf-zeile">
              <h2 id="h-naechstes" className="gruppen-kopf">
                {kickerTag ?? "Heute"}
                <span className="sr-only"> – Als Nächstes</span>
              </h2>
              {erster && <Link href="/plan/spiele" className="kopf-verweis">Meine Spiele</Link>}
            </div>
            {meineRes.error ? (
              <FehlerZeile text="Deine Termine konnten nicht geladen werden." />
            ) : !erster ? (
              <div className="gruppe">
                <div className="gruppen-zeile heute-zeile ohne">
                  <span className="titel">
                    <b>Noch nichts geplant</b>
                    <small>Such dir einen Platz – heute ist noch einiges frei.</small>
                  </span>
                </div>
              </div>
            ) : (
              <div className="gruppe">
                <Link href="/plan/spiele" className="gruppen-zeile heute-zeile">
                  <span className="titel">
                    <span className="zeit tnum">
                      {uhr(erster.starts_at)} <small>Uhr</small>
                    </span>
                    <small className="ort">{erster.court_name} · {mitText(erster)}</small>
                  </span>
                  {/* Gelb heisst "deins": der eigene Termin. */}
                  {kickerWann && <span className="dein-marker">{kickerWann}</span>}
                  <ZeilenPfeil />
                </Link>
              </div>
            )}
            {weitere.length > 0 && (
              <p className="gruppen-fuss">
                und {weitere.length} {weitere.length === 1 ? "weiterer Termin" : "weitere Termine"}
              </p>
            )}
          </section>

          {/* --- Die zwei Aktionen ---------------------------------------- */}
          <nav className="home-aktionen" aria-label="Schnellaktionen">
            {/* Das Blatt geht zur nächsten freien Zeit auf, wie in der App (U68) */}
            <Link href="/plan?buchen=jetzt" className="knopf haupt">
              <Pfad d="M12 5v14M5 12h14" />
              Platz buchen
            </Link>
            <Link href="/verein/getraenke" className="knopf zweit" aria-label="Getränk eintragen">
              <Pfad d="M6 3h12l-1.5 5.5a5 5 0 0 1-9 0zM12 14v7M8 21h8" />
              Getränk
            </Link>
          </nav>

          {/* --- Jetzt frei: hoechstens drei Zeilen ------------------------- */}
          <section className="gruppen-abschnitt" aria-labelledby="h-frei">
            <div className="gruppen-kopf-zeile">
              <h2 id="h-frei" className="gruppen-kopf">
                Jetzt frei
                {frei.length > 0 && (
                  <span className="kopf-zusatz"> · {frei.length} {frei.length === 1 ? "Platz" : "Plätze"}</span>
                )}
              </h2>
              {frei.length > 3 && <Link href="/plan" className="kopf-verweis">Alle {frei.length} anzeigen</Link>}
            </div>
            {freiFehler ? (
              <FehlerZeile text="Die freien Plätze konnten nicht geladen werden." />
            ) : frei.length === 0 ? (
              <Leerzustand text="Gerade ist kein Platz frei." aktion={{ href: "/plan", label: "Belegung" }} />
            ) : (
              <nav className="gruppe frei-reihe" aria-label="Freie Plätze">
                {freiSichtbar.map((f) => (
                  <Link key={f.courtId} href={`/plan?buchen=jetzt&platz=${f.courtId}`} className="gruppen-zeile">
                    <i aria-hidden="true" />
                    <b className="titel">{plaetze.find((p) => p.id === f.courtId)?.name}</b>
                    <span className="wert tnum">frei bis {minutesToTime(f.untilMinute)}</span>
                    <ZeilenPfeil />
                  </Link>
                ))}
              </nav>
            )}
          </section>
        </div>

        <div className="home-spalte">
          {/* --- Offene Spiele ------------------------------------------- */}
          <section className="gruppen-abschnitt" aria-labelledby="h-offen">
            <div className="gruppen-kopf-zeile">
              <h2 id="h-offen" className="gruppen-kopf">Offene Spiele</h2>
              {offen.length > 0 && <Link href="/plan/spiele" className="kopf-verweis">Alle anzeigen</Link>}
            </div>
            {offenRes.error ? (
              <FehlerZeile text="Die offenen Spiele konnten nicht geladen werden." />
            ) : offen.length === 0 ? (
              <Leerzustand text="Gerade sucht niemand Mitspieler." />
            ) : (
              <ul className="gruppe offen-liste">
                {offen.map((o) => {
                  const zusatz = partnerFilterText(partnerFilterAusZeile(o));
                  const wer = eigene.has(o.booking_id) ? "dein Spiel" : (o.owner_name?.trim() || "Jemand");
                  return (
                    <li key={o.booking_id} className="gruppen-zeile offen-zeile">
                      <span className="titel">
                        <b className="tnum">{tagLesbar(dayTag(o.starts_at, jetzt))}, {uhr(o.starts_at)}</b>
                        <small>{[o.type_name, o.court_name, wer].filter(Boolean).join(" · ")}</small>
                        {zusatz && <small className="offen-filter">{zusatz}</small>}
                      </span>
                      {o.bin_dabei ? (
                        <span className="dein-marker">Du bist dabei</span>
                      ) : (
                        <Link href="/plan/spiele" className="knopf zweit klein">Mitspielen</Link>
                      )}
                    </li>
                  );
                })}
              </ul>
            )}
          </section>

          {/* --- Demnaechst im Verein: die naechste, der Rest unter Verein --- */}
          {eventsRes.error ? (
            <section className="gruppen-abschnitt" aria-labelledby="h-verein">
              <h2 id="h-verein" className="gruppen-kopf">Demnächst im Verein</h2>
              <FehlerZeile text="Die Veranstaltungen konnten nicht geladen werden." />
            </section>
          ) : naechstesEvent ? (
            <section className="gruppen-abschnitt" aria-labelledby="h-verein">
              <h2 id="h-verein" className="gruppen-kopf">Demnächst im Verein</h2>
              <div className="gruppe">
                <Link href={`/verein/veranstaltungen/${naechstesEvent.id}`} className="gruppen-zeile event-streifen">
                  <IconKachel>
                    <Pfad d="M8 2v4M16 2v4M3 9h18M5 5h14a2 2 0 0 1 2 2v12a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z" />
                  </IconKachel>
                  <span className="titel">
                    {naechstesEvent.title}
                    <small>{HEUTE_LANG.format(new Date(naechstesEvent.starts_at))}</small>
                  </span>
                  <ZeilenPfeil />
                </Link>
              </div>
            </section>
          ) : null}
        </div>
      </div>
    </div>
  );
}

/** Fehler im Abschnitt: eine Zeile mit Warnsymbol in red-ink (ios-stil.md, Abschnitt 2). */
function FehlerZeile({ text }: { text: string }) {
  return (
    <div className="gruppe">
      <div className="gruppen-zeile fehler-zeile" role="alert">
        <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
          <path d="M12 3 2 21h20zM12 10v5M12 18v.01" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
        <span className="titel">{text}</span>
      </div>
    </div>
  );
}

/** "HEUTE" -> "Heute", "MI" -> "Mi" */
function tagLesbar(tag: string): string {
  return tag.charAt(0) + tag.slice(1).toLowerCase();
}

function mitText(t: { players: string[]; owner_name: string; bin_bucher: boolean }): string {
  const mit = t.players.filter((p) => p && p !== t.owner_name);
  if (mit.length > 0) return `mit ${mit.join(", ")}`;
  return t.bin_bucher ? "Du hast gebucht" : `von ${t.owner_name}`;
}

function Pfad({ d }: { d: string }) {
  return (
    <svg viewBox="0 0 24 24" stroke="currentColor" aria-hidden="true" focusable="false">
      <path d={d} strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
