import Link from "next/link";
import { redirect } from "next/navigation";
import {
  bookingKicker, buchungsregelnLesen, dayLabel, eventDemnaechst, eventFuerText, eventKartenZeit, eventMeineMarke, formatCents,
  freeCourtsNow, handelbarePersonen, handelnKopf, isoPlusTage, minutesOf, minutesToTime, partnerFilterAusZeile,
  partnerFilterText, terminNamen, termineImKreis, timeToMinutes, type MitgliedEvent, type TerminPerson,
} from "@tcm/core";
import { handelnAbgelehntBehandeln } from "@/lib/person";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { naechsteLuecke } from "@/lib/freiePlaetze";
import { TerminLink } from "@/components/TerminLink";
import { Leerzustand } from "@/components/Leerzustand";
import { ZeilenPfeil } from "@/components/Gruppe";

export const dynamic = "force-dynamic";

const BERLIN = "Europe/Berlin";
const HEUTE_LANG = new Intl.DateTimeFormat("de-DE", {
  weekday: "long", day: "numeric", month: "long", timeZone: BERLIN,
});
const MONAT_KURZ = new Intl.DateTimeFormat("de-DE", { month: "short", timeZone: BERLIN });
const TAG_ZWEI = new Intl.DateTimeFormat("de-DE", { day: "2-digit", timeZone: BERLIN });
const MONAT_LANG = new Intl.DateTimeFormat("de-DE", { month: "long", timeZone: BERLIN });

function heuteInBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: BERLIN }).format(new Date());
}

const uhr = (iso: string) => minutesToTime(minutesOf(iso));

/**
 * Home im neuen Webdesign (Entwurf „TCM Web – neues Design“, Board Start),
 * am Telefon wie HomeBildschirm.swift
 *
 * Links das Eigene: der naechste Termin als Karte, zwei Kacheln, freie Plaetze
 * als Kapseln. Rechts der Verein: offene Spiele und die naechsten zwei
 * Veranstaltungen. Der laufende Monat steht im Konto, Neuigkeiten hinter der
 * Glocke.
 *
 * Nur Lesen. Jede Quelle wird fuer sich geladen; schlaegt eine fehl, zeigt
 * nur ihr Abschnitt den Fehler.
 *
 * Die Termine (Platzbuchungen und Veranstaltungen) sind die des ganzen
 * Kreises: der angemeldeten Person und aller, die sie vertritt, mit dem Namen
 * am Termin (Teil 21, W13). Je Person ein Aufruf mit ihrem Kopf, ohne neue
 * RPC; wer nur zahlt, gehört nicht dazu. Ein Klick auf den Termin eines
 * Kindes öffnet ihn für das Kind (TerminLink).
 *
 * Alles andere laeuft fuer die angemeldete Person. Wer kein
 * Mitglied ist, sieht dort den Weg zum Antrag: auch veranstaltungen_fuer_mich
 * verlangt eine Mitgliedschaft.
 */
