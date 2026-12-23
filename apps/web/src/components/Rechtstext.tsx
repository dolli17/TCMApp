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
  const { data, error } = await supabase
    .from("rechtstexte")
    .select("code, fassung, titel, text_md, gueltig_ab")
    .eq("code", code)
    .eq("aktiv", true)
    .maybeSingle();
  // „Kein Text“ und „nicht erreichbar“ sind zweierlei: Sonst stünde bei einer
  // Störung der Entwurf oder „nicht gefunden“ statt der geltenden Fassung.
  if (error) throw new Error(`Rechtstext ${code}: ${error.message}`);
  return data;
}

/** „Fassung 2, gültig ab 01.10.2026“ */
export function fassung(d: { fassung: number; gueltig_ab: string }): string {
  return `Fassung ${d.fassung}, gültig ab ${DATUM.format(new Date(`${d.gueltig_ab}T12:00:00`))}`;
}

/** Satzung, Beitragsordnung oder Datenschutz als öffentliche Seite. */
export async function RechtstextSeite({ code, unterzeile, text }: {
  code: RechtstextCode;
  unterzeile: string;
  /** Schon geladen, sonst lädt die Seite selbst. */
  text?: Awaited<ReturnType<typeof ladeRechtstext>>;
}) {
  const d = text ?? await ladeRechtstext(code);
  if (!d) notFound();

  return (
    <Rechtsseite pfad={`/${code}` as `/${RechtstextCode}`} titel={`${d.titel}.`} unterzeile={unterzeile} fassung={fassung(d)}>
      <MarkdownText md={d.text_md} ohneTitel />
    </Rechtsseite>
  );
}
