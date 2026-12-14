/**
 * Protokoll der Verwaltung (Teil 11, Abschnitt 8): ein Eintrag aus der
 * Tabelle protokoll als Satz.
 *
 * Die Datenbank schreibt je Eintrag Tabelle, Aktion, die Kennfelder der Zeile
 * (kennung), die Aenderung ({"feld": {"alt", "neu"}}) und bei Ereignissen
 * dessen Namen. Hier wird daraus "Vera Vorstand hat Forderung „Gastgebühr
 * 10,00 €“ für Bernd Block angelegt". Namen zu Kennungen (Personen, Konten,
 * Plaetze, Beitragsarten, Einzuege ...) liefert der Aufrufer ueber `namen`,
 * weil nur er die Tabellen lesen kann.
 */
import type { Row } from "./client";
import {
  beschriftung, EINZUGSSTAND, LASTSCHRIFTSTAND, MANDATSSTAND, RUECKGABEFOLGE, ZAHLUNGSWEG,
} from "./forderungen";
import { formatCents } from "./money";
import { rollenLabel } from "./rollen";

// ---------------------------------------------------------------------------
// Bereiche
// ---------------------------------------------------------------------------

export type ProtokollBereich = "finanzen" | "plaetze" | "mitglieder" | "verein" | "system";

/** Filter der Seite: jede protokollierte Tabelle in genau einem Bereich. */
export const PROTOKOLL_BEREICHE: Record<ProtokollBereich, { titel: string; tabellen: readonly string[] }> = {
  finanzen: {
    titel: "Finanzen",
    tabellen: [
      "forderungen", "zahlungen", "einzuege", "lastschriften", "rueckgaben",
      "beitragsarten", "beitragspreise", "beitragsstaffeln",
    ],
  },
  plaetze: {
    titel: "Plätze",
    tabellen: ["belegungen", "serien", "plaetze", "belegungsarten"],
  },
  mitglieder: {
    titel: "Mitglieder",
    tabellen: [
      "personen", "mitgliedschaften", "rollen", "vertretungen", "beitragszuordnungen", "beitragsgemeinschaften",
      "bankverbindungen", "mandate", "merkmale", "notizen", "zustimmungen", "mitgliedsantraege", "antragspersonen",
    ],
  },
  verein: {
    titel: "Verein",
    tabellen: [
      "veranstaltungen", "anmeldungen", "arbeitsdienst_regeln", "arbeitsstunden",
      "getraenke", "getraenkepreise", "entnahmen", "kiosk_geraete", "merkmalsarten",
    ],
  },
  system: { titel: "System", tabellen: ["einstellungen", "rechtstexte", "benachrichtigungsarten", "rueckmeldungen"] },
};

/**
 * Tabellen in public, die nichts ins Protokoll schreiben: kein Trigger, kein
 * Ereignis. Was hier steht, braucht keinen Bereich.
 */
export const OHNE_PROTOKOLL: readonly string[] = [
  "abrechnungsmonate", "arbeitsdienst_abrechnungen", "benachrichtigungen", "lastschrift_posten",
  "merkmalsoptionen", "mitspieler", "protokoll", "push_geraete", "rueckmeldung_stimmen",
];

export function protokollBereich(tabelle: string): ProtokollBereich | null {
  for (const [bereich, { tabellen }] of Object.entries(PROTOKOLL_BEREICHE)) {
    if (tabellen.includes(tabelle)) return bereich as ProtokollBereich;
  }
  return null;
}

// ---------------------------------------------------------------------------
// Eintrag
// ---------------------------------------------------------------------------

export type ProtokollAktion = "angelegt" | "geaendert" | "geloescht" | "gelesen" | "ereignis";

/** Eine Zeile der Tabelle protokoll. */
export type ProtokollEintrag = Pick<
  Row<"protokoll">,
  "tabelle" | "zeile_id" | "betrifft_id" | "aktion" | "aenderung" | "ereignis" | "kennung" | "gehandelt_von" | "gehandelt_als"
