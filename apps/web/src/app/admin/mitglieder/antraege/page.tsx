import Link from "next/link";
import { antragAkteLesen, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { AntragsAkte } from "@/components/AntragsAkte";
import { ladeBeitragsarten } from "@/lib/beitragsarten";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/** Die Ansichten über der Liste (Board VwAntraege), wie die Filter von antraege_uebersicht */
const FILTER = [
  { wert: "offen", label: "Offen" },
  { wert: "erledigt", label: "Erledigt" },
  { wert: "spam", label: "Spam" },
] as const;
type Filter = (typeof FILTER)[number]["wert"];
/** Alte Adressen (?filter=neu|aufgenommen|abgelehnt|alle) führen weiter zum Ziel. */
const ALT: Record<string, Filter> = { neu: "offen", aufgenommen: "erledigt", abgelehnt: "erledigt", alle: "offen" };

/**
 * Die Aufnahmeanträge (Board VwAntraege): Liste, Antrag und Entscheidung
 * nebeneinander. Ein Antrag kann mehrere Personen enthalten (Familie);
 * entschieden wird je Person. Das öffentliche Formular steht unter /antrag.
 */
export default async function AntraegeSeite({ searchParams }: { searchParams: Promise<{ filter?: string; antrag?: string }> }) {
  const { filter, antrag: gewaehlt } = await searchParams;
  const wert: Filter = FILTER.find((f) => f.wert === filter)?.wert ?? ALT[filter ?? ""] ?? "offen";
  const supabase = await createServerSupabase();

  const [listeRes, offenRes, erledigtRes, spamRes, beitragsarten, alleArten] = await Promise.all([
    supabase.rpc("antraege_uebersicht", { p_filter: wert }),
    // Die Zahlen an den Ansichten
    supabase.rpc("antraege_uebersicht", { p_filter: "offen" }),
    supabase.rpc("antraege_uebersicht", { p_filter: "erledigt" }),
    supabase.rpc("antraege_uebersicht", { p_filter: "spam" }),
    ladeBeitragsarten(supabase),
    ladeBeitragsarten(supabase, undefined, false),
  ]);

  if (listeRes.error) return <Fehlerzustand text={translateDbError(listeRes.error)} />;

  // Offene der Reihe nach (der älteste zuerst), erledigte die jüngsten zuerst
  const antraege = [...(listeRes.data ?? [])].sort((a, b) =>
    wert === "offen" ? a.eingegangen_am.localeCompare(b.eingegangen_am) : b.eingegangen_am.localeCompare(a.eingegangen_am),
  );
  const zahl: Record<Filter, number> = {
    offen: offenRes.data?.length ?? 0,
    erledigt: erledigtRes.data?.length ?? 0,
    spam: spamRes.data?.length ?? 0,
  };
  const offenePersonen = (offenRes.data ?? []).reduce((s, a) => s + a.offene, 0);

  const auswahl = antraege.find((a) => a.antrag_id === gewaehlt) ?? antraege[0] ?? null;
  const akteRes = auswahl ? await supabase.rpc("antrag_akte", { p_antrag_id: auswahl.antrag_id }) : null;
  if (akteRes?.error) return <Fehlerzustand text={translateDbError(akteRes.error)} />;
  const akte = akteRes ? antragAkteLesen(akteRes.data) : null;

  return (
    <div className="verwaltung antraege-neu">
      <header className="verwaltung-kopf">
        <div>
          <div className="titelzeile"><h1 className="pagetitle">Anträge</h1></div>
          <p className="unterzeile">
            {offenePersonen === 0
              ? "Gerade wartet kein Antrag"
              : offenePersonen === 1
                ? "1 Mensch möchte Mitglied werden"
                : `${offenePersonen} Menschen möchten Mitglied werden`}
          </p>
        </div>
        <div className="kopf-aktionen">
          <Link className="knopf leise" href="/antrag" target="_blank">Formular ansehen</Link>
        </div>
      </header>

      <nav className="ansichten" aria-label="Filter">
        {FILTER.map((f) => (
          <Link key={f.wert} href={`/admin/mitglieder/antraege?filter=${f.wert}`} aria-current={f.wert === wert ? "true" : undefined}>
            {f.label}
            <span className="zahl tnum">{zahl[f.wert]}</span>
          </Link>
        ))}
      </nav>

      <AntragsAkte key={`${wert}:${auswahl?.antrag_id ?? ""}`} filter={wert} antraege={antraege} akte={akte} beitragsarten={beitragsarten} alleArten={alleArten} />
    </div>
  );
}