export default async function Start() {
  const angemeldet = await ichHolen();

  if (!angemeldet) redirect("/login");
  // Thekengeraete haben keine Person und landen direkt an der Theke.
  if (angemeldet.ich.theke || !angemeldet.ich.person) redirect("/kiosk");

  const mitglied = angemeldet.ich.mitglied === true;
  // Begruesst wird, wer angemeldet ist.
  const vorname = angemeldet.ich.person.vorname;

  const heute = heuteInBerlin();
  const supabase = await createServerSupabase();

  // Der Kreis: die angemeldete Person und die Vertretenen, soweit Mitglied
  // (meine_buchungen und veranstaltungen_fuer_mich verlangen das).
  const { ich: ichAntwort } = angemeldet;
  const kreis: TerminPerson[] = handelbarePersonen(ichAntwort)
    .filter((p) => p.mitglied)
    .map((p) => ({ id: p.id, vorname: p.vorname, selbst: p.id === ichAntwort.person?.id }));
  const kreisRes = await Promise.all(kreis.map(async (p) => {
    const db = await createServerSupabase(handelnKopf(ichAntwort, p.id));
    const [buchungen, events] = await Promise.all([db.rpc("meine_buchungen", {}), db.rpc("veranstaltungen_fuer_mich")]);
    return { person: p, buchungen, events };
  }));
  // Buchen, offene Spiele und Getraenke nur fuer Mitglieder: die RPCs lehnen
  // alle anderen ab, und ein Fehler waere hier die falsche Antwort.
  const nurMitglied = <T,>(abfrage: () => PromiseLike<T>): Promise<T | null> =>
    mitglied ? Promise.resolve(abfrage()) : Promise.resolve(null);
  const [plaetzeRes, planRes, regelnRes, artenRes, offenRes, eventsRes, getraenkeRes] =
    await Promise.all([
      nurMitglied(() => supabase.rpc("plaetze_aktiv")),
      nurMitglied(() => supabase.rpc("tagesplan", { p_tag: heute })),
      supabase.rpc("buchungsregeln"),
      nurMitglied(() => supabase.rpc("belegungsarten_aktiv", { p_sorte: "buchung" })),
      nurMitglied(() => supabase.rpc("offene_spiele", {})),
      // Sonst kommen die Veranstaltungen schon mit dem Kreis.
      kreis.some((p) => p.selbst) ? Promise.resolve(null) : nurMitglied(() => supabase.rpc("veranstaltungen_fuer_mich")),
      // Ohne Monat zaehlt der laufende (Berlin).
      nurMitglied(() => supabase.rpc("meine_getraenke_summe", {})),
    ]);
  for (const r of [planRes, offenRes, eventsRes, getraenkeRes]) await handelnAbgelehntBehandeln(r?.error);

  const jetzt = new Date();
  const termineFehler = kreisRes.find((r) => r.buchungen.error)?.buchungen.error ?? null;
  const termine = termineImKreis(
    kreisRes.map((r) => ({ person: r.person, termine: r.buchungen.data ?? [] })),
    (b) => b.belegung_id,
    jetzt,
  );
  const [erster, ...weitere] = termine;
  // Ein Termin eines Kindes öffnet sich für das Kind (TerminLink).
  const wechsel = (p: TerminPerson) => (p.id === ichAntwort.person?.id ? null : p.id);

  // Jetzt frei: dieselbe Regel wie im Belegungsplan (@tcm/core)
  const einstellungen = buchungsregelnLesen(regelnRes.data);
  const freiFehler = plaetzeRes?.error ?? planRes?.error ?? regelnRes.error ?? artenRes?.error;
  const auf = timeToMinutes(einstellungen?.openingTime || "08:00");
  const zu = timeToMinutes(einstellungen?.closingTime || "21:00");
  const belegung = planRes?.data ?? [];
  const plaetze = plaetzeRes?.data ?? [];
  const plan = {
    day: heute,
    courtIds: plaetze.map((p) => p.id),
    openingMinutes: auf,
    closingMinutes: zu,
    slotMinutes: einstellungen?.slotMinutes || 30,
    durationMinutes: artenRes?.data?.[0]?.dauer_minuten ?? 60,
    occupied: belegung,
    leadDays: einstellungen?.leadDays,
    now: jetzt,
  };
  const frei = freiFehler ? [] : freeCourtsNow(plan);
  const spaeter = !freiFehler && !frei.length ? naechsteLuecke(plan) : undefined;
  const ab = frei[0]?.fromMinute ?? spaeter?.from;
  const belegungLink = !freiFehler && !frei.length && !spaeter && einstellungen?.leadDays
    ? { href: `/plan?tag=${isoPlusTage(heute, 1)}`, label: "Morgen ansehen" }
    : { href: "/plan", label: "Zur Belegung" };
  const buchenLink = frei.length || spaeter ? "/plan?buchen=jetzt" : belegungLink.href;

  const offen = (offenRes?.data ?? []).slice(0, 3);
  // Veranstaltungen: die nächsten zwei des Vereins, dazu jede, zu der jemand
  // aus dem Kreis angemeldet ist, mit dem Namen (W13).
  const eigeneEvents = kreisRes.find((r) => r.person.selbst);
  const vereinsEvents: MitgliedEvent[] = (eigeneEvents ? eigeneEvents.events.data : eventsRes?.data) ?? [];
  const eventsFehler = (eigeneEvents ? eigeneEvents.events.error : eventsRes?.error)
    ?? kreisRes.find((r) => r.events.error)?.events.error ?? null;
  const demnaechst = eventsImKreis(
    eventDemnaechst(vereinsEvents, jetzt, 2),
    kreisRes.filter((r) => !r.person.selbst).map((r) => ({ person: r.person, events: r.events.data ?? [] })),
    jetzt,
  );
  const getraenkeCent = !getraenkeRes || getraenkeRes.error
    ? null
    : (getraenkeRes.data ?? []).reduce((s, z) => s + z.summe_cent, 0);

  const [kickerTag, ...kickerRest] = erster ? bookingKicker(erster.beginn, erster.ende, jetzt).split(" · ") : [];
  const kickerWann = kickerRest.join(" · ") || undefined;
  const freiSichtbar = frei.slice(0, FREI_KAPSELN);
  const terminInitialen = (p: TerminPerson) => {
    const ganz = ichAntwort.personen.find((x) => x.id === p.id);
    return initialen(`${ganz?.vorname ?? p.vorname} ${ganz?.nachname ?? ""}`);
  };

  return (
    <div className="home neu">
      <header className="home-kopf">
        <p className="kicker-datum">{HEUTE_LANG.format(jetzt)}</p>
        <h1 className="pagetitle">Hallo, {vorname}</h1>
      </header>

      {/* Am Schreibtisch zwei Spalten: links das Eigene, rechts der Verein. */}
      <div className="home-spalten">
        <div className="home-spalte">
          {kreis.length === 0 ? (
            <section className="home-abschnitt" aria-labelledby="h-naechstes">
              <div className="abschnitt-kopf"><h2 id="h-naechstes">Plätze</h2></div>
              <Leerzustand
                text="Plätze buchen und Getränke eintragen können nur Mitglieder."
                aktion={{ href: "/antrag", label: "Mitglied werden" }}
              />
            </section>
          ) : (
          <>
          {/* --- Als Naechstes: Termine des ganzen Kreises (W13) ----------- */}
          <section className="home-abschnitt" aria-labelledby="h-naechstes">
            <div className="abschnitt-kopf">
              <h2 id="h-naechstes">
                {kickerTag ?? "Heute"}
                <span className="sr-only"> – Als Nächstes</span>
              </h2>
              <Link href="/plan/spiele" className="kopf-verweis">Meine Spiele</Link>
            </div>
            {termineFehler ? (
              <FehlerZeile text="Deine Termine konnten nicht geladen werden." />
            ) : !erster ? (
              <div className="termin-leer">
                <p className="titel">Noch nichts geplant</p>
              </div>
            ) : (
              <>
                <TerminKarte
                  t={erster} jetzt={jetzt} kickerWann={kickerWann} ich={terminInitialen(erster.person)}
                  fuer={terminNamen(erster)} wechselZu={wechsel(erster.person)}
                  gebucht={erster.person.selbst ? "Du hast gebucht" : `${erster.person.vorname} hat gebucht`}
                />
                {weitere.length > 0 && (
                  <Link href="/plan/spiele" className="weitere-termine">
                    und {weitere.length} {weitere.length === 1 ? "weiterer Termin" : "weitere Termine"} ›
                  </Link>
                )}
              </>
            )}
          </section>

          {!mitglied ? (
            // Ein Elternteil ohne Mitgliedschaft sieht die Termine seiner
            // Kinder; buchen kann es für sie über „Buchen für“.
            <Leerzustand
              text="Plätze buchen und Getränke eintragen können nur Mitglieder."
              aktion={{ href: "/antrag", label: "Mitglied werden" }}
            />
          ) : (
          <>
          {/* --- Die zwei Kacheln ----------------------------------------- */}
          <nav className="home-aktionen" aria-label="Schnellaktionen">
            {/* Das Blatt geht zur nächsten freien Zeit auf, wie in der App (U68) */}
            <Link href={buchenLink} className="aktion-kachel">
              <span className="aktion-symbol"><Pfad d="M12 5v14M5 12h14" /></span>
              <span className="aktion-text">
                <b>Platz buchen</b>
                <small>{ab === undefined ? belegungLink.label : `Heute ab ${minutesToTime(ab)} Uhr`}</small>
              </span>
            </Link>
            <Link href="/verein/getraenke" className="aktion-kachel">
              <span className="aktion-symbol"><Pfad d="M6 3h12l-1.5 5.5a5 5 0 0 1-9 0zM12 14v7M8 21h8" /></span>
              <span className="aktion-text">
                <b>Getränk eintragen</b>
                <small>
                  {getraenkeCent == null
                    ? "Auf deinen Deckel"
                    : `${MONAT_LANG.format(jetzt)} bisher ${formatCents(getraenkeCent)}`}
                </small>
              </span>
            </Link>
          </nav>

          {/* --- Jetzt frei: Kapseln --------------------------------------- */}
          <section className="home-abschnitt" aria-labelledby="h-frei">
            <div className="abschnitt-kopf">
              <h2 id="h-frei">
                Jetzt frei
                {frei.length > 0 && (
                  <span className="kopf-zusatz"> · {frei.length} {frei.length === 1 ? "Platz" : "Plätze"}</span>
                )}
              </h2>
              {frei.length > FREI_KAPSELN && <Link href="/plan" className="kopf-verweis">Alle {frei.length} anzeigen</Link>}
            </div>
            {freiFehler ? (
              <FehlerZeile text="Die freien Plätze konnten nicht geladen werden." />
            ) : spaeter ? (
              <Leerzustand
                text={`Nächste freie Zeit heute auf ${plaetze.find((p) => p.id === spaeter.courtId)?.name} von ${minutesToTime(spaeter.from)} bis ${minutesToTime(spaeter.until)} Uhr.`}
                aktion={{ href: `${buchenLink}&platz=${spaeter.courtId}`, label: `Um ${minutesToTime(spaeter.from)} buchen` }}
              />
            ) : frei.length === 0 ? (
              <Leerzustand text="Heute ist kein Platz mehr frei." aktion={belegungLink} />
            ) : (
              <nav className="frei-reihe" aria-label="Freie Plätze">
                {freiSichtbar.map((f) => (
                  <Link key={f.courtId} href={`/plan?buchen=jetzt&platz=${f.courtId}`} className="frei-kapsel">
                    <i aria-hidden="true" />
                    <b>{plaetze.find((p) => p.id === f.courtId)?.name}</b>
                    <span className="tnum">bis {minutesToTime(f.untilMinute)}</span>
                  </Link>
                ))}
              </nav>
            )}
          </section>
          </>
          )}
          </>
          )}
        </div>

        <div className="home-spalte">
          {/* --- Offene Spiele ------------------------------------------- */}
          {mitglied && (
          <section className="home-abschnitt" aria-labelledby="h-offen">
            <div className="abschnitt-kopf">
              <h2 id="h-offen">Offene Spiele</h2>
              {offen.length > 0 && <Link href="/plan/spiele" className="kopf-verweis">Alle anzeigen</Link>}
            </div>
            {offenRes?.error ? (
              <FehlerZeile text="Die offenen Spiele konnten nicht geladen werden." />
            ) : offen.length === 0 ? (
              <Leerzustand text="Gerade sucht niemand Mitspieler." />
            ) : (
              <ul className="offen-liste">
                {offen.map((o) => {
                  const zusatz = partnerFilterText(partnerFilterAusZeile(o));
                  const wer = o.ist_eigene ? null : (o.bucher_name?.trim() || "Jemand");
                  const art = o.art_name || "Spiel";
                  return (
                    <li key={o.belegung_id} className="offen-zeile">
                      <span className="titel">
                        <time className="offen-zeit tnum" dateTime={o.beginn}>
                          {dayLabel(o.beginn, jetzt)} · <span>{uhr(o.beginn)}–{uhr(o.ende)}</span>
                        </time>
                        <b>{o.frei > 0 ? `${art} · ${o.frei} gesucht` : art}</b>
                        <small>{[o.platz_name, wer].filter(Boolean).join(" · ")}</small>
                        {zusatz && <small className="offen-filter">{zusatz}</small>}
                      </span>
                      {o.ist_eigene || o.bin_dabei ? (
                        <span className="dein-marker">{o.ist_eigene ? "Dein Spiel" : "Du bist dabei"}</span>
                      ) : (
                        <Link href="/plan/spiele" className="knopf zweit klein">Mitspielen</Link>
                      )}
                    </li>
                  );
                })}
              </ul>
            )}
          </section>
          )}

          {/* --- Demnaechst im Verein: die naechsten zwei, der Rest unter Verein --- */}
          {eventsFehler ? (
            <section className="home-abschnitt" aria-labelledby="h-verein">
              <div className="abschnitt-kopf"><h2 id="h-verein">Demnächst im Verein</h2></div>
              <FehlerZeile text="Die Veranstaltungen konnten nicht geladen werden." />
            </section>
          ) : demnaechst.length > 0 ? (
            <section className="home-abschnitt" aria-labelledby="h-verein">
              <div className="abschnitt-kopf">
                <h2 id="h-verein">Demnächst im Verein</h2>
                <Link href="/verein/veranstaltungen" className="kopf-verweis">Alle</Link>
              </div>
              <div className="event-liste">
                {demnaechst.map(({ e, fuer }) => (
                  <TerminLink
                    key={e.id} href={`/verein/veranstaltungen/${e.id}`} className="event-kachel"
                    fuer={fuer[0] ? wechsel(fuer[0].person) : null}
                  >
                    <DatumsKachel iso={e.beginn} />
                    <span className="titel">
                      <b>{e.titel}</b>
                      <small>{eventKartenZeit(e)}</small>
                    </span>
                    {(() => {
                      // Eigene Anmeldung: die Marke wie in iOS (Warteliste ist nicht
                      // „Angemeldet“). Für Vertretene je Person der Name, bei
                      // Warteliste mit Zusatz: „Kai (Warteliste), Lina“ (eventFuerText,
                      // Teil 23, Z-d). Grün, sobald jemand angemeldet ist.
                      if (fuer.length > 0) {
                        const ton = fuer.some((f) => f.stand !== "wartend") ? "gruen" : "gelb";
                        return <span className={`dabei-marke ${ton}`}>{eventFuerText(fuer.map((f) => ({ vorname: f.person.vorname, stand: f.stand })))}</span>;
                      }
                      const marke = eventMeineMarke(e, jetzt);
                      return marke && <span className={`dabei-marke ${marke.ton}`}>{marke.text}</span>;
                    })()}
                    <ZeilenPfeil />
                  </TerminLink>
                ))}
              </div>
            </section>
          ) : null}
        </div>
      </div>
    </div>
  );
}

