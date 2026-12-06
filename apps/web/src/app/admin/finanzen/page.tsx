import Link from "next/link";
import { redirect } from "next/navigation";
import {
  CHARGE_KINDS, einzugGruppeSchluessel, formatCents, kasseTodos, translateDbError,
  type ChargeKind, type DebitBatchStatus,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { EinstellungsGruppe } from "@/components/EinstellungsGruppe";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { LaufListe, type LaufZeile } from "@/components/LaufListe";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { VerwaltungsKopf } from "@/components/VerwaltungsKopf";
import { ForderungVonHand } from "@/components/ForderungVonHand";
import { BeitragslaufKarte } from "@/components/BeitragslaufKarte";
import { BeitragsartenPflege, type BeitragsartZeile } from "@/components/BeitragsartenPflege";
import { type ForderungZeile } from "@/components/ForderungsListe";
import { ForderungsTabelle } from "@/components/ForderungsTabelle";

export const dynamic = "force-dynamic";

const ABSCHNITTE = [
  { wert: "uebersicht", label: "Übersicht" },
  { wert: "forderungen", label: "Forderungen" },
  { wert: "einzuege", label: "Einzüge" },
  { wert: "beitraege", label: "Jahresbeiträge" },
  { wert: "arten", label: "Beitragsarten" },
  { wert: "regeln", label: "Regeln" },
] as const;

/**
 * Die drei Reiter des Segment-Schalters (docs/design/clubhaus/verwaltung,
 * Regel 1); der Rest sind Unterseiten.
 *
 * „Übersicht“ zeigt, was zu tun ist, die Kennzahlen und die Getränkemonate.
 * Unter „Forderungen“ stehen auch die Quellen, aus denen sie entstehen; ein
 * Einzug kündigt sie an und zieht sie ein (TCM-67).
 */
const SEGMENTE: readonly string[] = ["uebersicht", "forderungen", "einzuege"];

/**
 * Alte Adressen aus Lesezeichen und Links leiten um, auch die der früheren
 * Kasse (`/admin/kasse` reicht ihre Parameter hierher weiter). "" ist die
 * Übersicht; die Einstellungen sind kein Teil, sondern Zeilen am Ende.
 */
const ALIAS: Record<string, string> = {
  start: "",
  lastschriften: "einzuege",
  lastschrift: "einzuege",
  abrechnen: "forderungen",
  lauf: "beitraege",
  einstellungen: "",
};

/** Unterseiten führen dorthin zurück, wo sie verlinkt sind. */
const ZURUECK: Record<string, string> = {
  beitraege: "/admin/finanzen?abschnitt=forderungen",
  arten: "/admin/finanzen#einstellungen",
  regeln: "/admin/finanzen#einstellungen",
};

/** Die fehlende Angabe und das Feld unter Regeln, das sie aufnimmt. */
const PFLICHT = [
  { key: "sepa.creditor_id", text: "die Gläubiger-Identifikationsnummer", anker: "glaeubiger-id" },
  { key: "sepa.creditor_iban", text: "die IBAN des Vereinskontos", anker: "iban" },
] as const;

/**
 * Die Lastschriftfelder kommen nach Schlüssel sortiert, die BIC also vor der
 * IBAN. Gelesen wird andersherum: erst das Konto, dann das Freiwillige.
 */
const LASTSCHRIFT_ZUERST = ["sepa.creditor_iban", "sepa.creditor_bic"];
function lastschriftRang(key: string): number {
  const i = LASTSCHRIFT_ZUERST.indexOf(key);
  return i === -1 ? LASTSCHRIFT_ZUERST.length : i;
}

function heuteInBerlin(): string {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(new Date());
}

const KEINE = Promise.resolve({ data: null, error: null });

/**
 * Alles, was Geld betrifft, an einem Ort (früher „Kasse“). Drei Reiter:
 * Übersicht (was zu tun ist, Kennzahlen, Getränkemonate), Forderungen
 * (nachschlagen und entstehen lassen) und Einzüge. Die Einstellungen stehen
 * am Ende.
 */
export default async function FinanzenSeite({
  searchParams,
}: {
  searchParams: Promise<{ abschnitt?: string; jahr?: string; stand?: string; art?: string; monat?: string; neu?: string; mitglied?: string }>;
}) {
  const parameter = await searchParams;
  const { abschnitt, jahr: jahrParam, stand: standParam, art: artParam } = parameter;

  // Die Getränkemonate stehen seit dem neuen Design bei den Getränken.
  if (abschnitt === "getraenke" || abschnitt === "getraenkemonate") redirect("/admin/getraenke#getraenkemonate");

  if (abschnitt !== undefined && abschnitt in ALIAS) {
    const ziel = new URLSearchParams();
    if (ALIAS[abschnitt]) ziel.set("abschnitt", ALIAS[abschnitt]);
    for (const [k, v] of Object.entries(parameter)) {
      if (k !== "abschnitt" && typeof v === "string") ziel.set(k, v);
    }
    const suche = ziel.toString();
    redirect(`/admin/finanzen${suche ? `?${suche}` : ""}${abschnitt === "einstellungen" ? "#einstellungen" : ""}`);
  }

  const gewaehlt = ABSCHNITTE.some((a) => a.wert === abschnitt) ? abschnitt! : "uebersicht";
  const art = CHARGE_KINDS.includes(artParam as ChargeKind) ? (artParam as ChargeKind) : null;
  const stand = STAENDE.some((s) => s.wert === standParam) ? standParam! : "";
  const segment = SEGMENTE.includes(gewaehlt);
  const unterseite = segment ? null : ABSCHNITTE.find((a) => a.wert === gewaehlt)!;
  const heute = heuteInBerlin();
  const jahr = Number(jahrParam) || Number(heute.slice(0, 4));

  const supabase = await createServerSupabase();

  const [
    vorschauRes, einstellungRes, monateRes, forderungenRes, artenRes, laeufeRes,
    mitgliederRes, gastRes, gruppenRes, getraenkeRes, einzugstagRes,
  ] = await Promise.all([
    gewaehlt === "beitraege" ? supabase.rpc("fee_run_preview", { p_year: jahr }) : KEINE,
    supabase
      .from("settings")
      .select("key, value, value_type, label, description, updated_at")
      .or("key.like.sepa.%,key.like.fees.%")
      .order("key"),
    KEINE,
    gewaehlt === "forderungen" || gewaehlt === "uebersicht"
      ? supabase.rpc("charge_overview", { p_limit: 2000 })
      : KEINE,
    gewaehlt === "arten" ? supabase.rpc("fee_type_overview", { p_year: jahr }) : KEINE,
    segment ? supabase.rpc("debit_batch_overview", { p_limit: 24 }) : KEINE,
    // Für „Forderung anlegen“: im Kopf jedes Reiters und unter den Quellen
    segment
      ? supabase
          .from("members")
          .select("id, first_name, last_name")
          .eq("status", "active")
          .order("last_name")
          .order("first_name")
      : KEINE,
    KEINE,
    segment || gewaehlt === "beitraege" ? supabase.rpc("einzug_gruppen") : KEINE,
    segment
      ? supabase.from("billing_periods").select("year, month, status").in("status", ["open", "closed"])
      : KEINE,
    gewaehlt === "uebersicht" || gewaehlt === "forderungen" ? supabase.rpc("naechster_einzugstag", {}) : KEINE,
  ]);

  // Eine gescheiterte Abfrage darf nicht wie "alles erledigt" oder "kein
  // Einzug" aussehen (B14). Die Abfragen eines Abschnitts sind alle nötig;
  // scheitert eine, steht statt des Abschnitts der Fehler.
  const ladefehler =
    vorschauRes.error ?? einstellungRes.error ?? monateRes.error ?? forderungenRes.error ??
    artenRes.error ?? laeufeRes.error ?? mitgliederRes.error ?? gastRes.error ??
    gruppenRes.error ?? getraenkeRes.error ?? einzugstagRes.error;

  const einstellungen = einstellungRes.data ?? [];
  const glaeubigerId = String(
    einstellungen.find((s) => s.key === "sepa.creditor_id")?.value ?? "",
  ).replace(/"/g, "");
  const wert = (k: string) => String(einstellungen.find((e) => e.key === k)?.value ?? "").replace(/"/g, "");
  const fehlend = PFLICHT.filter((p) => wert(p.key) === "");

  const laeufe = (laeufeRes.data ?? []) as LaufZeile[];
  const gruppen = gruppenRes.data ?? [];
  const todos = segment && !ladefehler
    ? kasseTodos({
        today: heute,
        gruppen: gruppen.map((g) => ({ ...g, kind: g.kind as ChargeKind })),
        einzuege: laeufe
          .filter((l) => l.status !== "completed")
          .map((l) => ({ ...l, status: l.status as DebitBatchStatus })),
        getraenkemonate: (getraenkeRes.data ?? []) as { year: number; month: number; status: "open" | "closed" }[],
      })
    : [];

  // Ein gelber Knopf je Seite (Regel 4), und zwar für das, was wirklich als
  // Nächstes dran ist: „Einzug vorbereiten“ nur, wenn es etwas einzuziehen
  // gibt, sonst die erste Aufgabe – etwa einen Getränkemonat schließen (U50).
  const naechste = todos[0];
  const einziehbar = gruppen.some((g) => g.anzahl > 0);
  const hauptaktion = einziehbar ? (
    <Link className="knopf haupt" href="/admin/finanzen/einzuege/neu">Einzug vorbereiten</Link>
  ) : naechste ? (
    <Link className="knopf haupt" href={naechste.href}>{naechste.action}</Link>
  ) : null;
  const forderungen = (forderungenRes.data ?? []) as unknown as ForderungZeile[];
  const laufend = laeufe.find((l) => l.status !== "completed" && l.item_count > 0) ?? null;
  const mitglieder = (mitgliederRes.data ?? []).map((m) => ({
    id: m.id,
    name: `${m.first_name ?? ""} ${m.last_name ?? ""}`.trim(),
  }));

  return (
    <div className="verwaltung kasse">
      {unterseite || gewaehlt === "einzuege" ? (
        <VerwaltungsKopf
          // Das Jahr steht im Titel statt in einer zweiten Überschrift darunter (U63)
          titel={unterseite ? (gewaehlt === "beitraege" ? `${unterseite.label} ${jahr}` : unterseite.label) : "Einzüge"}
          zurueck={{ href: ZURUECK[gewaehlt] ?? "/admin/finanzen", text: "Finanzen" }}
        >
          {gewaehlt === "einzuege" && hauptaktion}
        </VerwaltungsKopf>
      ) : (
        <VerwaltungsKopf
          titel="Finanzen"
          unterzeile="Jede Forderung mit ihrem Stand, vom Anlegen bis zum Geld auf dem Konto"
        >
          <Link className="knopf leise" href={`/admin/finanzen?abschnitt=beitraege&jahr=${jahr + 1}`}>Beitragslauf {jahr + 1} …</Link>
          {!ladefehler && <ForderungVonHand mitglieder={mitglieder} alsKnopf anfangsOffen={parameter.neu === "1"} vorwahl={parameter.mitglied} />}
        </VerwaltungsKopf>
      )}

      {ladefehler && (
        <Fehlerzustand titel="Die Finanzen ließen sich nicht laden." text={translateDbError(ladefehler)} />
      )}

      {(gewaehlt === "uebersicht" || gewaehlt === "forderungen") && (
        <>
          {/* Mit dem Weg direkt ins Feld (U50) */}
          {fehlend.length > 0 && (
            <div className="hinweis gold">
              Es fehlt noch {fehlend.map((f) => f.text).join(" und ")}. Ohne diese Angabe lässt sich
              keine Bankdatei erzeugen.{" "}
              <Link href={`/admin/einstellungen/lastschrift#${fehlend[0]!.anker}`}>Jetzt eintragen</Link>
            </div>
          )}

          {!ladefehler && (
            <>
              {typeof einzugstagRes.data === "string" && (
                <NaechsterEinzug
                  tag={einzugstagRes.data}
                  heute={heute}
                  frist={Number(wert("sepa.prenotification_days") || 14)}
                  automatisch={wert("sepa.auto_collection") === "true"}
                  angekuendigt={forderungen.filter((f) => f.status === "notified")}
                  href={laufend ? `/admin/finanzen/einzuege/${laufend.id}` : einziehbar ? "/admin/finanzen/einzuege/neu" : null}
                />
              )}
              <StandKennzahlen forderungen={forderungen} jahr={jahr} einzugstag={typeof einzugstagRes.data === "string" ? einzugstagRes.data : null} />
              <ForderungsTabelle forderungen={forderungen} jahr={jahr} artVorwahl={art} standVorwahl={stand} />
            </>
          )}
        </>
      )}

      {!ladefehler && gewaehlt === "einzuege" && (
        <>
          <p className="unterzeile">
            Ein Einzug fasst angekündigte Forderungen zu einer Bankdatei zusammen. Jeder
            Einzug hat einen Abbuchungstag und läuft durch vier Stände: angekündigt → Bankdatei erzeugt →
            eingereicht → abgeschlossen.
          </p>
          <section className="liste-abschnitt" aria-labelledby="h-laufend">
            <Gruppenkopf titel="Laufend" id="h-laufend" />
            <LaufListe
              laeufe={laeufe.filter((l) => l.status !== "completed")}
              heute={heute}
              leer="Gerade läuft kein Einzug."
            />
          </section>
          <section className="liste-abschnitt" aria-labelledby="h-abgeschlossen">
            <Gruppenkopf titel="Abgeschlossen" id="h-abgeschlossen" />
            <LaufListe
              laeufe={laeufe.filter((l) => l.status === "completed")}
              heute={heute}
              leer="Noch kein Einzug abgeschlossen."
            />
          </section>
          <GeldErklaerung />
        </>
      )}

      {!ladefehler && gewaehlt === "beitraege" && (
        <Jahresbeitraege
          jahr={jahr}
          zeilen={(vorschauRes.data ?? []) as VorschauZeile[]}
          glaeubigerId={glaeubigerId}
          einstellungen={einstellungen}
          offen={
            gruppen.find((g) => g.kind === "fee" && g.period_label === String(jahr) && !g.ruecklaeufer) ?? null
          }
        />
      )}

      {!ladefehler && gewaehlt === "arten" && (
        <BeitragsartenPflege
          arten={(artenRes.data ?? []) as unknown as BeitragsartZeile[]}
          jahr={jahr}
        />
      )}

      {!ladefehler && gewaehlt === "regeln" && (
        <>
          <EinstellungsGruppe
            titel="Fälligkeit"
            text="Wann der Jahresbeitrag eingezogen wird."
            eintraege={einstellungen.filter((e) => e.key.startsWith("fees."))}
          />
          <EinstellungsGruppe
            titel="Lastschrift"
            text="Gläubiger-ID, Format und Vorabankündigung."
            eintraege={einstellungen
              .filter((e) => e.key.startsWith("sepa."))
              .sort((a, b) => lastschriftRang(a.key) - lastschriftRang(b.key))}
          />
        </>
      )}

      {/* Die Einrichtung braucht man selten: Zeilen am Ende statt eines Teils im Schalter */}
      {segment && (
        <section className="liste-abschnitt" id="einstellungen" aria-labelledby="h-einstellungen">
          <Gruppenkopf titel="Einstellungen" id="h-einstellungen" />
          <ul className="liste-gruppe" aria-label="Einrichtung der Finanzen">
            <li>
              <Listenzeile
                href="/admin/finanzen?abschnitt=arten"
                titel="Beitragsarten"
                kontext="Was ein Mitglied im Jahr zahlt"
              />
            </li>
            <li>
              <Listenzeile
                href="/admin/finanzen?abschnitt=regeln"
                titel="Regeln"
                kontext="Fälligkeit, Gläubiger-ID, IBAN und Bankdatei"
              />
            </li>
          </ul>
        </section>
      )}
    </div>
  );
}


/** Die vier Schritte als Erklärung für alle, die die Finanzen nicht kennen. */
function GeldErklaerung() {
  return (
    <section className="karte gross geld-erklaerung" aria-labelledby="h-geld">
      <h2 className="dpl" id="h-geld">So läuft das Geld</h2>
      <ol>
        <li><b>1 · Forderung</b><span>Entsteht beim Abrechnen: Beitrag, Getränke, Arbeitsdienst, Gast oder von Hand.</span></li>
        <li><b>2 · Einzug vorbereiten</b><span>Forderungen wählen, Abbuchungstag festlegen. Die Mitglieder bekommen die Ankündigung.</span></li>
        <li><b>3 · Datei einreichen</b><span>Sofort möglich. Die Bank bucht erst am festgelegten Tag ab.</span></li>
        <li><b>4 · Rückläufer</b><span>Bis zu acht Wochen danach. Dann ist der Einzug abgeschlossen.</span></li>
      </ol>
    </section>
  );
}

interface VorschauZeile {
  member_id: string;
  member_name: string;
  payer_name: string;
  fee_types: string;
  amount_cents: number;
  has_mandate: boolean;
  already_charged: boolean;
}

function Jahresbeitraege({
  jahr, zeilen, glaeubigerId, einstellungen, offen,
}: {
  jahr: number;
  zeilen: VorschauZeile[];
  glaeubigerId: string;
  einstellungen: { key: string; value: unknown }[];
  /** Was von diesem Jahr noch eingezogen werden kann (einzug_gruppen) */
  offen: { kind: string; period_label: string | null; ruecklaeufer: boolean; anzahl: number; summe_cents: number } | null;
}) {
  const summe = zeilen.reduce((s, z) => s + (z.amount_cents ?? 0), 0);
  const ohneMandat = zeilen.filter((z) => !z.has_mandate);
  const schonBerechnet = zeilen.filter((z) => z.already_charged);

  const zahl = (schluessel: string, ersatz: number) =>
    Number(einstellungen.find((e) => e.key === schluessel)?.value ?? ersatz);

  // Der Vorschlag kommt aus den Einstellungen; ändern lässt er sich trotzdem.
  const faellig = `${jahr}-${String(zahl("fees.annual_run_month", 1)).padStart(2, "0")}-${String(
    zahl("fees.annual_run_day", 15),
  ).padStart(2, "0")}`;

  return (
    <>
      <div className="abschnittskopf">
        <nav className="filterchips" aria-label="Jahr">
          <Link href={`/admin/finanzen?abschnitt=beitraege&jahr=${jahr - 1}`}>‹ {jahr - 1}</Link>
          <Link href={`/admin/finanzen?abschnitt=beitraege&jahr=${jahr}`} aria-current="true">
            {jahr}
          </Link>
          <Link href={`/admin/finanzen?abschnitt=beitraege&jahr=${jahr + 1}`}>{jahr + 1} ›</Link>
          {jahr !== Number(heuteInBerlin().slice(0, 4)) && <Link href="/admin/finanzen?abschnitt=beitraege">Dieses Jahr</Link>}
        </nav>
      </div>

      {!glaeubigerId && (
        <div className="hinweis fehler">
          Die Gläubiger-Identifikationsnummer fehlt noch. Sie steht im bisherigen Vereinsprogramm eBuSy
          und muss unverändert übernommen werden – nur dann bleiben die bestehenden Mandate gültig.
          Ohne sie lässt sich keine Bankdatei erzeugen.
        </div>
      )}

      <div className="kennzahlen">
        <div className="kennzahl">
          <span className="label">Mitglieder</span>
          <span className="wert dpl tnum">{zeilen.length}</span>
          <span className="info">mit Beitrag {jahr}</span>
        </div>
        <div className="kennzahl">
          <span className="label">Summe</span>
          <span className="wert dpl tnum">{formatCents(summe)}</span>
          <span className="info">alle Beitragsarten</span>
        </div>
        <div className="kennzahl">
          <span className="label">Ohne Mandat</span>
          <span className="wert dpl tnum">{ohneMandat.length}</span>
          <span className="info">gehen nicht in den Einzug</span>
        </div>
        <div className="kennzahl">
          <span className="label">Bereits berechnet</span>
          <span className="wert dpl tnum">{schonBerechnet.length}</span>
          <span className="info">Forderung erzeugt</span>
        </div>
      </div>

      {ohneMandat.length > 0 && (
        <div className="hinweis fehler">
          <strong>{ohneMandat.length} Mitglieder haben kein gültiges SEPA-Mandat.</strong> Es fehlt,
          ist widerrufen oder seit 36 Monaten ungenutzt und damit erloschen. Ohne neues Mandat
          gehen sie nicht in den Einzug:{" "}
          {ohneMandat.slice(0, 8).map((z) => z.member_name).join(", ")}
          {ohneMandat.length > 8 && ` und ${ohneMandat.length - 8} weitere`}.
        </div>
      )}

      {/* Gezählt wird nur, was eine Forderung ergibt: beitragsbefreite
          Mitglieder stehen mit 0,00 € in der Vorschau, bekommen nie eine
          Forderung und würden den Knopf sonst für immer stehen lassen. */}
      <BeitragslaufKarte
        jahr={jahr}
        mitglieder={zeilen.filter((z) => z.amount_cents > 0).length}
        summeCents={zeilen.filter((z) => !z.already_charged).reduce((s, z) => s + z.amount_cents, 0)}
        schonBerechnet={schonBerechnet.length}
        faelligAm={faellig}
      />

      {/* Der naechste Schritt steht direkt darunter: wer gerade Forderungen
          erzeugt hat, zieht sie als Naechstes ein - mit Ankuendigung. */}
      {offen && offen.anzahl > 0 && (
        <section className="naechster-schritt quer" aria-label="Einziehen">
          <div>
            <b className="titel">
              {offen.anzahl} {offen.anzahl === 1 ? "Forderung" : "Forderungen"} über{" "}
              {formatCents(offen.summe_cents)} noch nicht eingezogen
            </b>
            <p>Als Nächstes: Einzug vorbereiten. Dort legst du den Abbuchungstag fest, und die Mitglieder bekommen ihre Ankündigung.</p>
          </div>
          <Link
            className="knopf haupt"
            href={`/admin/finanzen/einzuege/neu?gruppe=${encodeURIComponent(
              einzugGruppeSchluessel({ kind: "fee", period_label: String(jahr), ruecklaeufer: false }),
            )}`}
          >
            Einzug vorbereiten
          </Link>
        </section>
      )}

      <section className="liste-abschnitt" aria-labelledby="h-positionen">
        <Gruppenkopf titel="Positionen" id="h-positionen" neben={`${zeilen.length} · ${formatCents(summe)}`} />
        <ul className="liste-gruppe" aria-label="Positionen">
          {zeilen.map((z) => (
            <li key={z.member_id}>
              <Listenzeile
                titel={z.member_name}
                kontext={`${z.fee_types} · ${
                  z.has_mandate ? "Mandat" : "kein Mandat"
                }`}
                neben={
                  <span className="neben">
                    <span className="betrag tnum">{formatCents(z.amount_cents ?? 0)}</span>
                    {!z.has_mandate ? (
                      <span className="statusmarke rot">kein Mandat</span>
                    ) : (
                      <span className={`statusmarke${z.already_charged ? " gruen" : ""}`}>
                        {z.already_charged ? "berechnet" : "offen"}
                      </span>
                    )}
                  </span>
                }
              />
            </li>
          ))}
        </ul>
      </section>

      <p className="mit">
        Nach dem Erzeugen der Forderungen folgt der Einzug: Er schickt jedem Mitglied die
        Vorabankündigung mit Betrag und Abbuchungstag und legt die Bankdatei an.
      </p>
    </>
  );
}

const STAENDE = [
  { wert: "", label: "Alle" },
  { wert: "open", label: "Offen" },
  { wert: "notified", label: "Angekündigt" },
  { wert: "submitted", label: "Im Einzug" },
  { wert: "settled", label: "Bezahlt" },
  { wert: "returned", label: "Zurückgebucht" },
] as const;



/**
 * Der nächste Einzug als Band oben in der Übersicht (Board Finanzen): wann
 * er ist und ob die App ihn von selbst ankündigt (sepa.auto_collection).
 */
function NaechsterEinzug({
  tag, heute, frist, automatisch, angekuendigt, href,
}: {
  tag: string; heute: string; frist: number; automatisch: boolean;
  angekuendigt: ForderungZeile[];
  /** Der laufende Einzug oder „Einzug vorbereiten“; null, wenn es nichts einzuziehen gibt */
  href: string | null;
}) {
  const tage = Math.round((Date.parse(`${tag}T12:00:00Z`) - Date.parse(`${heute}T12:00:00Z`)) / 86_400_000);
  const datum = new Date(`${tag}T12:00:00Z`);
  const monat = new Intl.DateTimeFormat("de-DE", { month: "short", timeZone: "UTC" }).format(datum).replace(".", "");
  const ankuendigung = new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", timeZone: "UTC" })
    .format(new Date(Date.parse(`${tag}T12:00:00Z`) - frist * 86_400_000));
  const summe = angekuendigt.reduce((s, f) => s + f.amount_cents, 0);
  const personen = new Set(angekuendigt.map((f) => f.member_id)).size;
  return (
    <section className="naechster-einzug" aria-label="Nächster Einzug">
      <span className="datums-kachel gross" aria-hidden="true">
        <small>{monat}</small>
        <b>{datum.getUTCDate()}</b>
      </span>
      <span className="text">
        <b>{tage <= 0 ? "Einzug heute" : tage === 1 ? "Nächster Einzug morgen" : `Nächster Einzug in ${tage} Tagen`}</b>
        <span>
          {angekuendigt.length > 0
            ? `${formatCents(summe)} von ${personen} ${personen === 1 ? "Mitglied" : "Mitgliedern"} · angekündigt${automatisch ? ` am ${ankuendigung}` : ""}`
            : automatisch
              ? `Die App kündigt ihn am ${ankuendigung} an und legt ihn von selbst an.`
              : "Die Automatik ist aus. Bereite den Einzug von Hand vor oder schalte sie in den Einstellungen ein."}
        </span>
      </span>
      {href ? (
        <Link className="knopf haupt" href={href}>Einzug prüfen <span aria-hidden="true">›</span></Link>
      ) : (
        <Link className="knopf" href="/admin/einstellungen/lastschrift">Zu den Regeln</Link>
      )}
    </section>
  );
}

/** Fünf Karten, eine je Stand (Board Finanzen); ein Klick filtert die Tabelle. */
function StandKennzahlen({ forderungen, jahr, einzugstag }: { forderungen: ForderungZeile[]; jahr: number; einzugstag: string | null }) {
  const von = (s: ForderungZeile["status"]) => forderungen.filter((f) => f.status === s);
  const summe = (z: ForderungZeile[]) => formatCents(z.reduce((s, f) => s + f.amount_cents, 0));
  const n = (z: ForderungZeile[]) => `${z.length} ${z.length === 1 ? "Forderung" : "Forderungen"}`;
  const offen = von("open");
  const ohne = offen.filter((f) => !f.hat_mandat).length;
  const bezahlt = von("settled").filter((f) => (f.due_date ?? f.created_at).startsWith(String(jahr)));
  const tag = einzugstag ? new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", timeZone: "UTC" }).format(new Date(`${einzugstag}T12:00:00Z`)) : null;
  const karten = [
    { s: "open", label: "Offen", ton: "gelb", z: offen, info: `${n(offen)}${ohne ? ` · ${ohne} ohne Mandat` : ""}` },
    { s: "notified", label: "Angekündigt", ton: "blau", z: von("notified"), info: `${n(von("notified"))}${tag ? ` · Einzug ${tag}` : ""}` },
    { s: "submitted", label: "Im Einzug", ton: "blau", z: von("submitted"), info: von("submitted").length ? n(von("submitted")) : "gerade kein Einzug offen" },
    { s: "returned", label: "Rückläufer", ton: "rot", z: von("returned"), info: n(von("returned")) },
    { s: "settled", label: "Bezahlt", ton: "gruen", z: bezahlt, info: `in ${jahr}` },
  ];
  return (
    <div className="stand-kennzahlen">
      {karten.map((k) => (
        <Link key={k.s} href={`/admin/finanzen?abschnitt=forderungen&stand=${k.s}`} className="stand-karte">
          <span className={`stand-label ${k.ton}`}>{k.label}</span>
          <b className="tnum">{summe(k.z)}</b>
          <small>{k.info}</small>
        </Link>
      ))}
    </div>
  );
}
