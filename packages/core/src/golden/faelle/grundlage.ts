/**
 * Golden Files, Bereich grundlage: Grundlage (errors.test.ts, zugang.test.ts, weiterleitung.test.ts). Paket 0.
 */

import { type GoldenEingabe } from "../hilfen";

const fehler = (name: string, error: unknown): GoldenEingabe => ({ name, input: { error } });

const translateDbErrorFaelle: GoldenEingabe[] = [
  fehler("Constraint am Namen in der Meldung", {
    message: 'duplicate key value violates unique constraint "members_email_key"',
    code: "23505",
  }),
  fehler("Constraint nur in details", {
    message: "irgendwas",
    details: "Key (member_id)=(…) conflicts with memberships_one_open_per_member",
  }),
  fehler("nuLiga-Id", { message: "members_nuliga_id_key" }),
  fehler("Notfallkontakt", { message: "members_emergency_contact_paarweise" }),
  fehler("RPC-Meldung mit Punkt wird durchgereicht", {
    message: "Der letzte Administrator kann die Rolle nicht abgeben.",
    code: "23514",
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
  fehler("Doppelte Einladung in die Mannschaft", {
    message: 'duplicate key value violates unique constraint "team_invitations_eine_offene"',
    code: "23505",
  }),
  fehler("MF-Wechselsperre wird durchgereicht", {
    message: "Du bist Mannschaftsführer von Herren 30. Das kann nur der Vorstand ändern.",
    code: "23514",
  }),
  fehler("Abgelaufene Einladung wird durchgereicht", {
    message: "Diese Einladung ist abgelaufen.",
    code: "23514",
  }),
  fehler("Meldung ohne Satzzeichen nicht", { message: "something went wrong", code: "23514" }),
  fehler("Meldung mit violates nicht", {
    message: 'new row violates row-level security policy for table "members".',
    code: "42501",
  }),
  fehler("Fehlercode 42501", { code: "42501" }),
  fehler("Fehlercode 23P01", { code: "23P01" }),
  fehler("Fehlercode P0002", { code: "P0002" }),
  fehler("technischer Text mit unbekanntem Code", {
    message: "Cannot coerce the result to a single JSON object",
    code: "PGRST116",
  }),
  fehler("technischer Text ohne Code", { message: "permission denied for table members" }),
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
  ...["archiviert", "gesperrt", "ausgetreten", "unbekannt"].map((wert) => ({
    name: `übernimmt ${wert}`,
    input: { wert },
  })),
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

export const faelle: Record<string, GoldenEingabe[]> = {
  translateDbError: translateDbErrorFaelle,
  zugangsGrund: zugangsGrundFaelle,
  sichererWeiterPfad: sichererWeiterPfadFaelle,
};
