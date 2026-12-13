import { KONTO_LOESCHEN_TEXT, KUENDIGUNG_TEXT } from "@tcm/core";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { familienPerson, handelndePerson, kontoBasis } from "@/lib/person";
import { kontoLink } from "@/lib/konto-link";
import { ichHolen } from "@/lib/supabase/server";
import { KontoReiter, ProfilNav, type KontoReiterName } from "@/components/KontoReiter";

/**
 * Kopf einer Unterseite des Kontos: zurück zum Konto (oder mit `zuProfil`
 * zum Profil, wo Persönliches und Einstellungen stehen; TCM-42), darunter der Titel und
 * gegebenenfalls ein Satz dazu. Die Karte darunter wiederholt den Titel nicht
 * (U56) - sie bekommt `ohneTitel`.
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
  // Zurück geht es zu der Seite, die den Namen der Person trägt
  // (docs/begriffe.md); handelt ein Elternteil für sein Kind, ist es dessen Name.
  // Wer nur zahlt, hat hier nur die Abrechnung: dann deren Name, zurück geht
  // es ins eigene Konto.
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
        {zuProfil ? (
          <ZurueckKnopf href={kontoLink(basis, "/konto/profil")} label={`Zurück zu ${name}`} />
        ) : (
          <ZurueckKnopf
            href={nurAbrechnung ? "/konto" : basis}
            label={andere && !nurAbrechnung ? `Zurück zum Konto von ${andere.vorname}` : "Zurück zum Konto"}
          />
        )}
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
          <div className="profil-inhalt">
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