> & Partial<Pick<Row<"protokoll">, "id" | "geaendert_am">>;

/**
 * Name zu einer Kennung: Person, Konto (auth.users), Platz, Beitragsart,
 * Getraenk, Merkmalsart, Einzug, Serie, Belegung, Veranstaltung. undefined,
 * wenn der Aufrufer sie nicht kennt.
 */
export type Namen = (id: string) => string | undefined;

const KEINE_NAMEN: Namen = () => undefined;

type Werte = Record<string, unknown>;

function werte(json: unknown): Werte {
  return json !== null && typeof json === "object" && !Array.isArray(json) ? (json as Werte) : {};
}

function text(wert: unknown): string {
  return wert === null || wert === undefined ? "" : String(wert);
}

function zahl(wert: unknown): number | null {
  if (wert === null || wert === undefined || wert === "") return null;
  const n = typeof wert === "number" ? wert : Number(wert);
  return Number.isNaN(n) ? null : n;
}

function euro(wert: unknown): string {
  const n = zahl(wert);
  return n === null ? "" : formatCents(n);
}

const DATUM = new Intl.DateTimeFormat("de-DE", { timeZone: "Europe/Berlin", day: "2-digit", month: "2-digit", year: "numeric" });
const ZEIT = new Intl.DateTimeFormat("de-DE", {
  timeZone: "Europe/Berlin", day: "2-digit", month: "2-digit", year: "numeric", hour: "2-digit", minute: "2-digit",
});
const MONATE = [
  "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember",
];

/** "2026-10-24" -> "24.10.2026", ein Zeitstempel -> "24.10.2026, 10:00" */
function tag(wert: unknown): string {
  const t = text(wert);
  if (/^\d{4}-\d{2}-\d{2}$/.test(t)) return DATUM.format(new Date(`${t}T12:00:00Z`));
  const d = new Date(t);
  return t && !Number.isNaN(d.getTime()) && /T|\s\d{2}:/.test(t) ? ZEIT.format(d) : t;
}

/** "2026-11" -> "November 2026" */
function monat(wert: unknown): string {
  const m = /^(\d{4})-(\d{2})$/.exec(text(wert));
  return m ? `${MONATE[Number(m[2]) - 1]} ${m[1]}` : text(wert);
}

/** Beginn eines tstzrange wie ["2026-10-24 08:00:00+00","2026-10-24 09:00:00+00") */
function beginn(zeit: unknown): string {
  const m = /^[[(]"?([^",]+)"?,/.exec(text(zeit));
  if (!m?.[1]) return "";
  const d = new Date(m[1].replace(" ", "T").replace(/([+-]\d{2})$/, "$1:00"));
  return Number.isNaN(d.getTime()) ? "" : ZEIT.format(d);
}

function zitat(wert: string): string {
  return wert ? `„${wert}“` : "";
}

function verbinde(...teile: string[]): string {
  return teile.filter(Boolean).join(" ");
}

function stunden(wert: unknown): string {
  const n = zahl(wert);
  if (n === null) return "Stunden";
  return `${String(n).replace(".", ",")} ${n === 1 ? "Stunde" : "Stunden"}`;
}

