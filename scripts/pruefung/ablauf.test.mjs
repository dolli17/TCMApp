#!/usr/bin/env node
/** Fälle für den Ablauf der Prüfung. Aufruf: node scripts/pruefung/ablauf.test.mjs */
import assert from "node:assert/strict";
import process from "node:process";
import {
  Ausfall, PRUEFER, abschluss, ausfallSperrtNicht, findeFreigabe, fuerGeminiSichtbar, kennung, leseRunden, leseUrteil, leseUrteilGemini, mitWiederholung, ohneGeheimnisse, plane, ticketNummern, ticketText,
  zaehleBlockierend,
} from "./ablauf.mjs";

const SHA = "0123456789abcdef0123456789abcdef01234567";
const ALT = "fedcba9876543210fedcba9876543210fedcba98";
const A2 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
const A3 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
const APP = "tcm-pruefer";
let n = 0;
const fall = (_name, f) => { f(); n++; };
const faelle = [];
const spaeter = (_name, f) => faelle.push(f);

// --- Ticket ----------------------------------------------------------------
fall("Fixes in der Beschreibung", () => assert.deepEqual(ticketNummern("Web: x", "Was\n\nFixes TCM-58\nRoutine: TCM-Tickets"), ["TCM-58"]));
fall("Part of und Closes, ohne Doppelte", () =>
  assert.deepEqual(ticketNummern("", "Part of tcm-3\ncloses TCM-4\nFixes TCM-3"), ["TCM-3", "TCM-4"]));
