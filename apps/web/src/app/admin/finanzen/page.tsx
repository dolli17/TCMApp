import Link from "next/link";
import { redirect } from "next/navigation";
import {
  EINZUGSSTAND, beschriftung, einzugLaeuft, isoDateLabel, naechsterEinzug,
  CHARGE_KINDS, FORDERUNGSSTAND, beitraegeVorschauLesen, einzuegeUebersichtLesen, formatCents,
  forderungenUebersichtLesen, summeFuerStand, translateDbError,
  type BeitraegeVorschau, type ForderungenSumme, type BeitragsvorschauPerson, type EinzugZeile,
  type Forderungsart,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { LaufListe } from "@/components/LaufListe";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { ForderungVonHand } from "@/components/ForderungVonHand";
import { BeitragslaufKarte } from "@/components/BeitragslaufKarte";
import { ForderungsTabelle } from "@/components/ForderungsTabelle";
import { STAENDE } from "@/lib/forderungen";
import { einstellungenLaden, einstellungText, einstellungZahl, GLAEUBIGER_PFLICHT, glaeubigerHinweis } from "@/lib/einstellungen";

export const dynamic = "force-dynamic";

const ABSCHNITTE = [
  { wert: "uebersicht", label: "Übersicht" },
  { wert: "forderungen", label: "Forderungen" },
  { wert: "einzuege", label: "Einzüge" },
  { wert: "beitraege", label: "Beitragslauf" },
] as const;

/**
 * Was man einmal einrichtet, steht in den Einstellungen der Verwaltung
 * (Board VwLastschrift). Die früheren Unterseiten leiten dorthin um.
 */
const IN_DEN_EINSTELLUNGEN: Record<string, string> = {
  arten: "/admin/einstellungen/beitraege",
  regeln: "/admin/einstellungen/lastschrift",
};

/**
 * Die drei Reiter; der Beitragslauf ist eine Unterseite.
 *
 * „Übersicht“ zeigt den nächsten Einzug, die Kennzahlen je Stand und die
 * Forderungen. Ein Einzug kündigt sie an und zieht sie ein (TCM-67).
 */
const SEGMENTE: readonly string[] = ["uebersicht", "forderungen", "einzuege"];

/**
 * Alte Adressen aus Lesezeichen und Links leiten um, auch die der früheren
 * Kasse (`/admin/kasse` reicht ihre Parameter hierher weiter). "" ist die
 * Übersicht.
 */
const ALIAS: Record<string, string> = {
  start: "",
  lastschriften: "einzuege",
  lastschrift: "einzuege",
  abrechnen: "forderungen",
  lauf: "beitraege",
  einstellungen: "",
};

/** Stände und Arten aus der Zeit vor dem Umbau, etwa in alten Links. */
const ALTER_STAND: Record<string, string> = {
  open: "offen", notified: "angekuendigt", submitted: "im_einzug", settled: "bezahlt", returned: "ruecklaeufer", waived: "erlassen",
};
const ALTE_ART: Record<string, Forderungsart> = {
  fee: "beitrag", drinks: "getraenke", deposit: "schluesselpfand", work_duty: "arbeitsdienst",
  misc: "sonstiges", guest: "gastgebuehr", event: "veranstaltung",
};

/** Unterseiten führen dorthin zurück, wo sie verlinkt sind. */
const ZURUECK: Record<string, string> = {
  beitraege: "/admin/finanzen?abschnitt=forderungen",
};

const BEENDET = [
  { stand: "abgeschlossen", titel: "Abgeschlossen", id: "h-abgeschlossen", leer: "Noch kein Einzug abgeschlossen." },
  { stand: "abgebrochen", titel: "Abgebrochen", id: "h-abgebrochen", leer: null },
] as const;

function heuteInBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
}

const KEINE = Promise.resolve({ data: null, error: null });

/**
 * Alles, was Geld betrifft, an einem Ort (früher „Kasse“). Drei Reiter:
 * Übersicht (nächster Einzug, Kennzahlen, Forderungen), Forderungen und
 * Einzüge; dazu der Beitragslauf. Was man einmal einrichtet, steht in den
 * Einstellungen.
 */