/** Was betroffen ist, ohne Artikel: "Forderung „Gastgebühr 10,00 €“". */
function gegenstand(tabelle: string, k: Werte, namen: Namen): string {
  const name = (id: unknown) => (id ? namen(text(id)) ?? "" : "");
  switch (tabelle) {
    case "einstellungen":
      return verbinde("Einstellung", zitat(text(k.bezeichnung) || text(k.schluessel)));
    case "personen":
      return verbinde("Person", verbinde(text(k.vorname), text(k.nachname)));
    case "mitgliedschaften":
      return verbinde("Mitgliedschaft", text(k.nummer));
    case "rollen":
      return verbinde("Rolle", zitat(k.rolle ? rollenLabel(text(k.rolle)) : ""));
    case "vertretungen":
      return verbinde("Vertretung", name(k.vertreter_id) ? `durch ${name(k.vertreter_id)}` : "");
    case "rechtstexte":
      return verbinde("Rechtstext", zitat(text(k.titel) || text(k.code)), k.fassung ? `(Fassung ${text(k.fassung)})` : "");
    case "zustimmungen":
      return verbinde("Zustimmung", k.code ? `zu ${zitat(text(k.code))}` : "", k.fassung ? `(Fassung ${text(k.fassung)})` : "");
    case "merkmalsarten":
      return verbinde("Merkmal", zitat(text(k.name)));
    case "merkmale":
      return verbinde("Merkmal", zitat(name(k.merkmalsart_id)));
    case "notizen":
      // Der Text der Notiz kommt nie ins Protokoll.
      return "Notiz";
    case "mitgliedsantraege":
      return "Mitgliedsantrag";
    case "antragspersonen":
      return verbinde("Mitgliedsantrag von", verbinde(text(k.vorname), text(k.nachname)));
    case "beitragsarten":
      return verbinde("Beitragsart", zitat(text(k.name)));
    case "beitragspreise":
      return verbinde("Beitragspreis", zitat(verbinde(name(k.beitragsart_id), k.gueltig_ab_jahr ? `ab ${text(k.gueltig_ab_jahr)}` : "")));
    case "beitragsstaffeln":
      return verbinde(
        "Beitragsstaffel",
        zitat(verbinde(
          name(k.beitragsart_id),
          k.monat_von ? `Monat ${text(k.monat_von)} bis ${text(k.monat_bis)}` : "",
          k.anteil_prozent !== undefined ? `${text(k.anteil_prozent)} %` : "",
        )),
      );
    case "beitragsgemeinschaften":
      return "Beitragsgemeinschaft";
    case "beitragszuordnungen":
      return verbinde("Beitragszuordnung", zitat(name(k.beitragsart_id)), k.gueltig_ab ? `ab ${tag(k.gueltig_ab)}` : "");
    case "forderungen":
      return verbinde("Forderung", zitat(verbinde(text(k.bezeichnung), euro(k.betrag_cent))));
    case "bankverbindungen":
      return k.iban_ende ? `Bankverbindung …${text(k.iban_ende)}` : "Bankverbindung";
    case "mandate":
      return verbinde("Mandat", text(k.referenz));
    case "zahlungen":
      return verbinde("Zahlung", zitat(verbinde(euro(k.betrag_cent), k.weg ? beschriftung(ZAHLUNGSWEG, text(k.weg)).bezeichnung : "")));
    case "einzuege":
      return verbinde("Einzug", zitat(text(k.bezeichnung)), k.einzugstag ? `(Abbuchung ${tag(k.einzugstag)})` : "");
    case "lastschriften":
      return verbinde("Lastschrift", zitat(verbinde(text(k.kennung), euro(k.betrag_cent))));
    case "rueckgaben":
      return verbinde("Rückgabe", k.folge ? `(${beschriftung(RUECKGABEFOLGE, text(k.folge)).bezeichnung})` : "");
    case "plaetze":
      return verbinde("Platz", zitat(text(k.name)));
    case "belegungsarten":
      return verbinde("Belegungsart", zitat(text(k.name)));
    case "serien":
      return verbinde("Serie", zitat(text(k.titel)));
    case "belegungen":
      return verbinde(
        k.sorte === "sperrung" ? "Sperrung" : "Buchung",
        zitat(text(k.titel)),
        name(k.platz_id),
        beginn(k.zeit) ? `am ${beginn(k.zeit)}` : "",
      );
    case "getraenke":
      return verbinde("Getränk", zitat(text(k.name)));
    case "getraenkepreise":
      return verbinde("Getränkepreis", zitat(verbinde(name(k.getraenk_id), euro(k.preis_cent))), k.gueltig_ab ? `ab ${tag(k.gueltig_ab)}` : "");
    case "veranstaltungen":
      return verbinde("Veranstaltung", zitat(text(k.titel)));
    case "anmeldungen":
      return verbinde("Anmeldung", k.titel ? `zu ${zitat(text(k.titel))}` : "");
    case "arbeitsdienst_regeln":
      return verbinde("Regel zum Arbeitsdienst", zitat(verbinde(name(k.beitragsart_id), k.gueltig_ab_jahr ? `ab ${text(k.gueltig_ab_jahr)}` : "")));
    case "arbeitsstunden":
      return verbinde(stunden(k.stunden), "Arbeitsdienst", k.tag ? `vom ${tag(k.tag)}` : "");
    case "entnahmen":
      return verbinde("Entnahme", zitat(verbinde(k.menge ? `${text(k.menge)} ×` : "", text(k.getraenk))));
    case "kiosk_geraete":
      return verbinde("Kiosk-Gerät", zitat(text(k.name)));
    case "benachrichtigungsarten":
      return verbinde("Benachrichtigungsart", zitat(text(k.bezeichnung) || text(k.art)));
    case "rueckmeldungen":
      return verbinde(k.art === "fehler" ? "Fehler" : "Idee", zitat(text(k.titel)));
    default:
      return verbinde("Eintrag in", tabelle);
  }
}

