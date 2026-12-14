import { sumOpenDrinks } from "@tcm/core";
import { Hochzaehlen } from "@/components/Hochzaehlen";
import { Leerzustand } from "@/components/Leerzustand";
import { nurFuerMitglieder } from "@/app/verein/mitglied";
import { FuerZeile } from "@/components/FuerZeile";
import { Getraenkekarte } from "@/components/Getraenkekarte";
import { Gruppe, IconKachel, ZeilenPfeil } from "@/components/Gruppe";
import { VereinSegmente } from "@/components/VereinSegmente";

export const dynamic = "force-dynamic";

/**
 * Getränke, ein Reiter von „Verein“ (docs/design/ios-stil.md, Abschnitt 4;
 * Gegenstück zu `GetraenkeAnsicht` in iOS)
 *
 * Oben „Dein Monat“ als eine Zeile mit der Summe; sie führt zu „Zuletzt“.
 * Darunter je Kategorie eine Gruppe mit Steppern, unten die Korbleiste.
 * „Zuletzt“ steht im Web auf derselben Seite unter der Karte, damit
 * Zurücknehmen und Hervorheben ohne Seitenwechsel bleiben.
 */
export default async function GetraenkeSeite({ searchParams }: { searchParams: Promise<{ fuer?: string }> }) {
  const monat = new Intl.DateTimeFormat("de-DE", { month: "long", timeZone: "Europe/Berlin" }).format(new Date());

  // Getränke nimmt nur, wer Mitglied ist: man selbst oder ein vertretenes Kind („Für“).
  const zugang = await nurFuerMitglieder((await searchParams).fuer);
  if (!zugang.mitglied) {
    return (
      <div className="verein-getraenke verein neu">
        <VereinSegmente aktiv="getraenke" unter={`Getränke im ${monat}`} />
        <Leerzustand
          text="Getränke über die App gibt es für Mitglieder."
          aktion={{ href: "/antrag", label: "Mitglied werden" }}
        />
      </div>
    );
  }
  const { supabase, personId, person, personen, andere } = zugang;
  const monatKopf = andere ? `Monat von ${andere}` : "Dein Monat";

  // Das Fenster für das Storno nennt getraenkekarte in jeder Zeile
  // (storno_minuten, Teil 21, S9/W12); je Buchung entscheidet stornierbar_bis
  // aus meine_entnahmen. Fehlen die Minuten, steht der Satz ohne Zahl da
  // (entnahmeStornoHinweis, Teil 23, Z-c), keine angenommenen 15.
  const [karteRes, entnahmenRes] = await Promise.all([
    supabase.rpc("getraenkekarte"),
    supabase.rpc("meine_entnahmen"),
  ]);

  const stornoFenster = karteRes.data?.[0]?.storno_minuten ?? null;

  const buchungen = entnahmenRes.data ?? [];
  const summe = sumOpenDrinks(buchungen);
  const entnahmen = buchungen.filter((b) => !b.storniert_am).length;

  return (
    <div className="verein-getraenke verein neu">
      <VereinSegmente aktiv="getraenke" unter={`Getränke im ${monat}`} />
      <FuerZeile personen={personen} aktiv={person.id} pfad="/verein/getraenke" />

      {/* Am Rechner: links die Karte, rechts Dein Monat und Zuletzt
          (Board Getränke). Die Reihenfolge im Dokument bleibt Monat, Karte,
          Zuletzt; die Spalten legt das Grid fest. */}
      <div className="getraenke-spalten">
      <div className="getraenke-monat">
      <Gruppe kopf={monatKopf} id="h-monat" als="nav" label={`Getränke im ${monat}`} fuss="Wird mit der Monatsabrechnung eingezogen.">
        <a href="#zuletzt" className="gruppen-zeile monats-zeile">
          <IconKachel>
            <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round" focusable="false">
              <path d="M5 8h11v6a5 5 0 0 1-5 5h-1a5 5 0 0 1-5-5V8zM16 10h1.5a2.5 2.5 0 0 1 0 5H16M8 3v2M11 3v2" />
            </svg>
          </IconKachel>
          <span className="titel">
            {monat} · läuft noch
            <small>{entnahmen} {entnahmen === 1 ? "Entnahme" : "Entnahmen"}</small>
          </span>
          <span className="summe tnum"><Hochzaehlen cents={summe} /></span>
          <ZeilenPfeil />
        </a>
      </Gruppe>
      {/* Am Rechner als blaue Karte (Board Getränke) */}
      <section className="monat-karte nur-rechner" aria-label={`${monatKopf}: ${monat}`}>
        <span className="kicker">{monatKopf}</span>
        <div className="zeile">
          <b>{monat} · läuft noch</b>
          <span className="summe tnum"><Hochzaehlen cents={summe} /></span>
        </div>
        <small>{entnahmen} {entnahmen === 1 ? "Entnahme" : "Entnahmen"} · Wird mit der Monatsabrechnung eingezogen.</small>
      </section>
      </div>

      <Getraenkekarte
        // Je Person ein eigener Korb: beim Wechsel neu anlegen, nichts mitnehmen.
        key={zugang.person.id}
        artikel={karteRes.data ?? []}
        buchungen={buchungen}
        stornoFensterMinuten={stornoFenster}
        kontoId={personId}
        fuer={andere ? person.id : null}
        fuerName={andere}
      />
      </div>
    </div>
  );
}
