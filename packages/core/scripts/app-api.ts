/**
 * Der API-Vertrag der App, maschinenlesbar (docs/native/app-api.json).
 *
 * Welche RPCs, Realtime-Kanaele, Auth-Aufrufe und Edge Functions die Apps
 * benutzen, steht unten von Hand - das ist die Liste, die die nativen Apps
 * abdecken muessen. Erhoben wurde sie an der frueheren Expo-App (apps/mobile,
 * bis Commit 9097399 in der Git-Historie) und mit dem Umbau des Datenmodells
 * auf die neuen Namen gebracht (Zuordnung alt -> neu: docs/umbau/funktionen.md).
 * Die Angaben "wo" nennen den Bereich der App (Plaetze, Konto, ...).
 * Parameter, Rueckgaben und Spalten kommen aus
 * packages/core/src/database.types.ts, also aus dem Schema selbst.
 *
 * Der Test app-api.test.ts haelt fest, dass die JSON zu den Typen passt. Die
 * menschenlesbare Fassung mit Fehlertexten steht in docs/native/app-api.md.
 *
 * Die Apps greifen auf keine Tabelle direkt zu: Fuer jeden frueheren
 * Tabellenzugriff gibt es eine RPC (NATIVE_RPCS), TABELLEN und EINGEBETTET
 * sind deshalb leer. Kommt ein direkter Zugriff dazu, steht er dort mit
 * Vorschlag.
 *
 * Neu erzeugen mit: pnpm --filter @tcm/core build:app-api
 */

import ts from "typescript";

// ---------------------------------------------------------------------------
// Was die App benutzt
// ---------------------------------------------------------------------------

/** Bereiche der App, in denen eine RPC vorkommt. */
export const BEREICHE = [
  "Start", "Onboarding", "Plätze", "Getränke", "Veranstaltungen", "Nachrichten", "Konto", "Verwaltung Plätze",
  "Ideen & Fehler",
] as const;
export type Bereich = (typeof BEREICHE)[number];

/**
 * Die RPCs der Apps und wo sie vorkommen. Grundlage ist die Liste der
 * frueheren Expo-App, je alte RPC der neue Name (docs/umbau/funktionen.md).
 */
export const RPCS: Record<string, Bereich[]> = {
  anmeldung_aendern: ["Veranstaltungen"],
  benachrichtigungen_gelesen: ["Nachrichten"],
  buchung_anlegen: ["Plätze"],
  buchung_austragen: ["Plätze"],
  buchung_mitspielen: ["Plätze"],
  buchung_mitspieler_setzen: ["Plätze"],
  buchung_stornieren: ["Plätze"],
  buchung_suche_setzen: ["Plätze"],
  buchung_umsetzen: ["Plätze"],
  buchungsregeln: ["Plätze"],
  entnahme_buchen: ["Getränke"],
  entnahme_stornieren: ["Getränke"],
  getraenkekarte: ["Getränke"],
  idee_stimme_setzen: ["Ideen & Fehler"],
  ideen: ["Ideen & Fehler"],
  kinderzugang_pausieren: ["Konto"],
  konto_loeschen: ["Konto"],
  konto_loeschen_pruefen: ["Konto"],
  kuendigen: ["Konto"],
  kuendigung_zuruecknehmen: ["Konto"],
  mandat_erteilen: ["Onboarding", "Konto"],
  mandat_vorschau: ["Onboarding", "Konto"],
  mein_arbeitsdienst: ["Konto"],
  mein_beitrag: ["Konto"],
  mein_kontingent: ["Plätze"],
  mein_onboarding: ["Onboarding"],
  mein_wartelistenplatz: ["Veranstaltungen"],
  meine_arbeitsstunden: ["Konto"],
  meine_benachrichtigungen: ["Nachrichten"],
  meine_buchungen: ["Plätze"],
  meine_entnahmen: ["Getränke"],
  meine_forderungen: ["Konto"],
  meine_getraenke_summe: ["Getränke"],
  meine_lastschriften: ["Konto"],
  meine_merkmale: ["Konto"],
  meine_ungelesenen: ["Start", "Nachrichten"],
  meine_zustimmungen: ["Konto"],
  merkmal_entfernen: ["Konto"],
  merkmal_setzen: ["Konto"],
  offene_spiele: ["Plätze"],
  onboarding_abschliessen: ["Onboarding"],
  onboarding_stammdaten_speichern: ["Onboarding"],
  person_aendern: ["Onboarding", "Konto"],
  plaetze_uebersicht: ["Verwaltung Plätze"],
  push_geraet_abmelden: ["Konto"],
  push_geraet_anmelden: ["Start"],
  rechtstexte_zustimmen: ["Onboarding"],
  rueckmeldung_anlegen: ["Ideen & Fehler"],
  serie_aendern: ["Verwaltung Plätze"],
  serie_anlegen: ["Verwaltung Plätze"],
  serie_beenden: ["Verwaltung Plätze"],
  serie_vorschau: ["Verwaltung Plätze"],
  serien_uebersicht: ["Verwaltung Plätze"],
  serientermin_absagen: ["Verwaltung Plätze"],
  sperrung_aendern: ["Plätze", "Verwaltung Plätze"],
  sperrung_anlegen: ["Plätze", "Verwaltung Plätze"],
  sperrung_aufheben: ["Plätze", "Verwaltung Plätze"],
  tagesplan: ["Plätze", "Verwaltung Plätze"],
  veranstaltung_abmelden: ["Veranstaltungen"],
  veranstaltung_anmelden: ["Veranstaltungen"],
  veranstaltungen_fuer_mich: ["Veranstaltungen"],
  verzeichnis: ["Plätze"],
};