export default async function FinanzenSeite({
  searchParams,
}: {
  searchParams: Promise<{
    abschnitt?: string; jahr?: string; stand?: string; art?: string; neu?: string; person?: string; mitglied?: string;
    forderung?: string; von?: string;
  }>;
}) {
  const parameter = await searchParams;
  const { abschnitt, jahr: jahrParam } = parameter;

  // Die Getränkemonate stehen seit dem neuen Design bei den Getränken.
  if (abschnitt === "getraenke" || abschnitt === "getraenkemonate") redirect("/admin/getraenke");
  if (abschnitt !== undefined && abschnitt in IN_DEN_EINSTELLUNGEN) redirect(IN_DEN_EINSTELLUNGEN[abschnitt]!);

  if (abschnitt !== undefined && abschnitt in ALIAS) {
    const ziel = new URLSearchParams();
    if (ALIAS[abschnitt]) ziel.set("abschnitt", ALIAS[abschnitt]);
    for (const [k, v] of Object.entries(parameter)) {
      if (k !== "abschnitt" && typeof v === "string") ziel.set(k, v);
    }
    const suche = ziel.toString();
    redirect(`/admin/finanzen${suche ? `?${suche}` : ""}`);
  }

  const gewaehlt = ABSCHNITTE.some((a) => a.wert === abschnitt) ? abschnitt! : "uebersicht";
  const artParam = parameter.art ? (ALTE_ART[parameter.art] ?? parameter.art) : null;
  const art = CHARGE_KINDS.includes(artParam as Forderungsart) ? (artParam as Forderungsart) : null;
  const standParam = parameter.stand ? (ALTER_STAND[parameter.stand] ?? parameter.stand) : "";
  const stand = (STAENDE as readonly string[]).includes(standParam) ? standParam : "";
  const segment = SEGMENTE.includes(gewaehlt);
  const unterseite = segment ? null : ABSCHNITTE.find((a) => a.wert === gewaehlt)!;
  const mitForderungen = gewaehlt === "uebersicht" || gewaehlt === "forderungen";
  const heute = heuteInBerlin();
  const aktuellesJahr = Number(heute.slice(0, 4));
  const jahr = Number(jahrParam) || aktuellesJahr;

  const supabase = await createServerSupabase();

  const [
    einstellungRes, forderungenRes, einzuegeRes, personenRes, einzugstagRes, vorschauRes, beitraegeOffenRes,
    summenRes, summenJahrRes,
  ] = await Promise.all([
    einstellungenLaden(supabase, ["sepa", "einzug"]),
    mitForderungen ? supabase.rpc("forderungen_uebersicht", { p_filter: { grenze: 5000 } }) : KEINE,
    gewaehlt === "einzuege" || mitForderungen ? supabase.rpc("einzuege_uebersicht", { p_grenze: mitForderungen ? 500 : 24 }) : KEINE,
    // Für „Forderung anlegen“ im Kopf: auch wer ausgetreten ist, kann noch etwas schulden.
    mitForderungen ? supabase.rpc("personen_uebersicht", { p_filter: "alle", p_limit: 5000 }) : KEINE,
    mitForderungen ? supabase.rpc("naechster_einzugstag") : KEINE,
    gewaehlt === "beitraege" ? supabase.rpc("beitraege_vorschau", { p_jahr: jahr }) : KEINE,
    // Summen rechnet die Datenbank (forderungen_summen, Teil 21, S4), nicht
    // die ersten 5000 Zeilen der Tabelle.
    gewaehlt === "beitraege"
      ? supabase.rpc("forderungen_summen", { p_filter: { art: "beitrag", zeitraum: String(jahr) } })
      : KEINE,
    mitForderungen ? supabase.rpc("forderungen_summen", { p_filter: {} }) : KEINE,
    mitForderungen ? supabase.rpc("forderungen_summen", { p_filter: { jahr } }) : KEINE,
  ]);

  // Eine gescheiterte Abfrage darf nicht wie "alles erledigt" oder "kein
  // Einzug" aussehen (B14). Die Abfragen eines Abschnitts sind alle nötig;
  // scheitert eine, steht statt des Abschnitts der Fehler.
  const ladefehler =
    einstellungRes.error ?? forderungenRes.error ?? einzuegeRes.error ?? personenRes.error ??
    einzugstagRes.error ?? vorschauRes.error ?? beitraegeOffenRes.error ?? summenRes.error ?? summenJahrRes.error;

  const einstellungen = einstellungRes.zeilen;
  const wert = (k: string) => einstellungText(einstellungen, k);
  const fehlend = GLAEUBIGER_PFLICHT.filter((p) => wert(p.schluessel) === "");
  const eingezogenNachTagen = einstellungZahl(einstellungen, "einzug.eingezogen_nach_tagen", 5);

  let forderungen = forderungenRes.data ? forderungenUebersichtLesen(forderungenRes.data) : [];
  // Vom Mitglied aus geöffnet, aber älter als die geladenen: die Forderungen dieser Person dazu.
  if (mitForderungen && parameter.forderung && parameter.von && !ladefehler && !forderungen.some((f) => f.id === parameter.forderung)) {
    const { data } = await supabase.rpc("forderungen_uebersicht", { p_filter: { person_id: parameter.von, grenze: 5000 } });
    const bekannt = new Set(forderungen.map((f) => f.id));
    forderungen = [...forderungen, ...(data ? forderungenUebersichtLesen(data) : []).filter((f) => !bekannt.has(f.id))];
  }
  const einzuege = einzuegeRes.data ? einzuegeUebersichtLesen(einzuegeRes.data) : [];
  const laufend = naechsterEinzug(einzuege, heute);
  const tag = laufend?.einzugstag ?? einzugstagRes.data;
  const einziehbar = forderungen.some((f) => (f.stand === "offen" || f.stand === "ruecklaeufer") && f.hat_mandat);
  const personen = (personenRes.data ?? []).map((p) => ({ id: p.id, name: `${p.vorname ?? ""} ${p.nachname ?? ""}`.trim() }));

  return (
    <div className="verwaltung kasse">
      {unterseite || gewaehlt === "einzuege" ? (
        <VerwaltungsKopf
          // Das Jahr steht im Titel statt in einer zweiten Überschrift darunter (U63)
          titel={unterseite ? `${unterseite.label} ${jahr}` : "Einzüge"}
          zurueck={{ href: ZURUECK[gewaehlt] ?? "/admin/finanzen", text: "Finanzen" }}
        >
          {gewaehlt === "einzuege" && (
            <Link className="knopf haupt" href="/admin/finanzen/einzuege/neu">Einzug vorbereiten</Link>
          )}
        </VerwaltungsKopf>
      ) : (
        <VerwaltungsKopf
          titel="Finanzen"
          unterzeile="Jede Forderung mit ihrem Stand, vom Anlegen bis zum Geld auf dem Konto"
        >
          <Link className="knopf leise" href={`/admin/finanzen?abschnitt=beitraege&jahr=${aktuellesJahr + 1}`}>Beitragslauf {aktuellesJahr + 1} …</Link>
          {!ladefehler && (
            <ForderungVonHand
              personen={personen}
              alsKnopf
              nachrangig={typeof tag === "string" && (laufend !== null || einziehbar)}
              anfangsOffen={parameter.neu === "1"}
              vorwahl={parameter.person ?? parameter.mitglied}
            />
          )}
        </VerwaltungsKopf>
      )}

      {ladefehler && (
        <Fehlerzustand titel="Die Finanzen ließen sich nicht laden." text={translateDbError(ladefehler)} />
      )}

      {mitForderungen && (
        <>
          {/* Mit dem Weg direkt zu den Einstellungen (U50) */}
          {!ladefehler && fehlend.length > 0 && (
            <div className="hinweis gold">
              {glaeubigerHinweis(fehlend)}{" "}
              <Link href="/admin/einstellungen/lastschrift">Jetzt eintragen</Link>
            </div>
          )}

          {!ladefehler && (
            <>
              {typeof tag === "string" && (
                <NaechsterEinzug
                  tag={tag}
                  lauf={laufend}
                  ueberfaellig={laufend !== null && tag < heute}
                  automatisch={wert("einzug.automatisch") === "true"}
                  einziehbar={einziehbar}
                />
              )}
              <StandKennzahlen summen={summenRes.data ?? []} summenJahr={summenJahrRes.data ?? []} jahr={jahr} />
              <ForderungsTabelle
                key={JSON.stringify([stand, art, jahr, parameter.forderung])}
                forderungen={forderungen}
                jahr={jahr}
                artVorwahl={art}
                standVorwahl={stand}
                forderungVorwahl={parameter.forderung}
              />
            </>
          )}
        </>
      )}

      {!ladefehler && gewaehlt === "einzuege" && (
        <>
          <p className="unterzeile">
            Ein Einzug zieht je Person eine Lastschrift ein. Jeder Einzug hat einen Abbuchungstag und läuft
            durch vier Stände: angekündigt → Bankdatei erzeugt → eingereicht → abgeschlossen.
          </p>
          <section className="liste-abschnitt" aria-labelledby="h-laufend">
            <Gruppenkopf titel="Laufend" id="h-laufend" />
            <LaufListe
              einzuege={einzuege.filter(einzugLaeuft)}
              heute={heute}
              eingezogenNachTagen={eingezogenNachTagen}
              leer="Gerade läuft kein Einzug."
            />
          </section>
          {BEENDET.map((g) => {
            const zeilen = einzuege.filter((e) => e.stand === g.stand);
            // Abgebrochene nur, wenn es welche gibt
            if (g.leer === null && zeilen.length === 0) return null;
            return (
              <section key={g.stand} className="liste-abschnitt" aria-labelledby={g.id}>
                <Gruppenkopf titel={g.titel} id={g.id} />
                <LaufListe einzuege={zeilen} heute={heute} eingezogenNachTagen={eingezogenNachTagen} leer={g.leer ?? ""} />
              </section>
            );
          })}
          <GeldErklaerung eingezogenNachTagen={eingezogenNachTagen} />
        </>
      )}

      {!ladefehler && gewaehlt === "beitraege" && vorschauRes.data != null && (
        <Jahresbeitraege
          jahr={jahr}
          aktuellesJahr={aktuellesJahr}
          vorschau={beitraegeVorschauLesen(vorschauRes.data)}
          glaeubigerFehlt={fehlend.length > 0}
          offen={summeFuerStand(beitraegeOffenRes.data ?? [], "offen")}
        />
      )}
    </div>
  );
}

