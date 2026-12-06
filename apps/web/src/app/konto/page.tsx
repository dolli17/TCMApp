import Link from "next/link";
import {
  abrechnungKurz,
  formatCents,
  ruecklastschriftText,
  sumOpenDrinks,
  translateDbError,
  KONTOLOESCHUNG_TEXT,
} from "@tcm/core";
import {
  mannschaftKurzfassung, meineMannschaftLesen, tennisKurzfassung, type OnboardingZustand,
} from "@tcm/core";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { KontoReiter } from "@/components/KontoReiter";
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

  const [forderungenRes, arbeitsdienstRes, ichRes, mitgliedschaftRes, getraenkeRes, onboardingRes, mannschaftRes, einladungenRes, mandatRes, notfallRes] = await Promise.all([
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
    supabase.rpc("my_onboarding"),
    supabase.rpc("meine_mannschaft"),
    supabase.rpc("meine_mannschaft_einladungen"),
    meineId
      ? supabase.from("sepa_mandates").select("status").eq("member_id", meineId).eq("status", "active").limit(1).maybeSingle()
      : Promise.resolve({ data: null }),
    meineId
      ? supabase.from("members").select("emergency_contact_name").eq("id", meineId).maybeSingle()
      : Promise.resolve({ data: null }),
  ]);
  const tennis = onboardingRes.error ? undefined : tennisKurzfassung((onboardingRes.data as unknown as OnboardingZustand | null)?.tennis);
  const mannschaft = mannschaftRes.error ? null : meineMannschaftLesen(mannschaftRes.data);
  const einladungen = einladungenRes.error ? 0 : (einladungenRes.data ?? []).length;
  const mannschaftText = mannschaft || einladungen ? mannschaftKurzfassung(mannschaft, einladungen) : null;
  const naechsterEinzug = (forderungenRes.data ?? [])
    .filter((f) => f.status === "notified" && f.due_date)
    .map((f) => f.due_date as string)
    .sort()[0];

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

  const einzugText = naechsterEinzug
    ? `Einzug am ${naechsterEinzug.slice(8, 10)}.${naechsterEinzug.slice(5, 7)}. per Lastschrift`
    : mandatRes.data ? "Per Lastschrift beim nächsten Einzug" : "Ohne Mandat: bitte überweisen";

  return (
    <div className="konto neu konto-uebersicht">
      <h1 className="sr-only">Konto</h1>
      <KontoReiter aktiv="uebersicht" />

      <div className="konto-spalten">
      <div className="konto-links">
      {/* --- Profil (Board Konto: Avatar mit Stift, Name, Marken) ----------- */}
      <section className="konto-profil" aria-label="Profil">
        <Link href="/konto/profil" className="konto-avatar">
          <span aria-hidden="true">{initialen}</span>
          {/* Name als verborgener Text statt aria-label: die Initialen sind
              zu sehen, ein abweichendes aria-label widerspräche ihnen (WCAG 2.5.3). */}
          <span className="sr-only">Persönliches und Einstellungen</span>
          <span className="stift" aria-hidden="true">
            <svg viewBox="0 0 24 24"><path d="M4 20h4L19 9l-4-4L4 16zM14 6l4 4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" /></svg>
          </span>
        </Link>
        <div>
          <h2>{vorname} {nachname}</h2>
          {marken.length > 0 && <p>{marken.join(" · ")}</p>}
        </div>
      </section>

      {/* --- Abrechnung als blaue Karte ------------------------------------ */}
      <section className="konto-geld" aria-labelledby="h-abrechnung">
        <h2 className="sr-only" id="h-abrechnung">Abrechnung</h2>
        {forderungenFehler ? (
          <Fehlerzustand
            kompakt
            titel="Deine Abrechnung ließ sich nicht laden."
            text={translateDbError(forderungenFehler)}
          />
        ) : abrechnung.art === "stand" ? (
          <>
            {zurueckText && <p className="geld-zurueck" role="status">{zurueckText}</p>}
            <p className="geld-kicker">{abrechnung.posten === 0 ? "Nichts offen" : `Offen · ${postenText(abrechnung.posten)}`}</p>
            <p className="geld-summe tnum">{formatCents(abrechnung.summeCents)}</p>
            {abrechnung.posten > 0 && <p className="geld-einzug">{einzugText}</p>}
            <Link href="/konto/abrechnung" className="geld-knopf">Abrechnung ansehen</Link>
          </>
        ) : null}
      </section>

      {/* --- Arbeitsdienst ------------------------------------------------- */}
      {arbeitsdienstRes.error ? (
        <Fehlerzustand
          kompakt
          titel="Dein Arbeitsdienst ließ sich nicht laden."
          text={translateDbError(arbeitsdienstRes.error)}
        />
      ) : stand && dienst ? (
        <nav aria-label="Arbeitsdienst">
          <Link href="/verein/arbeitsdienst" className="konto-dienst">
            <span className="dienst-kicker">Arbeitsdienst {dienst.year}</span>
            <b className="tnum">
              {stand.soll > 0 ? `${stand.wert.replace(" h", "").replace(" / ", " von ")} Stunden` : stand.wert}
            </b>
            {stand.soll > 0 && <DienstBalken ist={stand.ist} soll={stand.soll} />}
            <ZeilenPfeil />
            <span className="sr-only">{stand.text}</span>
          </Link>
        </nav>
      ) : null}
      </div>

      <div className="konto-rechts">
      <Gruppe kopf="Persönlich" id="h-persoenlich" als="nav" label="Persönlich">
        <GruppenZeile href="/konto/daten" titel="Meine Daten" kachel={<IconKachel><KontoSymbol name="person" /></IconKachel>} />
        <GruppenZeile href="/konto/notfall" titel="Notfallkontakt" wert={notfallRes.data?.emergency_contact_name || undefined} kachel={<IconKachel><KontoSymbol name="notfall" /></IconKachel>} />
        <GruppenZeile href="/konto/tennis" titel="Tennis" wert={tennis || undefined} kachel={<IconKachel><KontoSymbol name="tennis" /></IconKachel>} />
        {mannschaftText && (
          <GruppenZeile href="/konto/mannschaft" titel="Mannschaft" wert={mannschaftText} kachel={<IconKachel><KontoSymbol name="mannschaft" /></IconKachel>} />
        )}
        <GruppenZeile href="/konto/bank" titel="Bankverbindung & Mandat" wert={mandatRes.data ? "Mandat aktiv" : "kein Mandat"} kachel={<IconKachel><KontoSymbol name="karte" /></IconKachel>} />
        <GruppenZeile href="/konto/einwilligungen" titel="Einwilligungen" kachel={<IconKachel><KontoSymbol name="hand" /></IconKachel>} />
        <GruppenZeile href="/konto/profil" titel="Einstellungen" kachel={<IconKachel><KontoSymbol name="halbkreis" /></IconKachel>} />
      </Gruppe>

      <Gruppe kopf="Rechtliches" id="h-rechtliches" als="nav" label="Rechtliches">
        <GruppenZeile href="/datenschutz" titel="Datenschutz" kachel={<IconKachel ton="leise"><KontoSymbol name="schloss" /></IconKachel>} />
        <GruppenZeile href="/satzung" titel="Satzung" kachel={<IconKachel ton="leise"><KontoSymbol name="info" /></IconKachel>} />
        <GruppenZeile href="/beitragsordnung" titel="Beitragsordnung" kachel={<IconKachel ton="leise"><KontoSymbol name="info" /></IconKachel>} />
        <GruppenZeile href="/impressum" titel="Impressum" kachel={<IconKachel ton="leise"><KontoSymbol name="info" /></IconKachel>} />
      </Gruppe>

      <div className="konto-fuss">
        <section className="gruppen-abschnitt" aria-label="Abmelden">
          <div className="gruppe abmelden-gruppe">
            <AbmeldeKnopf alsZeile />
          </div>
        </section>
        {/* Abgesetzt, damit niemand sie beim Abmelden streift (U44). */}
        <nav aria-label={KONTOLOESCHUNG_TEXT.titel}>
          <Link href="/konto/loeschen" className="konto-kuendigen">{KONTOLOESCHUNG_TEXT.titel}</Link>
        </nav>
      </div>
      </div>
      </div>
    </div>
  );
}
