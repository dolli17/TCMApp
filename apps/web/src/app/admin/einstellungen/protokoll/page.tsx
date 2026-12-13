import Link from "next/link";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";
import { avatarTon } from "@tcm/ui";
import {
  berlinTagesbeginn,
  PROTOKOLL_BEREICHE,
  protokollBereich,
  protokollHandelnde,
  protokollSatz,
  translateDbError,
  type ProtokollBereich,
} from "@tcm/core";
import { KapselFeld } from "@/components/KapselFeld";

export const dynamic = "force-dynamic";

const JE_SEITE = 50;
const TAG = /^\d{4}-\d{2}-\d{2}$/;
const UUID = /^[0-9a-f-]{36}$/i;

const UHR = new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", hour: "2-digit", minute: "2-digit" });
const TAGESSCHLUESSEL = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" });
const TAGTEXT = new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", weekday: "long", day: "numeric", month: "long" });
const TAGTEXT_JAHR = new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", weekday: "long", day: "numeric", month: "long", year: "numeric" });

/** Überschrift eines Tages: „Heute“, „Gestern“ oder „Montag, 5. Dezember“. */
function tagUeberschrift(zeit: string, heute: string): string {
  const d = new Date(zeit);
  const tag = TAGESSCHLUESSEL.format(d);
  if (tag === heute) return "Heute";
  const gestern = new Date(`${heute}T12:00:00Z`);
  gestern.setUTCDate(gestern.getUTCDate() - 1);
  if (tag === gestern.toISOString().slice(0, 10)) return "Gestern";
  return (tag.slice(0, 4) === heute.slice(0, 4) ? TAGTEXT : TAGTEXT_JAHR).format(d);
}

