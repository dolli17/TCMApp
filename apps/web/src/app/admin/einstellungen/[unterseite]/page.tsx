import { notFound } from "next/navigation";
import { EINSTELLUNGS_UNTERSEITEN, einstellungenDerUnterseite, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungsFormular } from "@/components/EinstellungsGruppe";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";

export const dynamic = "force-dynamic";

/**
 * Eine Unterseite der Einstellungen mit den Werten ihrer Gruppe (TCM-72),
 * etwa /admin/einstellungen/arbeitsdienst. Welche Schlüssel dazugehören,
 * steht in @tcm/core (EINSTELLUNGS_UNTERSEITEN).
 *
 * Ein Formular, ein Knopf (U12): gespeichert wird nur, was sich geändert hat.
 */
export default async function EinstellungsUnterseite({ params }: { params: Promise<{ unterseite: string }> }) {
  const { unterseite } = await params;
  const seite = EINSTELLUNGS_UNTERSEITEN.find((s) => s.slug === unterseite);
  if (!seite) notFound();

  const supabase = await createServerSupabase();
  const { data, error } = await supabase
    .from("settings")
    .select("key, value, value_type, label, description, updated_at")
    .order("key");

  if (error) {
    return <Fehlerzustand text={translateDbError(error)} />;
  }

  const eintraege = einstellungenDerUnterseite(seite.slug, data ?? []);

  return (
    <div className="verwaltung">
      <VerwaltungsKopf
        titel={seite.titel}
        zurueck={{ href: "/admin/einstellungen", text: "Einstellungen" }}
        unterzeile={seite.text}
      />
      {eintraege.length > 0 ? (
        <EinstellungsFormular gruppen={[{ titel: seite.titel, text: seite.text, eintraege }]} />
      ) : (
        <Leerzustand text="Hier ist nichts einzustellen." />
      )}
    </div>
  );
}