/** So viele freie Plätze stehen als Kapseln da, der Rest hinter „Alle N anzeigen“. */
const FREI_KAPSELN = 6;

/** Eine Zeile aus meine_buchungen, so weit die Karte sie braucht. */
type Termin = {
  beginn: string; ende: string; platz_name: string | null; spieler: string[];
  bucher_name: string | null; bin_bucher: boolean; art_name: string | null; titel: string | null;
};

/**
 * Die Veranstaltungen der Startseite: die des Vereins und dazu jede, zu der ein
 * Vertretener angemeldet ist (auch auf der Warteliste), mit Name und Marke.
 */
function eventsImKreis(
  verein: MitgliedEvent[],
  andere: { person: TerminPerson; events: MitgliedEvent[] }[],
  jetzt: Date,
): { e: MitgliedEvent; fuer: { person: TerminPerson; stand: string | null }[] }[] {
  const liste = verein.map((e) => ({ e, fuer: [] as { person: TerminPerson; stand: string | null }[] }));
  for (const { person, events } of andere) {
    for (const e of eventDemnaechst(events, jetzt, events.length)) {
      // Nur, wo die Person angemeldet ist oder wartet (eventMeineMarke).
      if (!eventMeineMarke(e, jetzt)) continue;
      const eintrag = { person, stand: e.mein_stand ?? null };
      const da = liste.find((x) => x.e.id === e.id);
      if (da) da.fuer.push(eintrag);
      else liste.push({ e, fuer: [eintrag] });
    }
  }
  return liste.sort((a, b) => a.e.beginn.localeCompare(b.e.beginn));
}

