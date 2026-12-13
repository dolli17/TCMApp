/**
 * Golden Files, Bereich grundlage: Grundlage (errors.test.ts, zugang.test.ts, weiterleitung.test.ts, ich.test.ts). Paket 0.
 */

import { type GoldenEingabe } from "../hilfen";

const fehler = (name: string, error: unknown): GoldenEingabe => ({ name, input: { error } });

const translateDbErrorFaelle: GoldenEingabe[] = [
  fehler("Constraint am Namen in der Meldung", {
    message: 'duplicate key value violates unique constraint "personen_email_key"',
    code: "23505",
  }),
  fehler("Constraint nur in details", {
    message: "irgendwas",
    details: "Key (person_id)=(…) conflicts with mitgliedschaften_ohne_ueberschneidung",
  }),
  fehler("nuLiga-ID", { message: "personen_nuliga_id_key" }),
  fehler("Vertretung schon vergeben", { message: "vertretungen_eine_je_person" }),
  fehler("Doppelbelegung des Platzes am Ausschluss", {
    message: 'conflicting key value violates exclusion constraint "belegungen_keine_ueberschneidung"',
    code: "23P01",
  }),
  fehler("Mitspieler doppelt", { message: "mitspieler_person_einmal" }),
  fehler("Anmeldung doppelt", { message: "anmeldungen_eine_je_person" }),
  fehler("Forderung doppelt im Zeitraum", { message: "forderungen_eine_je_zuordnung_und_zeitraum" }),
  fehler("Alter Name wird nicht mehr erkannt", {
    message: 'duplicate key value violates unique constraint "members_email_key"',
    code: "23505",
  }),
  fehler("RPC-Meldung mit Punkt wird durchgereicht", {
    message: "Die letzte Person mit vollen Rechten kann die Rolle nicht abgeben.",
    code: "23514",
  }),
  fehler("Handeln abgelehnt wird durchgereicht", {
    message: "Für diese Person darfst du nicht handeln.",
    code: "42501",
  }),
  fehler("Doppelbelegung einer Person wird durchgereicht", {
    message: "Robin Heinzler spielt zu dieser Zeit schon auf Platz 2.",
    code: "23514",
  }),
  fehler("Mitspielersuche passt nicht wird durchgereicht", {
    message: "Diese Suche richtet sich an andere Spieler (LK oder Damen/Herren).",
    code: "23514",
  }),
  fehler("Ungültiger LK-Bereich wird durchgereicht", {
    message: "Beim LK-Bereich darf „von“ nicht größer sein als „bis“.",
    code: "22023",
  }),
  fehler("Meldung ohne Satzzeichen nicht", { message: "something went wrong", code: "23514" }),
  fehler("Meldung mit violates nicht", {
    message: 'new row violates row-level security policy for table "personen".',
    code: "42501",
  }),
  ...["22023", "23514", "P0002", "42501", "23505", "23P01"].map((code) => fehler(`Fehlercode ${code}`, { code })),
  fehler("technischer Text mit unbekanntem Code", {
    message: "Cannot coerce the result to a single JSON object",
    code: "PGRST116",
  }),
  fehler("technischer Text ohne Code", { message: "permission denied for table personen" }),
  ...[
    "TypeError: fetch failed",
    "TypeError: Failed to fetch",
    "NetworkError when attempting to fetch resource.",
    "Load failed",
    "Network request failed",
  ].map((message) => fehler(`keine Verbindung: ${message}`, { message, details: "", code: "" })),
  fehler("keine Verbindung in details", { message: "x", details: "Error: connect ECONNREFUSED 127.0.0.1:54321" }),
  fehler("leerer Fehler", {}),
  fehler("kein Fehler", null),
];

const zugangsGrundFaelle: GoldenEingabe[] = [
  ...["keine_person", "geloescht", "gesperrt", "pausiert", "unbekannt"].map((wert) => ({
    name: `übernimmt ${wert}`,
    input: { wert },
  })),
  // Gruende von vor dem Umbau: ohne Mitgliedschaft bleibt der Zugang.
  { name: "alter Grund archiviert", input: { wert: "archiviert" } },
  { name: "alter Grund ausgetreten", input: { wert: "ausgetreten" } },
  { name: "null", input: { wert: null } },
  { name: "fehlt", input: {} },
  { name: "leer", input: { wert: "" } },
  { name: "fremder Wert", input: { wert: "admin" } },
  { name: "Markup", input: { wert: "<script>" } },
];

const sichererWeiterPfadFaelle: GoldenEingabe[] = [
  ...["/", "/plan", "/plan?tag=2026-10-20#oben", "/admin/mitglieder/abc"].map((wert) => ({
    name: `eigene Seite: ${wert}`,
    input: { wert },
  })),
  { name: "null", input: { wert: null } },
  { name: "fehlt", input: {} },
  { name: "leer", input: { wert: "" } },
  { name: "Zahl", input: { wert: 42 } },
  ...[
    "https://boese.example",
    "http://boese.example/plan",
    "javascript:alert(1)",
    "data:text/html,<script>alert(1)</script>",
    "boese.example",
    "plan",
    "//boese.example",
    "///boese.example",
    "/\\boese.example",
    "/\\/boese.example",
    "/plan\\..\\x",
    "/\t/boese.example",
    "/\n/boese.example",
    "/\r/boese.example",
    "/plan\u0000",
  ].map((wert) => ({ name: `abgewiesen: ${JSON.stringify(wert)}`, input: { wert } })),
  { name: "eigener Fallback", input: { wert: "//boese.example", fallback: "/home" } },
];

