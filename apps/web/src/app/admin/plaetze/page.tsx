import Link from "next/link";
import { berlinDay, translateDbError } from "@tcm/core";
import { createServerSupabase, darfPlaetze, getCurrentMember } from "@/lib/supabase/server";
import { FensterKnopf } from "@/components/FensterKnopf";
import { PlatzSperren, type PlatzZeile } from "@/components/PlatzVerwaltung";
import { Belegungsplan, Legende } from "@/components/Belegungsplan";
import { PlanAbo } from "@/components/PlanAbo";
import { SerienFormular } from "@/components/SerienFormular";
import { SerienListe, type SerienZeile } from "@/components/SerienListe";
import { SperrungenListe, type SperrungGruppe, type SperrungZeile } from "@/components/SperrungenListe";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

function verschiebe(datum: string, tage: number): string {
  const [j, m, t] = datum.split("-").map(Number);
  const d = new Date(Date.UTC(j!, (m ?? 1) - 1, t! + tage));
  return d.toISOString().slice(0, 10);
}

const LANG = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" });

/**
 * Plätze in der Verwaltung (Boards VwBelegung und VwSerien).
 *
 * Belegung: alle Plätze an einem Tag, ein Klick auf einen Termin öffnet
 * rechts das Blatt mit allem, was der Vorstand damit tun kann. Serien: die
 * wiederkehrenden Belegungen als Tabelle, rechts „Neue Serie“.
 *
 * Plätze, Buchungsarten und Regeln stehen in den Einstellungen unter
 * „Buchen & Plätze“. Der Platzwart sieht dasselbe wie der Vorstand.
 */