/** Was mit der Zeile geschah, aus der Aenderung gelesen. */
function verb(tabelle: string, aktion: string, a: Werte): string {
  if (aktion === "angelegt") return "angelegt";
  if (aktion === "geloescht") return "gelöscht";
  if (aktion === "gelesen") return "eingesehen";
  const neu = (feld: string): unknown => werte(a[feld]).neu;
  const hat = (feld: string) => Object.hasOwn(a, feld);
  switch (tabelle) {
    case "personen":
      if (hat("geloescht_am") && neu("geloescht_am")) return "gelöscht";
      if (hat("gesperrt_am")) return neu("gesperrt_am") ? "gesperrt" : "entsperrt";
      break;
    case "mitgliedschaften":
      if (hat("gekuendigt_am") && neu("gekuendigt_am")) return "gekündigt";
      break;
    case "forderungen":
    case "belegungen":
      if (hat("storniert_am") && neu("storniert_am")) return "storniert";
      break;
    case "mitgliedsantraege":
      if (hat("spam_am")) return neu("spam_am") ? "als Spam markiert" : "nicht mehr als Spam markiert";
      break;
    case "antragspersonen":
      if (neu("stand") === "angenommen") return "angenommen";
      if (neu("stand") === "abgelehnt") return "abgelehnt";
      break;
    case "vertretungen":
      if (hat("beendet_am") && neu("beendet_am")) return "beendet";
      break;
    case "rueckmeldungen":
      if (hat("entfernt_am") && neu("entfernt_am")) return "entfernt";
      break;
    case "rueckgaben":
      if (hat("aufloesung") && neu("aufloesung")) {
        return `aufgelöst: ${beschriftung(RUECKGABEFOLGE, text(neu("aufloesung"))).bezeichnung}`;
      }
      break;
    case "einzuege":
      if (hat("stand")) return `auf ${zitat(beschriftung(EINZUGSSTAND, text(neu("stand"))).bezeichnung)} gesetzt`;
      break;
    case "lastschriften":
      if (hat("stand")) return `auf ${zitat(beschriftung(LASTSCHRIFTSTAND, text(neu("stand"))).bezeichnung)} gesetzt`;
      break;
    case "mandate":
      if (hat("stand")) return `auf ${zitat(beschriftung(MANDATSSTAND, text(neu("stand"))).bezeichnung)} gesetzt`;
      break;
  }
  return "geändert";
}

// ---------------------------------------------------------------------------
// Ereignisse
// ---------------------------------------------------------------------------