/**
 * RPCs, die die frueheren direkten Tabellenzugriffe der Expo-App ersetzen
 * (booking_types, courts, members, member_roles, memberships, push_tokens,
 * sepa_mandates, settings, charges). Je RPC ein Satz, wofuer sie da ist.
 * Die Zugriffe auf settings und charges sind ganz in andere RPCs
 * aufgegangen: das Stornofenster als stornierbar_bis je Zeile in
 * meine_entnahmen, die eigene Forderung als meine_forderung_id und
 * meine_forderung_stand in veranstaltungen_fuer_mich.
 */
export const NATIVE_RPCS: Record<string, string> = {
  belegungsarten_aktiv:
    "Aktive Buchungsarten bzw. Sperrarten mit Dauer und Spielerzahlen, nach Reihenfolge (ersetzt booking_types).",
  ich:
    "Wer angemeldet ist: Person, Name, Rollen, volle Rechte, Platzrechte, Theke, Zugang und Grund, " +
    "die Personen fuer den Umschalter (ersetzt members, member_roles und mein_zugang).",
  mein_mandat: "Das gueltige eigene SEPA-Mandat mit Kontoinhaber, Bank und den letzten Stellen der IBAN, dazu die laufenden Lastschriften (ersetzt sepa_mandates).",
  mein_profil:
    "Stammdaten, Notfallkontakt, Tennisangaben und die Mitgliedschaft der betroffenen Person " +
    "(ersetzt members und memberships; geaendert wird ueber person_aendern).",
  plaetze_aktiv: "Aktive Plaetze mit Namen und Reihenfolge (ersetzt courts).",
  push_geraet_aktiv: "Ist dieses Geraet fuer mich angemeldet und nicht stillgelegt? (ersetzt push_tokens)",
};

export interface Tabellenzugriff {
  /** Bereich der App */
  wo: string;
  art: "select" | "update";
  /** Gelesene bzw. geschriebene Spalten, wie im Aufruf; "teams(name)" ist ein eingebetteter Fremdschluessel */
  spalten: string[];
  /** Filter in PostgREST-Schreibweise, Werte in <spitzen Klammern> kommen zur Laufzeit */
  filter: string[];
  sortierung?: string;
  limit?: number;
  einzeln?: boolean;
}

export interface Tabelle {
  zugriffe: Tabellenzugriff[];
  /** Alle direkten Tabellenzugriffe sollen RPC oder View werden - hier der Vorschlag. */
  vorschlag: string;
  /** Die RPCs, die den Zugriff fuer die nativen Apps ersetzen (aus NATIVE_RPCS oder RPCS). */
  ersatz: string[];
}

export const TABELLEN: Record<string, Tabelle> = {};

/** Ueber Fremdschluessel mitgelesene Tabellen (select mit "tabelle(spalten)") */
export const EINGEBETTET: readonly string[] = [];

/**
 * Der Kopf x-tcm-person: Mit ihm handelt ein Elternteil fuer ein vertretenes
 * Kind (private.betroffene_person). Gesetzt wird er, solange im Umschalter
 * ein Kind gewaehlt ist; ich() laeuft immer ohne ihn. Ein Kopf mit einer
 * Person, fuer die man nicht handeln darf, endet mit einem Fehler, nie mit
 * einem stillen Rueckfall auf die eigene Person.
 */