/** "2026-10-24" -> "2026-10-25" */
function folgetag(tag: string): string {
  const d = new Date(`${tag}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + 1);
  return d.toISOString().slice(0, 10);
}

/**
 * Verwaltungsprotokoll (O27): wer hat in der Verwaltung was getan.
 *
 * Grundlage ist die Tabelle protokoll (es gibt keine RPC, die sie liest);
 * sehen dürfen sie nur volle Rechte (RLS). Sätze und Bereiche kommen aus dem
 * Kern (protokoll.ts), die Namen zu den Kennungen liest die Seite. Eigene
 * Buchungen, Getränke und Anmeldungen der Mitglieder stehen nicht darin,
 * Massenläufe als ein Sammeleintrag. Gefiltert wird über die Adresse, damit
 * ein Stand sich teilen und mit Zurück wiederfinden lässt.
 */
export default async function ProtokollSeite({
  searchParams,
}: {
  searchParams: Promise<{ bereich?: string; person?: string; von?: string; bis?: string; seite?: string }>;
}) {
  const roh = await searchParams;
  const bereich = roh.bereich && roh.bereich in PROTOKOLL_BEREICHE ? (roh.bereich as ProtokollBereich) : null;
  const person = roh.person && UUID.test(roh.person) ? roh.person : null;
  const von = roh.von && TAG.test(roh.von) ? roh.von : null;
  const bis = roh.bis && TAG.test(roh.bis) ? roh.bis : null;
  const seite = Math.max(1, Number(roh.seite) || 1);

  const supabase = await createServerSupabase();

  // Wer verwaltet: alle mit einer Rolle (Vorstand, App Admin, Platzwart).
  const verwaltendeRes = await supabase
    .from("rollen")
    .select("personen!rollen_person_id_fkey!inner(id, vorname, nachname)");

  let abfrage = supabase
    .from("protokoll")
    .select("id, tabelle, zeile_id, betrifft_id, aktion, ereignis, aenderung, kennung, gehandelt_von, gehandelt_als, geaendert_am")
    .order("geaendert_am", { ascending: false })
    .order("id", { ascending: false })
    // Einer mehr, um zu wissen, ob es weitergeht, ohne alles zu zählen.
    .range((seite - 1) * JE_SEITE, seite * JE_SEITE);
  if (bereich) abfrage = abfrage.in("tabelle", PROTOKOLL_BEREICHE[bereich].tabellen);
  if (person) abfrage = abfrage.eq("gehandelt_von", person);
  if (von) abfrage = abfrage.gte("geaendert_am", berlinTagesbeginn(von));
  if (bis) abfrage = abfrage.lt("geaendert_am", berlinTagesbeginn(folgetag(bis)));

  const { data, error } = await abfrage;
  if (error) return <Fehlerzustand text={translateDbError(error)} />;

  const weiter = (data ?? []).length > JE_SEITE;
  const eintraege = (data ?? []).slice(0, JE_SEITE);

  // Namen zu allen Kennungen der Seite in einem Rutsch, nicht je Zeile.
  // Welche Felder der Kennung auf welche Tabelle zeigen, steht in
  // protokoll.ts (gegenstand, lauf); die Tabellen darf nur der Aufrufer lesen.
  const ids = (felder: string[], tabellen: string[] = []) => {
    const menge = new Set<string>();
    for (const e of eintraege) {
      const k = (e.kennung ?? {}) as Record<string, unknown>;
      for (const f of felder) if (typeof k[f] === "string") menge.add(k[f] as string);
      if (e.zeile_id && tabellen.includes(e.tabelle)) menge.add(e.zeile_id);
    }
    return [...menge];
  };
  const personen = [
    ...new Set([
      ...eintraege.flatMap((e) => [e.gehandelt_von, e.betrifft_id]).filter((x): x is string => Boolean(x)),
      ...ids(["vertreter_id"]),
    ]),
  ];
  const konten = [...new Set(eintraege.filter((e) => !e.gehandelt_von && e.gehandelt_als).map((e) => e.gehandelt_als!))];
  const lade = async (tabelle: "plaetze" | "beitragsarten" | "getraenke" | "merkmalsarten" | "einzuege" | "serien" | "veranstaltungen", spalte: "name" | "bezeichnung" | "titel", menge: string[]) => {
    if (menge.length === 0) return [] as [string, string][];
    const { data: zeilen } = await supabase.from(tabelle).select(`id, ${spalte}`).in("id", menge);
    return ((zeilen ?? []) as unknown as Record<string, string>[]).map((z) => [z.id, z[spalte]] as [string, string]);
  };
  const [personenRes, thekenRes, ...weitere] = await Promise.all([
    personen.length
      ? supabase.from("personen").select("id, vorname, nachname").in("id", personen)
      : Promise.resolve({ data: [] as { id: string; vorname: string; nachname: string }[] }),
    // Ohne Person hat ein Konto gehandelt, etwa die Theke.
    konten.length
      ? supabase.from("kiosk_geraete").select("anmeldung_id, name").in("anmeldung_id", konten)
      : Promise.resolve({ data: [] as { anmeldung_id: string; name: string }[] }),
    lade("plaetze", "name", ids(["platz_id"])),
    lade("beitragsarten", "name", ids(["beitragsart_id"])),
    lade("getraenke", "name", ids(["getraenk_id"])),
    lade("merkmalsarten", "name", ids(["merkmalsart_id"])),
    lade("einzuege", "bezeichnung", ids(["einzug_id"], ["einzuege"])),
    lade("serien", "titel", ids(["serie_id"])),
    lade("veranstaltungen", "titel", ids(["veranstaltung_id"])),
  ]);
  const namen = new Map<string, string>([
    ...((personenRes.data ?? []).map((m) => [m.id, `${m.vorname} ${m.nachname}`]) as [string, string][]),
    ...((thekenRes.data ?? []).map((t) => [t.anmeldung_id, t.name]) as [string, string][]),
    ...weitere.flat(),
  ]);
  const name = (id: string) => namen.get(id);

  const verwaltende = new Map<string, string>();
  for (const z of verwaltendeRes.data ?? []) {
    const p = z.personen;
    if (p) verwaltende.set(p.id, `${p.nachname}, ${p.vorname}`);
  }
  const auswahl = [...verwaltende.entries()].sort((a, b) => a[1].localeCompare(b[1], "de"));

  const gefiltert = Boolean(bereich || person || von || bis);
  const heute = TAGESSCHLUESSEL.format(new Date());
  const tage: [string, typeof eintraege][] = [];
  for (const e of eintraege) {
    const t = tagUeberschrift(e.geaendert_am, heute);
    const letzter = tage[tage.length - 1];
    if (letzter && letzter[0] === t) letzter[1].push(e);
    else tage.push([t, [e]]);
  }
  function link(neueSeite: number): string {
    const p = new URLSearchParams();
    if (bereich) p.set("bereich", bereich);
    if (person) p.set("person", person);
    if (von) p.set("von", von);
    if (bis) p.set("bis", bis);
    if (neueSeite > 1) p.set("seite", String(neueSeite));
    const s = p.toString();
    return `/admin/einstellungen/protokoll${s ? `?${s}` : ""}`;
  }

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf
        titel="Protokoll"
        unterzeile="Wer in der Verwaltung was getan hat. Eigene Buchungen und Käufe der Mitglieder stehen nicht darin, Läufe als ein Eintrag."
      />

      {/* Filter als Leiste aus Kapseln (wie die Protokolle bei Railway oder
          PlanetScale): alles in einer Zeile über der Liste, Anzeigen rechts. */}
      <form key={`${bereich ?? ""}|${person ?? ""}|${von ?? ""}|${bis ?? ""}`} className="protokoll-filter" aria-label="Protokoll filtern">
        <label className="filter-kapsel">
          <span className="sr-only">Bereich</span>
          <select className="filter-wahl" name="bereich" defaultValue={bereich ?? ""}>
            <option value="">Alle Bereiche</option>
            {Object.entries(PROTOKOLL_BEREICHE).map(([wert, b]) => (
              <option key={wert} value={wert}>
                {b.titel}
              </option>
            ))}
          </select>
        </label>
        <label className="filter-kapsel">
          <span className="sr-only">Person</span>
          <select className="filter-wahl" name="person" defaultValue={person ?? ""}>
            <option value="">Alle Personen</option>
            {auswahl.map(([id, n]) => (
              <option key={id} value={id}>
                {n}
              </option>
            ))}
          </select>
        </label>
        <div className="filter-zeitraum">
          <label>
            <span>Von</span>
            <KapselFeld type="date" name="von" defaultValue={von ?? ""} />
          </label>
          <span aria-hidden="true">–</span>
          <label>
            <span>Bis</span>
            <KapselFeld type="date" name="bis" defaultValue={bis ?? ""} />
          </label>
        </div>
        <div className="filter-knoepfe">
          {gefiltert && (
            <Link className="knopf leise klein" href="/admin/einstellungen/protokoll">
              Zurücksetzen
            </Link>
          )}
          <button type="submit" className="knopf haupt klein">
            Anzeigen
          </button>
        </div>
      </form>

      {eintraege.length === 0 ? (
        <Leerzustand
          text={gefiltert ? "Für diese Auswahl gibt es keine Einträge." : "Noch keine Einträge."}
          aktion={gefiltert ? { href: "/admin/einstellungen/protokoll", label: "Filter zurücksetzen" } : undefined}
        />
      ) : (
        <section aria-label="Protokolleinträge" className="protokoll-tage">
          {/* Nach Tagen gruppiert, je Eintrag eine Zeile: wer (fett) und was als
              Satz, rechts die Uhrzeit, darunter der Bereich. */}
          {tage.map(([ueberschrift, zeilen]) => (
            <section key={ueberschrift} className="protokoll-tag" aria-label={ueberschrift}>
              <h2>{ueberschrift}</h2>
              <ul className="protokoll-liste">
                {zeilen.map((e) => {
                  const b = protokollBereich(e.tabelle);
                  const wer = protokollHandelnde(e, name);
                  const kurz = e.gehandelt_von || e.gehandelt_als
                    ? wer.split(" ").map((t) => t[0] ?? "").join("").slice(0, 2)
                    : "A";
                  const satz = protokollSatz(e, name);
                  return (
                    <li key={e.id} className="protokoll-eintrag">
                      <span className={`avatar ton-${avatarTon(e.gehandelt_von ?? e.gehandelt_als ?? "app")}`} aria-hidden="true">{kurz}</span>
                      <div className="protokoll-text">
                        <p>
                          {satz.startsWith(wer) ? (<><b>{wer}</b>{satz.slice(wer.length)}</>) : satz}
                        </p>
                        {b && <span className="protokoll-bereich">{PROTOKOLL_BEREICHE[b].titel}</span>}
                      </div>
                      <time dateTime={e.geaendert_am} className="tnum">{UHR.format(new Date(e.geaendert_am))}</time>
                    </li>
                  );
                })}
              </ul>
            </section>
          ))}
          <div className="tabellenfuss">
            <span>Seite {seite}</span>
            {(seite > 1 || weiter) && (
              <div className="blaettern">
                {seite > 1 ? (
                  <Link className="knopf leise klein" href={link(seite - 1)}>
                    Zurück
                  </Link>
                ) : (
                  <span className="knopf leise klein" aria-disabled="true">
                    Zurück
                  </span>
                )}
                {weiter ? (
                  <Link className="knopf leise klein" href={link(seite + 1)}>
                    Weiter
                  </Link>
                ) : (
                  <span className="knopf leise klein" aria-disabled="true">
                    Weiter
                  </span>
                )}
              </div>
            )}
          </div>
        </section>
      )}
    </div>
  );
}
