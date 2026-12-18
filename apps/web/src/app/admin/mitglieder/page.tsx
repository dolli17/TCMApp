import Link from "next/link";
import {
  EINLADUNGS_STATUS_TEXT, formatCents, forderungenUebersichtLesen, istOffeneForderung, istOffenerAntrag, memberCategory, rollenMarken,
  translateDbError, type MemberCategory,
} from "@tcm/core";
import { ladeEinladungsstatus } from "@/lib/einladungen";
import { createServerSupabase } from "@/lib/supabase/server";
import { MitgliederKopf } from "@/components/MitgliederKopf";
import { MitgliederExport, MitgliederTabelle, type MitgliedZeile } from "@/components/MitgliederTabelle";
import { FilterMenue } from "@/components/FilterMenue";
import { berlinJahr, ladeBeitragsarten } from "@/lib/beitragsarten";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { Leerzustand } from "@/components/Leerzustand";
import { LiveSuche } from "@/components/LiveSuche";

export const dynamic = "force-dynamic";

/**
 * Welche Personen die Datenbank liefert (personen_uebersicht, p_filter). Alte
 * Links (?filter=aktiv|archiviert) wirken weiter.
 */
type Bestand = "mitglieder" | "ausgetreten" | "ohne_mitgliedschaft" | "gesperrt" | "alle" | "ohne_mandat";
const BESTAND: Record<string, Bestand> = {
  mitglieder: "mitglieder", aktiv: "mitglieder", ausgetreten: "ausgetreten", archiviert: "ausgetreten",
  ohne_mitgliedschaft: "ohne_mitgliedschaft", gesperrt: "gesperrt", alle: "alle",
};

/** Rollen-Filter aus früheren Chips (?art=vorstand) - alte Links wirken weiter. */
const ROLLEN = ["vorstand", "platzwart", "admins"] as const;
type Rolle = (typeof ROLLEN)[number];

/**
 * Die Ansichten über der Tabelle (Board VwMitglieder): fest vorgegeben, je
 * mit Anzahl. „Ausgetreten“, „Ohne Mitgliedschaft“ und „Gesperrt“ laden einen
 * anderen Bestand.
 */
type Ansicht =
  | "" | "ohne-mandat" | "offen" | "ohne-login" | "neu" | "ausgetreten" | "ohne-mitgliedschaft" | "gesperrt"
  | "onboarding" | MemberCategory | Rolle;
const ANSICHTEN: { wert: Ansicht; label: string }[] = [
  { wert: "", label: "Alle Mitglieder" },
  { wert: "ohne-mandat", label: "Ohne Mandat" },
  { wert: "offen", label: "Offener Betrag" },
  { wert: "ohne-login", label: "Ohne Zugang" },
  { wert: "neu", label: "Neu seit 30 Tagen" },
  { wert: "ausgetreten", label: "Ausgetreten" },
  { wert: "ohne-mitgliedschaft", label: "Ohne Mitgliedschaft" },
];
const WEITERE_ANSICHTEN: Ansicht[] = ["gesperrt", "onboarding", "aktiv", "jugend", "passiv", ...ROLLEN];
/** Ansichten mit eigenem Bestand: ihre Zahl steht nicht in der Leiste. */
const EIGENER_BESTAND: Partial<Record<Ansicht, "ausgetreten" | "ohne_mitgliedschaft" | "gesperrt">> = {
  ausgetreten: "ausgetreten", "ohne-mitgliedschaft": "ohne_mitgliedschaft", gesperrt: "gesperrt",
};

const JE_SEITE = 50;

type Parameter = {
  q?: string; filter?: string; art?: string; seite?: string; sort?: string; neu?: string;
  beitrag?: string | string[]; mandat?: string; login?: string;
  eintritt?: string | string[]; alter?: string | string[];
};
const liste = (w: string | string[] | undefined) => (w === undefined ? [] : Array.isArray(w) ? w : [w]);