/** Die vier Schritte als Erklärung für alle, die die Finanzen nicht kennen. */
function GeldErklaerung({ eingezogenNachTagen }: { eingezogenNachTagen: number }) {
  return (
    <section className="karte gross geld-erklaerung" aria-labelledby="h-geld">
      <h2 className="dpl" id="h-geld">So läuft das Geld</h2>
      <ol>
        <li><b>1 · Forderung</b><span>Entsteht von selbst: Beitrag, Getränke, Arbeitsdienst, Veranstaltung, Gast; oder von Hand.</span></li>
        <li><b>2 · Einzug vorbereiten</b><span>Von selbst im Monat oder von Hand: Abbuchungstag festlegen, jede Person bekommt die Ankündigung.</span></li>
        <li><b>3 · Datei einreichen</b><span>Sofort möglich. Die Bank bucht erst am festgelegten Tag ab.</span></li>
        <li><b>4 · Eingezogen</b><span>{eingezogenNachTagen} Bankarbeitstage nach der Abbuchung; dann schließt sich der Einzug selbst. Rückgaben lassen sich auch danach erfassen.</span></li>
      </ol>
    </section>
  );
}

/** Eine Liste aus der Beitragsvorschau, die den Vorstand etwas angeht. */
function VorschauListe({ titel, zeilen, text }: { titel: string; zeilen: BeitragsvorschauPerson[]; text: (z: BeitragsvorschauPerson) => string }) {
  if (zeilen.length === 0) return null;
  const id = `h-${titel.toLowerCase().replace(/[^a-z]+/g, "-")}`;
  return (
    <section className="liste-abschnitt" aria-labelledby={id}>
      <Gruppenkopf titel={titel} id={id} neben={String(zeilen.length)} />
      <ul className="liste-gruppe" aria-label={titel}>
        {zeilen.map((z) => (
          <li key={`${z.mitgliedschaft_id}-${z.zuordnung_id ?? ""}`}>
            <Listenzeile href={`/admin/mitglieder/${z.person_id}`} titel={z.name} kontext={text(z)} />
          </li>
        ))}
      </ul>
    </section>
  );
}

