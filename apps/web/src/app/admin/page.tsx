import Link from "next/link";
import {
  adminTodos, blockingLabel, einzuegeUebersichtLesen, eventTodos, formatCents,
  istOffeneForderung, istOffenerAntrag, klaerungenLesen, ohneMandatLesen,
} from "@tcm/core";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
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
 * Vier Kennzahlen mit Sprungziel, die Anlage heute und rechts, was heute zu
 * tun ist. Was auf die Liste gehört, rechnet @tcm/core (adminTodos,
 * eventTodos) aus dem, was die Datenbank liefert: Anträge, Einzüge,
 * Klärungen, Personen ohne Mandat, Vorschau des nächsten Einzugs und
 * Pfand-Hinweise. Ob eingezogen werden darf, entscheidet weiter allein die
 * Datenbank.
 *
 * Nur Lesen. Jede Quelle wird für sich geladen; schlägt eine fehl, zeigt
 * nur ihr Abschnitt den Fehler.
 */
export default async function VerwaltungSeite() {
  const supabase = await createServerSupabase();
  const heute = heuteInBerlin();
  const jetzt = new Date();

  const jahresbeginn = `${heute.slice(0, 4)}-01-01`;
  const [
    antraegeRes, mitgliederRes, plaetzeRes, planRes, forderungenRes, einzuegeRes, klaerungenRes, ohneMandatRes,
    ohneMandatAnzahlRes, einzugstagRes, pfandRes, automatischRes, eventsRes, angemeldet,
  ] = await Promise.all([
    supabase.rpc("antraege_uebersicht", { p_filter: "offen" }),
    supabase.rpc("personen_uebersicht", { p_filter: "mitglieder", p_limit: 1000 }),
    supabase.rpc("plaetze_aktiv"),
    supabase.rpc("tagesplan", { p_tag: heute }),
    // Summen je Stand rechnet die Datenbank (forderungen_summen, Teil 21, S4).
    supabase.rpc("forderungen_summen", { p_filter: {} }),
    supabase.rpc("einzuege_uebersicht", { p_grenze: 6 }),
    supabase.rpc("klaerungen"),
    // ohne_mandat: Personen mit offenen Forderungen ohne Mandat, für die Aufgabenliste.
    supabase.rpc("ohne_mandat"),
    // Die Kachel zählt wie die Liste „Ohne Mandat“ (personen_uebersicht mit
    // ohne_mandat), ohne deren Grenze von 1000 Zeilen (Teil 23, Z-b).
    supabase.rpc("personen_anzahl", { p_filter: "ohne_mandat" }),
    supabase.rpc("naechster_einzugstag"),
    supabase.rpc("pfand_hinweise"),
    supabase.from("einstellungen").select("wert").eq("schluessel", "einzug.automatisch").maybeSingle(),
    supabase.rpc("veranstaltungen_uebersicht"),
    ichHolen(),
  ]);

  // Die Vorschau braucht den Einzugstag.
  const einzugstag = einzugstagRes.error ? null : (einzugstagRes.data ?? null);
  const vorschauRes = einzugstag ? await supabase.rpc("einzug_vorschau", { p_einzugstag: einzugstag }) : null;

  // --- Kennzahlen ----------------------------------------------------------
  const antraege = antraegeRes.data ?? [];
  const offeneAntraege = antraege.filter(istOffenerAntrag).length;
  const plaetze = plaetzeRes.data ?? [];
  const belegung = planRes.data ?? [];
  const offeneSummen = (forderungenRes.data ?? []).filter(istOffeneForderung);
  const offenSumme = offeneSummen.reduce((s, z) => s + z.summe_cent, 0);
  const offenAnzahl = offeneSummen.reduce((s, z) => s + z.anzahl, 0);
  const ohneMandat = ohneMandatRes.error ? [] : ohneMandatLesen(ohneMandatRes.data);

  // --- Heute zu tun --------------------------------------------------------
  const aufgaben = adminTodos({
    heute,
    antraege,
    einzuege: einzuegeRes.error ? [] : einzuegeUebersichtLesen(einzuegeRes.data),
    klaerungen: klaerungenRes.error ? [] : klaerungenLesen(klaerungenRes.data),
    ohne_mandat: ohneMandat,
    // Ohne Eintrag gilt der Standard der Datenbank: automatisch.
    einzug_automatisch: automatischRes.data ? automatischRes.data.wert !== false : true,
    naechster_einzugstag: einzugstag,
    einzug_vorschau: vorschauRes?.data ?? [],
    pfand_hinweise: pfandRes.data ?? [],
  });
  // Veranstaltungen: einziehen, Stunden gutschreiben (früher „Zu tun“ auf der Veranstaltungsseite)
  const veranstaltungen = eventsRes.data ?? [];
  const eventAufgaben = eventTodos(veranstaltungen, jetzt).map((t) => ({
    key: `event-${t.key}`,
    title: t.title,
    text: t.text,
    urgent: false,
    href: `/admin/veranstaltungen/${t.eventId}`,
    action: t.marke,
  }));
  aufgaben.push(...eventAufgaben);
  aufgaben.sort((a, b) => Number(b.urgent) - Number(a.urgent));
  const aufgabenFehler =
    antraegeRes.error ?? einzuegeRes.error ?? klaerungenRes.error ?? ohneMandatRes.error ?? pfandRes.error ?? vorschauRes?.error;

  // --- Kennzahlen (Board Eingang) -----------------------------------------
  const mitglieder = (mitgliederRes.data ?? []).filter((m) => m.stand === "mitglied");
  const neuDiesesJahr = mitglieder.filter((m) => (m.beginn ?? "") >= jahresbeginn).length;
  const naechste = veranstaltungen
    .filter((e) => e.stand === "veroeffentlicht" && e.beginn >= jetzt.toISOString())
    .sort((a, b) => a.beginn.localeCompare(b.beginn))[0];

  const kennzahlen = [
    {
      label: "Mitglieder",
      wert: mitgliederRes.error ? "–" : String(mitglieder.length),
      info: mitgliederRes.error ? "" : `+${neuDiesesJahr} seit Jahresbeginn`,
      href: "/admin/mitglieder",
    },
    {
      label: "Offene Forderungen",
      wert: forderungenRes.error ? "–" : formatCents(offenSumme),
      info: `${offenAnzahl} ${offenAnzahl === 1 ? "Forderung" : "Forderungen"}`,
      href: "/admin/finanzen?abschnitt=forderungen",
    },
    {
      label: "Ohne Mandat",
      wert: ohneMandatAnzahlRes.error ? "–" : String(ohneMandatAnzahlRes.data ?? 0),
      info: "Personen ohne SEPA-Mandat",
      href: "/admin/mitglieder?art=ohne-mandat",
    },
    {
      label: "Nächste Veranstaltung",
      wert: naechste ? `${TAG_MONAT.format(new Date(naechste.beginn))}` : "–",
      info: naechste
        ? `${naechste.titel} · ${naechste.personen}${naechste.plaetze ? ` von ${naechste.plaetze}` : " angemeldet"}`
        : "keine geplant",
      href: naechste ? `/admin/veranstaltungen/${naechste.id}` : "/admin/veranstaltungen",
    },
  ];

  // --- Heute auf den Plätzen: gleiche Zeit und gleiche Art zusammen --------
  const platzName = new Map(plaetze.map((p) => [p.id, p.name]));
  const gruppen = new Map<string, { von: string; bis: string; art: string; ton: string; text: string; plaetze: string[]; anzahl: number }>();
  for (const b of belegung) {
    const serie = b.serie_id !== null;
    const sperre = b.sorte === "sperrung" && !serie;
    const art = serie ? "Serie" : sperre ? blockingLabel(b).kategorie : "Buchung";
    const ton = serie ? "blau" : sperre ? (art === "Verbandsspiel" ? "gelb" : "rot") : "grau";
    const text = serie ? (b.titel ?? b.art_name) : sperre ? (blockingLabel(b).grund ?? art) : "";
    const schluessel = `${b.beginn}|${b.ende}|${art}|${text}`;
    const g = gruppen.get(schluessel) ?? {
      von: b.beginn, bis: b.ende, art, ton, text, plaetze: [], anzahl: 0,
    };
    const name = platzName.get(b.platz_id);
    if (name && !g.plaetze.includes(name)) g.plaetze.push(name);
    g.anzahl += 1;
    gruppen.set(schluessel, g);
  }
  const heutePlaetze = [...gruppen.values()].sort((a, b) => a.von.localeCompare(b.von));
  const anlageFehler = plaetzeRes.error ?? planRes.error;

  const vorname = angemeldet?.ich.person?.vorname ?? "";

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
              <p className="eingang-leer">
                Heute ist nichts eingetragen.
                <Link className="knopf klein" href="/admin/plaetze?ansicht=serien&neu=1">Neue Serie anlegen</Link>
              </p>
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
