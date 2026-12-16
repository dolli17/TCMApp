import { minutesOf, minutesToTime, occupancyKind, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { einstellungenLaden } from "@/lib/einstellungen";
import { PlatzVerwaltung } from "@/components/PlatzVerwaltung";
import { BuchungsRegeln } from "@/components/BuchungsRegeln";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Buchen & Plätze (Board VwBuchen): die Regeln als Sätze mit Vorschau,
 * die Belegungsarten als Tabelle, die Plätze zum Sortieren und Stilllegen.
 * Gesperrt und belegt wird in der Belegung unter /admin/plaetze.
 *
 * Die Belegungsarten kommen aus belegungsarten_uebersicht: belegungsarten_aktiv
 * liefert nur die aktiven, hier stehen auch die stillgelegten.
 */
export default async function BuchenSeite() {
  const supabase = await createServerSupabase();
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
  const [plaetzeRes, artenRes, einstellungen, planRes] = await Promise.all([
    supabase.rpc("plaetze_uebersicht"),
    // Auch die stillgelegten Arten (belegungsarten_uebersicht, Teil 21, S10/W15).
    supabase.rpc("belegungsarten_uebersicht"),
    einstellungenLaden(supabase, ["buchung"]),
    supabase.rpc("tagesplan", { p_tag: heute }),
  ]);
  const fehler = plaetzeRes.error ?? artenRes.error ?? einstellungen.error;
  if (fehler) return <Fehlerzustand text={translateDbError(fehler)} />;

  // Die gespeicherten Werte als Text, wie BuchungsRegeln sie für `alt:` braucht
  const roh: Record<string, string> = {};
  for (const e of einstellungen.zeilen) {
    roh[e.schluessel] = e.wert === null || e.wert === undefined ? "" : typeof e.wert === "string" ? e.wert : String(e.wert);
  }
  const zahl = (k: string, ersatz: number) => (roh[k] !== undefined && roh[k] !== "" ? Number(roh[k]) : ersatz);
  const zeit = (k: string, ersatz: string) => (roh[k] || ersatz).slice(0, 5);

  // Was gerade auf dem Platz liegt, wie im Belegungsplan eingeordnet
  const jetzt = Date.now();
  const zustand: Record<string, { text: string; art: "gesperrt" | "serie" }> = {};
  for (const b of planRes.data ?? []) {
    const art = occupancyKind(b);
    if ((art !== "gesperrt" && art !== "serie") || zustand[b.platz_id]) continue;
    if (new Date(b.beginn).getTime() <= jetzt && jetzt < new Date(b.ende).getTime()) {
      const bis = minutesToTime(minutesOf(b.ende));
      zustand[b.platz_id] = { art, text: art === "gesperrt" ? `gerade gesperrt bis ${bis}` : `Serie bis ${bis}` };
    }
  }

  return (
    <div className="verwaltung einstellungen-seite buchen-seite">
      <EinstellungenKopf titel="Buchen" unterzeile="Regeln, Buchungsarten und Plätze" />
      <BuchungsRegeln
        heute={heute}
        werte={{
          vorlauf: zahl("buchung.vorlauf_tage", 7),
          offen: zahl("buchung.max_offen", 0),
          oeffnung: zeit("buchung.oeffnung", "08:00"),
          schluss: zeit("buchung.schluss", "21:00"),
          raster: zahl("buchung.raster_minuten", 30),
          anzeige: zahl("buchung.anzeige_minuten", 60),
          gast: zahl("buchung.gastgebuehr_cent", 0),
          // Fehlt die Einstellung, gilt an (wie private.einstellung_wahr in der Datenbank).
          namenSichtbar: roh["buchung.namen_sichtbar"] !== "false",
        }}
      />
      <PlatzVerwaltung
        plaetze={plaetzeRes.data ?? []}
        arten={artenRes.data ?? []}
        zustand={zustand}
      />
    </div>
  );
}
