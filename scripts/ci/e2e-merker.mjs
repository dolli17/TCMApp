#!/usr/bin/env node
// Muss "e2e" für diesen Stand laufen, oder war genau dieser Stand schon grün?
// (.github/workflows/ci.yml, Job "e2e-noetig"; docs/pruefung.md, „Merker für e2e“)
//
//   node scripts/ci/e2e-merker.mjs pruefen     schreibt schluessel, noetig und grund nach $GITHUB_OUTPUT
//   node scripts/ci/e2e-merker.mjs entfernen   löscht vor den Tests, was nicht im Schlüssel steckt
//
// Der Schlüssel ist der Hash über alle Dateien des geprüften Stands außer NEUTRAL. Nach einem grünen "e2e" legt die CI ein
// Artefakt mit dem Schlüssel im Namen ab, den Merker. Findet ein späterer Lauf ihn, entfällt "e2e". Weil "entfernen" die
// neutralen Dateien vor jedem Lauf löscht, hat ein grünes "e2e" sie nie gesehen: Der Schlüssel deckt ab, was es sehen konnte.
// Im Zweifel läuft "e2e": auch bei jedem Fehler hier.

import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { appendFileSync, rmSync } from "node:fs";
import process from "node:process";
import { fileURLToPath } from "node:url";

/** Was "e2e" nicht sieht. Alles andere zählt, auch jede neue Datei. Nur aufnehmen, was oft allein geändert wird. */
export const NEUTRAL = [
  /^apps\/(ios|android)\//, // eigene Apps mit eigenen Jobs, das Web bindet nichts daraus ein
  /^(docs|\.agents)\//, // Texte für Menschen und Agents
  /^(AGENTS|CONTRIBUTING|README)\.md$/, // ebenso
];
export const istNeutral = (pfad) => NEUTRAL.some((muster) => muster.test(pfad));

const GUELTIG_MS = 24 * 60 * 60 * 1000;
export const CI = ".github/workflows/ci.yml";
export const merkerName = (schluessel) => `e2e-gruen-${schluessel}`;

/** Hash über die nicht neutralen Einträge von "git ls-tree -r -z" ("<modus> <art> <hash>\t<pfad>"). */
export function schluessel(eintraege) {
  const zaehlt = eintraege.filter((e) => !istNeutral(e.slice(e.indexOf("\t") + 1)));
  if (zaehlt.length === 0) throw new Error("Der Stand hat keine Dateien.");
  return createHash("sha256").update(zaehlt.join("\0")).digest("hex");
}

/**
 * @param {{ ereignis: string, basis: string, versuch: number, schluessel: string, hole: (pfad: string) => Promise<any>, jetzt?: number }} lauf
 *   hole: GET auf die API dieses Repos, wirft bei einem Fehler.
 * @returns {Promise<{ noetig: boolean, grund: string, warnung?: string }>}
 */
export async function entscheide({ ereignis, basis, versuch, schluessel, hole, jetzt = Date.now() }) {
  if (ereignis !== "pull_request") return { noetig: true, grund: `Auslöser ist ${ereignis}, da läuft e2e immer.` };
  if (basis !== "main") return { noetig: true, grund: `Der PR geht nach ${basis}, da läuft e2e immer.` };
  if (versuch !== 1) return { noetig: true, grund: "Der ganze Lauf wurde von Hand neu gestartet." };

  // War der letzte Nachtlauf rot, hat sich vielleicht außerhalb des Repos etwas geändert: Ältere Merker zählen dann nicht.
  let seit = jetzt - GUELTIG_MS;
  let warnung;
  const nacht = (await hole("actions/workflows/nachtlauf.yml/runs?branch=main&status=completed&per_page=1")).workflow_runs[0];
  if (nacht && nacht.conclusion !== "success") {
    seit = Math.max(seit, Date.parse(nacht.updated_at));
    warnung = `Der letzte Nachtlauf auf main war nicht grün (${nacht.conclusion}): ${nacht.html_url}`;
  }

  const name = merkerName(schluessel);
  for (const merker of (await hole(`actions/artifacts?name=${name}&per_page=100`)).artifacts) {
    if (merker.name !== name || merker.expired || !(Date.parse(merker.created_at) > seit)) continue;
    // Nur aus diesem Repo: Ein Fork könnte in seinem Lauf jedes Artefakt hochladen.
    const { id, repository_id: hier, head_repository_id: quelle } = merker.workflow_run ?? {};
    if (!id || !hier || hier !== quelle) continue;
    const lauf = await hole(`actions/runs/${id}`);
    if (lauf.path !== CI) continue;
    // Der letzte Versuch zählt: Wurde "e2e" dort später doch noch rot, gilt der Merker nicht mehr.
    const { jobs } = await hole(`actions/runs/${id}/jobs?per_page=100`);
    if (!jobs.some((j) => j.name === "e2e" && j.conclusion === "success")) continue;
    return { noetig: false, grund: `Derselbe Stand war schon grün: ${lauf.html_url}`, warnung };
  }
  return { noetig: true, grund: "Für diesen Stand gibt es in den letzten 24 Stunden kein grünes e2e.", warnung };
}

const eintraege = () => execFileSync("git", ["ls-tree", "-r", "-z", "HEAD"], { encoding: "utf8", maxBuffer: 1 << 28 }).split("\0").filter(Boolean);

async function hole(pfad) {
  const antwort = await globalThis.fetch(`${process.env.GITHUB_API_URL}/repos/${process.env.GITHUB_REPOSITORY}/${pfad}`, {
    headers: { authorization: `Bearer ${process.env.GH_TOKEN}`, accept: "application/vnd.github+json" },
    signal: globalThis.AbortSignal.timeout(20_000),
  });
  if (!antwort.ok) throw new Error(`GitHub antwortet mit ${antwort.status} auf ${pfad}`);
  return antwort.json();
}

async function pruefen() {
  let key = "", ergebnis;
  try {
    key = schluessel(eintraege());
    ergebnis = await entscheide({
      ereignis: process.env.EREIGNIS, basis: process.env.BASIS, versuch: Number(process.env.GITHUB_RUN_ATTEMPT), schluessel: key, hole,
    });
  } catch (fehler) {
    ergebnis = { noetig: true, grund: "Der Merker ließ sich nicht prüfen.", warnung: String(fehler?.message ?? fehler).split("\n")[0] };
  }
  const { noetig, grund, warnung } = ergebnis;
  if (warnung) process.stdout.write(`::warning::${warnung}\n`);
  const ausgabe = `schluessel=${key}\nnoetig=${noetig}\ngrund=${grund}\n`;
  process.stdout.write(ausgabe);
  if (process.env.GITHUB_OUTPUT) appendFileSync(process.env.GITHUB_OUTPUT, ausgabe);
}

function entfernen() {
  const pfade = eintraege().map((e) => e.slice(e.indexOf("\t") + 1)).filter(istNeutral);
  for (const pfad of pfade) rmSync(pfad, { force: true });
  process.stdout.write(`${pfade.length} neutrale Dateien entfernt, die Tests sehen sie nicht.\n`);
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const befehl = { pruefen, entfernen }[process.argv[2]];
  if (!befehl) throw new Error("Aufruf: e2e-merker.mjs pruefen|entfernen");
  await befehl();
}
