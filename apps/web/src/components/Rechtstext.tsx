import { notFound } from "next/navigation";
import { MarkdownText } from "@/components/MarkdownText";
import { Rechtsseite } from "@/components/Rechtsseite";
import { createServerSupabase } from "@/lib/supabase/server";

export type RechtstextCode = "satzung" | "beitragsordnung" | "datenschutz";

const DATUM = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", year: "numeric" });

/**
 * Die aktive Fassung eines Rechtstexts (Tabelle rechtstexte, je Code
 * höchstens eine aktive). Öffentlich lesbar: Besucher sehen die aktive
 * Fassung (RLS rechtstexte_lesen_besucher), eine RPC dafür gibt es nicht.
 */
export async function ladeRechtstext(code: RechtstextCode) {
  const supabase = await createServerSupabase();
  const { data } = await supabase
    .from("rechtstexte")
    .select("code, fassung, titel, text_md, gueltig_ab")
    .eq("code", code)
    .eq("aktiv", true)
    .maybeSingle();
  return data;
}

/** „Version 2, gültig ab 01.10.2026“ */
export function fassung(d: { fassung: number; gueltig_ab: string }): string {
  return `Version ${d.fassung}, gültig ab ${DATUM.format(new Date(`${d.gueltig_ab}T12:00:00`))}`;
}

/** Satzung oder Beitragsordnung als öffentliche Seite. */
export async function RechtstextSeite({ code, unterzeile }: { code: RechtstextCode; unterzeile: string }) {
  const d = await ladeRechtstext(code);
  if (!d) notFound();

  return (
    <Rechtsseite pfad={`/${code}` as "/satzung" | "/beitragsordnung"} titel={`${d.titel}.`} unterzeile={unterzeile} fassung={fassung(d)}>
      <MarkdownText md={d.text_md} ohneTitel />
    </Rechtsseite>
  );
}
