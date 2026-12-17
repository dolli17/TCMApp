import {
  LK_FELD_LABEL,
  LK_FELD_HINWEIS,
  LK_WICHTIG_TEXT,
  meinProfilLesen,
  tennisKurzfassung,
  translateDbError,
} from "@tcm/core";
import { handelnAbgelehntBehandeln, kontoBasis, supabaseFuerPerson } from "@/lib/person";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Stammdatenkarte, type Feld } from "@/components/Stammdatenkarte";
import { tennisAngabenSpeichern } from "../aktionen";

export const dynamic = "force-dynamic";

/**
 * Tennis - LK und nuLiga-ID nach dem Onboarding (Vereinsentscheidung vom
 * 02.11.2026). Dieselben Felder wie der Onboarding-Schritt; gelesen über
 * mein_profil(), geschrieben über person_aendern.
 */
export default async function TennisSeite() {
  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("mein_profil");
  await handelnAbgelehntBehandeln(error);
  const tennis = error ? null : meinProfilLesen(data);

  const fremd = (await kontoBasis()) !== "/konto";
  const felder: Feld[] = tennis
    ? [
        { name: "lk", halb: true, label: LK_FELD_LABEL, art: "text", wert: tennis.lk, hinweis: fremd ? "Ohne offizielle LK bitte schätzen. 1 ist die beste, 25 die schwächste." : LK_FELD_HINWEIS },
        { name: "nuliga_id", halb: true, label: "nuLiga-ID", art: "text", wert: tennis.nuliga_id },
      ]
    : [];

  return (
    <KontoUnterseite pfad="/konto/tennis" zuProfil titel="Tennis" text={fremd ? "Die LK bestimmt, welche Mitspielersuchen sichtbar sind." : LK_WICHTIG_TEXT}>
      {error && (
        <Fehlerzustand kompakt titel="Die Tennisangaben ließen sich nicht laden." text={translateDbError(error)} />
      )}
      {tennis && (
        <>
          {/* Entwurf "Tennis": der Stand groß in einer Karte, darunter die Felder */}
          <p className="karte stand-karte" data-testid="tennis-stand">
            <span className="kicker">Aktuell: </span>
            <b className="dpl">{tennisKurzfassung(tennis)}</b>
          </p>
          <Stammdatenkarte titel="Tennis" ohneTitel hauptaktion felder={felder} aktion={tennisAngabenSpeichern} />
        </>
      )}
    </KontoUnterseite>
  );
}
