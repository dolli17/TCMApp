import type { ReactNode } from "react";
import { translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungsFormular } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

/** Präfixe, die eine eigene Einstellungsseite haben. Alles andere landet unter „Allgemein“. */
export const BEKANNTE_PRAEFIXE = ["booking", "drinks", "fees", "sepa", "work_duty", "notifications"];

/**
 * Eine Einstellungsseite aus Gruppen von Werten (settings), je Präfix eine
 * Gruppe. Gespeichert wird mit einem Knopf, nur was sich geändert hat.
 */
export async function EinstellungsSeite({ titel, unterzeile, gruppen, sonstige, vorher }: {
  titel: string;
  unterzeile: string;
  gruppen: { praefix: string; titel: string; text: string }[];
  /** Auch Werte ohne bekannten Präfix zeigen (Allgemein) */
  sonstige?: boolean;
  vorher?: ReactNode;
}) {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("settings")
    .select("key, value, value_type, label, description, updated_at")
    .order("key");
  if (error) return <Fehlerzustand text={translateDbError(error)} />;
  const alle = data ?? [];
  const bekannt = new Set([...BEKANNTE_PRAEFIXE, ...gruppen.map((g) => g.praefix)]);

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel={titel} unterzeile={unterzeile} />
      {vorher}
      <EinstellungsFormular
        gruppen={[
          ...gruppen.map((g) => ({ titel: g.titel, text: g.text, eintraege: alle.filter((e) => e.key.startsWith(`${g.praefix}.`)) })),
          ...(sonstige
            ? [{ titel: "Weitere", text: "Werte ohne festen Ort.", eintraege: alle.filter((e) => !bekannt.has(e.key.split(".")[0] ?? "")) }]
            : []),
        ].filter((g) => g.eintraege.length > 0)}
      />
    </div>
  );
}