export const KOPF = {
  name: "x-tcm-person",
  wert: "uuid einer Person aus ich().personen mit art vertretung",
  wer: "Die App, solange im Umschalter ein Kind gewaehlt ist",
  wirkt: [
    "anmeldung_aendern", "belegungsarten_aktiv", "buchung_anlegen", "buchung_austragen", "buchung_mitspielen",
    "buchung_mitspieler_setzen", "buchung_stornieren", "buchung_suche_setzen", "buchungsregeln", "entnahme_buchen",
    "entnahme_stornieren", "getraenkekarte", "konto_loeschen",
    "konto_loeschen_pruefen", "kuendigen", "kuendigung_zuruecknehmen", "mein_arbeitsdienst", "mein_beitrag", "mein_kontingent", "mein_onboarding", "mein_profil",
    "mein_wartelistenplatz", "meine_arbeitsstunden", "meine_buchungen", "meine_entnahmen", "meine_forderungen",
    "meine_getraenke_summe", "meine_zustimmungen",
    "meine_merkmale", "merkmal_entfernen", "merkmal_setzen", "offene_spiele", "onboarding_abschliessen",
    "onboarding_stammdaten_speichern", "person_aendern", "plaetze_aktiv", "rechtstexte_zustimmen", "tagesplan",
    "veranstaltung_abmelden", "veranstaltung_anmelden", "veranstaltungen_fuer_mich", "verzeichnis",
  ],
  abrechnung:
    "mein_beitrag und meine_forderungen lesen den Kopf ueber private.abrechnung_fuer: ausser den vertretenen " +
    "Personen auch die, fuer die man zahlt (ich().personen mit art zahler; im Kern abrechnungKopf).",
  ohne:
    "Alle anderen RPCs lesen nur die handelnde Person. mandat_erteilen lehnt den Kopf ab " +
    "(Fuer Kinder zahlt der Elternteil ueber sein eigenes Mandat). kinderzugang_pausieren nimmt das Kind " +
    "als Parameter p_person_id und laeuft ohne Kopf.",
};

/** Edge Functions, die die Apps aufrufen (POST mit dem Token des Nutzers). */
export const FUNCTIONS = [
  {
    name: "member-login",
    aktion: "kind_einladen",
    koerper: { aktion: "kind_einladen", personId: "uuid" },
    wo: "Konto",
    zweck:
      "Ein Elternteil laedt sein minderjaehriges Kind ein: Konto anlegen, Einladung schicken, Versand im " +
      "Protokoll. Antwort { ok, meldung }; 403 ohne Vertretung, 400 mit dem Grund (etwa schon Zugang).",
  },
];

export interface RealtimeKanal {
  wo: string;
  kanal: string;
  art: string;
  event: string;
  schema: string;
  tabelle: string;
  zweck: string;
}

export const REALTIME: RealtimeKanal[] = [
  {
    wo: "Plätze",
    kanal: "plan-<datum>",
    art: "postgres_changes",
    event: "*",
    schema: "public",
    tabelle: "belegungen",
    zweck:
      "Belegungsplan neu laden, hoechstens einmal pro Sekunde; beim Zurueckkehren in die App " +
      "wird ohnehin neu geladen, weil der Kanal im Schlaf nichts sieht.",
  },
];

export const AUTH = [
  { aufruf: "signInWithPassword", wo: "Anmeldung", zweck: "Anmelden mit E-Mail und Passwort" },
  { aufruf: "signOut", wo: "Konto", zweck: "Abmelden" },
  {
    aufruf: "signOut({ scope: 'local' })",
    wo: "Passwort setzen",
    zweck: "Alte Sitzung verwerfen, bevor ein Passwort-Link eingeloest wird",
  },
  { aufruf: "resetPasswordForEmail", wo: "Anmeldung", zweck: "Passwort-Link anfordern" },
  { aufruf: "updateUser({ password })", wo: "Passwort setzen", zweck: "Neues Passwort setzen" },
  {
    aufruf: "verifyOtp({ token_hash, type })",
    wo: "Passwort setzen",
    zweck: "Link aus der Mail (Einladung, Wiederherstellung) mit token_hash einloesen",
  },
  {
    aufruf: "setSession({ access_token, refresh_token })",
    wo: "Passwort setzen",
    zweck: "Link im alten Format mit Tokens im Fragment einloesen",
  },
  { aufruf: "getSession", wo: "Start, Passwort setzen", zweck: "Gibt es eine Sitzung?" },
  { aufruf: "onAuthStateChange", wo: "Start", zweck: "Weiche bei An- und Abmelden" },
];

// ---------------------------------------------------------------------------
// Typen aus database.types.ts
// ---------------------------------------------------------------------------