/**
 * Die Ereignisse, die die Migrationen ins Protokoll schreiben. sammel: Ein
 * Lauf fasst viele Zeilen in einem Eintrag zusammen (tcm.protokoll_sammel,
 * kennung mit aktion, anzahl und betrag_cent).
 */
export const PROTOKOLL_EREIGNISSE: Readonly<Record<string, { titel: string; sammel: boolean }>> = {
  beitragslauf: { titel: "Beitragslauf", sammel: true },
  getraenke_abgerechnet: { titel: "Abrechnung der Getränke", sammel: true },
  arbeitsdienst_abgerechnet: { titel: "Abrechnung des Arbeitsdienstes", sammel: true },
  einzug_angelegt: { titel: "Einzug angelegt", sammel: true },
  einzug_eingereicht: { titel: "Einzug eingereicht", sammel: true },
  lastschriften_eingezogen: { titel: "Lastschriften eingezogen", sammel: true },
  sperrung_anlegen: { titel: "Sperrung angelegt", sammel: true },
  sperrung_aendern: { titel: "Sperrung geändert", sammel: true },
  serie_anlegen: { titel: "Serie angelegt", sammel: true },
  serie_aendern: { titel: "Serie geändert", sammel: true },
  serie_beenden: { titel: "Serie beendet", sammel: true },
  bankdatei_erzeugt: { titel: "Bankdatei erzeugt", sammel: false },
  geburtsdatum_geaendert: { titel: "Geburtsdatum geändert", sammel: false },
  einladung: { titel: "Eingeladen", sammel: false },
  einladung_erneut: { titel: "Einladung erneut gesendet", sammel: false },
  passwort_zuruecksetzen: { titel: "Passwort zurücksetzen", sammel: false },
  versand_gescheitert: { titel: "Versand gescheitert", sammel: false },
  konto_geloescht: { titel: "Konto gelöscht", sammel: false },
  entnahme_nachgetragen: { titel: "Entnahme nachgetragen", sammel: false },
  entnahme_storniert: { titel: "Entnahme storniert", sammel: false },
  anmeldung_angelegt: { titel: "Angemeldet", sammel: false },
  anmeldung_geaendert: { titel: "Anmeldung geändert", sammel: false },
  anmeldung_abgemeldet: { titel: "Abgemeldet", sammel: false },
  stunden_bestaetigt: { titel: "Stunden bestätigt", sammel: false },
  bestaetigung_zurueckgenommen: { titel: "Bestätigung zurückgenommen", sammel: false },
};

const MEHRZAHL: Record<string, [string, string]> = {
  forderungen: ["Forderung", "Forderungen"],
  zahlungen: ["Zahlung", "Zahlungen"],
  lastschriften: ["Lastschrift", "Lastschriften"],
  belegungen: ["Termin", "Termine"],
};

/** Wo ein Sammellauf geschah: "im Beitragslauf 2027". */
function lauf(ereignis: string, k: Werte, namen: Namen): string {
  const name = (id: unknown) => zitat(id ? namen(text(id)) ?? "" : "");
  switch (ereignis) {
    case "beitragslauf":
      return verbinde("im Beitragslauf", text(k.jahr));
    case "getraenke_abgerechnet":
      return verbinde("bei der Abrechnung der Getränke", k.monat ? `für ${monat(k.monat)}` : "");
    case "arbeitsdienst_abgerechnet":
      return verbinde("bei der Abrechnung des Arbeitsdienstes", text(k.jahr));
    case "einzug_angelegt":
      return verbinde("beim Anlegen des Einzugs", name(k.einzug_id));
    case "einzug_eingereicht":
      return verbinde("beim Einreichen des Einzugs", name(k.einzug_id));
    case "lastschriften_eingezogen":
      return "beim Vermerken eingezogener Lastschriften";
    case "sperrung_anlegen":
      return verbinde("beim Anlegen der Sperrung", zitat(text(k.titel)));
    case "sperrung_aendern":
      return verbinde("beim Ändern der Sperrung", name(k.belegung_id));
    case "serie_anlegen":
      return verbinde("beim Anlegen der Serie", zitat(text(k.titel)));
    case "serie_aendern":
      return verbinde("beim Ändern der Serie", name(k.serie_id));
    case "serie_beenden":
      return verbinde("beim Beenden der Serie", name(k.serie_id));
    default:
      return `bei ${zitat(ereignis)}`;
  }
}