// ich.test.ts: Eva vertritt Kai und zahlt fuer Lina, ohne sie zu vertreten.
const umschalterPerson = (id: string, vorname: string, art: string) => ({
  id,
  vorname,
  nachname: "Elternteil",
  minderjaehrig: art !== "selbst",
  mitglied: art !== "selbst",
  art,
  onboarding_offen: false,
});
const FAMILIE = {
  zugang: true,
  grund: null,
  theke: false,
  person: { id: "eva", vorname: "Eva", nachname: "Elternteil" },
  rollen: [],
  volle_rechte: false,
  mitglied: false,
  onboarding_offen: false,
  braucht_mandat: true,
  hat_mandat: true,
  personen: [
    umschalterPerson("eva", "Eva", "selbst"),
    umschalterPerson("kai", "Kai", "vertretung"),
    umschalterPerson("lina", "Lina", "zahler"),
  ],
};
const THEKE = { ...FAMILIE, theke: true, person: null, braucht_mandat: false, hat_mandat: false, personen: [] };
// beispiele/ich-zahler.json: Paul zahlt fuer Pia, vertritt sie aber nicht.
const NUR_ZAHLER = {
  ...FAMILIE,
  person: { id: "paul", vorname: "Paul", nachname: "Platzwart" },
  rollen: ["platzwart"],
  mitglied: true,
  personen: [
    { ...umschalterPerson("paul", "Paul", "selbst"), nachname: "Platzwart", mitglied: true },
    { ...umschalterPerson("pia", "Pia", "zahler"), nachname: "Platzwart", minderjaehrig: false },
  ],
};

const umschalterFaelle: GoldenEingabe[] = [
  { name: "eigene Person gewaehlt", input: { ich: FAMILIE, personId: "eva" } },
  { name: "vertretene Person gewaehlt", input: { ich: FAMILIE, personId: "kai" } },
  { name: "Zahler gewaehlt: zurueck auf die eigene Person", input: { ich: FAMILIE, personId: "lina" } },
  { name: "unbekannte Person: zurueck auf die eigene", input: { ich: FAMILIE, personId: "fremd" } },
  { name: "nichts gewaehlt", input: { ich: FAMILIE, personId: null } },
  { name: "ohne Angabe", input: { ich: FAMILIE } },
  { name: "Theke ohne Person", input: { ich: THEKE, personId: "kai" } },
  { name: "nur Zahler: Abrechnung fuer Pia", input: { ich: NUR_ZAHLER, personId: "pia" } },
  { name: "nur Zahler: eigene Person", input: { ich: NUR_ZAHLER, personId: "paul" } },
];

// Eva ist selbst Mitglied: dann ist sie unter "Buchen fuer" vorgewaehlt.
const FAMILIE_MITGLIED = {
  ...FAMILIE,
  mitglied: true,
  personen: [
    { ...umschalterPerson("eva", "Eva", "selbst"), mitglied: true },
    umschalterPerson("kai", "Kai", "vertretung"),
    { ...umschalterPerson("mia", "Mia", "vertretung"), mitglied: false },
    umschalterPerson("lina", "Lina", "zahler"),
  ],
};

const buchenFuerFaelle: GoldenEingabe[] = [
  { name: "Mitglied: Ich vorgewaehlt, Kind ohne Mitgliedschaft nicht buchbar", input: { ich: FAMILIE_MITGLIED, personId: "kai" } },
  { name: "Elternteil ohne Mitgliedschaft: Kind vorgewaehlt", input: { ich: FAMILIE, personId: "eva" } },
  { name: "Zahler bekommt keinen Kopf", input: { ich: FAMILIE_MITGLIED, personId: "lina" } },
  { name: "unbekannte Person bekommt keinen Kopf", input: { ich: FAMILIE_MITGLIED, personId: "fremd" } },
  { name: "ohne Angabe", input: { ich: FAMILIE_MITGLIED } },
  { name: "Kind bucht", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "kai", spielerIds: ["eva"] } },
  { name: "Kind spielt mit", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "fremd", spielerIds: ["fremd2", "mia"] } },
  { name: "Kind bucht, anderes spielt: der Bucher zaehlt", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "mia", spielerIds: ["kai"] } },
  { name: "nur die eigene Person beteiligt", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "eva", spielerIds: [] } },
  { name: "Zahler-Person beteiligt zaehlt nicht", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "lina", spielerIds: null } },
  { name: "eigene Person bucht, Kind spielt mit: man handelt als man selbst", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "eva", spielerIds: ["kai"] } },
  { name: "Fremder bucht, man selbst und Kind spielen mit", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "fremd", spielerIds: ["kai", "eva"] } },
  { name: "fremde Belegung ohne Bezug", input: { ich: FAMILIE_MITGLIED, personId: "eva", bucherId: "fremd", spielerIds: ["fremd2"] } },
  { name: "Theke ohne Person", input: { ich: THEKE, personId: "kai", bucherId: "kai" } },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  translateDbError: translateDbErrorFaelle,
  zugangsGrund: zugangsGrundFaelle,
  sichererWeiterPfad: sichererWeiterPfadFaelle,
  umschalter: umschalterFaelle,
  buchenFuer: buchenFuerFaelle,
};
