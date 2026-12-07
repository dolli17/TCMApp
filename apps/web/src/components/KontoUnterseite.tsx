import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { getCurrentMember } from "@/lib/supabase/server";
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
  // Zurück geht es zu der Seite, die den Namen des Mitglieds trägt (docs/begriffe.md).
  const angemeldet = zuProfil ? await getCurrentMember() : null;
  const name = [angemeldet?.member?.first_name, angemeldet?.member?.last_name].filter(Boolean).join(" ") || "Zurück";
  const aktiv: KontoReiterName = reiter ?? (zuProfil ? "profil" : "uebersicht");
  const kopf = (
    <header className="unterseite-kopf">
      <div className="titel-mit-zurueck">
        {zuProfil ? (
          <ZurueckKnopf href="/konto/profil" label={`Zurück zu ${name}`} />
        ) : (
          <ZurueckKnopf href="/konto" label="Zurück zum Konto" />
        )}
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
          <ProfilNav aktiv={pfad ?? ""} />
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
