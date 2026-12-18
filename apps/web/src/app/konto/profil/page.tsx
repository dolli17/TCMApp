import { ichHolen } from "@/lib/supabase/server";
import { Gruppe } from "@/components/Gruppe";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { ThemeUmschalter } from "@/components/ThemeUmschalter";

export const dynamic = "force-dynamic";

/**
 * Einstellungen. Die Seite trägt den Namen der Person
 * (docs/begriffe.md, „Konto“) (docs/design/ios-stil.md, Abschnitt 4;
 * TCM-42). Hinter der Profilzeile des Kontos, wie die Apple-ID-Seite in den
 * Einstellungen von iOS.
 */
export default async function ProfilSeite() {
  const person = (await ichHolen())?.ich.person;
  const name = [person?.vorname, person?.nachname].filter(Boolean).join(" ") || "Konto";

  return (
    <KontoUnterseite zuProfil pfad="/konto/profil" titel={name}>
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