/**
 * Ein Typ, wie er in der JSON steht: einfache Typen als Text ("string",
 * "number", "boolean", "Json", "null", "enum:booking_kind", auch
 * "string | null"), sonst { liste }, { objekt } oder { oder }. In einem
 * Objekt markiert ein "?" am Feldnamen ein optionales Feld.
 */
export type ApiTyp = string | { liste: ApiTyp } | { objekt: Record<string, ApiTyp> } | { oder: ApiTyp[] };

function eigenschaft(knoten: ts.TypeLiteralNode, name: string): ts.TypeNode | undefined {
  for (const m of knoten.members) {
    if (ts.isPropertySignature(m) && m.name.getText() === name) return m.type;
  }
  return undefined;
}

function alsLiteral(knoten: ts.TypeNode | undefined, wo: string): ts.TypeLiteralNode {
  if (!knoten || !ts.isTypeLiteralNode(knoten)) throw new Error(`${wo} ist kein Objekttyp`);
  return knoten;
}

function typ(knoten: ts.TypeNode): ApiTyp {
  switch (knoten.kind) {
    case ts.SyntaxKind.StringKeyword:
      return "string";
    case ts.SyntaxKind.NumberKeyword:
      return "number";
    case ts.SyntaxKind.BooleanKeyword:
      return "boolean";
    case ts.SyntaxKind.UndefinedKeyword:
      return "undefined";
    case ts.SyntaxKind.UnknownKeyword:
      return "unknown";
  }
  if (ts.isLiteralTypeNode(knoten)) {
    if (knoten.literal.kind === ts.SyntaxKind.NullKeyword) return "null";
    return knoten.literal.getText();
  }
  if (ts.isParenthesizedTypeNode(knoten)) return typ(knoten.type);
  if (ts.isArrayTypeNode(knoten)) return { liste: typ(knoten.elementType) };
  if (ts.isTypeReferenceNode(knoten)) return knoten.typeName.getText();
  if (ts.isIndexedAccessTypeNode(knoten)) {
    // Database["public"]["Enums"]["booking_kind"]
    const m = /\["Enums"\]\["([a-z_0-9]+)"\]$/.exec(knoten.getText());
    if (m) return `enum:${m[1]}`;
    throw new Error(`Unbekannter Typverweis: ${knoten.getText()}`);
  }
  if (ts.isTypeLiteralNode(knoten)) {
    const objekt: Record<string, ApiTyp> = {};
    for (const m of knoten.members) {
      if (!ts.isPropertySignature(m) || !m.type) continue;
      objekt[m.name.getText() + (m.questionToken ? "?" : "")] = typ(m.type);
    }
    return { objekt };
  }
  if (ts.isUnionTypeNode(knoten)) {
    const teile = knoten.types.map(typ);
    if (teile.every((t) => typeof t === "string")) return teile.join(" | ");
    return { oder: teile };
  }
  throw new Error(`Unbekannter Typ: ${knoten.getText()}`);
}

