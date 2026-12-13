import type { ReactNode } from "react";
import { einstellungenGruppieren, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { einstellungenLaden } from "@/lib/einstellungen";
import { EinstellungsFormular } from "@/components/EinstellungsGruppe";
import { EinstellungenKopf } from "@/components/EinstellungenNav";
import { Fehlerzustand } from "@/components/Fehlerzustand";

/**
 * Gruppen des Kerns (EINSTELLUNGS_GRUPPEN), die eine eigene Seite haben. Was
 * sonst noch kommt, landet unter „Allgemein“.
 */
export const EIGENE_SEITE = ["buchung", "einzug", "sepa", "getraenke", "arbeitsdienst"];

/**
 * Eine Einstellungsseite aus Gruppen von Werten, je Gruppe des Kerns eine
 * Karte (einstellungenGruppieren). Gespeichert wird mit einem Knopf, nur was
 * sich geändert hat.
 */
export async function EinstellungsSeite({ titel, unterzeile, gruppen, sonstige, vorher }: {
  titel: string;
  unterzeile: string;
  /** Gruppen des Kerns mit dem Satz, der darunter steht */
  gruppen: { id: string; text: string }[];
  /** Auch Gruppen zeigen, die keine eigene Seite und keinen Satz haben (Allgemein) */
  sonstige?: boolean;
  vorher?: ReactNode;
}) {
  const supabase = await createServerSupabase();
  const { zeilen, error } = await einstellungenLaden(supabase);
  if (error) return <Fehlerzustand text={translateDbError(error)} />;
  const alle = einstellungenGruppieren(zeilen);
  const genannt = new Set(gruppen.map((g) => g.id));

  return (
    <div className="verwaltung einstellungen-seite">
      <EinstellungenKopf titel={titel} unterzeile={unterzeile} />
      {vorher}
      <EinstellungsFormular
        gruppen={[
          ...gruppen.flatMap((g) => {
            const gefunden = alle.find((a) => a.id === g.id);
            return gefunden ? [{ titel: gefunden.titel, text: g.text, eintraege: gefunden.zeilen }] : [];
          }),
          ...(sonstige
            ? alle
              .filter((a) => !genannt.has(a.id) && !EIGENE_SEITE.includes(a.id))
              .map((a) => ({ titel: a.titel, text: "Werte ohne festen Ort.", eintraege: a.zeilen }))
            : []),
        ]}
      />
    </div>
  );
}
