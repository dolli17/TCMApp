import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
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
  const [meineRes, offenRes, angemeldet, einstellungRes, quotaRes, plaetzeRes] = await Promise.all([
    supabase.rpc("my_bookings", {}),
    supabase.rpc("open_matches", {}),
    getCurrentMember(),
    supabase.rpc("booking_settings"),
    supabase.rpc("my_booking_quota"),
    supabase.from("courts").select("id", { count: "exact", head: true }).eq("active", true),
  ]);
  // Dieselbe Unterzeile wie in der Belegung (Board Spiele)
  const einstellungen = einstellungRes.data?.[0];
  const quota = quotaRes.data?.[0];
  const erlaubt = quota?.allowed ?? einstellungen?.max_open_bookings ?? 0;
  const eckdaten = einstellungen
    ? `${plaetzeRes.count ?? 0} Plätze · ${String(einstellungen.opening_time).slice(0, 2)} bis ${String(einstellungen.closing_time).slice(0, 2)} Uhr` +
      (erlaubt > 0 ? ` · Kontingent: ${quota?.used ?? 0} von ${erlaubt} offenen Buchungen` : "")
    : null;
  const ich = angemeldet?.member ? `${angemeldet.member.first_name} ${angemeldet.member.last_name}` : null;
  const anzahl = (meineRes.data ?? []).length;

  return (
    <div className="plaetze neu">
      {/* Wie in iOS (SpieleBildschirm.swift): derselbe Titel wie die Belegung,
          die Sicht wählt das Segment. Am Rechner zwei Spalten (Board Plätze). */}
      <header className="plan-kopf plaetze-kopf">
        <div className="kopf-text">
          <h1 className="pagetitle">Plätze</h1>
          {eckdaten && <p className="unterzeile plan-eckdaten">{eckdaten}</p>}
        </div>
        <PlanSegmente aktiv="spiele" />
      </header>

      <div className="spiele-spalten">

      <section className="spiele-abschnitt meine gruppen-abschnitt" aria-labelledby="h-meine">
        {/* Board Spiele: links der Titel, rechts klein die Zahl */}
        <div className="spiele-kopf">
          <h2 id="h-meine" className="gruppen-kopf">
            Deine Termine
            {!meineRes.error && anzahl > 0 && (
              <span className="sr-only"> · {anzahl} {anzahl === 1 ? "Buchung" : "Buchungen"}</span>
            )}
          </h2>
          {!meineRes.error && anzahl > 0 && (
            <span className="kopf-zusatz" aria-hidden="true">{anzahl} {anzahl === 1 ? "Buchung" : "Buchungen"}</span>
          )}
        </div>
        {meineRes.error ? (
          <Fehlerzustand kompakt titel="Deine Buchungen konnten nicht geladen werden." text={translateDbError(meineRes.error)} />
        ) : (
          <MeineBuchungen
            buchungen={(meineRes.data ?? []) as MeineBuchung[]}
            jetzt={jetzt}
            ich={ich}
            gesucht={(offenRes.data ?? []).map((o) => o.booking_id)}
          />
        )}
      </section>

      <section className="spiele-abschnitt offen gruppen-abschnitt" aria-labelledby="h-offen">
        <div className="spiele-kopf">
          <h2 id="h-offen" className="gruppen-kopf">Offene Spiele</h2>
          <span className="kopf-zusatz" aria-hidden="true">Mitspieler gesucht</span>
        </div>
        {offenRes.error ? (
          <Fehlerzustand kompakt titel="Die offenen Spiele konnten nicht geladen werden." text={translateDbError(offenRes.error)} />
        ) : (
          <OffeneSpiele
            spiele={(offenRes.data ?? []) as OffenesSpiel[]}
            eigene={(meineRes.data ?? []).filter((b) => b.bin_bucher).map((b) => b.booking_id)}
            jetzt={jetzt}
            ich={ich}
          />
        )}
      </section>
      </div>
    </div>
  );
}
