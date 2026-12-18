import {
  CHARGE_KIND_LABEL,
  abrechnungKurz,
  FORDERUNGSSTAND,
  LASTSCHRIFTSTAND,
  beschriftung,
  forderungenNachPerson,
  formatCents,
  istOffeneForderung,
  eigeneMandatZeile,
  meinBeitragLesen,
  meineForderungenLesen,
  meineLastschriftenLesen,
  meinProfilLesen,
  ruecklastschriftText,
  sumOpenDrinks,
  translateDbError,
  type ForderungZeile,
} from "@tcm/core";
import Link from "next/link";
import { redirect } from "next/navigation";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { datumDe, laufendeEntnahmen, ohneMandatHinweis, postenText } from "@/lib/konto";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { MandatFehlt } from "@/components/MandatFehlt";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

const MONAT = new Intl.DateTimeFormat("de-DE", { month: "long", timeZone: "Europe/Berlin" });

/**
 * Abrechnung im Einzelnen (docs/design/ios-stil.md, Abschnitt 4; TCM-42)
 *
 * Das Konto zeigt nur „Offen · N Posten“; hier stehen die Posten. „Abrechnung“
 * statt „Offene Forderungen“: der laufende Getränkemonat steht hier als
 * Normalfall („läuft noch“) und ist keine Schuld (U56).
 *
 * meine_forderungen liefert auch die Forderungen der Personen, für die man
 * zahlt; dann steht bei den Posten, zu wem sie gehören.
 */
