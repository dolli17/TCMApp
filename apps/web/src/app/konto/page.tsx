import Link from "next/link";
import {
  KONTO_LOESCHEN_TEXT,
  KUENDIGUNG_TEXT,
  abrechnungKurz,
  abrechnungsPersonen,
  arbeitsdienstText,
  formatCents,
  istOffeneForderung,
  kuendigungStand,
  meinBeitragLesen,
  meinProfilLesen,
  meineForderungenLesen,
  ruecklastschriftText,
  sumOpenDrinks,
  tennisKurzfassung,
  translateDbError,
} from "@tcm/core";
import { redirect } from "next/navigation";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import {
  abrechnungsPerson,
  handelndePerson,
  handelnAbgelehntBehandeln,
  kontoBasis,
  supabaseFuerAbrechnung,
  supabaseFuerPerson,
} from "@/lib/person";
import { KontoReiter } from "@/components/KontoReiter";
import { dienstStand, laufendeEntnahmen, ohneMandatHinweis, postenText } from "@/lib/konto";
import { AbmeldeKnopf } from "@/components/AbmeldeKnopf";
import { DienstBalken } from "@/components/DienstBalken";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Gruppe, GruppenZeile, IconKachel, ZeilenPfeil } from "@/components/Gruppe";
import { KontoSymbol } from "@/components/KontoSymbole";
import { kontoLink } from "@/lib/konto-link";
import { MandatFehlt } from "@/components/MandatFehlt";
import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { RueckmeldungBlatt } from "@/components/RueckmeldungBlatt";

export const dynamic = "force-dynamic";

/**
 * Konto (docs/design/ios-stil.md, Abschnitt 4; Gegenstück zu
 * `KontoBildschirm` in iOS; TCM-42)
 *
 * Oben die Profilzeile; sie führt zu Persönlich und Einstellungen
 * (/konto/profil). Darunter die Abrechnung als eine Zeile „Offen · N Posten“
 * (führt zu den Posten), der Arbeitsdienst mit Balken (führt in den Reiter
 * im Verein), Rechtliches, Abmelden und abgesetzt Kündigen bzw. Löschen.
 *
 * Unter „Familie“ je vertretene Person und je Person, für die man zahlt, eine
 * Zeile; sie führt zu ihrem Konto unter /konto/familie/<id> (Entscheidung
 * 13.12.2026, kein Umschalter mehr). Dort gilt alles für diese Person
 * (supabaseFuerPerson), die Abrechnung auch für eine, für die man nur zahlt
 * (supabaseFuerAbrechnung). Jede Quelle lädt für sich: schlägt eine
 * fehl, zeigt nur ihr Abschnitt den Fehler.
 */