function ereignisVorgang(e: ProtokollEintrag, k: Werte, namen: Namen): string {
  const ereignis = text(e.ereignis);
  const bekannt = PROTOKOLL_EREIGNISSE[ereignis];
  const person =
    (e.betrifft_id ? namen(e.betrifft_id) : undefined) ?? (verbinde(text(k.vorname), text(k.nachname)) || "einer Person");
  const titel = zitat(text(k.titel));

  // Sammellauf, auch ein unbekannter: Anzahl und Aktion stehen in der Kennung.
  if (bekannt?.sammel || (!bekannt && k.anzahl !== undefined && k.aktion !== undefined)) {
    const anzahl = zahl(k.anzahl) ?? 0;
    const [eins, viele] = MEHRZAHL[e.tabelle] ?? ["Eintrag", "Einträge"];
    const summe = zahl(k.betrag_cent) ? ` (zusammen ${euro(k.betrag_cent)})` : "";
    return `${lauf(ereignis, k, namen)} ${anzahl} ${anzahl === 1 ? eins : viele}${summe} ${verb(e.tabelle, text(k.aktion), {})}`;
  }

  switch (ereignis) {
    case "bankdatei_erzeugt": {
      const anzahl = zahl(k.anzahl) ?? 0;
      const einzug = e.zeile_id ? zitat(namen(e.zeile_id) ?? "") : "";
      return verbinde(
        "die Bankdatei", einzug ? `des Einzugs ${einzug}` : "",
        `mit ${anzahl} ${anzahl === 1 ? "Lastschrift" : "Lastschriften"}`, k.betrag_cent !== undefined ? `(${euro(k.betrag_cent)})` : "",
        "erzeugt",
      );
    }
    case "geburtsdatum_geaendert":
      return `das Geburtsdatum von ${person} geändert`;
    case "einladung":
      return `${person} eingeladen`;
    case "einladung_erneut":
      return `die Einladung an ${person} erneut gesendet`;
    case "passwort_zuruecksetzen":
      return `${person} einen Link zum Zurücksetzen des Passworts gesendet`;
    case "versand_gescheitert": {
      const was: Record<string, string> = {
        einladung: "der Einladung",
        einladung_erneut: "der erneuten Einladung",
        passwort_zuruecksetzen: "des Links zum Zurücksetzen des Passworts",
      };
      return verbinde(
        `den gescheiterten Versand ${was[text(k.versand)] ?? "einer Mail"} an ${person} vermerkt`,
        k.grund ? `(Grund: ${text(k.grund)})` : "",
      );
    }
    case "konto_geloescht":
      return verbinde(`das Konto von ${person} gelöscht`, k.grund ? `(Grund: ${text(k.grund)})` : "");
    case "entnahme_nachgetragen":
      return verbinde(`für ${person}`, `${text(k.menge)} × ${text(k.getraenk)}`, k.summe_cent !== undefined ? `(${euro(k.summe_cent)})` : "", "nachgetragen");
    case "entnahme_storniert":
      return verbinde(
        `die Entnahme von ${text(k.menge)} × ${text(k.getraenk)}`, k.summe_cent !== undefined ? `(${euro(k.summe_cent)})` : "",
        `für ${person} storniert`, k.grund ? `(Grund: ${text(k.grund)})` : "",
      );
    case "anmeldung_angelegt":
      return verbinde(person, titel ? `zu ${titel}` : "", "angemeldet");
    case "anmeldung_geaendert":
      return verbinde(`die Anmeldung von ${person}`, titel ? `zu ${titel}` : "", "geändert");
    case "anmeldung_abgemeldet":
      return verbinde(person, titel ? `von ${titel}` : "", "abgemeldet");
    case "stunden_bestaetigt":
      return verbinde(stunden(k.stunden), `von ${person}`, titel ? `bei ${titel}` : "", "bestätigt");
    case "bestaetigung_zurueckgenommen":
      return verbinde(`die Bestätigung der Stunden von ${person}`, titel ? `bei ${titel}` : "", "zurückgenommen");
    default:
      return verbinde(
        `das Ereignis ${zitat(ereignis || "ohne Namen")}`,
        e.betrifft_id || k.vorname ? `für ${person}` : "",
        "festgehalten",
      );
  }
}

