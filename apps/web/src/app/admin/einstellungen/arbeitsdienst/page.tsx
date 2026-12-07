import Link from "next/link";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { SollJeBeitragsart, type SollZeile } from "@/components/ArbeitsdienstTeile";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/**
 * Wie viel Arbeitsdienst Pflicht ist und was eine fehlende Stunde kostet.
 * Stunden eintragen und das Jahr abrechnen bleibt beim Arbeitsdienst unter
 * Mitglieder: das ist die tägliche Arbeit.
 */
export default async function ArbeitsdienstEinstellungen({ searchParams }: { searchParams: Promise<{ jahr?: string }> }) {
  const { jahr: jahrParam } = await searchParams;
  const aktuell = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date()).slice(0, 4));
  const jahr = Number(jahrParam) || aktuell;
  const supabase = await createServerSupabase();
  const [artenRes, einstellungRes] = await Promise.all([
    supabase.rpc("fee_type_overview", { p_year: jahr }),
    supabase.from("settings").select("key, value, value_type, label, description, updated_at").like("key", "work_duty.%").order("key"),
  ]);
  const fehler = artenRes.error ?? einstellungRes.error;
  if (fehler) return <Fehlerzustand text={translateDbError(fehler)} />;
  const arten = ((artenRes.data ?? []) as unknown as SollZeile[]).filter((a) => a.id);

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel="Arbeitsdienst" unterzeile="Wie viele Stunden Pflicht sind und was eine fehlende Stunde kostet">
        <details className="filter-menue jahr-menue">
          <summary><span>{jahr}</span><svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="m7 10 5 5 5-5" fill="currentColor" /></svg></summary>
          <nav className="filter-liste" aria-label="Jahr">
            {[aktuell + 1, aktuell, aktuell - 1].map((j) => (
              <Link key={j} href={`/admin/einstellungen/arbeitsdienst?jahr=${j}`} aria-current={j === jahr ? "true" : undefined}>{j}</Link>
            ))}
          </nav>
        </details>
      </EinstellungenKopf>
      {/* Nur das Jahr im key: nach dem Speichern lädt die Seite neu, Eingaben und eine Fehlermeldung sollen stehen bleiben. */}
      <SollJeBeitragsart key={jahr} arten={arten} jahr={jahr} />
      <EinstellungsGruppe titel="Abrechnung" text="Was am Jahresende für eine fehlende Stunde in Rechnung gestellt wird." eintraege={einstellungRes.data ?? []} />
      <p className="einstellungen-verweis"><Link href={`/admin/arbeitsdienst?jahr=${jahr}`}>Zum Arbeitsdienst {jahr}</Link> – Stunden eintragen und das Jahr abrechnen.</p>
    </div>
  );
}