/** Der nächste Termin als hellblaue Karte (Board Start, HomeBildschirm.swift); für ein Kind mit seinem Namen. */
function TerminKarte({ t, jetzt, kickerWann, ich, fuer, wechselZu, gebucht }: {
  t: Termin; jetzt: Date; kickerWann?: string; ich: string;
  /** Name(n) der Vertretenen, denen der Termin gehört; null bei einem eigenen */
  fuer: string | null;
  wechselZu: string | null;
  /** „Du hast gebucht“ oder „Kai hat gebucht“: die Person, aus deren Liste der Termin kommt (bin_bucher gilt für sie). */
  gebucht: string;
}) {
  const mit = mitNamen(t);
  const beginn = new Date(t.beginn).getTime();
  const ende = new Date(t.ende).getTime();
  const laeuft = beginn <= jetzt.getTime() && jetzt.getTime() < ende;
  const anteil = laeuft ? (jetzt.getTime() - beginn) / (ende - beginn) : 0;
  const art = [t.platz_name, t.art_name || t.titel].map((s) => s?.trim()).filter(Boolean).join(" · ");
  return (
    <TerminLink href="/plan/spiele" className="termin-karte" fuer={wechselZu}>
      <span className="termin-oben">
        <DatumsKachel iso={t.beginn} gross />
        <span className="termin-text">
          {fuer && <span className="termin-fuer">{fuer}</span>}
          {kickerWann && <span className={laeuft ? "termin-wann laeuft" : "termin-wann"}>{kickerWann}</span>}
          <span className="termin-zeit tnum">{uhr(t.beginn)} – {uhr(t.ende)}</span>
          <span className="termin-art">{art}</span>
        </span>
        <ZeilenPfeil />
      </span>
      {laeuft && (
        <span className="termin-fortschritt" aria-hidden="true">
          <span style={{ width: `${Math.round(anteil * 100)}%` }} />
        </span>
      )}
      <span className="termin-unten">
        {mit.length > 0 && (
          <span className="avatare" aria-hidden="true">
            <span className="avatar-klein dein">{ich}</span>
            {mit.slice(0, 3).map((n) => <span key={n} className="avatar-klein">{initialen(n)}</span>)}
          </span>
        )}
        <span className="termin-mit">{mitText(t, gebucht)}</span>
        {t.bin_bucher && mit.length > 0 && <span className="dein-marker">{gebucht}</span>}
      </span>
    </TerminLink>
  );
}

