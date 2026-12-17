import { KONTO_LOESCHEN_TEXT, KUENDIGUNG_TEXT } from "@tcm/core";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { familienPerson, handelndePerson, kontoBasis } from "@/lib/person";
import { ichHolen } from "@/lib/supabase/server";
import { KontoReiter, ProfilNav, type KontoReiterName } from "@/components/KontoReiter";

/**
 * Unterseiten führen immer zur Übersicht der gewählten Person zurück.
 * Wer nur zahlt, kehrt aus der Abrechnung ins eigene Konto zurück.
 */
export async function KontoUnterseite({
  titel,
  text,
  zuProfil = false,
  reiter,
  pfad,
  children,
}: {
  /** Der Reiter im Kopf am Rechner; ohne Angabe „profil“ bei zuProfil */
  reiter?: KontoReiterName;
  /** Der eigene Pfad, damit links in der Profil-Navigation der Eintrag markiert ist */
  pfad?: string;
  titel: string;
  text?: string;
  /** Die Seite liegt hinter dem Profil (Persönlich, Einstellungen). */
  zuProfil?: boolean;
  children: React.ReactNode;
}) {
  const angemeldet = await ichHolen();
  const familie = angemeldet ? await familienPerson(angemeldet.ich) : null;
  const person = familie?.person ?? (angemeldet ? await handelndePerson(angemeldet.ich) : null);
  const basis = await kontoBasis(angemeldet?.ich);
  const andere = familie?.person ?? null;
  const nurAbrechnung = familie?.nurAbrechnung === true;
  const name = [person?.vorname, person?.nachname].filter(Boolean).join(" ") || "Zurück";
  const endeText = person?.mitglied ? KUENDIGUNG_TEXT.titel : KONTO_LOESCHEN_TEXT.titel;
  const aktiv: KontoReiterName = reiter ?? (zuProfil ? "profil" : "uebersicht");
  const kopf = (
    <header className="unterseite-kopf">
      <div className="titel-mit-zurueck">
        <ZurueckKnopf
          href={nurAbrechnung ? "/konto" : basis}
          label={andere && !nurAbrechnung ? `Zurück zum Konto von ${name}` : "Zurück zum Konto"}
        />
        {andere && pfad !== "/konto/profil" && <span className="konto-person">{name}</span>}
        <h1 className="pagetitle">{titel}</h1>
      </div>
      {text && <p className="unterzeile">{text}</p>}
    </header>
  );
  return (
    <div className={`konto-unterseite neu reiter-${aktiv}${zuProfil ? " mit-profil-nav" : ""}`} data-pfad={pfad}>
      <KontoReiter
        aktiv={aktiv}
        basis={basis}
        titel={andere ? `${nurAbrechnung ? "Abrechnung" : "Konto"} von ${andere.vorname}` : "Konto"}
        ohneReiter={nurAbrechnung}
      />
      {zuProfil ? (
        <div className="profil-rahmen">
          <ProfilNav aktiv={pfad ?? ""} endeText={endeText} basis={basis} />
          <div className="profil-inhalt kasten-felder">
            {kopf}
            {children}
          </div>
        </div>
      ) : (
        <>
          {kopf}
          {children}
        </>
      )}
    </div>
  );
}
