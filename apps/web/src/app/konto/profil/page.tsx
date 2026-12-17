import { meinProfilLesen } from "@tcm/core";
import { handelndePerson, handelnAbgelehntBehandeln, supabaseFuerPerson } from "@/lib/person";
import { ichHolen } from "@/lib/supabase/server";
import { Gruppe } from "@/components/Gruppe";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Stammdatenkarte } from "@/components/Stammdatenkarte";
import { ThemeUmschalter } from "@/components/ThemeUmschalter";
import { ZugangPausieren } from "@/components/ZugangPausieren";
import { kindZugangEinrichten } from "../aktionen";

export const dynamic = "force-dynamic";

/**
 * Einstellungen. Die Seite trägt den Namen der Person
 * (docs/begriffe.md, „Konto“) (docs/design/ios-stil.md, Abschnitt 4;
 * TCM-42). Hinter der Profilzeile des Kontos, wie die Apple-ID-Seite in den
 * Einstellungen von iOS.
 *
 * Handelt ein Elternteil für ein minderjähriges Kind, steht hier auch der
 * Zugang des Kindes: ohne eigenen Zugang die Adresse, an die die Einladung
 * geht (kind_zugang_vorbereiten, danach kind_einladen).
 */
export default async function ProfilSeite() {
  const angemeldet = await ichHolen();
  const handelnd = angemeldet ? await handelndePerson(angemeldet.ich) : null;
  const name = [handelnd?.vorname, handelnd?.nachname].filter(Boolean).join(" ") || "Konto";
  const fuerKind = Boolean(handelnd && handelnd.id !== angemeldet?.ich.person?.id && handelnd.minderjaehrig);

  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("mein_profil");
  await handelnAbgelehntBehandeln(error);
  const profil = error ? null : meinProfilLesen(data);

  return (
    <KontoUnterseite zuProfil pfad="/konto/profil" titel={name}>
      {fuerKind && profil && (
        <Gruppe kopf={`Zugang für ${profil.vorname}`} id="h-kind-zugang" als="div">
          {profil.hat_zugang ? (
            <ZugangPausieren vorname={profil.vorname} pausiert={Boolean(profil.zugang_pausiert_am)} />
          ) : (
            <Stammdatenkarte
              titel={`Zugang für ${profil.vorname}`}
              ohneTitel
              text={`Mit einem eigenen Zugang meldet sich ${profil.vorname} selbst an. Die Einladung geht an diese Adresse.`}
              felder={[{ name: "email", label: "E-Mail", art: "email", wert: profil.email }]}
              aktion={kindZugangEinrichten}
              knopfText="Einladung senden"
            />
          )}
        </Gruppe>
      )}

      <Gruppe kopf="Einstellungen" id="h-einstellungen" als="div">
        <div className="erscheinungsbild-zeile">
          <span className="titel" id="erscheinungsbild-titel">Erscheinungsbild</span>
          <span className="beschreibung">Hell, dunkel oder so, wie dein Gerät eingestellt ist.</span>
          <ThemeUmschalter />
        </div>
      </Gruppe>
    </KontoUnterseite>
  );
}