export default async function PlaetzeSeite({
  searchParams,
}: {
  searchParams: Promise<{ ansicht?: string; sperren?: string; tag?: string; stand?: string; neu?: string; zeit?: string }>;
}) {
  const p = await searchParams;
  const supabase = await createServerSupabase();
  const heute = berlinDay(new Date());

  if (p.ansicht === "serien") {
    const [serienRes, plaetzeRes, artenRes] = await Promise.all([
      supabase.rpc("series_overview"),
      supabase.from("courts").select("id, name").eq("active", true).order("position"),
      supabase.from("booking_types").select("code, name").eq("active", true).eq("applies_to", "blocking").order("sort_order"),
    ]);
    if (serienRes.error) return <Fehlerzustand text={translateDbError(serienRes.error)} />;
    const alle = (serienRes.data ?? []) as SerienZeile[];
    const laufend = alle.filter((s) => s.kuenftige > 0 && String(s.valid_to).slice(0, 10) >= heute);
    const beendet = alle.filter((s) => !laufend.includes(s));
    const zeigeBeendet = p.stand === "beendet";
    const neu = p.neu === "1";
    const basis = "/admin/plaetze?ansicht=serien";

    return (
      <div className="verwaltung serien-seite">
        <header className="verwaltung-kopf">
          <div>
            <h1 className="pagetitle">Serien</h1>
            <p className="unterzeile">Wiederkehrende Belegung für Training, Medenspiele und Pflege</p>
          </div>
          <div className="aktionen">
            <Link className="knopf leise" href="/admin/plaetze">
              <Symbol d="M4 6h16v14H4zM4 10h16M9 3v4M15 3v4" />
              Belegung
            </Link>
            <Link className="knopf haupt" href={`${basis}${zeigeBeendet ? "&stand=beendet" : ""}&neu=1`} aria-current={neu ? "true" : undefined}>
              <Symbol d="M12 5v14M5 12h14" />
              Neue Serie
            </Link>
          </div>
        </header>

        <div className={`serien-raster${neu ? " mit-blatt" : ""}`}>
          <div>
            <nav className="serien-reiter" aria-label="Serien filtern">
              <Link href={basis} aria-current={!zeigeBeendet ? "page" : undefined}>Laufend <span>{laufend.length}</span></Link>
              <Link href={`${basis}&stand=beendet`} aria-current={zeigeBeendet ? "page" : undefined}>Beendet <span>{beendet.length}</span></Link>
            </nav>
            <SerienListe serien={zeigeBeendet ? beendet : laufend} />
          </div>
          {neu && (
            <aside className="serien-blatt" aria-label="Neue Serie">
              <header>
                <h2>Neue Serie</h2>
                <Link className="blatt-zu" href={`${basis}${zeigeBeendet ? "&stand=beendet" : ""}`} aria-label="Schließen">
                  <Symbol d="M6 6l12 12M18 6 6 18" />
                </Link>
              </header>
              <SerienFormular plaetze={plaetzeRes.data ?? []} arten={artenRes.data ?? []} />
            </aside>
          )}
        </div>
      </div>
    );
  }

  if (p.ansicht === "sperrungen") return <Sperrungen zeit={p.zeit} />;

  // --- Belegung ------------------------------------------------------------
  const datum = p.tag && /^\d{4}-\d{2}-\d{2}$/.test(p.tag) ? p.tag : heute;
  const [angemeldet, uebersichtRes, plaetzeRes, planRes, artenRes, einstellungRes, verzeichnisRes, blockungsartenRes, serienRes] = await Promise.all([
    getCurrentMember(),
    supabase.rpc("court_overview"),
    supabase.from("courts").select("id, name, short_name").eq("active", true).order("position"),
    supabase.rpc("day_schedule", { p_date: datum }),
    supabase
      .from("booking_types")
      .select("code, name, duration_minutes, requires_partner, min_players, max_players")
      .eq("active", true)
      .eq("applies_to", "booking")
      .order("sort_order"),
    supabase.rpc("booking_settings"),
    supabase.rpc("member_directory", { p_query: "" }),
    supabase.from("booking_types").select("code, name").eq("active", true).eq("applies_to", "blocking").order("sort_order"),
    supabase.rpc("series_overview"),
  ]);
  const einstellungen = einstellungRes.data?.[0];
  const fehler = plaetzeRes.error ?? planRes.error ?? artenRes.error ?? einstellungRes.error;
  if (fehler || !einstellungen) {
    return <Fehlerzustand titel="Die Belegung ließ sich nicht laden." text={fehler ? translateDbError(fehler) : undefined} />;
  }
  const oeffnung = String(einstellungen.opening_time).slice(0, 5);
  const schluss = String(einstellungen.closing_time).slice(0, 5);
  const tagLink = (t: string) => (t === heute ? "/admin/plaetze" : `/admin/plaetze?tag=${t}`);
  const [j, m, d] = datum.split("-").map(Number);

  return (
    <div className="verwaltung belegung-seite plaetze neu">
      <header className="verwaltung-kopf">
        <div>
          <h1 className="pagetitle">Belegung</h1>
          <p className="unterzeile">Alle Plätze an einem Tag. Klick auf einen Termin zeigt Details.</p>
        </div>
        <div className="aktionen">
          <Link className="knopf leise" href="/admin/plaetze?ansicht=serien">
            <Symbol d="M20 11a8 8 0 0 0-14.9-3.5M4 4v4h4M4 13a8 8 0 0 0 14.9 3.5M20 20v-4h-4" />
            Serien
          </Link>
          <FensterKnopf titel="Plätze sperren" knopf="Plätze sperren" knopfKurz="Sperren" breit offen={p.sperren === "1"}>
            <PlatzSperren plaetze={(uebersichtRes.data ?? []) as PlatzZeile[]} arten={blockungsartenRes.data ?? []} oeffnung={oeffnung} schluss={schluss} />
          </FensterKnopf>
        </div>
      </header>

      <div className="belegung-leiste">
        <div className="tag-schieber">
          <Link href={tagLink(verschiebe(datum, -1))} aria-label="Vorheriger Tag"><Symbol d="m15 6-6 6 6 6" /></Link>
          <b>{LANG.format(new Date(Date.UTC(j!, m! - 1, d)))}</b>
          <Link href={tagLink(verschiebe(datum, 1))} aria-label="Nächster Tag"><Symbol d="m9 6 6 6-6 6" /></Link>
        </div>
        {datum !== heute && <Link className="knopf leise klein heute-knopf" href="/admin/plaetze">Heute</Link>}
        <div className="plan-legende"><Legende verwaltung /></div>
      </div>

      <PlanAbo datum={datum} />

      <Belegungsplan
        datum={datum}
        jetzt={new Date().toISOString()}
        plaetze={plaetzeRes.data ?? []}
        belegungen={(planRes.data ?? []) as never}
        arten={artenRes.data ?? []}
        blockungsarten={blockungsartenRes.data ?? []}
        verzeichnis={verzeichnisRes.data ?? []}
        meineId={angemeldet?.member?.id ?? null}
        oeffnung={oeffnung}
        schluss={schluss}
        rasterMinuten={einstellungen.slot_minutes}
        anzeigeMinuten={einstellungen.display_minutes}
        dauerMinuten={artenRes.data?.[0]?.duration_minutes ?? 60}
        vorlaufTage={Math.max(einstellungen.lead_days, 365)}
        kontingentFrei={null}
        gastgebuehrCents={einstellungen.guest_fee_cents ?? 0}
        darfPlaetze={darfPlaetze(angemeldet?.roles ?? [])}
        verwaltung
        serien={(serienRes.data ?? []) as SerienZeile[]}
      />
    </div>
  );
}

