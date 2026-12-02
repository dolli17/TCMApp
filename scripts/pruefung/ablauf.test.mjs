#!/usr/bin/env node
/** Fälle für den Ablauf der Prüfung. Aufruf: node scripts/pruefung/ablauf.test.mjs */
import assert from "node:assert/strict";
import process from "node:process";
import { abschluss, findeFreigabe, leseRunden, leseUrteil, marker, plane, zaehleBlockierend } from "./ablauf.mjs";

const SHA = "0123456789abcdef0123456789abcdef01234567";
const ALT = "fedcba9876543210fedcba9876543210fedcba98";
const BOT = "tcm-pruefer[bot]";
let n = 0;
const fall = (name, f) => { f(); n++; void name; };

// --- Freigabe ---------------------------------------------------------------
const k = (login, body, app = null) => ({ user: { login }, body, performed_via_github_app: app });
fall("Freigabe im Browser zählt", () =>
  assert.ok(findeFreigabe([k("dolli17", `/freigabe ${SHA.slice(0, 7)}`)], { freigeber: "dolli17", sha: SHA })));
fall("volle SHA zählt", () =>
  assert.ok(findeFreigabe([k("dolli17", `/freigabe ${SHA}\nPasst.`)], { freigeber: "dolli17", sha: SHA })));
fall("über eine App (Claude-Sitzung) zählt nicht", () =>
  assert.equal(findeFreigabe([k("dolli17", `/freigabe ${SHA}`, { slug: "claude" })], { freigeber: "dolli17", sha: SHA }), null));
fall("anderes Konto zählt nicht", () =>
  assert.equal(findeFreigabe([k("fremd", `/freigabe ${SHA}`)], { freigeber: "dolli17", sha: SHA }), null));
fall("älterer Commit zählt nicht", () =>
  assert.equal(findeFreigabe([k("dolli17", `/freigabe ${ALT}`)], { freigeber: "dolli17", sha: SHA }), null));
fall("ohne SHA zählt nicht", () =>
  assert.equal(findeFreigabe([k("dolli17", "/freigabe")], { freigeber: "dolli17", sha: SHA }), null));
fall("zu kurze SHA zählt nicht", () =>
  assert.equal(findeFreigabe([k("dolli17", `/freigabe ${SHA.slice(0, 6)}`)], { freigeber: "dolli17", sha: SHA }), null));
fall("nur am Anfang des Kommentars", () =>
  assert.equal(findeFreigabe([k("dolli17", `Bitte noch nicht /freigabe ${SHA}`)], { freigeber: "dolli17", sha: SHA }), null));

// --- Runden -----------------------------------------------------------------
const bericht = (runde, sha, blockierend, login = BOT) => k(login, `Bericht\n${marker({ runde, sha, blockierend })}`);
fall("Marker des Prüfers werden gelesen", () =>
  assert.deepEqual(leseRunden([bericht(1, ALT, 2)], BOT).map((r) => [r.runde, r.sha, r.blockierend]), [[1, ALT, 2]]));
fall("Marker anderer Konten zählen nicht", () =>
  assert.equal(leseRunden([bericht(1, ALT, 0, "dolli17")], BOT).length, 0));

// --- Planung ----------------------------------------------------------------
fall("Freigabe geht vor", () =>
  assert.equal(plane({ stufe: "rot", runden: [], sha: SHA, freigabe: {} }).aktion, "freigegeben"));
fall("nur Doku: kein KI-Prüfer", () =>
  assert.equal(plane({ stufe: "gruen", runden: [], sha: SHA, freigabe: null }).aktion, "gruen"));
fall("erste Runde", () =>
  assert.deepEqual(plane({ stufe: "gelb", runden: [], sha: SHA, freigabe: null }), { aktion: "pruefen", runde: 1 }));
fall("geprüfter Commit wird nicht noch einmal bezahlt", () =>
  assert.equal(plane({ stufe: "gelb", runden: leseRunden([bericht(1, SHA, 1)], BOT), sha: SHA, freigabe: null }).aktion, "wiederverwenden"));
fall("nach drei blockierenden Runden: Mensch", () => {
  const runden = leseRunden([bericht(1, ALT, 2), bericht(2, ALT, 1), bericht(3, ALT, 1)], BOT);
  assert.equal(plane({ stufe: "gelb", runden, sha: SHA, freigabe: null }).aktion, "needs-human");
});
fall("Runden ohne Befund zählen nicht zum Limit", () => {
  const runden = leseRunden([bericht(1, ALT, 2), bericht(2, ALT, 0), bericht(3, ALT, 1)], BOT);
  assert.deepEqual(plane({ stufe: "gelb", runden, sha: SHA, freigabe: null }), { aktion: "pruefen", runde: 4 });
});

// --- Abschluss --------------------------------------------------------------
fall("keine Befunde: grün", () =>
  assert.equal(abschluss({ stufe: "gelb", aktion: "pruefen", runde: 1, blockierend: 0 }).conclusion, "success"));
fall("Befunde: rot, Routine darf nachbessern", () => {
  const a = abschluss({ stufe: "gelb", aktion: "pruefen", runde: 1, blockierend: 2 });
  assert.equal(a.conclusion, "failure");
  assert.equal(a.mensch, false);
});
fall("Befunde in Runde 3: Mensch", () =>
  assert.equal(abschluss({ stufe: "gelb", aktion: "pruefen", runde: 3, blockierend: 1 }).mensch, true));
fall("rote Pfade ohne Befund: wartet auf Freigabe", () =>
  assert.equal(abschluss({ stufe: "rot", aktion: "pruefen", runde: 1, blockierend: 0 }).conclusion, "failure"));
fall("rote Pfade mit Freigabe: grün", () =>
  assert.equal(abschluss({ stufe: "rot", aktion: "freigegeben" }).conclusion, "success"));
fall("Limit erreicht: rot und Mensch", () => {
  const a = abschluss({ stufe: "gelb", aktion: "needs-human" });
  assert.equal(a.conclusion, "failure");
  assert.equal(a.mensch, true);
});

// --- Urteil lesen -----------------------------------------------------------
const urteil = { zusammenfassung: "ok", befunde: [{ schwere: "blockierend" }, { schwere: "hinweis" }], kriterien: [] };
fall("strukturierte Ausgabe", () =>
  assert.equal(zaehleBlockierend(leseUrteil(JSON.stringify({ structured_output: urteil }))), 1));
fall("Ausgabe als JSON-Block im Text", () =>
  assert.equal(leseUrteil(JSON.stringify({ result: "Ergebnis:\n```json\n" + JSON.stringify(urteil) + "\n```" })).zusammenfassung, "ok"));
fall("Fehler des Prüfers wird gemeldet", () =>
  assert.throws(() => leseUrteil(JSON.stringify({ is_error: true, result: "Limit" })), /Fehler/));
fall("falsches Format wird gemeldet", () =>
  assert.throws(() => leseUrteil(JSON.stringify({ structured_output: { foo: 1 } })), /Format/));

process.stdout.write(`${n} Fälle bestanden\n`);