export default async function AbrechnungSeite() {
  const angemeldet = await ichHolen();
  if (!angemeldet) redirect("/login");
  const { ich } = angemeldet;

  const supabase = await createServerSupabase();
  const [forderungenRes, getraenkeRes, lastschriftenRes, mandatRes, beitragRes, profilRes] = await Promise.all([
    supabase.rpc("meine_forderungen"),
    supabase.rpc("meine_entnahmen", {}),
    supabase.rpc("meine_lastschriften"),
    supabase.rpc("mein_mandat"),
    // Wer zahlt und ob dafür ein Mandat da ist (mein_beitrag, Teil 21, S7/W10).
    supabase.rpc("mein_beitrag"),
    // Ob die Person minderjährig ist, für den Satz ohne Mandat.
    supabase.rpc("mein_profil"),
  ]);

  // Das letzte eigene Mandat mit seiner Marke, auch widerrufen oder erloschen;
  // „Noch kein Mandat“ nur, wenn es nie eines gab; nach einem Ladefehler
  // keine Zeile, wie in den Apps (Teil 24, Y-b).
  const mandatText = eigeneMandatZeile(mandatRes);
  const zahler = beitragRes.error ? null : meinBeitragLesen(beitragRes.data).zahler;
  const mandatDa = zahler ? zahler.hat_mandat : ich.hat_mandat;

  // Eine gescheiterte Abfrage ist nicht "Nichts offen" (B14).
  const fehler = forderungenRes.error ?? getraenkeRes.error;
  const forderungen = forderungenRes.error ? [] : meineForderungenLesen(forderungenRes.data);
  const gruppen = forderungenNachPerson(forderungen, ich.person?.id);
  const offen = forderungen.filter(istOffeneForderung);
  // Die Getränke des laufenden Monats sind noch keine Forderung - sie stehen
  // trotzdem da, damit "Zusammen" die ehrliche Zahl ist.
  const getraenkeLaufend = sumOpenDrinks(laufendeEntnahmen(getraenkeRes.data ?? []));
  const kurz = abrechnungKurz({ fehler: Boolean(fehler), forderungen, getraenkeLaufendCents: getraenkeLaufend });
  const summe = kurz.art === "stand" ? kurz.summeCents : 0;
  const posten = kurz.art === "stand" ? kurz.posten : 0;
  const zurueck = kurz.art === "stand" ? kurz.zurueck : 0;
  const einzug = offen.map((f) => f.einzugstag).filter((t): t is string => Boolean(t)).sort()[0];
  const lastschriften = !lastschriftenRes.error && lastschriftenRes.data ? meineLastschriftenLesen(lastschriftenRes.data) : [];
  const eigeneId = ich.person?.id ?? "";
  // Namen nur, wo in diesem Abschnitt auch Posten einer anderen Person stehen.
  const fremd = (passt: (f: ForderungZeile) => boolean) =>
    gruppen.some((g) => g.person_id !== eigeneId && g.forderungen.some(passt));
  const namenOffen = fremd(istOffeneForderung);
  const namenFrueher = fremd((f) => !istOffeneForderung(f));
  // Die Getränke des laufenden Monats sind die eigenen: Sie stehen bei der
  // eigenen Person, auch wenn es von ihr sonst nichts Offenes gibt.
  const offenNachPerson = gruppen.some((g) => g.person_id === eigeneId)
    ? gruppen
    : [{ person_id: eigeneId, person: ich.person?.vorname ?? "", forderungen: [] }, ...gruppen];
  // Ohne Mandat ist die ganze Karte rot (TCM-123); überwiesen wird nicht.
  const ohneMandat = ohneMandatHinweis({
    ich,
    minderjaehrig: profilRes.error ? null : meinProfilLesen(profilRes.data).minderjaehrig,
    mandat: mandatRes,
    beitrag: beitragRes,
    forderungen,
    getraenkeLaufendCents: getraenkeLaufend,
  });
  const einzugText = einzug ? `Einzug am ${datumDe(einzug).slice(0, 6)} per Lastschrift` : mandatDa ? "Per Lastschrift beim nächsten Einzug" : null;

  return (
    <KontoUnterseite reiter="abrechnung" titel="Abrechnung">
      <div className="abr-raster">
      <div className="abr-links">
        {!fehler && (
          <section className={`konto-geld${ohneMandat ? " ohne-mandat" : ""}`} aria-label="Summe">
            <p className="geld-kicker">{posten === 0 ? "Nichts offen" : `Offen · ${postenText(posten)}`}</p>
            <p className="geld-summe tnum">{formatCents(summe)}</p>
            {ohneMandat
              ? <MandatFehlt hinweis={ohneMandat} />
              : posten > 0 && einzugText && <p className="geld-einzug">{einzugText}</p>}
          </section>
        )}
        <Link href="/konto/bank" className="abr-mandat">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M3 10h18M5 10v8M9.5 10v8M14.5 10v8M19 10v8M3 20h18M12 3l9 5H3z" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinejoin="round" /></svg>
          <span>
            <b>SEPA-Lastschrift</b>
            {mandatText && <small>{mandatText}</small>}
          </span>
          <span aria-hidden="true" className="pfeil">›</span>
        </Link>
      </div>
      <div className="abr-rechts">
      <section className="gruppen-abschnitt" aria-labelledby="h-offen">
        <h2 className="gruppen-kopf" id="h-offen">Offen</h2>
        {fehler && (
          <Fehlerzustand kompakt titel="Die Abrechnung ließ sich nicht laden." text={translateDbError(fehler)} />
        )}
        {!fehler && zurueck > 0 && (
          <div className="hinweis fehler">{ruecklastschriftText(zurueck)}</div>
        )}
        {!fehler && (
          <ul className="gruppe forderungen">
            {offenNachPerson.flatMap((g) => {
              const offene = g.forderungen.filter(istOffeneForderung);
              const getraenke = g.person_id === eigeneId && getraenkeLaufend > 0;
              if (offene.length === 0 && !getraenke) return [];
              return [
                ...(namenOffen ? [<li key={`kopf-${g.person_id}`} className="gruppen-zeile leer-zeile"><b>{g.person}</b></li>] : []),
                ...offene.map((f) => <Posten key={f.id} f={f} />),
                ...(getraenke ? [
                  <li key="getraenke" className="forderung">
                    <span className="was">
                      <b>Getränke {MONAT.format(new Date())}</b>
                      <span className="was-zeile"><span className="statusmarke grau">läuft noch</span></span>
                    </span>
                    <span className="betrag tnum">{formatCents(getraenkeLaufend)}</span>
                  </li>,
                ] : []),
              ];
            })}
            {offen.length === 0 && getraenkeLaufend === 0 ? (
              <li className="gruppen-zeile leer-zeile">Nichts offen.</li>
            ) : (
              <li className="summe">
                <span>Zusammen</span>
                <span className="betrag tnum">{formatCents(summe)}</span>
              </li>
            )}
          </ul>
        )}
      </section>

      {forderungen.some((f) => !istOffeneForderung(f)) && (
        <section className="gruppen-abschnitt frueher" aria-labelledby="h-frueher">
          <h2 className="gruppen-kopf" id="h-frueher">Frühere Posten</h2>
          <ul className="gruppe forderungen">
            {forderungen.filter((f) => !istOffeneForderung(f)).map((f) => (
              <Posten key={f.id} f={f} mitPerson={namenFrueher} />
            ))}
          </ul>
        </section>
      )}

      {lastschriften.length > 0 && (
        <section className="gruppen-abschnitt frueher" aria-labelledby="h-lastschriften">
          <h2 className="gruppen-kopf" id="h-lastschriften">Lastschriften</h2>
          <ul className="gruppe forderungen">
            {lastschriften.map((l) => {
              const m = beschriftung(LASTSCHRIFTSTAND, l.stand);
              return (
                <li key={l.id} className="forderung">
                  <span className="was">
                    <b>Einzug am {datumDe(l.einzugstag)}</b>
                    <span className="was-zeile">
                      <span className={`statusmarke ${m.ton}`}>{m.bezeichnung}</span>
                      <small>{l.posten.map((p) => (p.vorname ? `${p.vorname}: ${p.bezeichnung}` : p.bezeichnung)).join(", ")}</small>
                    </span>
                  </span>
                  <span className="betrag tnum">{formatCents(l.betrag_cent)}</span>
                </li>
              );
            })}
          </ul>
        </section>
      )}
      </div>
      </div>
    </KontoUnterseite>
  );
}

/** Eine Forderung: Bezeichnung, Stand als Marke (Töne aus dem Kern), Betrag. */
function Posten({ f, mitPerson = false }: { f: ForderungZeile; mitPerson?: boolean }) {
  const stand = beschriftung(FORDERUNGSSTAND, f.stand);
  const markeText = f.einzugstag && (f.stand === "angekuendigt" || f.stand === "im_einzug")
    ? `Einzug am ${datumDe(f.einzugstag)}`
    : stand.bezeichnung;
  const art = CHARGE_KIND_LABEL[f.art as keyof typeof CHARGE_KIND_LABEL] ?? f.art;
  return (
    <li className="forderung">
      <span className="was">
        <b>{f.bezeichnung || art}{f.zeitraum && !f.bezeichnung.includes(f.zeitraum) ? ` ${f.zeitraum}` : ""}</b>
        <span className="was-zeile">
          <span className={`statusmarke ${stand.ton}`}>{markeText}</span>
          {mitPerson && <small>{f.person}</small>}
          {f.storno_grund && <small>{f.storno_grund}</small>}
        </span>
      </span>
      <span className="betrag tnum">{formatCents(f.betrag_cent)}</span>
    </li>
  );
}
