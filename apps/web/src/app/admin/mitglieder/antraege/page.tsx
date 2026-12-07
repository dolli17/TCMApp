import Link from "next/link";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { AntragsAkte, type Antrag } from "@/components/AntragsAkte";
import { ladeBeitragsarten } from "@/lib/beitragsarten";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

/** Die Ansichten über der Liste (Board VwAntraege), je mit Anzahl */
const FILTER = [
  { wert: "neu", status: "new", label: "Neu" },
  { wert: "aufgenommen", status: "accepted", label: "Aufgenommen" },
  { wert: "abgelehnt", status: "declined", label: "Abgelehnt" },
  { wert: "spam", status: "spam", label: "Spam" },
] as const;
/** Alte Adressen (?filter=offen|erledigt|alle) führen weiter zum Ziel. */
const ALT: Record<string, string> = { offen: "neu", erledigt: "abgelehnt", alle: "neu" };

/**
 * Die Aufnahmeanträge (Board VwAntraege): Liste, Antrag und Entscheidung
 * nebeneinander. Das öffentliche Formular steht unter /antrag.
 */
export default async function AntraegeSeite({ searchParams }: { searchParams: Promise<{ filter?: string }> }) {
  const { filter } = await searchParams;
  const wert = FILTER.find((f) => f.wert === (ALT[filter ?? ""] ?? filter))?.wert ?? "neu";
  const status = FILTER.find((f) => f.wert === wert)!.status;
  const supabase = await createServerSupabase();
  const jahr = Number(new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin", year: "numeric" }).format(new Date()));

  const [antraegeRes, zahlenRes, beitragsarten] = await Promise.all([
    supabase
      .from("membership_applications")
      .select(
        "id, first_name, last_name, salutation, gender, birthday, email, phone, mobile, street, postcode, city, emergency_contact_name, emergency_contact_phone, guardian_name, guardian_email, desired_fee_type_id, attribute_choices, message, status, possible_duplicate, submitted_at",
      )
      .eq("status", status)
      // Neue der Reihe nach (der älteste zuerst), erledigte die jüngsten zuerst
      .order("submitted_at", { ascending: status !== "new" ? false : true })
      .limit(200),
    supabase.from("membership_applications").select("status").limit(5000),
    ladeBeitragsarten(supabase),
  ]);

  if (antraegeRes.error) return <Fehlerzustand text={translateDbError(antraegeRes.error)} />;

  const antraege = (antraegeRes.data ?? []) as unknown as Antrag[];
  const zahl = (s: string) => (zahlenRes.data ?? []).filter((a) => a.status === s).length;
  const neu = zahl("new");

  return (
    <div className="verwaltung antraege-neu">
      <header className="verwaltung-kopf">
        <div>
          <div className="titelzeile"><h1 className="pagetitle">Anträge</h1></div>
          <p className="unterzeile">
            {neu === 0 ? "Gerade wartet kein Antrag" : neu === 1 ? "1 Mensch möchte Mitglied werden" : `${neu} Menschen möchten Mitglied werden`}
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
            <span className="zahl tnum">{zahl(f.status)}</span>
          </Link>
        ))}
      </nav>

      <AntragsAkte key={wert} antraege={antraege} beitragsarten={beitragsarten} jahr={jahr} />
    </div>
  );
}