/** Altersgruppe aus dem Geburtsdatum am heutigen Tag */
function altersgruppe(geburtsdatum: string | null, heute: Date): string | null {
  if (!geburtsdatum) return null;
  const g = new Date(`${geburtsdatum}T12:00:00Z`);
  let jahre = heute.getUTCFullYear() - g.getUTCFullYear();
  const m = heute.getUTCMonth() - g.getUTCMonth();
  if (m < 0 || (m === 0 && heute.getUTCDate() < g.getUTCDate())) jahre -= 1;
  return jahre < 18 ? "unter18" : jahre < 30 ? "18-29" : jahre < 60 ? "30-59" : "60plus";
}
const ALTER = [
  { wert: "unter18", label: "unter 18" },
  { wert: "18-29", label: "18 bis 29" },
  { wert: "30-59", label: "30 bis 59" },
  { wert: "60plus", label: "60 und älter" },
];

const STAND_TEXT: Record<string, string> = {
  ausgetreten: "ausgetreten",
  kuenftig: "Eintritt folgt",
  ohne_mitgliedschaft: "ohne Mitgliedschaft",
};

/**
 * Die Mitgliederliste (Board VwMitglieder)
 *
 * Kopf mit Zahl der Mitglieder und wartenden Anträge, rechts Export und
 * „Neues Mitglied“. Darunter die Ansichten mit Anzahl, Suche und
 * Filtermenüs, dann die Tabelle; eine Zeile führt zur Akte der Person.
 *
 * Die Personen kommen aus personen_uebersicht. Beitragsart, Mandat, offener
 * Betrag und der Stand des Onboardings werden daneben gelesen und hier nur
 * zusammengestellt.
 */
