import { KONTO_LOESCHEN_TEXT, KUENDIGUNG_TEXT } from "@tcm/core";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { ichHolen } from "@/lib/supabase/server";
import { KontoReiter, ProfilNav, type KontoReiterName } from "@/components/KontoReiter";

/** Unterseiten führen immer zur Übersicht des Kontos zurück. */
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
  const endeText = angemeldet?.ich.mitglied ? KUENDIGUNG_TEXT.titel : KONTO_LOESCHEN_TEXT.titel;
  const aktiv: KontoReiterName = reiter ?? (zuProfil ? "profil" : "uebersicht");
  const kopf = (
    <header className="unterseite-kopf">
      <div className="titel-mit-zurueck">
        <ZurueckKnopf href="/konto" label="Zurück zum Konto" />
        <h1 className="pagetitle">{titel}</h1>
      </div>
      {text && <p className="unterzeile">{text}</p>}
    </header>
  );
  return (
    <div className={`konto-unterseite neu reiter-${aktiv}${zuProfil ? " mit-profil-nav" : ""}`} data-pfad={pfad}>
      <KontoReiter aktiv={aktiv} />
      {zuProfil ? (
        <div className="profil-rahmen">
          <ProfilNav aktiv={pfad ?? ""} endeText={endeText} />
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
