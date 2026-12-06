import { createServerSupabase } from "@/lib/supabase/server";
import { MeineBuchungen, type MeineBuchung } from "@/components/MeineBuchungen";
import { OffeneSpiele, type OffenesSpiel } from "@/components/OffeneSpiele";
import { PlanSegmente } from "@/components/PlanSegmente";
import { translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Meine & offene Spiele (Entwurf AppSpiele, wie in der App)
 *
 * Frueher zwei Seiten, /plan/meine und /plan/offen. Zusammen, weil beides
 * dieselbe Frage beantwortet: wann spiele ich, und wo fehlt noch jemand? Die
 * alten Adressen leiten hierher.
 */
export default async function SpieleSeite() {
  const supabase = await createServerSupabase();
  const jetzt = new Date().toISOString();
  const [meineRes, offenRes] = await Promise.all([
    supabase.rpc("my_bookings", {}),
    supabase.rpc("open_matches", {}),
  ]);

  return (
    <div className="plaetze neu">
      {/* Wie in iOS (SpieleBildschirm.swift): derselbe Titel wie die Belegung,
          die Sicht wählt das Segment. Am Rechner zwei Spalten (Board Plätze). */}
      <header className="plan-kopf plaetze-kopf">
        <div className="kopf-text">
          <h1 className="pagetitle">Plätze</h1>
        </div>
        <PlanSegmente aktiv="spiele" />
      </header>

      <div className="spiele-spalten">

      <section className="spiele-abschnitt meine gruppen-abschnitt" aria-labelledby="h-meine">
        <h2 id="h-meine" className="gruppen-kopf">
          Deine Termine
          {!meineRes.error && (meineRes.data ?? []).length > 0 && (
            <span className="kopf-zusatz">
              {" · "}{(meineRes.data ?? []).length} {(meineRes.data ?? []).length === 1 ? "Buchung" : "Buchungen"}
            </span>
          )}
        </h2>
        {meineRes.error ? (
          <Fehlerzustand kompakt titel="Deine Buchungen konnten nicht geladen werden." text={translateDbError(meineRes.error)} />
        ) : (
          <MeineBuchungen buchungen={(meineRes.data ?? []) as MeineBuchung[]} jetzt={jetzt} />
        )}
      </section>

      <section className="spiele-abschnitt offen gruppen-abschnitt" aria-labelledby="h-offen">
        <h2 id="h-offen" className="gruppen-kopf">Offene Spiele</h2>
        {offenRes.error ? (
          <Fehlerzustand kompakt titel="Die offenen Spiele konnten nicht geladen werden." text={translateDbError(offenRes.error)} />
        ) : (
          <OffeneSpiele
            spiele={(offenRes.data ?? []) as OffenesSpiel[]}
            eigene={(meineRes.data ?? []).filter((b) => b.bin_bucher).map((b) => b.booking_id)}
            jetzt={jetzt}
          />
        )}
      </section>
      </div>
    </div>
  );
}