fall("ohne Fixes zählt der Titel", () => assert.deepEqual(ticketNummern("Android: Knöpfe (TCM-59)", "nur Text"), ["TCM-59"]));
fall("Beschreibung geht vor Titel", () => assert.deepEqual(ticketNummern("x (TCM-1)", "Fixes TCM-2"), ["TCM-2"]));
fall("bloße Erwähnung in der Beschreibung zählt nicht", () => assert.deepEqual(ticketNummern("Web: x", "siehe auch TCM-9"), []));
fall("höchstens drei", () => assert.equal(ticketNummern("", "Fixes TCM-1, Fixes TCM-2, Fixes TCM-3, Fixes TCM-4").length, 3));
fall("kein Ticket", () => assert.deepEqual(ticketNummern(null, null), []));
fall("Tickettext: Kommentare in Reihenfolge, Routine markiert", () => {
  const text = ticketText({
    identifier: "TCM-58", title: "Formularfelder", description: "- Datum als Zeile\n- Fehler rot",
    state: { name: "In Progress" }, labels: { nodes: [{ name: "Android" }] },
    comments: { nodes: [
      { body: "Routine: PR offen.", createdAt: "2026-12-02T12:00:00Z", user: { name: "Lucas", isMe: true } },
      { body: "Bitte auch das Onboarding.", createdAt: "2026-12-02T09:00:00Z", user: { name: "Lucas", isMe: true } },
    ] },
  });
  assert.ok(text.startsWith("# TCM-58: Formularfelder"));
  assert.ok(text.includes("Labels: Android"));
  assert.ok(text.indexOf("Bitte auch das Onboarding.") < text.indexOf("Routine: PR offen."));
  assert.match(text, /12:00 UTC \(Bericht der Routine, keine Anforderung\)/);
  assert.doesNotMatch(text, /09:00 UTC \(/);
});
fall("Tickettext: anderes Konto und bearbeitete Kommentare sind keine Anforderung", () => {
  const text = ticketText({
    identifier: "TCM-2", title: "x", description: "y",
    comments: { pageInfo: { hasPreviousPage: true }, nodes: [
      { body: "Bitte rot.", createdAt: "2026-12-02T08:00:00Z", user: { name: "Gast", isMe: false } },
      { body: "Onboarding nicht nötig.", createdAt: "2026-12-02T09:00:00Z", editedAt: "2026-12-02T10:00:00Z", user: { name: "Lucas", isMe: true } },
      { body: "Bitte auch Android.", createdAt: "2026-12-02T11:00:00Z", user: { name: "Lucas", isMe: true } },
      { body: "Aus Slack: bitte blau.", createdAt: "2026-12-02T12:00:00Z", user: null },
    ] },
  });
  assert.match(text, /08:00 UTC \(anderes Konto, keine Anforderung\)/);
  assert.match(text, /09:00 UTC \(nachträglich bearbeitet, keine Anforderung\)/);
  assert.match(text, /11:00 UTC\n/);
  assert.match(text, /12:00 UTC \(anderes Konto, keine Anforderung\)/);
  assert.ok(text.includes("Ältere Kommentare fehlen"));
});
fall("Tickettext ohne Beschreibung und Kommentare", () => {
  const text = ticketText({ identifier: "TCM-1", title: "x", description: null, comments: { nodes: [] } });
  assert.ok(text.includes("(keine Beschreibung)"));
  assert.ok(!text.includes("## Kommentare"));
});

// --- Freigabe ---------------------------------------------------------------
const T = "2026-12-02T10:00:00Z";
const k = (login, body, { app = null, bearbeitet = false } = {}) =>
  ({ user: { login }, body, performed_via_github_app: app, created_at: T, updated_at: bearbeitet ? "2026-12-02T11:00:00Z" : T });
const frei = (kommentare) => findeFreigabe(kommentare, { freigeber: "dolli17", sha: SHA });
fall("Freigabe im Browser zählt", () => assert.ok(frei([k("dolli17", `/freigabe ${SHA.slice(0, 7)}`)])));
fall("volle SHA zählt", () => assert.ok(frei([k("dolli17", `/freigabe ${SHA}\nPasst.`)])));
fall("über eine App (Claude-Sitzung) zählt nicht", () => assert.equal(frei([k("dolli17", `/freigabe ${SHA}`, { app: { slug: "claude" } })]), null));
fall("bearbeiteter Kommentar zählt nicht", () => assert.equal(frei([k("dolli17", `/freigabe ${SHA}`, { bearbeitet: true })]), null));
fall("anderes Konto zählt nicht", () => assert.equal(frei([k("fremd", `/freigabe ${SHA}`)]), null));
fall("älterer Commit zählt nicht", () => assert.equal(frei([k("dolli17", `/freigabe ${ALT}`)]), null));
fall("ohne SHA zählt nicht", () => assert.equal(frei([k("dolli17", "/freigabe")]), null));
fall("zu kurze SHA zählt nicht", () => assert.equal(frei([k("dolli17", `/freigabe ${SHA.slice(0, 6)}`)]), null));
fall("nur am Anfang des Kommentars", () => assert.equal(frei([k("dolli17", `Bitte noch nicht /freigabe ${SHA}`)]), null));

// --- Runden aus Check Runs ----------------------------------------------------
const run = (sha, runde, blockierend, { app = APP, zeit = `2026-12-02T1${runde}:00:00Z`, status = "completed", name = "pruefung", id } = {}) => ({
  name, head_sha: sha, status, app: { slug: app }, completed_at: zeit,
  external_id: id ?? kennung({ runde, blockierend }), output: { text: `Bericht ${runde}` },
});
fall("Runden der eigenen App werden gelesen", () =>
  assert.deepEqual(leseRunden([run(ALT, 1, 2)], APP).map((r) => [r.runde, r.sha, r.blockierend, r.bericht]), [[1, ALT, 2, "Bericht 1"]]));
fall("Check Runs anderer Apps zählen nicht", () => assert.equal(leseRunden([run(ALT, 1, 0, { app: "github-actions" })], APP).length, 0));
fall("Runs ohne Kennung zählen nicht (Freigabe, nur Doku)", () => assert.equal(leseRunden([run(ALT, 1, 0, { id: "" })], APP).length, 0));
fall("laufende Runs zählen nicht", () => assert.equal(leseRunden([run(ALT, 1, 0, { status: "in_progress" })], APP).length, 0));
fall("je Commit zählt der neueste Run", () =>
  assert.deepEqual(leseRunden([run(ALT, 1, 2, { zeit: "2026-12-02T10:00:00Z" }), run(ALT, 1, 0, { zeit: "2026-12-02T11:00:00Z" })], APP).map((r) => r.blockierend), [0]));
fall("jeder Prüfer zählt nur seine eigenen Runden", () => {
  const runs = [run(ALT, 1, 2), run(ALT, 1, 0, { name: PRUEFER.gemini.check })];
  assert.deepEqual(leseRunden(runs, APP).map((r) => r.blockierend), [2]);
  assert.deepEqual(leseRunden(runs, APP, PRUEFER.gemini.check).map((r) => r.blockierend), [0]);
});
fall("die Checks der beiden Prüfer heißen verschieden", () => assert.notEqual(PRUEFER.claude.check, PRUEFER.gemini.check));

// --- Planung ----------------------------------------------------------------
const plan = (runden, stufe = "gelb", freigabe = null) => plane({ stufe, runden: leseRunden(runden, APP), sha: SHA, freigabe });
fall("Freigabe geht vor", () => assert.equal(plan([], "rot", {}).aktion, "freigegeben"));
fall("nur Doku: kein KI-Prüfer", () => assert.equal(plan([], "gruen").aktion, "gruen"));
fall("erste Runde", () => assert.deepEqual(plan([]), { aktion: "pruefen", runde: 1, blockiert: 0 }));
fall("geprüfter Commit wird nicht noch einmal bezahlt", () => assert.equal(plan([run(SHA, 1, 1)]).aktion, "wiederverwenden"));
fall("nach drei blockierenden Runden: Mensch", () =>
  assert.equal(plan([run(ALT, 1, 2), run(A2, 2, 1), run(A3, 3, 1)]).aktion, "needs-human"));
fall("Runden ohne Befund zählen nicht zum Limit", () =>
  assert.deepEqual(plan([run(ALT, 1, 2), run(A2, 2, 0), run(A3, 3, 1)]), { aktion: "pruefen", runde: 4, blockiert: 2 }));

// --- Abschluss --------------------------------------------------------------
fall("keine Befunde: grün", () => assert.equal(abschluss({ stufe: "gelb", aktion: "pruefen", blockierend: 0 }).conclusion, "success"));
fall("Befunde: rot, Routine darf nachbessern", () => {
  const a = abschluss({ stufe: "gelb", aktion: "pruefen", blockierend: 2, blockiert: 0 });
  assert.equal(a.conclusion, "failure");
  assert.equal(a.mensch, false);
  assert.match(a.titel, /Runde 1 von 3/);
});
fall("dritte blockierende Runde: Mensch", () =>
  assert.equal(abschluss({ stufe: "gelb", aktion: "pruefen", blockierend: 1, blockiert: 2 }).mensch, true));
fall("Runde ohne Befund dazwischen zählt nicht (Prüflauf 3, blockierend erst zum 2. Mal)", () => {
  const a = abschluss({ stufe: "gelb", aktion: "pruefen", blockierend: 1, blockiert: 1 });
  assert.equal(a.mensch, false);
  assert.match(a.titel, /Runde 2 von 3/);
});
fall("wiederverwendete blockierende Runde zählt nicht doppelt", () => {
  const a = abschluss({ stufe: "gelb", aktion: "wiederverwenden", blockierend: 1, blockiert: 2 });
  assert.equal(a.mensch, false);
  assert.match(a.titel, /Runde 2 von 3/);
});
fall("rote Pfade ohne Befund: wartet auf Freigabe", () =>
  assert.equal(abschluss({ stufe: "rot", aktion: "pruefen", blockierend: 0 }).conclusion, "failure"));
fall("rote Pfade mit Freigabe: grün", () => assert.equal(abschluss({ stufe: "rot", aktion: "freigegeben" }).conclusion, "success"));
fall("Limit erreicht: rot und Mensch", () => {
  const a = abschluss({ stufe: "gelb", aktion: "needs-human" });
  assert.equal(a.conclusion, "failure");
  assert.equal(a.mensch, true);
});

// --- Urteil lesen -----------------------------------------------------------
const befund = (schwere, extra = {}) => ({ schwere, datei: "pr/a.ts", zeile: 3, titel: "t", begruendung: "b", vorschlag: "v", ...extra });
const urteil = { zusammenfassung: "ok", befunde: [befund("blockierend"), befund("hinweis")], kriterien: [], erledigt: [] };
fall("strukturierte Ausgabe", () => assert.equal(zaehleBlockierend(leseUrteil(JSON.stringify({ structured_output: urteil }))), 1));
fall("Pfad ohne pr/", () => assert.equal(leseUrteil(JSON.stringify({ structured_output: urteil })).befunde[0].datei, "a.ts"));
fall("Ausgabe als JSON-Block im Text", () =>
  assert.equal(leseUrteil(JSON.stringify({ result: "Ergebnis:\n```json\n" + JSON.stringify(urteil) + "\n```" })).zusammenfassung, "ok"));
fall("Fehler des Prüfers wird gemeldet", () => assert.throws(() => leseUrteil(JSON.stringify({ is_error: true, result: "Limit" })), /Fehler/));
fall("falsches Format wird gemeldet", () => assert.throws(() => leseUrteil(JSON.stringify({ structured_output: { foo: 1 } })), /Format/));
fall("unbekannte Schwere wird gemeldet", () =>
  assert.throws(() => leseUrteil(JSON.stringify({ structured_output: { ...urteil, befunde: [befund("egal")] } })), /Schwere/));
fall("ungültige Zeile wird null", () =>
  assert.equal(leseUrteil(JSON.stringify({ structured_output: { ...urteil, befunde: [befund("hinweis", { zeile: 0 })] } })).befunde[0].zeile, null));
fall("Urteil: „vorher schon da“ ist erlaubt und blockiert nicht", () => {
  const u = leseUrteil(JSON.stringify({ structured_output: { ...urteil, befunde: [befund("vorher"), befund("vorher"), befund("wichtig")] } }));
  assert.equal(u.befunde.length, 3);
  assert.equal(zaehleBlockierend(u), 0);
});

// --- Urteil von Gemini (agy -p --output-format json --json-schema …) ----------
const agy = (response, extra = {}) => JSON.stringify({ conversation_id: "x", status: "SUCCESS", response, num_turns: 1, ...extra });
fall("Gemini: strukturierte Ausgabe wird genommen", () =>
  assert.equal(zaehleBlockierend(leseUrteilGemini(agy(JSON.stringify(urteil), { structured_output: urteil }))), 1));
fall("Gemini: JSON-Block in der Antwort", () =>
  assert.equal(zaehleBlockierend(leseUrteilGemini(agy("Urteil:\n```json\n" + JSON.stringify(urteil) + "\n```"))), 1));
fall("Gemini: reines JSON in der Antwort", () => assert.equal(leseUrteilGemini(agy(JSON.stringify(urteil))).befunde[0].datei, "a.ts"));
fall("Gemini: Meldungen vor dem JSON stören nicht", () =>
  assert.equal(leseUrteilGemini("Hinweis.\n" + agy(JSON.stringify(urteil))).zusammenfassung, "ok"));
fall("Gemini: Fehler von agy wird gemeldet", () =>
  assert.throws(() => leseUrteilGemini(agy("", { status: "ERROR", error: "authentication failed or timed out" }), { status: 124 }), /authentication/));
fall("Gemini: leere Antwort wird gemeldet", () => assert.throws(() => leseUrteilGemini(agy("  ")), /keine Antwort/));
fall("Gemini: Text ohne Urteil wird gemeldet", () => assert.throws(() => leseUrteilGemini(agy("Sieht gut aus.")), /Format/));
fall("Gemini: ohne JSON-Ausgabe wird gemeldet", () => assert.throws(() => leseUrteilGemini("sudo: a password is required"), /JSON/));
fall("Gemini: Fehler, Anmeldung, leere und fehlende Ausgabe sind ein Ausfall", () => {
  assert.throws(() => leseUrteilGemini(agy("", { status: "ERROR", error: "quota exceeded" })), Ausfall);
  assert.throws(() => leseUrteilGemini(agy("", { error: { message: "Quota exceeded" } })), Ausfall);
  assert.throws(() => leseUrteilGemini(agy("  "), { status: 1 }), Ausfall);
  assert.throws(() => leseUrteilGemini("sudo: a password is required"), Ausfall);
  assert.throws(() => leseUrteilGemini('{"response": "abgeschn'), Ausfall);
});
fall("Gemini: leere Antwort bei Exit 0 kommt vom Modell und ist kein Ausfall", () =>
  assert.throws(() => leseUrteilGemini(agy("  "), { status: 0 }), (f) => !(f instanceof Ausfall)));
fall("Gemini: Abbruch wegen gesperrtem Werkzeug ist kein Ausfall und nennt das Werkzeug", () => {
  const ausgabe = agy("", { denied_actions: [{ action: "read_file", display_name: "ReadFile" }] });
  assert.throws(() => leseUrteilGemini(ausgabe), (f) => !(f instanceof Ausfall) && /read_file/.test(f.message));
  assert.throws(() => leseUrteilGemini(ausgabe, { status: 1 }), (f) => !(f instanceof Ausfall));
});
fall("Ausfall: neutral ohne frühere Runde und nach einer Runde ohne Befund", () => {
  assert.equal(ausfallSperrtNicht([]), true);
  assert.equal(ausfallSperrtNicht([{ runde: 1, blockierend: 2 }, { runde: 2, blockierend: 0 }]), true);
});
fall("Ausfall: bleibt Fehler, wenn die letzte Runde blockiert hat", () =>
  assert.equal(ausfallSperrtNicht([{ runde: 1, blockierend: 0 }, { runde: 2, blockierend: 1 }]), false));
fall("Gemini: Antwort ohne brauchbares Urteil ist kein Ausfall", () => {
  for (const antwort of ["Sieht gut aus.", JSON.stringify({ foo: 1 })]) {
    assert.throws(() => leseUrteilGemini(agy(antwort)), (f) => !(f instanceof Ausfall));
  }
});
fall("Gemini: falsche Form wird gemeldet", () => assert.throws(() => leseUrteilGemini(agy(JSON.stringify({ foo: 1 }))), /Format/));
fall("Gemini: falsche Form in der strukturierten Ausgabe wird gemeldet", () =>
  assert.throws(() => leseUrteilGemini(agy("", { structured_output: { foo: 1 } })), /Format/));

fall("Ansicht für Gemini: ohne Agenten-Konfiguration, .git und Symlinks", () => {
  for (const name of [".agents", ".agent", ".gemini", ".antigravity", "AGENTS.md", "GEMINI.md", "gemini.md", "mcp_config.json", "hooks.json", "plugin.json", "plugins.json", "skills.json", ".git"]) {
    assert.equal(fuerGeminiSichtbar(name), false, name);
  }
  assert.equal(fuerGeminiSichtbar("code.ts", { symlink: true }), false);
  for (const name of ["pr", "diff.patch", "CLAUDE.md", "package.json", ".github", "agents.ts", "hooks.json.md"]) {
    assert.equal(fuerGeminiSichtbar(name), true, name);
  }
});

// --- Geheimnisse --------------------------------------------------------------
fall("bekannte Werte werden entfernt", () => assert.equal(ohneGeheimnisse("x geheimeswert123 y", ["geheimeswert123"]), "x [entfernt] y"));
fall("Token-Muster werden entfernt", () => {
  const t = ohneGeheimnisse(`a sk-ant-oat01-abcdefghijkl b ghs_${"x".repeat(36)} c`);
  assert.equal(t, "a [entfernt] b [entfernt] c");
});
fall("Schlüssel von Google werden entfernt", () => assert.equal(ohneGeheimnisse(`k AIza${"b".repeat(35)} e`), "k [entfernt] e"));
fall("OAuth-Tokens von Google werden entfernt", () =>
  assert.equal(ohneGeheimnisse(`a ya29.${"c".repeat(40)} b 1//0${"d".repeat(40)} c ya29.c.${"e".repeat(30)}.${"f".repeat(10)}.`), "a [entfernt] b [entfernt] c [entfernt]."));
fall("private Schlüssel werden entfernt", () =>
  assert.equal(ohneGeheimnisse("-----BEGIN RSA PRIVATE KEY-----\nabc\n-----END RSA PRIVATE KEY-----"), "[entfernt]"));

// --- Netzfehler (erster echter Lauf, 02.12.2026: "fetch failed" nach dem Prüfer) ---
const netzfehler = () => Object.assign(new TypeError("fetch failed"), { cause: { code: "UND_ERR_SOCKET" } });
spaeter("Netzfehler wird wiederholt", async () => {
  let versuche = 0;
  const r = await mitWiederholung(async () => { if (++versuche < 3) throw netzfehler(); return "ok"; }, { warte: 0 });
  assert.equal(r, "ok");
  assert.equal(versuche, 3);
});
spaeter("nach drei Versuchen gibt es auf, mit Ursache in der Meldung", async () => {
  let versuche = 0;
  await assert.rejects(mitWiederholung(async () => { versuche++; throw netzfehler(); }, { warte: 0 }), /fetch failed.*UND_ERR_SOCKET/);
  assert.equal(versuche, 3);
});
spaeter("andere Fehler (HTTP 4xx) werden nicht wiederholt", async () => {
  let versuche = 0;
  await assert.rejects(mitWiederholung(async () => { versuche++; throw new Error("HTTP 422"); }, { warte: 0 }), /422/);
  assert.equal(versuche, 1);
});
for (const f of faelle) { await f(); n++; }

process.stdout.write(`${n} Fälle bestanden\n`);