function Symbol({ d }: { d: string }) {
  return (
    <svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true" focusable="false">
      <path d={d} fill="none" stroke="currentColor" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}

const ZEITEN = [
  { wert: "7", label: "7 Tage", tage: 7 },
  { wert: "30", label: "30 Tage", tage: 30 },
  { wert: "alle", label: "Alle kommenden", tage: null },
] as const;

/** Der Bereich einer Buchung aus der Range der Datenbank */
function grenzen(slot: unknown): { von: string; bis: string } | null {
  const m = typeof slot === "string" ? slot.match(/^[[(]"?([^",]+)"?,"?([^")]+)"?[\])]$/) : null;
  if (!m) return null;
  const iso = (s: string) => new Date(s.trim().replace(" ", "T").replace(/([+-]\d\d)$/, "$1:00")).toISOString();
  return { von: iso(m[1]!), bis: iso(m[2]!) };
}

/**
 * Plätze › Sperrungen (Board VwSperrungen): alle kommenden Sperrungen nach
 * Kategorie, eine Zeile je Sperrung, auch über mehrere Plätze. Termine von
 * Serien stehen unter Serien, sonst füllte ein wöchentliches Training die
 * Liste.
 */
async function Sperrungen({ zeit }: { zeit?: string }) {
  const supabase = await createServerSupabase();
  const wahl = ZEITEN.find((z) => z.wert === zeit) ?? ZEITEN[1];
  const jetzt = new Date();
  const ende = wahl.tage === null ? "infinity" : new Date(jetzt.getTime() + wahl.tage * 864e5).toISOString();
  const { data, error } = await supabase
    .from("bookings")
    .select("id, slot, title, booking_type_id, booking_types(name, sort_order), courts(name, position)")
    .eq("kind", "blocking")
    .neq("status", "cancelled")
    .is("series_id", null)
    .filter("slot", "ov", `[${jetzt.toISOString()},${ende})`)
    .limit(2000);
  if (error) return <Fehlerzustand titel="Die Sperrungen ließen sich nicht laden." text={translateDbError(error)} />;

  // Eine Sperrung über mehrere Plätze sind mehrere Buchungen mit gleicher Art,
  // gleichem Titel und gleicher Zeit.
  const sperrungen = new Map<string, SperrungZeile & { art: string; rang: number; pos: number[] }>();
  for (const b of data ?? []) {
    const g = grenzen(b.slot);
    if (!g) continue;
    const art = b.booking_types?.name ?? "Sperrung";
    const schluessel = `${b.booking_type_id}|${b.title ?? ""}|${g.von}|${g.bis}`;
    const z = sperrungen.get(schluessel) ?? {
      ids: [], titel: b.title?.trim() || art, plaetze: [], von: g.von, bis: g.bis, art, rang: b.booking_types?.sort_order ?? 0, pos: [],
    };
    z.ids.push(b.id);
    z.plaetze.push(b.courts?.name ?? "Platz");
    z.pos.push(b.courts?.position ?? 0);
    sperrungen.set(schluessel, z);
  }
  const gruppen = new Map<string, SperrungGruppe & { rang: number }>();
  for (const z of [...sperrungen.values()].sort((a, b) => a.von.localeCompare(b.von))) {
    const reihenfolge = z.pos.map((p, i) => [p, z.plaetze[i]!] as const).sort((a, b) => a[0] - b[0]);
    z.plaetze = reihenfolge.map(([, n]) => n);
    const gruppe = gruppen.get(z.art) ?? { art: z.art, zeilen: [], rang: z.rang };
    gruppe.zeilen.push({ ids: z.ids, titel: z.titel, plaetze: z.plaetze, von: z.von, bis: z.bis });
    gruppen.set(z.art, gruppe);
  }
  const liste = [...gruppen.values()].sort((a, b) => a.rang - b.rang || a.art.localeCompare(b.art));
  const anzahl = sperrungen.size;

  return (
    <div className="verwaltung sperrungen-seite">
      <header className="verwaltung-kopf">
        <div>
          <h1 className="pagetitle">Sperrungen</h1>
          <p className="unterzeile">Was in nächster Zeit gesperrt ist. Serien stehen unter Serien.</p>
        </div>
        <div className="aktionen">
          <Link className="knopf leise" href="/admin/plaetze">
            <Symbol d="M4 6h16v14H4zM4 10h16M9 3v4M15 3v4" />
            Belegung
          </Link>
          <Link className="knopf haupt" href="/admin/plaetze?sperren=1">
            <Symbol d="M12 5v14M5 12h14" />
            Plätze sperren
          </Link>
        </div>
      </header>
      <nav className="serien-reiter" aria-label="Zeitraum">
        {ZEITEN.map((z) => (
          <Link key={z.wert} href={`/admin/plaetze?ansicht=sperrungen&zeit=${z.wert}`} aria-current={z === wahl ? "page" : undefined}>
            {z.label}{z === wahl && <span> {anzahl}</span>}
          </Link>
        ))}
      </nav>
      {anzahl === 0 ? (
        <p className="verlauf-leer">In diesem Zeitraum ist kein Platz gesperrt.</p>
      ) : (
        <SperrungenListe gruppen={liste} />
      )}
    </div>
  );
}