export default async function KontoSeite() {
  const angemeldet = await ichHolen();
  if (!angemeldet) redirect("/login");
  const { ich } = angemeldet;

  const basis = await kontoBasis(ich);
  const k = (pfad: string) => kontoLink(basis, pfad);
  const [person, abrechnung, handelnd, abrechnungFuer] = await Promise.all([
    supabaseFuerPerson(),
    supabaseFuerAbrechnung(),
    handelndePerson(ich),
    abrechnungsPerson(ich),
  ]);
  // Die Getränke liest meine_entnahmen nur für die handelnde Person. Ist die
  // Abrechnung einer Person gewählt, für die man nur zahlt, fehlen sie.
  const mitGetraenken = !abrechnungFuer || abrechnungFuer.id === handelnd?.id;

  // Wer zahlt, sagt mein_beitrag (Teil 21, S7/W10); das eigene Mandat kommt ohne Kopf.
  const andere = Boolean(abrechnungFuer && abrechnungFuer.id !== ich.person?.id);

  const [forderungenRes, getraenkeRes, arbeitsdienstRes, profilRes, beitragRes, mandatRes] = await Promise.all([
    abrechnung.rpc("meine_forderungen"),
    mitGetraenken ? person.rpc("meine_entnahmen", {}) : Promise.resolve({ data: [], error: null }),
    person.rpc("mein_arbeitsdienst", {}),
    person.rpc("mein_profil"),
    abrechnung.rpc("mein_beitrag"),
    createServerSupabase().then((s) => s.rpc("mein_mandat")),
  ]);
  for (const r of [forderungenRes, getraenkeRes, arbeitsdienstRes, profilRes, beitragRes]) await handelnAbgelehntBehandeln(r.error);

  const forderungen = forderungenRes.error ? [] : meineForderungenLesen(forderungenRes.data);
  const naechsterEinzug = forderungen
    .filter((f) => istOffeneForderung(f) && f.einzugstag)
    .map((f) => f.einzugstag as string)
    .sort()[0];

  // Eine gescheiterte Abfrage ist nicht "Nichts offen" (B14) und auch keine
  // Teilsumme: dann steht nur der Fehler da.
  const forderungenFehler = forderungenRes.error ?? getraenkeRes.error;
  const getraenkeLaufendCents = sumOpenDrinks(laufendeEntnahmen(getraenkeRes.data ?? []));
  const kurz = abrechnungKurz({ fehler: Boolean(forderungenFehler), forderungen, getraenkeLaufendCents });
  const zurueckText = kurz.art === "stand" ? ruecklastschriftText(kurz.zurueck) : null;

  const dienst = arbeitsdienstRes.data?.[0];
  const stand = dienst ? dienstStand(dienst) : null;
  const dienstText = dienst ? arbeitsdienstText(dienst) : null;

  const profil = profilRes.error ? null : meinProfilLesen(profilRes.data);
  const vorname = profil?.vorname || handelnd?.vorname || "";
  const nachname = profil?.nachname || handelnd?.nachname || "";
  const initialen = `${vorname.charAt(0)}${nachname.charAt(0)}`.toUpperCase();
  const kuendigung = kuendigungStand(profil?.mitgliedschaft ?? null);
  const marken = [
    profil?.mitglied && profil.mitgliedschaft?.beginn && `Mitglied seit ${profil.mitgliedschaft.beginn.slice(0, 4)}`,
    kuendigung && kuendigung.stand !== "laeuft" && kuendigung.text,
  ].filter(Boolean);
  // Kündigen, solange die Mitgliedschaft läuft; sonst das Konto löschen.
  const endeText = handelnd?.mitglied ? KUENDIGUNG_TEXT.titel : KONTO_LOESCHEN_TEXT.titel;

  const zahler = beitragRes.error ? null : meinBeitragLesen(beitragRes.data).zahler;
  const mandatDa = zahler ? zahler.hat_mandat : !andere && ich.hat_mandat;
  // Ließ sich mein_beitrag nicht laden, steht die Zeile ohne Kurzfassung da (B14).
  const mandatWert = andere && beitragRes.error ? undefined : !mandatDa
    ? "kein Mandat"
    : zahler && !zahler.selbst ? `zahlt ${zahler.vorname}` : "Mandat aktiv";

  // Ohne Mandat ist die ganze Karte rot (TCM-123); überwiesen wird nicht.
  const ohneMandat = forderungenFehler ? null : ohneMandatHinweis({ ich, andere, mandat: mandatRes, beitrag: beitragRes, forderungen, getraenkeLaufendCents });
  const einzugText = naechsterEinzug
    ? `Einzug am ${naechsterEinzug.slice(8, 10)}.${naechsterEinzug.slice(5, 7)}. per Lastschrift`
    : mandatDa ? "Per Lastschrift beim nächsten Einzug" : null;

  // Das Konto einer anderen Person aus der Familie, sonst das eigene.
  const fremd = basis !== "/konto" ? abrechnungFuer : null;
  const familie = fremd ? [] : abrechnungsPersonen(ich).filter((p) => p.id !== ich.person?.id);

  return (
    <div className="konto neu konto-uebersicht">
      <h1 className="sr-only">Konto</h1>
      <KontoReiter aktiv="uebersicht" basis={basis} titel={fremd ? `Konto von ${fremd.vorname}` : "Konto"} />
      {fremd && (
        <header className="unterseite-kopf familie-kopf">
          <div className="titel-mit-zurueck">
            <ZurueckKnopf href="/konto" label="Zurück zu meinem Konto" />
            <p className="pagetitle">Konto von {fremd.vorname}</p>
          </div>
        </header>
      )}

      <div className="konto-spalten">
      <div className="konto-links">
      {/* --- Profil (Board Konto: Avatar mit Stift, Name, Marken) ----------- */}
      <section className="konto-profil" aria-label="Profil">
        <Link href={k("/konto/profil")} className="konto-avatar">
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

      {/* --- Abrechnung als blaue Karte; rot, wenn das Mandat fehlt --------- */}
      <section className={`konto-geld${ohneMandat ? " ohne-mandat" : ""}`} aria-labelledby="h-abrechnung">
        <h2 className="sr-only" id="h-abrechnung">Abrechnung</h2>
        {forderungenFehler ? (
          <Fehlerzustand
            kompakt
            titel="Deine Abrechnung ließ sich nicht laden."
            text={translateDbError(forderungenFehler)}
          />
        ) : kurz.art === "stand" ? (
          <>
            {zurueckText && <p className="geld-zurueck" role="status">{zurueckText}</p>}
            <p className="geld-kicker">{kurz.posten === 0 ? "Nichts offen" : `Offen · ${postenText(kurz.posten)}`}</p>
            <p className="geld-summe tnum">{formatCents(kurz.summeCents)}</p>
            {ohneMandat
              ? <MandatFehlt hinweis={ohneMandat} />
              : kurz.posten > 0 && einzugText && <p className="geld-einzug">{einzugText}</p>}
            <Link href={k("/konto/abrechnung")} className="geld-knopf">Abrechnung ansehen</Link>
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
      ) : stand && dienst && dienstText ? (
        <nav aria-label="Arbeitsdienst">
          <Link href={fremd ? `/verein/arbeitsdienst?fuer=${fremd.id}` : "/verein/arbeitsdienst"} className="konto-dienst">
            <span className="dienst-kicker">Arbeitsdienst {dienst.jahr}</span>
            <b className="tnum">{dienstText.kurz}</b>
            {stand.soll > 0 && <DienstBalken ist={stand.ist} soll={stand.soll} />}
            <ZeilenPfeil />
            <span className="sr-only">{dienstText.satz}</span>
          </Link>
        </nav>
      ) : null}
      </div>

      <div className="konto-rechts">
      <Gruppe kopf="Persönlich" id="h-persoenlich" als="nav" label="Persönlich">
        <GruppenZeile href={k("/konto/daten")} titel="Meine Daten" kachel={<IconKachel><KontoSymbol name="person" /></IconKachel>} />
        <GruppenZeile href={k("/konto/notfall")} titel="Notfallkontakt" wert={profil?.notfall_name || undefined} kachel={<IconKachel><KontoSymbol name="notfall" /></IconKachel>} />
        {/* Ließ sich das Profil nicht laden, steht die Zeile ohne Kurzfassung da -
            "Noch keine Angaben" wäre dann falsch (B14). */}
        <GruppenZeile href={k("/konto/tennis")} titel="Tennis" wert={profil ? tennisKurzfassung(profil) : undefined} kachel={<IconKachel><KontoSymbol name="tennis" /></IconKachel>} />
        <GruppenZeile href={k("/konto/bank")} titel="Bankverbindung & Mandat" wert={mandatWert} kachel={<IconKachel><KontoSymbol name="karte" /></IconKachel>} />
        <GruppenZeile href={k("/konto/einwilligungen")} titel="Einwilligungen" kachel={<IconKachel><KontoSymbol name="hand" /></IconKachel>} />
        <GruppenZeile href={k("/konto/profil")} titel="Einstellungen" kachel={<IconKachel><KontoSymbol name="halbkreis" /></IconKachel>} />
      </Gruppe>

      {familie.length > 0 && (
        <Gruppe kopf="Familie" id="h-familie" als="nav" label="Familie">
          {familie.map((p) => (
            <GruppenZeile
              key={p.id}
              href={
                p.art === "zahler"
                  ? `/konto/familie/${p.id}/abrechnung`
                  : p.onboarding_offen ? `/konto/familie/${p.id}/onboarding` : `/konto/familie/${p.id}`
              }
              titel={`${p.vorname} ${p.nachname}`}
              wert={p.art === "zahler" ? "Nur Abrechnung" : p.onboarding_offen ? "Anmeldung offen" : undefined}
              kachel={<IconKachel><span className="familie-kuerzel" aria-hidden="true">{`${p.vorname.charAt(0)}${p.nachname.charAt(0)}`.toUpperCase()}</span></IconKachel>}
            />
          ))}
        </Gruppe>
      )}

      {/* Ideen & Fehler (TCM-101): nur im eigenen Konto. Es stimmt und
          meldet immer die angemeldete Person, nie ein Kind. */}
      {!fremd && (
        <Gruppe kopf="App" id="h-app" als="nav" label="App">
          <GruppenZeile href="/konto/ideen" titel="Ideen" kachel={<IconKachel><KontoSymbol name="idee" /></IconKachel>} />
          <RueckmeldungBlatt start="fehler" als="zeile" />
        </Gruppe>
      )}

      <Gruppe kopf="Rechtliches" id="h-rechtliches" als="nav" label="Rechtliches">
        <GruppenZeile href="/datenschutz" titel="Datenschutz" kachel={<IconKachel ton="leise"><KontoSymbol name="schloss" /></IconKachel>} />
        <GruppenZeile href="/satzung" titel="Satzung" kachel={<IconKachel ton="leise"><KontoSymbol name="info" /></IconKachel>} />
        <GruppenZeile href="/beitragsordnung" titel="Beitragsordnung" kachel={<IconKachel ton="leise"><KontoSymbol name="info" /></IconKachel>} />
        <GruppenZeile href="/impressum" titel="Impressum" kachel={<IconKachel ton="leise"><KontoSymbol name="info" /></IconKachel>} />
      </Gruppe>

      <div className="konto-fuss">
        {!fremd && (
          <section className="gruppen-abschnitt" aria-label="Abmelden">
            <div className="gruppe abmelden-gruppe">
              <AbmeldeKnopf alsZeile />
            </div>
          </section>
        )}
        {/* Abgesetzt, damit niemand sie beim Abmelden streift (U44). */}
        <nav aria-label={endeText}>
          <Link href={k("/konto/loeschen")} className="konto-kuendigen">{endeText}</Link>
        </nav>
      </div>
      </div>
      </div>
    </div>
  );
}
