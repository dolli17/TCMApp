import { minutesOf, minutesToTime, occupancyKind, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { PlatzVerwaltung, type ArtZeile, type PlatzZeile } from "@/components/PlatzVerwaltung";
import { BuchungsRegeln } from "@/components/BuchungsRegeln";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Buchen & Plätze (Board VwBuchen): die Regeln als Sätze mit Vorschau,
 * die Buchungsarten als Tabelle, die Plätze zum Sortieren und Stilllegen.
 * Gesperrt und belegt wird in der Belegung unter /admin/plaetze.
 */
export default async function BuchenSeite() {
  const supabase = await createServerSupabase();
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const [plaetzeRes, artenRes, einstellungRes, planRes] = await Promise.all([
    supabase.rpc("court_overview"),
    supabase
      .from("booking_types")
      .select("code, name, applies_to, duration_minutes, min_players, max_players, requires_partner, counts_towards_quota, active")
      .order("sort_order"),
    supabase.from("settings").select("key, value").like("key", "booking.%"),
    supabase.rpc("day_schedule", { p_date: heute }),
  ]);
  const fehler = plaetzeRes.error ?? artenRes.error ?? einstellungRes.error;
  if (fehler) return <Fehlerzustand text={translateDbError(fehler)} />;

  const roh: Record<string, string> = {};
  for (const e of einstellungRes.data ?? []) {
    roh[e.key] = e.value === null || e.value === undefined ? "" : typeof e.value === "string" ? e.value : String(e.value);
  }
  const zahl = (k: string, ersatz: number) => (roh[k] !== undefined && roh[k] !== "" ? Number(roh[k]) : ersatz);
  const zeit = (k: string, ersatz: string) => (roh[k] || ersatz).replace(/"/g, "").slice(0, 5);

  // Was gerade auf dem Platz liegt, wie im Belegungsplan eingeordnet
  const jetzt = Date.now();
  const zustand: Record<string, { text: string; art: "gesperrt" | "serie" }> = {};
  for (const b of planRes.data ?? []) {
    const art = occupancyKind(b);
    if ((art !== "gesperrt" && art !== "serie") || zustand[b.court_id]) continue;
    if (new Date(b.starts_at).getTime() <= jetzt && jetzt < new Date(b.ends_at).getTime()) {
      const bis = minutesToTime(minutesOf(b.ends_at));
      zustand[b.court_id] = { art, text: art === "gesperrt" ? `gerade gesperrt bis ${bis}` : `Serie bis ${bis}` };
    }
  }

  return (
    <div className="verwaltung einstellungen-seite buchen-seite">
      <EinstellungenKopf titel="Buchen" unterzeile="Regeln, Buchungsarten und Plätze" />
      <BuchungsRegeln
        heute={heute}
        werte={{
          vorlauf: zahl("booking.lead_days", 7),
          offen: zahl("booking.max_open_bookings", 0),
          oeffnung: zeit("booking.opening_time", "08:00"),
          schluss: zeit("booking.closing_time", "21:00"),
          raster: zahl("booking.slot_minutes", 30),
          anzeige: zahl("booking.display_minutes", 60),
          gast: zahl("booking.guest_fee_cents", 0),
          roh,
        }}
      />
      <PlatzVerwaltung
        plaetze={(plaetzeRes.data ?? []) as PlatzZeile[]}
        arten={(artenRes.data ?? []) as unknown as ArtZeile[]}
        zustand={zustand}
      />
    </div>
  );
}
