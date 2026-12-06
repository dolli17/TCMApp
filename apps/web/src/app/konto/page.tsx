import Link from "next/link";
import {
  abrechnungKurz,
  formatCents,
  ruecklastschriftText,
  sumOpenDrinks,
  translateDbError,
  KONTOLOESCHUNG_TEXT,
} from "@tcm/core";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { dienstStand, postenText } from "@/lib/konto";
import { AbmeldeKnopf } from "@/components/AbmeldeKnopf";
import { DienstBalken } from "@/components/DienstBalken";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Gruppe, GruppenZeile, IconKachel, ZeilenPfeil } from "@/components/Gruppe";
import { KontoSymbol } from "@/components/KontoSymbole";

export const dynamic = "force-dynamic";

/**
 * Konto (docs/design/ios-stil.md, Abschnitt 4; Gegenstück zu
 * `KontoBildschirm` in iOS; TCM-42)
 *
 * Oben die Profilzeile; sie führt zu Persönlich und Einstellungen
 * (/konto/profil). Darunter die Abrechnung als eine Zeile „Offen · N Posten“
 * (führt zu den Posten), der Arbeitsdienst mit Balken (führt in den Reiter
 * im Verein), Datenschutz und Impressum, Abmelden und abgesetzt die
 * Kündigung.
 *
 * Jede Quelle lädt für sich: schlägt eine fehl, zeigt nur ihr Abschnitt den
 * Fehler.
 */