function Jahresbeitraege({
  jahr, aktuellesJahr, vorschau, glaeubigerFehlt, offen,
}: {
  jahr: number;
  aktuellesJahr: number;
  vorschau: BeitraegeVorschau;
  glaeubigerFehlt: boolean;
  /** Offene Beiträge dieses Jahres (forderungen_summen) */
  offen: ForderungenSumme;
}) {
  const ohneMandat = vorschau.ohne_mandat;
  const offenSumme = offen.summe_cent;
  const nummer = (z: BeitragsvorschauPerson) => (z.nummer ? `Nr. ${z.nummer}` : "ohne Nummer");

  return (
    <>
      <div className="abschnittskopf">
        <nav className="filterchips" aria-label="Jahr">
          <Link href={`/admin/finanzen?abschnitt=beitraege&jahr=${jahr - 1}`}>‹ {jahr - 1}</Link>
          <Link href={`/admin/finanzen?abschnitt=beitraege&jahr=${jahr}`} aria-current="true">
            {jahr}
          </Link>
          <Link href={`/admin/finanzen?abschnitt=beitraege&jahr=${jahr + 1}`}>{jahr + 1} ›</Link>
          {jahr !== aktuellesJahr && <Link href="/admin/finanzen?abschnitt=beitraege">Dieses Jahr</Link>}
        </nav>
      </div>

      {glaeubigerFehlt && (
        <div className="hinweis fehler">
          {/* Ein Satz: Ohne eigenen Block würde der Link zur zweiten Spalte des Hinweises. */}
          <div>
            Die Gläubigerdaten des Vereins sind unvollständig. Die Gläubiger-Identifikationsnummer steht im
            bisherigen Vereinsprogramm eBuSy und muss unverändert übernommen werden. Ohne sie lässt sich
            keine Bankdatei erzeugen.{" "}
            <Link href="/admin/einstellungen/lastschrift">Jetzt eintragen</Link>
          </div>
        </div>
      )}

      <div className="kennzahlen">
        <div className="kennzahl">
          <span className="label">Forderungen</span>
          <span className="wert dpl tnum">{vorschau.forderungen.anzahl}</span>
          <span className="info">{jahr > aktuellesJahr ? `entstehen zum ${jahr}` : "fehlen noch"}</span>
        </div>
        <div className="kennzahl">
          <span className="label">Summe</span>
          <span className="wert dpl tnum">{formatCents(vorschau.forderungen.summe_cent)}</span>
          <span className="info">alle Beitragsarten</span>
        </div>
        <div className="kennzahl">
          <span className="label">Ohne Mandat</span>
          <span className="wert dpl tnum">{ohneMandat.length}</span>
          <span className="info">Personen, deren Beiträge warten</span>
        </div>
        <div className="kennzahl">
          <span className="label">Ohne Beitragsart</span>
          <span className="wert dpl tnum">{vorschau.ohne_beitragsart.length}</span>
          <span className="info">bekommen keinen Beitrag</span>
        </div>
      </div>

      <BeitragslaufKarte
        jahr={jahr}
        aktuellesJahr={aktuellesJahr}
        anzahl={vorschau.forderungen.anzahl}
        summeCent={vorschau.forderungen.summe_cent}
        stichtag={vorschau.stichtag}
      >
        {ohneMandat.length > 0 && (
          <div className="hinweis fehler">
            {/* Ein Textblock: Überschrift und Erklärung untereinander, nicht als
                zwei Spalten des Hinweises. */}
            <div className="hinweis-text">
              <strong>
                {ohneMandat.length} {ohneMandat.length === 1 ? "Person hat" : "Personen haben"} kein gültiges SEPA-Mandat.
              </strong>
              <p>
                Ihre Beiträge entstehen trotzdem und warten, bis ein Mandat da ist:{" "}
                {ohneMandat.slice(0, 8).map((z) => z.name).join(", ")}
                {ohneMandat.length > 8 && ` und ${ohneMandat.length - 8} weitere`}.
              </p>
            </div>
          </div>
        )}
      </BeitragslaufKarte>

      {/* Der nächste Schritt steht direkt darunter: was an Beiträgen offen ist,
          zieht als Nächstes ein Einzug ein - mit Ankündigung. */}
      {offen.anzahl > 0 && (
        <section className="naechster-schritt quer" aria-label="Einziehen">
          <div>
            <b className="titel">
              {offen.anzahl} {offen.anzahl === 1 ? "Beitrag" : "Beiträge"} über {formatCents(offenSumme)} noch nicht eingezogen
            </b>
            <p>Als Nächstes: Einzug vorbereiten. Dort legst du den Abbuchungstag fest, und jede Person bekommt ihre Ankündigung.</p>
          </div>
          <Link className="knopf haupt" href="/admin/finanzen/einzuege/neu?art=beitrag">Einzug vorbereiten</Link>
        </section>
      )}

      {vorschau.wechsel.length > 0 && (
        <section className="liste-abschnitt" aria-labelledby="h-wechsel">
          <Gruppenkopf titel="Wechsel der Beitragsart" id="h-wechsel" neben={String(vorschau.wechsel.length)} />
          <ul className="liste-gruppe" aria-label="Wechsel der Beitragsart">
            {vorschau.wechsel.map((w) => (
              <li key={w.mitgliedschaft_id}>
                <Listenzeile
                  href={`/admin/mitglieder/${w.person_id}`}
                  titel={w.name}
                  kontext={`${w.alte_art ?? "keine"} → ${w.neue_art ?? "keine"} · ${w.grund}`}
                />
              </li>
            ))}
          </ul>
        </section>
      )}
      <VorschauListe titel="Ohne Beitragsart" zeilen={vorschau.ohne_beitragsart} text={(z) => `${nummer(z)} · keine gültige Beitragsart`} />
      <VorschauListe titel="Ohne Preis" zeilen={vorschau.ohne_preis} text={(z) => `${z.beitragsart ?? "Beitragsart"} hat für ${jahr} keinen Preis`} />
      <VorschauListe titel="Ohne Geburtsdatum" zeilen={vorschau.ohne_geburtsdatum} text={(z) => `${z.beitragsart ?? "Beitragsart"} hat eine Altersgrenze`} />
      <VorschauListe titel="Paar unvollständig" zeilen={vorschau.paar_unvollstaendig} text={(z) => `${z.beitragsart ?? "Paar-Beitrag"} ohne zweite laufende Mitgliedschaft`} />

      <p className="mit">
        Die Beiträge entstehen von selbst. Eingezogen werden sie mit dem nächsten Einzug: Er schickt jeder
        Person die Vorabankündigung mit Betrag und Abbuchungstag.
      </p>
    </>
  );
}

