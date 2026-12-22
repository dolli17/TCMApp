import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { MeineBuchungen } from "@/components/MeineBuchungen";
import { OffeneSpiele } from "@/components/OffeneSpiele";
import { PlanSegmente } from "@/components/PlanSegmente";
import { buchungsregelnLesen, translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

/**
 * Meine & offene Spiele (Entwurf AppSpiele, wie in der App)
 *
 * Frueher zwei Seiten, /plan/meine und /plan/offen. Zusammen, weil beides
 * dieselbe Frage beantwortet: wann spiele ich, und wo fehlt noch jemand? Die
 * alten Adressen leiten hierher.
 */
export default async function SpieleSeite({ searchParams }: { searchParams: Promise<{ spiel?: string }> }) {
  const { spiel } = await searchParams;
  // Wie /plan: nur für Mitglieder.
  const angemeldet = await ichHolen();
  const ich = angemeldet?.ich ?? null;
  if (!ich?.mitglied) {
    return (
      <div className="plaetze neu mitglieder-plaetze">
        <header className="plan-kopf plaetze-kopf">
          <div className="kopf-text">
            <h1 className="pagetitle">Plätze</h1>
          </div>
        </header>
        <Leerzustand
          text="Plätze buchen können nur Mitglieder."
          aktion={{ href: "/antrag", label: "Mitglied werden" }}
        />
      </div>
    );
  }

  const supabase = await createServerSupabase();
  const jetzt = new Date().toISOString();
  const [meineRes, offenRes, regelnRes, quotaRes, plaetzeRes] = await Promise.all([
    supabase.rpc("meine_buchungen", {}),
    supabase.rpc("offene_spiele", {}),
    supabase.rpc("buchungsregeln"),
    supabase.rpc("mein_kontingent"),
    supabase.rpc("plaetze_aktiv"),
  ]);

  // Dieselbe Unterzeile wie in der Belegung (Board Spiele)
  const einstellungen = buchungsregelnLesen(regelnRes.data);
  const quota = quotaRes.data?.[0];
  const erlaubt = quota?.erlaubt ?? einstellungen?.maxOpenBookings ?? 0;
  const eckdaten = einstellungen
    ? `${plaetzeRes.data?.length ?? 0} Plätze · ${einstellungen.openingTime.slice(0, 2)} bis ${einstellungen.closingTime.slice(0, 2)} Uhr` +
      (erlaubt > 0 ? ` · Kontingent: ${quota?.belegt ?? 0} von ${erlaubt} offenen Buchungen` : "")
    : null;
  const ichName = ich.person ? `${ich.person.vorname} ${ich.person.nachname}`.trim() || null : null;
  const anzahl = (meineRes.data ?? []).length;

  return (
    <div className="plaetze neu mitglieder-plaetze">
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
            buchungen={meineRes.data ?? []}
            jetzt={jetzt}
            ich={ichName}
            gesucht={(offenRes.data ?? []).map((o) => o.belegung_id)}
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
            wunsch={spiel}
            eigenerTermin={meineRes.data?.some((t) => t.belegung_id === spiel) ?? false}
            spiele={offenRes.data ?? []}
            jetzt={jetzt}
            ich={ichName}
          />
        )}
      </section>
      </div>
    </div>
  );
}