export default async function KontoSeite() {
  const supabase = await createServerSupabase();
  const angemeldet = await getCurrentMember();
  const meineId = angemeldet?.member?.id;

  const [forderungenRes, arbeitsdienstRes, ichRes, mitgliedschaftRes, getraenkeRes] = await Promise.all([
    supabase.rpc("my_charges"),
    supabase.rpc("my_work_duty", {}),
    meineId
      ? supabase.from("members").select("first_name, last_name, is_team_captain, teams(name)").eq("id", meineId).maybeSingle()
      : Promise.resolve({ data: null }),
    meineId
      ? supabase
          .from("memberships")
          .select("started_on")
          .eq("member_id", meineId)
          .eq("status", "active")
          .order("started_on", { ascending: false })
          .limit(1)
          .maybeSingle()
      : Promise.resolve({ data: null }),
    supabase.rpc("my_drink_purchases"),
  ]);

  // Eine gescheiterte Abfrage ist nicht "Nichts offen" (B14) und auch keine
  // Teilsumme: dann steht nur der Fehler da.
  const forderungenFehler = forderungenRes.error ?? getraenkeRes.error;
  const abrechnung = abrechnungKurz({
    fehler: Boolean(forderungenFehler),
    forderungen: forderungenRes.data ?? [],
    getraenkeLaufendCents: sumOpenDrinks(getraenkeRes.data ?? []),
  });
  const zurueckText = abrechnung.art === "stand" ? ruecklastschriftText(abrechnung.zurueck) : null;

  const dienst = arbeitsdienstRes.data?.[0];
  const stand = dienst ? dienstStand(dienst) : null;

  const ich = ichRes.data;
  const vorname = ich?.first_name ?? angemeldet?.member?.first_name ?? "";
  const nachname = ich?.last_name ?? angemeldet?.member?.last_name ?? "";
  const initialen = `${vorname.charAt(0)}${nachname.charAt(0)}`.toUpperCase();
  const seit = mitgliedschaftRes.data?.started_on?.slice(0, 4);
  const marken = [
    seit && `Mitglied seit ${seit}`,
    ich?.teams?.name,
    ich?.teams && ich.is_team_captain && "Mannschaftsführer",
  ].filter(Boolean);

  return (
    <div className="konto neu">
      <header className="plan-kopf plaetze-kopf konto-kopf">
        <div className="kopf-text">
          <h1 className="pagetitle">Konto</h1>
          <p className="unterzeile">Persönliches und Einstellungen</p>
        </div>
      </header>

      {/* Am Rechner (Board Konto): links Profil, Abrechnung und Arbeitsdienst,
          rechts Rechtliches und Abmelden. Am Telefon untereinander wie in iOS. */}
      <div className="konto-spalten">
      <div className="konto-links">
      {/* --- Profilzeile --------------------------------------------------- */}
      <Gruppe als="nav" label="Profil">
        <Link href="/konto/profil" className="gruppen-zeile profil-zeile">
          <span className="avatar profil-avatar" aria-hidden="true">{initialen}</span>
          <span className="titel">
            <b>{vorname} {nachname}</b>
            {marken.length > 0 && <small>{marken.join(" · ")}</small>}
          </span>
          <span className="sr-only">Persönliches und Einstellungen</span>
          <ZeilenPfeil />
        </Link>
      </Gruppe>

      {/* --- Abrechnung ---------------------------------------------------- */}
      <Gruppe kopf="Abrechnung" id="h-abrechnung" als="div">
        {forderungenFehler && (
          <Fehlerzustand
            kompakt
            titel="Deine Abrechnung ließ sich nicht laden."
            text={translateDbError(forderungenFehler)}
          />
        )}
        {zurueckText && (
          <p className="gruppen-zeile zurueck-zeile" role="status">{zurueckText}</p>
        )}
        {abrechnung.art === "stand" && (
          <GruppenZeile
            href="/konto/abrechnung"
            kachel={
              <IconKachel ton={abrechnung.zurueck > 0 ? "gefahr" : "blau"}>
                <KontoSymbol name="euro" />
              </IconKachel>
            }
            titel={abrechnung.posten === 0 ? "Nichts offen" : "Offen"}
            unterzeile={abrechnung.posten > 0 ? postenText(abrechnung.posten) : undefined}
            wert={<span className="betrag tnum">{formatCents(abrechnung.summeCents)}</span>}
          />
        )}
      </Gruppe>

      {/* --- Arbeitsdienst ------------------------------------------------- */}
      {arbeitsdienstRes.error ? (
        <Gruppe kopf="Arbeitsdienst" id="h-arbeitsdienst" als="div">
          <Fehlerzustand
            kompakt
            titel="Dein Arbeitsdienst ließ sich nicht laden."
            text={translateDbError(arbeitsdienstRes.error)}
          />
        </Gruppe>
      ) : stand && dienst ? (
        <Gruppe kopf="Arbeitsdienst" id="h-arbeitsdienst" als="nav" label="Arbeitsdienst" fuss={stand.text}>
          <Link href="/verein/arbeitsdienst" className="gruppen-zeile dienst-zeile">
            <span className="dienst-zeile-kopf">
              <span className="titel">Stunden {dienst.year}</span>
              <span className="wert tnum">{stand.wert}</span>
              <ZeilenPfeil />
            </span>
            {stand.soll > 0 && <DienstBalken ist={stand.ist} soll={stand.soll} />}
          </Link>
        </Gruppe>
      ) : null}
      </div>

      <div className="konto-rechts">
      {/* --- Rechtliches --------------------------------------------------- */}
      <Gruppe als="nav" label="Rechtliches">
        <GruppenZeile
          href="/datenschutz"
          titel="Datenschutz"
          kachel={<IconKachel ton="leise"><KontoSymbol name="schloss" /></IconKachel>}
        />
        <GruppenZeile
          href="/impressum"
          titel="Impressum"
          kachel={<IconKachel ton="leise"><KontoSymbol name="info" /></IconKachel>}
        />
      </Gruppe>

      {/* --- Abmelden ------------------------------------------------------ */}
      <section className="gruppen-abschnitt" aria-label="Abmelden">
        <div className="gruppe abmelden-gruppe">
          <AbmeldeKnopf alsZeile />
        </div>
      </section>

      {/* Abgesetzt, damit niemand sie beim Abmelden streift (U44). */}
      <Gruppe als="nav" label={KONTOLOESCHUNG_TEXT.titel}>
        <GruppenZeile href="/konto/loeschen" titel={KONTOLOESCHUNG_TEXT.titel} gefahr />
      </Gruppe>
      </div>
      </div>
    </div>
  );
}
