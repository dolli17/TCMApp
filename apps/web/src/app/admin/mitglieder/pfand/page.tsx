import { translateDbError } from "@tcm/core";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { PfandHinweise } from "@/components/PfandHinweise";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { createServerSupabase } from "@/lib/supabase/server";

export const dynamic = "force-dynamic";

/**
 * Schlüsselpfand (TCM-134): Wem der Verein noch Pfand zurückzahlen oder von
 * wem er noch einen Schlüssel zurückfordern muss. Hierher führt die Aufgabe
 * auf der Startseite der Verwaltung.
 */
export default async function PfandSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("pfand_hinweise");

  return (
    <div className="verwaltung">
      <VerwaltungsKopf
        titel="Schlüsselpfand"
        unterzeile="Pfand zurückzahlen oder Schlüssel zurückfordern, danach hier abhaken"
        zurueck={{ href: "/admin/mitglieder", text: "Mitglieder" }}
      />
      {error ? <Fehlerzustand text={translateDbError(error)} /> : <PfandHinweise hinweise={data ?? []} />}
    </div>
  );
}
