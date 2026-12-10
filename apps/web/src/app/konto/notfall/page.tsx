import { meinProfilLesen, translateDbError } from "@tcm/core";
import { handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Stammdatenkarte, type Feld } from "@/components/Stammdatenkarte";
import { notfallkontaktSpeichern } from "../aktionen";

export const dynamic = "force-dynamic";

/** Notfallkontakt (mein_profil, gespeichert über person_aendern), für die gewählte Person. */
export default async function NotfallkontaktSeite() {
  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("mein_profil");
  await handelnAbgelehntBehandeln(error);
  const ich = error ? null : meinProfilLesen(data);

  const felder: Feld[] = ich
    ? [
        { name: "notfall_name", label: "Name", art: "text", wert: ich.notfall_name },
        { name: "notfall_telefon", label: "Telefon", art: "tel", wert: ich.notfall_telefon },
        {
          name: "notfall_beziehung",
          label: "Verhältnis",
          art: "text",
          wert: ich.notfall_beziehung,
          hinweis: "z. B. Mutter, Ehepartner",
        },
      ]
    : [];

  return (
    <KontoUnterseite pfad="/konto/notfall" zuProfil titel="Notfallkontakt" text="Wen sollen wir anrufen, wenn auf der Anlage etwas passiert?">
      {error && <Fehlerzustand kompakt titel="Der Notfallkontakt ließ sich nicht laden." text={translateDbError(error)} />}
      {ich && (
        <Stammdatenkarte
          titel="Notfallkontakt"
          ohneTitel
          hauptaktion
          felder={felder}
          aktion={notfallkontaktSpeichern}
        />
      )}
    </KontoUnterseite>
  );
}