// ---------------------------------------------------------------------------
// Saetze
// ---------------------------------------------------------------------------

/**
 * Was geschah, ohne Subjekt: "Forderung „Gastgebühr 10,00 €“ für Bernd Block
 * angelegt". Das Protokoll je Person zeigt die handelnde Person in einer
 * eigenen Spalte und braucht nur diesen Teil. Ein unbekanntes Ereignis ergibt
 * einen allgemeinen Satz mit seinem Namen, keinen Fehler.
 */
export function protokollVorgang(e: ProtokollEintrag, namen: Namen = KEINE_NAMEN): string {
  const k = werte(e.kennung);
  if (e.aktion === "ereignis") return ereignisVorgang(e, k, namen);
  const person = e.betrifft_id ? namen(e.betrifft_id) : undefined;
  const fuer = person && e.tabelle !== "personen" && e.betrifft_id !== e.gehandelt_von ? ` für ${person}` : "";
  return `${gegenstand(e.tabelle, k, namen)}${fuer} ${verb(e.tabelle, e.aktion, werte(e.aenderung))}`;
}

/**
 * Wer gehandelt hat: die Person (gehandelt_von). Ohne Person steht das
 * Konto da, mit dem gehandelt wurde (gehandelt_als, etwa die Theke), ohne
 * beides die App. Fuer wen gehandelt wurde, steht in betrifft_id; das nennt
 * protokollVorgang ("… für Kai Elternteil angelegt").
 */
export function protokollHandelnde(e: Pick<ProtokollEintrag, "gehandelt_von" | "gehandelt_als">, namen: Namen = KEINE_NAMEN): string {
  if (e.gehandelt_von) return namen(e.gehandelt_von) ?? "Eine Person";
  if (e.gehandelt_als) return namen(e.gehandelt_als) ?? "Ein Konto";
  return "Die App";
}

/** Der Eintrag als Satz, mit den Handelnden als Subjekt. */
export function protokollSatz(e: ProtokollEintrag, namen: Namen = KEINE_NAMEN): string {
  return `${protokollHandelnde(e, namen)} hat ${protokollVorgang(e, namen)}`;
}

// ---------------------------------------------------------------------------
// Felder der Aenderung
// ---------------------------------------------------------------------------

