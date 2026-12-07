import Link from "next/link";
import {
  adminTodos, berlinDay, blockingLabel, einzugGruppeTitel, eventTodos, formatCents, type ChargeKind, type DebitBatchStatus,
} from "@tcm/core";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { alsEvent } from "@/lib/veranstaltungen";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { Symbol } from "@/components/Navigation";

export const dynamic = "force-dynamic";

const BERLIN = "Europe/Berlin";
const HEUTE_LANG = new Intl.DateTimeFormat("de-DE", {
  weekday: "long", day: "numeric", month: "long", timeZone: BERLIN,
});
const UHR = new Intl.DateTimeFormat("de-DE", { hour: "2-digit", minute: "2-digit", timeZone: BERLIN });
const TAG_MONAT = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", timeZone: BERLIN });
const STUNDE = new Intl.DateTimeFormat("de-DE", { hour: "numeric", hourCycle: "h23", timeZone: BERLIN });

/** Guten Morgen bis 11 Uhr, Guten Tag bis 18 Uhr, danach Guten Abend. */
function gruss(d: Date): string {
  const h = Number(STUNDE.format(d));
  return h < 11 ? "Guten Morgen" : h < 18 ? "Guten Tag" : "Guten Abend";
}

/** Symbol und Farbe einer Aufgabe nach ihrer Art (Board Eingang). */
function aufgabenArt(key: string): { symbol: string; ton: string } {
  if (key === "ruecklaeufer") return { symbol: "warnung", ton: "rot" };
  if (key.startsWith("lauf") || key === "ankuendigung") return { symbol: "datei", ton: "gelb" };
  if (key === "antraege") return { symbol: "person-plus", ton: "blau" };
  if (key.startsWith("getraenke")) return { symbol: "becher", ton: "blau" };
  if (key.startsWith("event-")) return { symbol: "kalender", ton: "gelb" };
  return { symbol: "euro", ton: "blau" };
}

/** "Platz 3", "Platz 3–6" oder "Platz 1, 4" aus den Nummern der Plätze. */
function platzText(namen: string[]): string {
  const nummern = namen.map((n) => Number(/(\d+)/.exec(n)?.[1] ?? NaN));
  if (nummern.some((n) => !Number.isFinite(n))) return namen.join(", ");
  const s = [...nummern].sort((a, b) => a - b);
  if (s.length === 1) return `Platz ${s[0]}`;
  const lueckenlos = s.every((n, i) => i === 0 || n === s[i - 1]! + 1);
  return lueckenlos ? `Platz ${s[0]}–${s.at(-1)}` : `Platz ${s.join(", ")}`;
}

/** Die Bereiche als Liste - am Telefon, wo keine Seitenleiste steht. */
const BEREICHE = [
  { href: "/admin/mitglieder", label: "Mitglieder", symbol: "mitglieder" },
  { href: "/admin/veranstaltungen", label: "Veranstaltungen", symbol: "veranstaltung" },
  { href: "/admin/arbeitsdienst", label: "Arbeitsdienst", symbol: "dienst" },
  { href: "/admin/finanzen", label: "Finanzen", symbol: "kasse" },
  { href: "/admin/plaetze", label: "Plätze", symbol: "serie" },
  { href: "/admin/getraenke", label: "Getränke", symbol: "getraenk" },
  { href: "/admin/einstellungen", label: "Einstellungen", symbol: "system" },
] as const;

function heuteInBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: BERLIN }).format(new Date());
}

/**
 * Der Einstieg in die Verwaltung (Entwurf AdminUebersicht, docs/design/clubhaus)
 *
 * Vier Kennzahlen mit Sprungziel, der Stand des laufenden Einzugs, die
 * Anlage heute und rechts, was heute zu tun ist. Welcher Stand erreicht ist
 * und was auf die Liste gehoert, rechnet @tcm/core (einzugStand, adminTodos) -
 * aus dem, was die Datenbank liefert. Ob eingezogen werden darf, entscheidet
 * weiter allein die Datenbank.
 *
 * Nur Lesen. Jede Quelle wird fuer sich geladen; schlaegt eine fehl, zeigt
 * nur ihr Abschnitt den Fehler.
 */