/** Ohne anstehenden Einzug ist der Termin nur ein Vorschlag für einen neuen Einzug. */
function NaechsterEinzug({ tag, lauf, ueberfaellig, automatisch, einziehbar }: {
  ueberfaellig: boolean;
  tag: string;
  lauf: EinzugZeile | null;
  automatisch: boolean;
  einziehbar: boolean;
}) {
  const datum = new Date(`${tag}T12:00:00Z`);
  const monat = new Intl.DateTimeFormat("de-DE", { month: "short", timeZone: "UTC" }).format(datum).replace(".", "");
  return (
    <section className="naechster-einzug" aria-label="Nächster Einzug">
      <span className="datums-kachel gross" aria-hidden="true">
        <small>{monat}</small>
        <b>{datum.getUTCDate()}</b>
      </span>
      <span className="text">
        <b>Nächster Einzug{ueberfaellig ? " · überfällig seit " : lauf ? " am " : " · Vorschlag für den "}<time dateTime={tag}>{isoDateLabel(tag)}</time></b>
        <span>
          {lauf
            ? `${formatCents(lauf.summe_cent)} · ${lauf.anzahl} ${lauf.anzahl === 1 ? "Lastschrift" : "Lastschriften"} · ${beschriftung(EINZUGSSTAND, lauf.stand).bezeichnung}`
            : automatisch
              ? "Die App legt den Einzug mit dem Monatslauf an und kündigt ihn an."
              : "Die Automatik ist aus. Du kannst sie in den Einstellungen einschalten."}
        </span>
      </span>
      {lauf ? (
        <Link className="knopf haupt" href={`/admin/finanzen/einzuege/${lauf.id}`}>Einzug prüfen <span aria-hidden="true">›</span></Link>
      ) : einziehbar ? (
        <Link className="knopf haupt" href="/admin/finanzen/einzuege/neu">Einzug vorbereiten</Link>
      ) : (
        <Link className="knopf" href="/admin/einstellungen/lastschrift">Zu den Einstellungen</Link>
      )}
    </section>
  );
}