/** Alle Mitglieder eines Objekttyps als Name -> Knoten */
function mitglieder(knoten: ts.TypeLiteralNode): Map<string, ts.TypeNode> {
  const out = new Map<string, ts.TypeNode>();
  for (const m of knoten.members) {
    if (ts.isPropertySignature(m) && m.type) out.set(m.name.getText().replace(/"/g, ""), m.type);
  }
  return out;
}

interface Schema {
  tabellen: Map<string, ts.TypeNode>;
  funktionen: Map<string, ts.TypeNode>;
  enums: Map<string, ts.TypeNode>;
}

function leseSchema(quelltext: string): Schema {
  const datei = ts.createSourceFile("database.types.ts", quelltext, ts.ScriptTarget.ES2022, true);
  let database: ts.TypeLiteralNode | undefined;
  datei.forEachChild((k) => {
    if (ts.isTypeAliasDeclaration(k) && k.name.text === "Database" && ts.isTypeLiteralNode(k.type)) {
      database = k.type;
    }
  });
  if (!database) throw new Error("type Database fehlt in database.types.ts");
  const publicSchema = alsLiteral(eigenschaft(database, "public"), "Database.public");
  return {
    tabellen: mitglieder(alsLiteral(eigenschaft(publicSchema, "Tables"), "public.Tables")),
    funktionen: mitglieder(alsLiteral(eigenschaft(publicSchema, "Functions"), "public.Functions")),
    enums: mitglieder(alsLiteral(eigenschaft(publicSchema, "Enums"), "public.Enums")),
  };
}

/** Args und Returns einer Funktion; mit Ueberladungen eine Liste von Varianten. */
function signatur(knoten: ts.TypeNode, name: string): { args: ApiTyp; returns: ApiTyp }[] {
  const varianten = ts.isUnionTypeNode(knoten) ? knoten.types : [knoten];
  return varianten.map((v) => {
    const literal = alsLiteral(v, `Funktion ${name}`);
    const args = eigenschaft(literal, "Args");
    const returns = eigenschaft(literal, "Returns");
    if (!args || !returns) throw new Error(`Funktion ${name} ohne Args oder Returns`);
    // "Args: never" heisst: keine Parameter
    return { args: args.kind === ts.SyntaxKind.NeverKeyword ? { objekt: {} } : typ(args), returns: typ(returns) };
  });
}

/** Alle enum:<name>, die in einem Typ vorkommen */
function enumsIn(t: ApiTyp, out: Set<string>): void {
  if (typeof t === "string") {
    for (const m of t.matchAll(/enum:([a-z_0-9]+)/g)) out.add(m[1]!);
  } else if ("liste" in t) enumsIn(t.liste, out);
  else if ("objekt" in t) Object.values(t.objekt).forEach((x) => enumsIn(x, out));
  else t.oder.forEach((x) => enumsIn(x, out));
}

export function appApi(databaseTypes: string): unknown {
  const schema = leseSchema(databaseTypes);
  const enums = new Set<string>();

  const rpc = (name: string) => {
    const knoten = schema.funktionen.get(name);
    if (!knoten) throw new Error(`RPC ${name} fehlt in database.types.ts`);
    const sig = signatur(knoten, name);
    sig.forEach((s) => (enumsIn(s.args, enums), enumsIn(s.returns, enums)));
    return sig.length === 1 ? { ...sig[0] } : { varianten: sig };
  };

  const rpcs = Object.fromEntries(
    Object.entries(RPCS)
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([name, wo]) => [name, { ...rpc(name), genutztIn: wo }]),
  );

  const nativ = Object.fromEntries(
    Object.entries(NATIVE_RPCS)
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([name, zweck]) => [name, { ...rpc(name), zweck }]),
  );

  const zeile = (name: string) => {
    const knoten = schema.tabellen.get(name);
    if (!knoten) throw new Error(`Tabelle ${name} fehlt in database.types.ts`);
    const row = eigenschaft(alsLiteral(knoten, `Tabelle ${name}`), "Row");
    if (!row) throw new Error(`Tabelle ${name} ohne Row`);
    const t = typ(row);
    enumsIn(t, enums);
    return t;
  };

  const tabellen = Object.fromEntries(
    Object.entries(TABELLEN)
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([name, t]) => [
        name,
        { sollRpcOderViewWerden: true, vorschlag: t.vorschlag, ersatz: t.ersatz, zugriffe: t.zugriffe, row: zeile(name) },
      ]),
  );
  const eingebettet = Object.fromEntries(EINGEBETTET.map((name) => [name, { row: zeile(name) }]));

  const enumWerte = Object.fromEntries(
    [...enums].sort().map((name) => {
      const knoten = schema.enums.get(name);
      if (!knoten) throw new Error(`Enum ${name} fehlt in database.types.ts`);
      const t = typ(knoten);
      if (typeof t !== "string") throw new Error(`Enum ${name} ist keine Aufzaehlung`);
      return [name, t.split(" | ").map((w) => JSON.parse(w) as string)];
    }),
  );

  return {
    $kommentar:
      "ERZEUGT von packages/core/scripts/app-api.ts aus packages/core/src/database.types.ts - " +
      "NICHT VON HAND AENDERN. Neu erzeugen mit: pnpm --filter @tcm/core build:app-api. " +
      "Lesefassung mit Fehlertexten: docs/native/app-api.md. " +
      "Die Apps greifen auf keine Tabelle direkt zu; tabellen und eingebettet sind deshalb leer.",
    typen:
      "Einfache Typen als Text (string, number, boolean, Json, null, undefined, enum:<name>, auch mit ' | '), " +
      "sonst {liste}, {objekt} oder {oder}. Ein '?' am Feldnamen heisst optional. " +
      "Rueckgabe {liste: {objekt}} ist eine Tabelle (setof), undefined heisst void. " +
      "rpcs nennt je RPC die Bereiche der App (genutztIn), nativ die RPCs, die fruehere direkte Tabellenzugriffe ersetzen. " +
      "kopf beschreibt x-tcm-person, functions die Edge Functions der Apps.",
    rpcs,
    nativ,
    tabellen,
    eingebettet,
    kopf: KOPF,
    functions: FUNCTIONS,
    realtime: REALTIME,
    auth: AUTH,
    enums: enumWerte,
  };
}

export function appApiJson(databaseTypes: string): string {
  return JSON.stringify(appApi(databaseTypes), null, 2) + "\n";
}