export default async function MitgliederSeite({
  searchParams,
}: {
  searchParams: Promise<Parameter>;
}) {
  const p = await searchParams;
  const { q, filter, seite } = p;
  // Ohne ?art= entscheidet die Rolle aus ?filter= (Vorstand, …); die leere
  // Ansicht „Alle Mitglieder“ darf sie nicht verdecken.
  const ansichtWahl: Ansicht = p.art && ([...ANSICHTEN.map((a) => a.wert), ...WEITERE_ANSICHTEN] as string[]).includes(p.art)
    ? (p.art as Ansicht)
    : ROLLEN.find((r) => r === filter) ?? "";
  // „Ohne Mandat“ zählt und filtert die Datenbank (personen_uebersicht mit
  // ohne_mandat, Teil 21, S3): auch Zahler ohne eigene Mitgliedschaft.
  const gewaehlt: Bestand = ansichtWahl === "ohne-mandat"
    ? "ohne_mandat"
    : EIGENER_BESTAND[ansichtWahl] ?? BESTAND[filter ?? ""] ?? "mitglieder";
  const suche = (q ?? "").trim().slice(0, 60);
  const beitragWahl = liste(p.beitrag);
  const eintrittWahl = liste(p.eintritt);
  const alterWahl = liste(p.alter);
  const mandatWahl = p.mandat === "gueltig" || p.mandat === "fehlt" ? p.mandat : "";
  const loginWahl = p.login === "aktiv" || p.login === "eingeladen" || p.login === "kein" ? p.login : "";
  const absteigend = p.sort === "za";
  const jetzt = new Date();
  const heute = new Intl.DateTimeFormat("sv-SE", { timeZone: "Europe/Berlin" }).format(jetzt);
  const supabase = await createServerSupabase();

  // personen_uebersicht filtert, sucht und sortiert in der Datenbank. Der
  // Suchbegriff geht als Parameter hinein, nicht in einen Filterausdruck.
  //
  // Für Beitragsart, Mandat und Onboarding gibt es keine RPC über alle
  // Personen; die Verwaltung liest dafür die Tabellen (volle Rechte, RLS).
  const [
    { data, error }, zuordnungRes, mandateRes, zahlerRes, forderungenRes, personenRes, beitragsarten, antraegeRes, ohneMandatRes,
    ohneMandatAnzahlRes,
  ] =
    await Promise.all([
      supabase.rpc("personen_uebersicht", { p_filter: gewaehlt, p_suche: suche || undefined, p_limit: 1000 }),
      supabase
        .from("beitragszuordnungen")
        .select("gueltig_ab, gueltig_bis, beitragsart_id, mitgliedschaften(person_id)")
        .lte("gueltig_ab", heute)
        .or(`gueltig_bis.is.null,gueltig_bis.gte.${heute}`),
      supabase.from("mandate").select("person_id").eq("stand", "aktiv"),
      supabase.from("mitgliedschaften").select("person_id, zahler_id, beginn").order("beginn", { ascending: false }),
      supabase.rpc("forderungen_uebersicht", { p_filter: { grenze: 5000 } }),
      supabase.from("personen").select("id, onboarding_abgeschlossen_am, auth_user_id"),
      ladeBeitragsarten(supabase, berlinJahr(), false),
      supabase.rpc("antraege_uebersicht", { p_filter: "offen" }),
      supabase.rpc("personen_uebersicht", { p_filter: "ohne_mandat", p_suche: suche || undefined, p_limit: 1000 }),
      // Die Zahl der Ansicht „Ohne Mandat“ ohne die Grenze von 1000 Zeilen
      // (personen_anzahl, Teil 23, Z-b); dieselbe wie die Kachel auf /admin.
      supabase.rpc("personen_anzahl", { p_filter: "ohne_mandat", p_suche: suche || undefined }),
    ]);

  if (error) {
    return <Fehlerzustand text={translateDbError(error)} />;
  }

  // Die Namen der Beitragsarten kommen aus beitragsarten_uebersicht. Das
  // Schlüsselpfand ist kein Beitrag und steht nicht in der Spalte.
  const artNach = new Map(beitragsarten.filter((a) => a.code !== "schluesselpfand").map((a, i) => [a.id, { ...a, reihenfolge: i }]));
  // Im Fenster „Neues Mitglied“ nur, was sich einer Person zuordnen lässt.
  const zuordenbar = await ladeBeitragsarten(supabase);
  const beitrag = new Map<string, { code: string; name: string; reihenfolge: number }[]>();
  for (const z of zuordnungRes.data ?? []) {
    const art = artNach.get(z.beitragsart_id);
    const person = z.mitgliedschaften?.person_id;
    if (art && person) beitrag.set(person, [...(beitrag.get(person) ?? []), art]);
  }
  // Eingezogen wird beim Zahler: wer für eine Person zahlt, dessen Mandat gilt
  // (die neueste Mitgliedschaft entscheidet, mitgliedschaften.zahler_id).
  const mitMandatSelbst = new Set((mandateRes.data ?? []).map((m) => m.person_id));
  const zahlerVon = new Map<string, string>();
  for (const z of zahlerRes.data ?? []) if (!zahlerVon.has(z.person_id) && z.zahler_id) zahlerVon.set(z.person_id, z.zahler_id);
  const mitMandat = { has: (id: string) => mitMandatSelbst.has(zahlerVon.get(id) ?? id) };
  const offen = new Map<string, number>();
  for (const f of forderungenRes.error ? [] : forderungenUebersichtLesen(forderungenRes.data)) {
    if (istOffeneForderung(f)) offen.set(f.person_id, (offen.get(f.person_id) ?? 0) + f.betrag_cent);
  }
  const onboarding = new Map((personenRes.data ?? []).map((x) => [x.id, x]));
  const ohneMandat = new Set((ohneMandatRes.data ?? []).map((x) => x.id));
  const ohneMandatAnzahl = ohneMandatAnzahlRes.error ? ohneMandat.size : (ohneMandatAnzahlRes.data ?? 0);
  const nebenFehler = ohneMandatRes.error ?? ohneMandatAnzahlRes.error ?? zuordnungRes.error ?? mandateRes.error ?? zahlerRes.error ?? forderungenRes.error ?? personenRes.error;

  // Personen mit Zugang, deren Onboarding offen ist: Stand der Einladung (O24).
  const offeneIds = (data ?? [])
    .filter((m) => { const o = onboarding.get(m.id); return o && o.auth_user_id && !o.onboarding_abgeschlossen_am; })
    .map((m) => m.id);
  const einladungen = await ladeEinladungsstatus(offeneIds);

  const zeilen = (data ?? []).map((m) => {
    const arten = (beitrag.get(m.id) ?? []).sort((a, b) => a.reihenfolge - b.reihenfolge);
    return {
      ...m,
      beitragsart: arten.map((f) => f.name).join(" + ") || null,
      kategorie: memberCategory(arten),
      mandat: mitMandat.has(m.id),
      offenCent: offen.get(m.id) ?? 0,
      einladung: einladungen.get(m.id) ?? null,
      beitragCodes: arten.map((f) => f.code),
    };
  });

  const vor30 = new Date(jetzt.getTime() - 30 * 24 * 3600_000).toISOString().slice(0, 10);
  const login = (z: (typeof zeilen)[number]): "aktiv" | "eingeladen" | "kein" =>
    z.einladung ? "eingeladen" : z.hat_zugang ? "aktiv" : "kein";

  /** Passt die Zeile zur Ansicht? */
  function inAnsicht(z: (typeof zeilen)[number], a: Ansicht): boolean {
    switch (a) {
      case "": case "ausgetreten": case "ohne-mitgliedschaft": case "gesperrt": return true;
      case "ohne-mandat": return ohneMandat.has(z.id);
      case "offen": return z.offenCent > 0;
      case "ohne-login": return login(z) === "kein";
      case "neu": return (z.beginn ?? "") >= vor30;
      case "onboarding": return z.einladung !== null;
      case "admins": return z.rollen.includes("app_admin");
      case "vorstand": return z.rollen.includes("vorstand");
      case "platzwart": return z.rollen.includes("platzwart");
      default: return z.kategorie === a;
    }
  }
  /** Passt die Zeile zu den Filtermenüs? */
  function inFiltern(z: (typeof zeilen)[number]): boolean {
    if (beitragWahl.length > 0 && !z.beitragCodes.some((c) => beitragWahl.includes(c))) return false;
    if (mandatWahl && (mandatWahl === "gueltig") !== z.mandat) return false;
    if (loginWahl && login(z) !== loginWahl) return false;
    if (eintrittWahl.length > 0 && !eintrittWahl.includes((z.beginn ?? "").slice(0, 4))) return false;
    if (alterWahl.length > 0 && !alterWahl.includes(altersgruppe(z.geburtsdatum, jetzt) ?? "")) return false;
    return true;
  }

  const gefiltert = zeilen
    .filter((z) => inAnsicht(z, ansichtWahl) && inFiltern(z))
    .sort((a, b) => {
      const v = `${a.nachname} ${a.vorname}`.localeCompare(`${b.nachname} ${b.vorname}`, "de");
      return absteigend ? -v : v;
    });
  const seiten = Math.max(1, Math.ceil(gefiltert.length / JE_SEITE));
  const seiteNr = Math.min(seiten, Math.max(1, Number(seite) || 1));
  const sichtbar = gefiltert.slice((seiteNr - 1) * JE_SEITE, seiteNr * JE_SEITE);

  // Anzahlen in den Menüs: innerhalb der Ansicht, ohne den eigenen Filter
  const basis = zeilen.filter((z) => inAnsicht(z, ansichtWahl));
  const zaehle = (f: (z: (typeof zeilen)[number]) => boolean) => basis.filter(f).length;
  const eintrittsjahre = [...new Set(zeilen.map((z) => (z.beginn ?? "").slice(0, 4)).filter(Boolean))].sort().reverse().slice(0, 8);
  // Die Beitragsarten, die in der Liste vorkommen, in ihrer Reihenfolge
  const arten = beitragsarten.filter((a) => zeilen.some((z) => z.beitragCodes.includes(a.code)));
  const mitgliederAnzahl = zeilen.filter((z) => z.stand === "mitglied").length;
  const antraege = (antraegeRes.data ?? []).filter(istOffenerAntrag).length;

  /** Alle Parameter behalten, einzelne ändern. */
  function link(aenderung: Partial<Record<"art" | "seite" | "sort", string>>): string {
    const u = new URLSearchParams();
    const art = aenderung.art ?? ansichtWahl;
    if (art) u.set("art", art);
    if (filter === "alle" && !EIGENER_BESTAND[art as Ansicht]) u.set("filter", filter);
    if (suche) u.set("q", suche);
    for (const b of beitragWahl) u.append("beitrag", b);
    if (mandatWahl) u.set("mandat", mandatWahl);
    if (loginWahl) u.set("login", loginWahl);
    for (const e of eintrittWahl) u.append("eintritt", e);
    for (const a of alterWahl) u.append("alter", a);
    const sort = aenderung.sort ?? (absteigend ? "za" : "");
    if (sort) u.set("sort", sort);
    if (aenderung.seite && aenderung.seite !== "1") u.set("seite", aenderung.seite);
    const s = u.toString();
    return `/admin/mitglieder${s ? `?${s}` : ""}`;
  }

  const loginText = (m: (typeof zeilen)[number]) =>
    m.einladung ? EINLADUNGS_STATUS_TEXT[m.einladung].replace("Einladung ausstehend", "eingeladen") : m.hat_zugang ? "aktiv" : "kein Zugang";
  const zeile = (m: (typeof zeilen)[number], mitZusatz: boolean): MitgliedZeile => ({
    id: m.id,
    vorname: m.vorname,
    nachname: m.nachname,
    nummer: m.nummer || null,
    email: m.email || null,
    beitragsart: m.beitragsart,
    beginn: m.beginn || null,
    mandat: m.mandat,
    login: login(m),
    loginText: loginText(m),
    offen: m.offenCent > 0 ? formatCents(m.offenCent) : null,
    zusatz: mitZusatz
      ? [STAND_TEXT[m.stand] ?? null, m.gesperrt ? "gesperrt" : null, ...rollenMarken(m.rollen)].filter(Boolean).join(" · ") || null
      : null,
  });
  const tabelle = sichtbar.map((m) => zeile(m, true));
  const exportZeilen = gefiltert.map((m) => zeile(m, false));
  const filterAktiv = beitragWahl.length + eintrittWahl.length + alterWahl.length > 0
    || mandatWahl !== "" || loginWahl !== "" || suche !== "";

  return (
    <div className="verwaltung mitglieder mitglieder-neu">
      <header className="verwaltung-kopf">
        <div>
          <div className="titelzeile"><h1 className="pagetitle">Mitglieder</h1></div>
          <p className="unterzeile">
            {gewaehlt === "mitglieder" ? `${mitgliederAnzahl} Mitglieder` : `${zeilen.length} Personen`}
            {antraege > 0 && <> · <Link href="/admin/mitglieder/antraege">{antraege} {antraege === 1 ? "Antrag wartet" : "Anträge warten"}</Link></>}
          </p>
        </div>
        <div className="kopf-aktionen">
          <MitgliederExport zeilen={exportZeilen} />
          <MitgliederKopf beitragsarten={zuordenbar} offen={p.neu === "1"} />
        </div>
      </header>

      <nav className="ansichten" aria-label="Ansichten">
        {ANSICHTEN.map((a) => (
          <Link key={a.label} href={link({ art: a.wert, seite: "1" })} aria-current={a.wert === ansichtWahl ? "true" : undefined}>
            {a.label}
            {a.wert === "ohne-mandat" ? (
              <span className="zahl tnum">{ohneMandatAnzahl}</span>
            ) : !EIGENER_BESTAND[a.wert] && !EIGENER_BESTAND[ansichtWahl] && gewaehlt !== "ohne_mandat" && (
              <span className="zahl tnum">{zeilen.filter((z) => inAnsicht(z, a.wert)).length}</span>
            )}
          </Link>
        ))}
      </nav>

      <form className="mitglieder-filter" role="search">
        {ansichtWahl && <input type="hidden" name="art" value={ansichtWahl} />}
        {absteigend && <input type="hidden" name="sort" value="za" />}
        <label className="suchfeld">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false">
            <path d="M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" />
          </svg>
          <LiveSuche defaultValue={suche} placeholder="Name oder E-Mail" aria-label="Mitglieder durchsuchen" />
        </label>
        <FilterMenue
          name="beitrag"
          titel="Beitragsart"
          gewaehlt={beitragWahl}
          werte={arten.map((b) => ({ wert: b.code, label: b.name, anzahl: zaehle((z) => z.beitragCodes.includes(b.code)) }))}
        />
        <FilterMenue
          name="mandat"
          titel="Mandat"
          einzeln
          gewaehlt={mandatWahl ? [mandatWahl] : []}
          werte={[
            { wert: "gueltig", label: "gültig", anzahl: zaehle((z) => z.mandat) },
            { wert: "fehlt", label: "fehlt", anzahl: zaehle((z) => !z.mandat) },
          ]}
        />
        <FilterMenue
          name="login"
          titel="Zugang"
          einzeln
          gewaehlt={loginWahl ? [loginWahl] : []}
          werte={[
            { wert: "aktiv", label: "aktiv", anzahl: zaehle((z) => login(z) === "aktiv") },
            { wert: "eingeladen", label: "eingeladen", anzahl: zaehle((z) => login(z) === "eingeladen") },
            { wert: "kein", label: "kein Zugang", anzahl: zaehle((z) => login(z) === "kein") },
          ]}
        />
        <FilterMenue
          name="eintritt"
          titel="Eintritt"
          gewaehlt={eintrittWahl}
          werte={eintrittsjahre.map((j) => ({ wert: j, label: j, anzahl: zaehle((z) => (z.beginn ?? "").startsWith(j)) }))}
        />
        <FilterMenue
          name="alter"
          titel="Alter"
          gewaehlt={alterWahl}
          werte={ALTER.map((a) => ({ ...a, anzahl: zaehle((z) => altersgruppe(z.geburtsdatum, jetzt) === a.wert) }))}
        />
        <span className="filter-luecke" />
        {filterAktiv && (
          <Link className="textknopf" href={ansichtWahl ? `/admin/mitglieder?art=${ansichtWahl}` : "/admin/mitglieder"}>Zurücksetzen</Link>
        )}
      </form>

      {nebenFehler && (
        <div className="hinweis fehler">
          Beitragsart, Mandat oder offene Beträge konnten nicht vollständig geladen werden.
        </div>
      )}

      {sichtbar.length === 0 ? (
        <Leerzustand
          text="Keine Personen gefunden."
          aktion={filterAktiv || ansichtWahl || gewaehlt !== "mitglieder" ? { href: "/admin/mitglieder", label: "Filter zurücksetzen" } : undefined}
        />
      ) : (
        <>
          <MitgliederTabelle zeilen={tabelle} sortLink={link({ sort: absteigend ? "" : "za", seite: "1" })} absteigend={absteigend} />
          <div className="tabellenfuss">
            <span>
              {gefiltert.length} {gewaehlt === "mitglieder" ? "Mitglieder" : "Personen"} · {sichtbar.length} angezeigt
            </span>
            {seiten > 1 && (
              <div className="blaettern">
                {seiteNr > 1 ? (
                  <Link className="knopf leise klein" href={link({ seite: String(seiteNr - 1) })}>Zurück</Link>
                ) : (
                  <span className="knopf leise klein" aria-disabled="true">Zurück</span>
                )}
                {seiteNr < seiten ? (
                  <Link className="knopf leise klein" href={link({ seite: String(seiteNr + 1) })}>Weiter</Link>
                ) : (
                  <span className="knopf leise klein" aria-disabled="true">Weiter</span>
                )}
              </div>
            )}
          </div>
        </>
      )}
    </div>
  );
}