/** Monat klein über dem Tag: „DEZ“ und „05“, in Berliner Zeit. */
function DatumsKachel({ iso, gross }: { iso: string; gross?: boolean }) {
  const d = new Date(iso);
  return (
    <span className={gross ? "datums-kachel gross" : "datums-kachel"} aria-hidden="true">
      <small>{MONAT_KURZ.format(d).replace(".", "").toUpperCase()}</small>
      <b className="tnum">{TAG_ZWEI.format(d)}</b>
    </span>
  );
}

/** Fehler im Abschnitt: eine Zeile mit Warnsymbol in red-ink (ios-stil.md, Abschnitt 2). */
function FehlerZeile({ text }: { text: string }) {
  return (
    <div className="fehler-zeile" role="alert">
      <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
        <path d="M12 3 2 21h20zM12 10v5M12 18v.01" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
      <span className="titel">{text}</span>
    </div>
  );
}

/** Die Mitspieler ohne den, der gebucht hat (meine_buchungen nennt ihn nicht in spieler). */
function mitNamen(t: { spieler: string[]; bucher_name: string | null }): string[] {
  return t.spieler.filter((p) => p && p !== t.bucher_name);
}

function mitText(t: { spieler: string[]; bucher_name: string | null; bin_bucher: boolean }, gebucht: string): string {
  const mit = mitNamen(t);
  if (mit.length > 0) return `mit ${mit.join(", ")}`;
  if (t.bin_bucher) return gebucht;
  return `von ${t.bucher_name ?? "jemandem"}`;
}

/** "Jonas Weber" -> "JW", "Cher" -> "C" */
function initialen(name: string): string {
  const teile = name.split(" ").filter(Boolean);
  const erste = teile[0]?.charAt(0) ?? "";
  const letzte = teile.length > 1 ? teile[teile.length - 1]!.charAt(0) : "";
  return (erste + letzte).toUpperCase();
}

function Pfad({ d }: { d: string }) {
  return (
    <svg viewBox="0 0 24 24" stroke="currentColor" aria-hidden="true" focusable="false">
      <path d={d} strokeWidth="1.8" fill="none" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
