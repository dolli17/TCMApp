import { translateDbError } from "@tcm/core";
import { handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { MerkmaleKarte } from "@/components/MerkmaleKarte";

export const dynamic = "force-dynamic";

/**
 * Einwilligungen und was die Person sonst selbst pflegt, etwa die
 * E-Mail-Benachrichtigungen (meine_merkmale, für die gewählte Person).
 */
export default async function EinwilligungenSeite() {
  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("meine_merkmale");
  await handelnAbgelehntBehandeln(error);

  return (
    <KontoUnterseite pfad="/konto/einwilligungen"
      zuProfil
      titel="Einwilligungen"
      text="Du entscheidest, was der Verein darf. Jede Angabe gilt sofort und lässt sich jederzeit widerrufen."
    >
      {error ? (
        <Fehlerzustand kompakt titel="Deine Einwilligungen ließen sich nicht laden." text={translateDbError(error)} />
      ) : (
        <MerkmaleKarte zeilen={data ?? []} titel="Einwilligungen" ohneTitel nurSelbstpflege />
      )}
      <p className="beschreibung">Jede Änderung wird protokolliert und ist für den Vorstand einsehbar.</p>
    </KontoUnterseite>
  );
}