/** Fünf Karten, eine je Stand (Board Finanzen); ein Klick filtert die Tabelle. */
function StandKennzahlen({ summen, summenJahr, jahr }: {
  /** Je Stand Anzahl und Summe über alle Forderungen (forderungen_summen, Teil 21, S4) */
  summen: ForderungenSumme[];
  /** Dasselbe, nur Fälligkeiten im Jahr: für „bezahlt in …“ */
  summenJahr: ForderungenSumme[];
  jahr: number;
}) {
  type Summe = { anzahl: number; summe_cent: number };
  const von = (...staende: string[]): Summe => staende.map((s) => summeFuerStand(summen, s)).reduce(
    (a, b) => ({ anzahl: a.anzahl + b.anzahl, summe_cent: a.summe_cent + b.summe_cent }), { anzahl: 0, summe_cent: 0 },
  );
  const summe = (z: Summe) => formatCents(z.summe_cent);
  const n = (z: Summe) => `${z.anzahl} ${z.anzahl === 1 ? "Forderung" : "Forderungen"}`;
  const offen = von("offen");
  const ohne = summeFuerStand(summen, "offen").ohne_mandat;
  const angekuendigt = von("angekuendigt");
  const imEinzug = von("im_einzug");
  const zurueck = von("ruecklaeufer", "zur_klaerung");
  const klaerung = summeFuerStand(summen, "zur_klaerung").anzahl;
  const bezahlt = summeFuerStand(summenJahr, "bezahlt");
  const karten = [
    { s: "offen", z: offen, info: `${n(offen)}${ohne ? ` · ${ohne} ohne Mandat` : ""}` },
    { s: "angekuendigt", z: angekuendigt, info: `${n(angekuendigt)} insgesamt` },
    { s: "im_einzug", z: imEinzug, info: imEinzug.anzahl ? n(imEinzug) : "gerade kein Einzug offen" },
    { s: "ruecklaeufer", z: zurueck, info: `${n(zurueck)}${klaerung ? ` · ${klaerung} zur Klärung` : ""}` },
    { s: "bezahlt", z: bezahlt, info: `in ${jahr}` },
  ] as const;
  return (
    <div className="stand-kennzahlen">
      {karten.map((k) => {
        const b = FORDERUNGSSTAND[k.s];
        return (
          <Link key={k.s} href={`/admin/finanzen?abschnitt=forderungen&stand=${k.s}`} className={k.z.anzahl ? "stand-karte" : "stand-karte leer"}>
            <span className={`stand-label ${b.ton}`}>{b.bezeichnung}</span>
            <b className="tnum">{summe(k.z)}</b>
            <small>{k.info}</small>
          </Link>
        );
      })}
    </div>
  );
}