/** Beschriftung der haeufigen Felder; die uebrigen erscheinen mit ihrem Namen. */
export const PROTOKOLL_FELDER: Readonly<Record<string, string>> = {
  abbruch_grund: "Grund des Abbruchs",
  aktiv: "Aktiv",
  art: "Art",
  beginn: "Beginn",
  beschreibung: "Beschreibung",
  betrag_cent: "Betrag",
  bezeichnung: "Bezeichnung",
  datei_pfad: "Bankdatei",
  datum: "Datum",
  einzugstag: "Abbuchungstag",
  eingereicht_am: "Eingereicht am",
  email: "E-Mail",
  ende: "Ende",
  faellig_ab: "Fällig ab",
  folge: "Folge",
  geburtsdatum: "Geburtsdatum",
  gekuendigt_am: "Gekündigt am",
  gesperrt_am: "Gesperrt am",
  grund: "Grund",
  gueltig_ab: "Gültig ab",
  gueltig_bis: "Gültig bis",
  iban_ende: "IBAN endet auf",
  inhaber: "Kontoinhaber",
  kuendigung_grund: "Grund der Kündigung",
  menge: "Menge",
  mobil: "Mobil",
  nachname: "Nachname",
  name: "Name",
  nummer: "Mitgliedsnummer",
  nur_verwaltung: "Nur für die Verwaltung",
  ort: "Ort",
  plz: "PLZ",
  position: "Reihenfolge",
  preis_cent: "Preis",
  referenz: "Mandatsreferenz",
  rolle: "Rolle",
  sperrgrund: "Grund der Sperre",
  stand: "Stand",
  storniert_am: "Storniert am",
  storno_grund: "Grund der Stornierung",
  strasse: "Straße",
  stunden: "Stunden",
  summe_cent: "Summe",
  tag: "Tag",
  telefon: "Telefon",
  titel: "Titel",
  vorname: "Vorname",
  wert: "Wert",
  weg: "Zahlungsweg",
  zeitraum: "Zeitraum",
  zuletzt_genutzt_am: "Zuletzt genutzt am",
};

export function protokollFeld(feld: string): string {
  return Object.hasOwn(PROTOKOLL_FELDER, feld) ? PROTOKOLL_FELDER[feld]! : feld;
}

/** Ein Wert der Aenderung lesbar: Cent als Euro, ja/nein, Datum, Listen; leer als "–". */
export function protokollWert(feld: string, wert: unknown): string {
  if (wert === null || wert === undefined || wert === "") return "–";
  if (typeof wert === "boolean") return wert ? "ja" : "nein";
  if (feld.endsWith("_cent") && typeof wert === "number") return formatCents(wert);
  if (Array.isArray(wert)) return wert.map((w) => protokollWert("", w)).join(", ");
  if (typeof wert === "object") return JSON.stringify(wert);
  if (typeof wert === "string" && /^\d{4}-\d{2}-\d{2}(T|$)/.test(wert)) return tag(wert);
  return String(wert);
}

/** Die Felder einer Aenderung mit Beschriftung; "_aktion" (beim Loeschen) faellt weg. */
export function protokollAenderungen(aenderung: unknown): { feld: string; bezeichnung: string; alt: string; neu: string }[] {
  return Object.entries(werte(aenderung))
    .filter(([feld]) => feld !== "_aktion")
    .map(([feld, w]) => {
      const { alt, neu } = werte(w);
      return { feld, bezeichnung: protokollFeld(feld), alt: protokollWert(feld, alt), neu: protokollWert(feld, neu) };
    });
}

// ---------------------------------------------------------------------------
// Filter
// ---------------------------------------------------------------------------

/**
 * Beginn eines Kalendertags in Berlin als Zeitpunkt mit Versatz, fuer Filter
 * auf geaendert_am: "2026-10-24" -> "2026-10-24T00:00:00+02:00".
 */
export function berlinTagesbeginn(tag: string): string {
  // Um 0 Uhr UTC gilt in Berlin noch der Versatz der Mitternacht davor, auch
  // an den Tagen der Zeitumstellung (sie liegt nachts zwischen 1 und 3 Uhr UTC).
  const nullUhr = new Date(`${tag}T00:00:00Z`);
  const versatz = new Intl.DateTimeFormat("en-US", { timeZone: "Europe/Berlin", timeZoneName: "longOffset" })
    .formatToParts(nullUhr)
    .find((t) => t.type === "timeZoneName")?.value;
  const m = /GMT([+-]\d{2}):?(\d{2})?/.exec(versatz ?? "");
  return `${tag}T00:00:00${m ? `${m[1]}:${m[2] ?? "00"}` : "Z"}`;
}