export default async function VerwaltungSeite() {
  const supabase = await createServerSupabase();
  const heute = heuteInBerlin();

  const jahresbeginn = `${heute.slice(0, 4)}-01-01`;
  const [
    antraegeRes, mitgliederRes, plaetzeRes, planRes, forderungenRes, laeufeRes, monateRes,
    neuRes, mandateRes, aktiveRes, eventRes, angemeldet, verwaltungEventsRes,
  ] = await Promise.all([
    supabase
      .from("membership_applications")
      .select("submitted_at", { count: "exact" })
      .eq("status", "new")
      .order("submitted_at")
      .limit(1),
    supabase
      .from("members")
      .select("id", { count: "exact", head: true })
      .eq("status", "active"),
    supabase.from("courts").select("id, name").eq("active", true).order("position"),
    supabase.rpc("day_schedule", { p_date: heute }),
    supabase
      .from("charges")
      .select("kind, period_label, event_id, amount_cents, status, due_date, debit_items(result), events(title), members!charges_member_id_fkey(first_name, last_name)")
      .in("status", ["open", "notified", "returned"]),
    supabase.rpc("debit_batch_overview", { p_limit: 6 }),
    supabase.from("billing_periods").select("id, year, month, status").in("status", ["open", "closed"]),
    supabase
      .from("memberships")
      .select("id", { count: "exact", head: true })
      .gte("started_on", jahresbeginn),
    supabase.from("sepa_mandates").select("member_id").eq("status", "active"),
    supabase.from("members").select("id").eq("status", "active"),
    supabase
      .from("events")
      .select("id, title, starts_at, max_participants, event_registrations(id, cancelled_at)")
      .eq("status", "published")
      .gte("starts_at", new Date().toISOString())
      .order("starts_at")
      .limit(1)
      .maybeSingle(),
    getCurrentMember(),
    supabase.rpc("event_verwaltung"),
  ]);

  // --- Kennzahlen ----------------------------------------------------------
  const offeneAntraege = antraegeRes.count ?? 0;
  const plaetze = plaetzeRes.data ?? [];
  const belegung = planRes.data ?? [];
  const forderungen = forderungenRes.data ?? [];
  const offenSumme = forderungen.reduce((s, f) => s + f.amount_cents, 0);

  // --- Der laufende Einzug -----------------------------------------------
  const offeneLaeufe = (laeufeRes.data ?? []).filter((l) => l.status !== "completed" && l.item_count > 0);
  const lauf = offeneLaeufe[0] ?? null;
  const laufHref = lauf ? `/admin/finanzen/einzuege/${lauf.id}` : "/admin/finanzen?abschnitt=einzuege";

  // Was in keinem Einzug steckt und noch eingezogen werden kann.
  const imEinzug = (f: (typeof forderungen)[number]) =>
    (f.debit_items ?? []).some((i) => i.result === "pending" || i.result === "settled");
  const ohneEinzug = forderungen.filter((f) => f.status !== "returned" && !imEinzug(f));

  // Fuer "Heute zu tun" zaehlt der Einzug, bei dem etwas zu tun ist - nicht
  // der juengste.
  const dran =
    offeneLaeufe.find((l) => l.status === "draft") ??
    offeneLaeufe.find((l) => l.status === "generated") ??
    null;

  // Angekuendigt, aber in keinem Einzug: das gibt es nur noch aus der alten
  // Kasse, in der Ankuendigung und Lauf getrennt waren.
  const angekuendigtOhne = ohneEinzug.filter((f) => f.status === "notified");
  const notice = angekuendigtOhne.length === 0 ? null : {
    count: angekuendigtOhne.length,
    totalCents: angekuendigtOhne.reduce((s, f) => s + f.amount_cents, 0),
    dueDate: angekuendigtOhne.reduce((max, f) => (f.due_date && f.due_date > max ? f.due_date : max), ""),
    groups: [...new Set(angekuendigtOhne.map((f) =>
      einzugGruppeTitel({
        kind: f.kind as ChargeKind, period_label: f.period_label, ruecklaeufer: false,
        event_id: f.event_id, titel: f.events?.title ?? null,
      })))].sort(),
  };

  // --- Heute zu tun --------------------------------------------------------
  // Genauer wie im Board: wer zurückgebucht wurde, was im Einzug steckt,
  // was im abzurechnenden Getränkemonat entnommen wurde.
  const zurueck = forderungen.filter((f) => f.status === "returned");
  const aeltester = antraegeRes.data?.[0]?.submitted_at;
  const tageSeit = (iso: string) =>
    Math.max(0, Math.round((Date.parse(`${heute}T12:00:00Z`) - Date.parse(`${berlinDay(new Date(iso))}T12:00:00Z`)) / 86_400_000));
  const [jahrHeute, monatHeute] = heute.split("-").map(Number) as [number, number];
  const vorbeiMonate = (monateRes.data ?? []).filter((m) => m.year * 12 + m.month < jahrHeute * 12 + monatHeute);
  const entnahmen = await Promise.all(vorbeiMonate.map(async (m) => {
    const { data, count } = await supabase
      .from("drink_purchases")
      .select("member_id, total_cents", { count: "exact" })
      .eq("billing_period_id", m.id)
      .is("voided_at", null)
      .limit(5000);
    const zeilen = data ?? [];
    // Nur wenn alle Zeilen da sind, stimmen Mitglieder und Summe; sonst nur die Zahl.
    const vollstaendig = count !== null && zeilen.length === count;
    return {
      year: m.year, month: m.month, entries: count ?? zeilen.length,
      members: vollstaendig ? new Set(zeilen.map((z) => z.member_id)).size : undefined,
      totalCents: vollstaendig ? zeilen.reduce((s, z) => s + (z.total_cents ?? 0), 0) : undefined,
    };
  }));
  const aufgaben = adminTodos({
    today: heute,
    openApplications: offeneAntraege,
    notice: notice?.dueDate ? notice : null,
    batchStatus: (dran?.status as DebitBatchStatus | undefined) ?? null,
    batchHref: dran ? `/admin/finanzen/einzuege/${dran.id}` : laufHref,
    returnedCharges: forderungen.filter((f) => f.status === "returned").length,
    openDrinkMonths: (monateRes.data ?? []).filter((m) => m.status === "open"),
    closedDrinkMonths: (monateRes.data ?? []).filter((m) => m.status === "closed"),
    details: {
      returnedNames: [...new Set(zurueck.map((f) => [f.members?.first_name, f.members?.last_name].filter(Boolean).join(" ")).filter(Boolean))],
      returnedTotalCents: zurueck.reduce((s, f) => s + f.amount_cents, 0),
      oldestApplicationDays: aeltester ? tageSeit(aeltester) : undefined,
      batch: dran?.status === "draft" && dran.collection_date
        ? { collectionDate: dran.collection_date, count: dran.positionen, totalCents: dran.total_cents }
        : undefined,
      drinkMonths: entnahmen,
    },
  });
  // Veranstaltungen: einziehen, Stunden gutschreiben (früher „Zu tun“ auf der Veranstaltungsseite)
  const eventAufgaben = eventTodos((verwaltungEventsRes.data ?? []).map(alsEvent), new Date()).map((t) => ({
    key: `event-${t.key}`,
    title: t.title,
    text: t.text,
    urgent: false,
    href: `/admin/veranstaltungen/${t.eventId}`,
    action: t.marke,
  }));
  aufgaben.push(...eventAufgaben);
  const aufgabenFehler = antraegeRes.error ?? forderungenRes.error ?? monateRes.error;

  // --- Kennzahlen (Board Eingang) -----------------------------------------
  const mitMandat = new Set((mandateRes.data ?? []).map((m) => m.member_id));
  const ohneMandat = (aktiveRes.data ?? []).filter((m) => !mitMandat.has(m.id)).length;
  const naechste = eventRes.data;
  const angemeldete = (naechste?.event_registrations ?? []).filter((r) => !r.cancelled_at).length;

  const kennzahlen = [
    {
      label: "Aktive Mitglieder",
      wert: mitgliederRes.error ? "–" : String(mitgliederRes.count ?? 0),
      info: neuRes.error ? "" : `+${neuRes.count ?? 0} seit Jahresbeginn`,
      href: "/admin/mitglieder",
    },
    {
      label: "Offene Forderungen",
      wert: forderungenRes.error ? "–" : formatCents(offenSumme),
      info: `${forderungen.length} ${forderungen.length === 1 ? "Forderung" : "Forderungen"}`,
      href: "/admin/finanzen?abschnitt=forderungen",
    },
    {
      label: "Ohne Mandat",
      wert: mandateRes.error || aktiveRes.error ? "–" : String(ohneMandat),
      info: "aktive ohne SEPA-Mandat",
      href: "/admin/mitglieder?art=ohne-mandat",
    },
    {
      label: "Nächste Veranstaltung",
      wert: naechste ? `${TAG_MONAT.format(new Date(naechste.starts_at))}` : "–",
      info: naechste
        ? `${naechste.title} · ${angemeldete}${naechste.max_participants ? ` von ${naechste.max_participants}` : " angemeldet"}`
        : "keine geplant",
      href: naechste ? `/admin/veranstaltungen/${naechste.id}` : "/admin/veranstaltungen",
    },
  ];

  // --- Heute auf den Plätzen: gleiche Zeit und gleiche Art zusammen --------
  const platzName = new Map(plaetze.map((p) => [p.id, p.name]));
  const gruppen = new Map<string, { von: string; bis: string; art: string; ton: string; text: string; plaetze: string[]; anzahl: number }>();
  for (const b of belegung) {
    const serie = b.series_id !== null;
    const sperre = b.kind === "blocking" && !serie;
    const art = serie ? "Serie" : sperre ? blockingLabel(b).kategorie : "Buchung";
    const ton = serie ? "blau" : sperre ? (art === "Verbandsspiel" ? "gelb" : "rot") : "grau";
    const text = serie ? (b.title ?? b.type_name) : sperre ? (blockingLabel(b).grund ?? art) : "";
    const schluessel = `${b.starts_at}|${b.ends_at}|${art}|${text}`;
    const g = gruppen.get(schluessel) ?? {
      von: b.starts_at, bis: b.ends_at, art, ton, text, plaetze: [], anzahl: 0,
    };
    const name = platzName.get(b.court_id);
    if (name && !g.plaetze.includes(name)) g.plaetze.push(name);
    g.anzahl += 1;
    gruppen.set(schluessel, g);
  }
  const heutePlaetze = [...gruppen.values()].sort((a, b) => a.von.localeCompare(b.von));
  const anlageFehler = plaetzeRes.error ?? planRes.error;

  const vorname = angemeldet?.member?.first_name ?? "";

  return (
    <div className="verwaltung uebersicht eingang">
      {/* Board Eingang: Gruß mit Namen, darunter Datum und „das steht heute an“ */}
      <header>
        <h1 className="pagetitle">{gruss(new Date())}{vorname ? `, ${vorname}` : ""}</h1>
        <p className="unterzeile">{HEUTE_LANG.format(new Date())} · das steht heute an</p>
      </header>

      <div className="eingang-kennzahlen">
        {kennzahlen.map((k) => (
          <Link key={k.label} href={k.href} className="kennzahl">
            <span className="label">{k.label}</span>
            <span className="wert dpl tnum">{k.wert}</span>
            <span className="info">{k.info}</span>
          </Link>
        ))}
      </div>

      <div className="eingang-raster">
        {/* --- Zu erledigen ------------------------------------------------- */}
        <section className="eingang-karte zu-erledigen" aria-labelledby="h-zutun">
          <div className="eingang-karte-kopf">
            <h2 id="h-zutun">Zu erledigen</h2>
            {aufgaben.length > 0 && <span>{aufgaben.length} {aufgaben.length === 1 ? "Aufgabe" : "Aufgaben"}</span>}
          </div>
          {aufgabenFehler ? (
            <div className="hinweis fehler">Die offenen Punkte konnten nicht geladen werden.</div>
          ) : aufgaben.length === 0 ? (
            <p className="eingang-leer">Alles erledigt. Heute liegt nichts an.</p>
          ) : (
            <ul className="aufgaben">
              {aufgaben.map((x) => {
                const a = aufgabenArt(x.key);
                return (
                  <li key={x.key}>
                    <span className={`aufgabe-symbol ${a.ton}`} aria-hidden="true"><EingangSymbol name={a.symbol} /></span>
                    <span className="aufgabe-text">
                      <b>
                        {x.title}
                        {x.urgent && <span className="dringend">dringend</span>}
                      </b>
                      <small>{x.text}</small>
                    </span>
                    <Link href={x.href} className="aufgabe-link">
                      {x.action}
                      <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m9 6 6 6-6 6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
                    </Link>
                  </li>
                );
              })}
            </ul>
          )}
        </section>

        <div className="eingang-rechts">
          {/* --- Schnell -------------------------------------------------- */}
          <section className="schnell" aria-labelledby="h-schnell">
            <h2 id="h-schnell">Schnell</h2>
            <nav aria-label="Schnell">
              {[
                { href: "/admin/mitglieder?neu=1", label: "Neues Mitglied", symbol: "person-plus" },
                { href: "/admin/plaetze?sperren=1", label: "Platz sperren", symbol: "verbot" },
                { href: "/admin/veranstaltungen/neu", label: "Veranstaltung anlegen", symbol: "kalender" },
                { href: "/admin/finanzen?abschnitt=forderungen&neu=1", label: "Forderung anlegen", symbol: "euro" },
              ].map((s) => (
                <Link key={s.label} href={s.href} className="schnell-karte">
                  <span className="aufgabe-symbol blau" aria-hidden="true"><EingangSymbol name={s.symbol} /></span>
                  {s.label}
                </Link>
              ))}
            </nav>
          </section>

          {/* --- Heute auf den Plätzen ------------------------------------- */}
          <section className="eingang-karte heute-plaetze" aria-labelledby="h-anlage">
            <div className="eingang-karte-kopf">
              <h2 id="h-anlage">Heute auf den Plätzen</h2>
              <Link href="/admin/plaetze">Belegung</Link>
            </div>
            {anlageFehler ? (
              <div className="hinweis fehler">Die Belegung konnte nicht geladen werden.</div>
            ) : heutePlaetze.length === 0 ? (
              <p className="eingang-leer">Heute ist nichts eingetragen.</p>
            ) : (
              <ul>
                {heutePlaetze.map((g) => (
                  <li key={`${g.von}${g.art}${g.text}`}>
                    <b className="tnum">{UHR.format(new Date(g.von))}–{UHR.format(new Date(g.bis))}</b>
                    <span>
                      {platzText(g.plaetze)} ·{" "}
                      {g.art === "Buchung" ? `${g.anzahl} ${g.anzahl === 1 ? "Buchung" : "Buchungen"}` : g.text}
                    </span>
                    <span className={`art-marke ${g.ton}`}>{g.art}</span>
                  </li>
                ))}
              </ul>
            )}
          </section>
          {/* --- Bereiche (nur Telefon; am Desktop führt die Seitenleiste) -- */}
          <section className="liste-abschnitt nur-schmal" aria-labelledby="h-bereiche">
            <Gruppenkopf titel="Bereiche" id="h-bereiche" />
            <nav className="liste-gruppe" aria-label="Bereiche der Verwaltung">
              {BEREICHE.map((b) => (
                <Listenzeile
                  key={b.href}
                  href={b.href}
                  symbol={<Symbol name={b.symbol} />}
                  titel={b.label}
                  hinweis={b.href === "/admin/mitglieder" && offeneAntraege > 0 ? `${offeneAntraege} Anträge` : undefined}
                  hinweisTon="gold"
                />
              ))}
            </nav>
          </section>
        </div>
      </div>
    </div>
  );
}

function EingangSymbol({ name }: { name: string }) {
  const pfade: Record<string, string> = {
    warnung: "M12 4 2.5 20h19zM12 10v4.5M12 17.2v.3",
    datei: "M7 3h7l4 4v14H7zM14 3v4h4M12 11v6M9.5 14.5 12 17l2.5-2.5",
    "person-plus": "M10 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM3 21a7 7 0 0 1 12-5M18 14v6M15 17h6",
    becher: "M7 4h10l-1.5 16h-7zM7.5 9h9",
    euro: "M17 6.5A6.5 6.5 0 1 0 17 17.5M4 10.5h9M4 13.5h9",
    verbot: "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM5.6 5.6l12.8 12.8",
    kalender: "M5 5h14v15H5zM5 10h14M9 3v4M15 3v4",
  };
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" focusable="false">
      <path d={pfade[name] ?? pfade.euro} />
    </svg>
  );
}
