#!/usr/bin/env node
// Führt die pgTAP-Tests aus supabase/tests aus, mehrere gleichzeitig:
//
//   pnpm db:test                     alle Tests
//   pnpm db:test 26_theke            eine Datei (ein Teil des Namens reicht)
//   pnpm db:test test_austritte_lauf eine Funktion (ein Teil des Namens reicht)
//   pnpm db:test --teile 2           Zahl der Kopien (Vorgabe: Kerne, höchstens 4)
//   pnpm db:test --zufall            Reihenfolge würfeln
//
// Braucht nur den Container der Datenbank, die übrigen Dienste sind egal.
//
// Auf EINER Datenbank geht das nicht: Tests legen Trigger an und ändern
// dieselben Einstellungen, gleichzeitig gibt das Deadlocks. Deshalb bekommt
// jeder Teil eine eigene Kopie (CREATE DATABASE … TEMPLATE). Dafür müsste die
// Vorlage frei von Verbindungen sein; im laufenden Stack hieße das, PostgREST
// und Auth zu trennen, und PostgREST antwortet danach rund 2 s lang mit 503.
// Die Kopien entstehen deshalb in einer Wegwerf-Datenbank: einem zweiten
// Container, der mit einer Online-Sicherung der laufenden Datenbank startet
// (siehe SICHERUNG und KOPIE). Er endet mit diesem Prozess und lässt nichts zurück.
//
// runtests() von pgTAP rollt nach jeder Funktion alles zurück, was sie getan
// hat. Welche Kopie welche Funktion ausführt, entscheidet sich erst im Lauf.
//
// Exit 0 nur, wenn jede im Quelltext definierte Funktion gelaufen ist, keine
// Prüfung rot war und keine fehlt (siehe urteil).

import { spawn } from "node:child_process";
import { readdirSync, readFileSync } from "node:fs";
import { availableParallelism } from "node:os";
import path from "node:path";
import process from "node:process";
import { createInterface } from "node:readline";
import { fileURLToPath } from "node:url";

const WURZEL = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const ORDNER = path.join(WURZEL, "supabase/tests");
/** So viele Funktionen führt eine Kopie am Stück aus. */
const PAECKCHEN = 10;

class Abbruch extends Error {}

/** Alle Funktionen tests.test_… einer Datei als { name, datei, zeile, mindestens }. */
export function funktionen(datei, sql) {
  const kopf = /^[ \t]*create\s+(?:or\s+replace\s+)?function\s+"?tests"?\.(test_\w+)[\s\S]*?\bas (\$\w*\$)([\s\S]*?)\2/gim;
  return [...sql.matchAll(kopf)].map((m) => ({
    name: m[1], datei, zeile: sql.slice(0, m.index).split("\n").length, mindestens: mindestens(m[3]),
  }));
}

/** So viele Prüfungen muss eine Funktion mindestens ausgeben: ihre "return next" außerhalb von "if … end if" und "exception when … end". */
function mindestens(rumpf) {
  const sicher = rumpf.replace(/--.*$/gm, "").replace(/\bexception\s+when\b[\s\S]*?\bend\b/gi, "");
  let tiefe = 0;
  let zahl = 0;
  for (const [wort] of sicher.matchAll(/\bend if\b|\bif\b(?=[^;]*?\bthen\b)|\breturn next\b/gi)) {
    if (/^end/i.test(wort)) tiefe -= 1;
    else if (/^if/i.test(wort)) tiefe += 1;
    else if (tiefe === 0) zahl += 1;
  }
  return Math.max(1, zahl);
}

/** Der Teil einer Testdatei, den dieser Läufer lädt. */
export function ladbar(sql) {
  return sql
    // Ohne "or replace" lehnt Postgres einen doppelten Namen ab. Mit überschriebe die zweite Funktion die erste stumm.
    .replace(/(\bcreate\s+)or(\s+)replace(?=\s+function\s+"?tests"?\.)/gi, "$1$2")
    // Der Schluss jeder Datei (plan, pass, finish) ist nur für "supabase test db" da.
    .replace(/^select (\* from )?extensions\.(plan|pass|finish)\(.*\);$/gm, "");
}

/** Wählt die Tests zu den Namen auf der Befehlszeile: der genaue Name, sonst alle, in deren Funktion oder Datei er vorkommt. */
export function auswaehlen(tests, muster) {
  const treffer = muster.flatMap((m) => {
    const genau = tests.filter((t) => t.name === m);
    const passend = genau.length > 0 ? genau : tests.filter((t) => t.name.includes(m) || t.datei.includes(path.basename(m)));
    if (passend.length === 0) throw new Abbruch(`Kein Test passt zu: ${m}`);
    return passend;
  });
  return tests.filter((t) => treffer.includes(t));
}

/** Zerlegt die Ausgabe von runtests() in { name: { gesamt, zeilen } }, die Zeilen ohne die Einrückung. */
export function zerlegen(zeilen) {
  const bloecke = {};
  let block;
  for (const z of zeilen) {
    const beginn = /^\s*# Subtest: tests\.(\w+)\(\)/.exec(z);
    const ende = /^(ok|not ok) \d+ - tests\.(\w+)/.exec(z);
    if (beginn) block = bloecke[beginn[1]] = { gesamt: "ohne Ergebnis", zeilen: [] };
    else if (ende && bloecke[ende[2]]) {
      bloecke[ende[2]].gesamt = ende[1];
      block = undefined;
    } else block?.zeilen.push(z.replace(/^ {4}/, ""));
  }
  return bloecke;
}

/** Urteil über den Block einer Funktion: { pruefungen, fehler } - ohne Fehler ist sie grün. */
export function urteil(test, block) {
  const pruefungen = block?.zeilen.filter((z) => /^(not )?ok \d+/.test(z)).length ?? 0;
  const plan = Number(block?.zeilen.map((z) => /^1\.\.(\d+)$/.exec(z)).find(Boolean)?.[1] ?? 0);
  let fehler = "";
  if (!block) fehler = "nicht gelaufen";
  else if (block.zeilen.some((z) => z.startsWith("# Test died"))) fehler = "abgebrochen";
  else if (block.gesamt !== "ok") fehler = block.gesamt === "not ok" ? "rote Prüfung" : block.gesamt;
  else if (plan !== pruefungen) fehler = `${pruefungen} Prüfungen gelesen, pgTAP nennt ${plan}`;
  else if (pruefungen < test.mindestens) fehler = `nur ${pruefungen} Prüfungen gelaufen, im Quelltext stehen mindestens ${test.mindestens}`;
  return { pruefungen, fehler };
}

async function haupt(argumente) {
  const start = Date.now();
  const { teile, zufall, muster } = optionen(argumente);

  // --- Was gibt es? ---------------------------------------------------------
  const dateien = readdirSync(ORDNER).filter((d) => d.endsWith(".sql") && d !== "99_runtests.sql").sort();
  const quellen = dateien.map((datei) => ({ datei, sql: readFileSync(path.join(ORDNER, datei), "utf8") }));
  const tests = quellen.flatMap(({ datei, sql }) => funktionen(datei, sql));
  let auswahl = muster.length > 0 ? auswaehlen(tests, muster) : tests;
  if (zufall) auswahl = auswahl.map((t) => [Math.random(), t]).sort((a, b) => a[0] - b[0]).map(([, t]) => t);

  // --- Kopien und Ausführen --------------------------------------------------
  const abzug = await abzugStarten(`tcm-pgtap-${process.pid}-${start.toString(36)}`);
  try {
    const kopien = ["postgres"];
    for (let i = 2; i <= Math.min(teile, Math.ceil(auswahl.length / PAECKCHEN)); i += 1) kopien.push(`teil_${i}`);
    await fuellen(abzug.name, kopien, quellen, tests);
    const bereit = Date.now();
    const offen = [...auswahl];
    const bloecke = {};
    await Promise.all(kopien.map((kopie) => teil(abzug.name, kopie, offen, bloecke)));
    return bericht({ auswahl, tests, bloecke, kopien, start, bereit, einzeln: muster.length > 0 });
  } finally {
    abzug.beenden();
  }
}

function optionen(argumente) {
  const o = { teile: Math.min(4, availableParallelism()), zufall: false, muster: [] };
  for (let i = 0; i < argumente.length; i += 1) {
    const a = argumente[i];
    if (a === "--zufall") o.zufall = true;
    else if (a === "--teile") o.teile = Number(argumente[(i += 1)]);
    else if (a === "--") continue; // pnpm reicht es durch
    else if (a.startsWith("-")) throw new Abbruch(`Unbekannte Option ${a}. Siehe Kopf von scripts/db-test.mjs.`);
    else o.muster.push(a);
  }
  if (!Number.isInteger(o.teile) || o.teile < 1 || o.teile > 16) throw new Abbruch("--teile braucht eine Zahl von 1 bis 16.");
  return o;
}

const ort = (f) => `supabase/tests/${f.datei}:${f.zeile}`;

/**
 * Läuft als postgres im Container der laufenden Datenbank: Online-Sicherung
 * als tar auf die Ausgabe. Der Slot hält das WAL fest, bis es gelesen ist, und
 * endet spätestens mit der Sitzung. Es gibt nur fünf, und Realtime belegt auch
 * welche; die Sperre lässt deshalb eine nach der anderen laufen. Hängt eine,
 * beendet Postgres ihre Sitzung nach zwei Minuten Leerlauf. "head" nimmt den
 * ersten beiden Archiven das Ende-Zeichen (bei busybox 1024 Byte), damit alle
 * drei zusammen eines ergeben. Der Schlüssel des Vault liegt außerhalb des
 * Datenordners.
 */
const SICHERUNG = `set -euo pipefail
cd /var/lib/postgresql/data; N=$(mktemp -d); trap 'rm -rf $N' EXIT; exec 3>&1
cp /etc/postgresql-custom/pgsodium_root.key $N/
psql -h 127.0.0.1 -U supabase_admin -d template1 -XqAt -v ON_ERROR_STOP=1 >&2 <<SQL
set lock_timeout = '5min'; set idle_session_timeout = '2min';
select pg_advisory_lock(hashtext('db:test')) \\g /dev/null
select pg_create_physical_replication_slot('abzug_' || pg_backend_pid(), true, true) \\g /dev/null
select pg_walfile_name(pg_backup_start('db:test', true)) as von \\gset
\\! tar -c --exclude=./pg_wal --exclude=./pg_replslot --exclude=./postmaster.pid . | head -c -1024 >&3
select labelfile, pg_walfile_name(lsn) as bis from pg_backup_stop(false) \\gset
select 'pg_wal/' || name from pg_ls_waldir() where name between :'von' and :'bis' \\g |xargs tar -c | head -c -1024 >&3
select :'labelfile' \\g $N/backup_label
select pg_read_file(current_setting('config_file')) \\g $N/abzug.conf
select pg_drop_replication_slot('abzug_' || pg_backend_pid()) \\g /dev/null
SQL
tar -c -C $N pgsodium_root.key abzug.conf backup_label >&3`;

/**
 * Läuft als postgres im zweiten Container: packt die Sicherung von der Eingabe
 * aus und startet Postgres darauf. Er hängt an keinem Netz und keinem Volume
 * des Stacks, "pnpm db:reset" geht also auch mitten im Lauf. Er schreibt nichts
 * sicher auf die Platte und führt keine Cron-Jobs aus. tar (busybox) liest nach
 * dem Ende des Archivs weiter, bis die Eingabe endet: So lange lebt der
 * Container, und so endet er auch nach Strg+C oder kill -9.
 */
const KOPIE = `set -euo pipefail
Z=/tmp/abzug; mkdir -m 700 $Z $Z/pg_replslot
tar -x -C $Z <&0 & TAR=$!
until [ -s $Z/backup_label ]; do kill -0 $TAR; [ $SECONDS -lt 600 ]; sleep 0.02; done
cp $Z/pgsodium_root.key /etc/postgresql-custom/
postgres -c config_file=$Z/abzug.conf -c data_directory=$Z -c listen_addresses= -c fsync=off -c full_page_writes=off \\
  -c cron.database_name=template1 -c pg_net.database_name=template1 >&2 &
SECONDS=0; until psql -U supabase_admin -d template1 -XqAtc "select 'bereit'" 2>/dev/null; do kill -0 $!; [ $SECONDS -lt 60 ]; sleep 0.02; done
wait $TAR`;

/** Startet den Container mit der Sicherung und liefert { name, beenden }, sobald er Abfragen annimmt. */
async function abzugStarten(name) {
  const projekt = /^project_id = "(.*)"$/m.exec(readFileSync(path.join(WURZEL, "supabase/config.toml"), "utf8"))?.[1];
  const datenbank = `supabase_db_${projekt}`;
  const bild = (await docker(["inspect", "-f", "{{if .State.Running}}{{.Config.Image}}{{end}}", datenbank]).catch(() => "")).trim();
  if (!bild) throw new Abbruch(`Die lokale Datenbank (${datenbank}) läuft nicht: pnpm db:start`);
  // "detached": Strg+C trifft nur diesen Prozess, der Container endet dann über seine Eingabe.
  const p = spawn("docker", ["run", "-i", "--rm", "--pull", "never", "--name", name, "--user", "postgres",
    "--network", "none", "--entrypoint", "bash", bild, "-c", KOPIE], { detached: true });
  p.stdin.on("error", () => {});
  return new Promise((gut, schlecht) => {
    let meldungen = "";
    p.stderr.on("data", (d) => { meldungen += d; });
    p.on("close", () => schlecht(new Abbruch(`Die Kopie der Datenbank startete nicht:\n${meldungen.trim()}`)));
    p.stdout.once("data", () => {
      p.stderr.removeAllListeners("data").resume();
      gut({ name, beenden: () => { p.stdin.end(); for (const s of [p, p.stdout, p.stderr]) s.unref(); } }); // Aufs Ende wartet niemand.
    });
    const quelle = spawn("docker", ["exec", "-u", "postgres", datenbank, "bash", "-c", SICHERUNG]);
    quelle.stderr.on("data", (d) => { meldungen += d; });
    quelle.stdout.pipe(p.stdin, { end: false });
    quelle.on("close", (code) => { if (code !== 0) p.stdin.end(); }); // "close" von p meldet es
  });
}

/** Führt docker aus und liefert die Ausgabe; bei einem Fehler wirft es mit der Meldung. */
function docker(argumente, eingabe = "") {
  return new Promise((gut, schlecht) => {
    const p = spawn("docker", argumente);
    let aus = "";
    let fehler = "";
    p.stdout.on("data", (d) => { aus += d; });
    p.stderr.on("data", (d) => { fehler += d; });
    p.on("error", schlecht);
    p.on("close", (code) => (code === 0 ? gut(aus) : schlecht(new Abbruch(fehler.trim() || `docker endete mit ${code}`))));
    p.stdin.on("error", () => {}); // docker endete vor dem Lesen, "close" meldet es
    p.stdin.end(eingabe);
  });
}

/** Aufruf von psql im Abzug, liest von der Eingabe. */
const psql = (abzug, rolle, kopie) => ["exec", "-i", "-e", "PGOPTIONS=-c client_min_messages=warning", abzug,
  "psql", "-U", rolle, "-d", kopie, "-XqAt", "-f", "-"];

/** Lädt die Testfunktionen in die erste Kopie und legt die übrigen als Klone davon an. */
async function fuellen(abzug, [erste, ...weitere], quellen, tests) {
  // Reste früherer Läufe von "supabase test db" raus, dann alle Dateien, zusammen in einer Transaktion.
  const vorspann = "select format('drop routine %s cascade;', oid::regprocedure) from pg_proc where pronamespace = 'tests'::regnamespace \\gexec\n";
  const nachspann = "\nselect proname from pg_proc where pronamespace = 'tests'::regnamespace and proname ~ '^test_';\n";
  const geladen = await docker([...psql(abzug, "postgres", erste), "-1", "-v", "ON_ERROR_STOP=1"], vorspann + quellen.map((q) => ladbar(q.sql)).join("\n") + nachspann)
    .catch((e) => { throw new Abbruch(stelle(e.message, quellen)); });
  const fremd = geladen.trim().split("\n").filter((n) => !tests.some((t) => t.name === n));
  if (fremd.length > 0) throw new Abbruch(`In der Datenbank, aber im Quelltext nicht erkannt (siehe funktionen): ${fremd.join(", ")}`);
  // Einstellungen aus "alter database postgres set …" kommen beim Klonen nicht von selbst mit.
  await Promise.all(weitere.map((k) => docker([...psql(abzug, "supabase_admin", "template1"), "-v", "ON_ERROR_STOP=1"],
    `create database ${k} template ${erste} owner postgres strategy file_copy;
    insert into pg_db_role_setting select k.oid, setrole, setconfig from pg_db_role_setting
      join pg_database v on v.oid = setdatabase and v.datname = '${erste}', pg_database k where k.datname = '${k}';`)));
}

/** Rechnet die Zeile aus "psql:<stdin>:1234: ERROR" in Datei und Zeile um (Zeile 1 ist der Vorspann). */
function stelle(meldung, quellen) {
  return meldung.replace(/psql:<stdin>:(\d+):/g, (_, nr) => {
    let zeile = Number(nr) - 1;
    for (const q of quellen) {
      const laenge = q.sql.split("\n").length;
      if (zeile <= laenge) return `supabase/tests/${q.datei}:${zeile}:`;
      zeile -= laenge;
    }
    return `Zeile ${nr}:`;
  });
}

/**
 * Ein Teil: eine Sitzung in ihrer Kopie, die sich Päckchen aus "offen" holt, bis
 * keine mehr da sind. runtests() je Funktion wäre fast doppelt so teuer, ein
 * festes Viertel je Teil ließe am Ende Kerne leer stehen.
 */
async function teil(abzug, kopie, offen, bloecke) {
  const args = psql(abzug, "postgres", kopie);
  // Fehler und Ausgabe in einem Strom, sonst fehlt bei einem Abbruch der Grund.
  const i = args.indexOf("psql");
  const p = spawn("docker", [...args.slice(0, i), "sh", "-c", `exec ${args.slice(i).join(" ")} 2>&1`]);
  p.stdin.on("error", () => {});
  // Eine Transaktion für alle Päckchen: now() bleibt stehen, auch wenn der Lauf über Mitternacht geht.
  p.stdin.write("begin;\nset search_path = extensions, public, tests;\n");
  const zeilen = createInterface({ input: p.stdout })[Symbol.asyncIterator]();
  while (offen.length > 0) {
    const namen = offen.splice(0, PAECKCHEN).map((t) => t.name);
    p.stdin.write(`select * from runtests('tests'::name, '^(${namen.join("|")})$');\n\\echo @@fertig\n`);
    const ausgabe = [];
    for (;;) {
      const { value, done } = await zeilen.next();
      if (value === "@@fertig") break;
      if (done) throw new Abbruch(`Die Verbindung zu ${kopie} brach ab, während ${namen.join(", ")} liefen:\n${ausgabe.join("\n")}`);
      ausgabe.push(value);
    }
    const neu = zerlegen(ausgabe);
    if (Object.keys(neu).length === 0) throw new Abbruch(`Kein Ergebnis für ${namen.join(", ")}:\n${ausgabe.join("\n")}`);
    Object.assign(bloecke, neu);
  }
  p.stdin.end();
}

/** Schreibt je Datei eine Zeile und zu jedem roten Test alles, was pgTAP dazu sagt. Liefert true, wenn alles grün ist. */
function bericht({ auswahl, tests, bloecke, kopien, start, bereit, einzeln }) {
  const s = (ms) => `${(ms / 1000).toFixed(1).replace(".", ",")} s`;
  const stand = auswahl.map((t) => ({ ...t, ...urteil(t, bloecke[t.name]) }));
  const rot = stand.filter((t) => t.fehler);
  const summe = (liste) => liste.reduce((n, t) => n + t.pruefungen, 0);
  const aus = [];
  for (const datei of [...new Set(stand.map((t) => t.datei))].sort()) {
    const hier = stand.filter((t) => t.datei === datei);
    aus.push(`${hier.some((t) => t.fehler) ? "ROT" : "ok "}  ${datei.padEnd(42)} ${String(hier.length).padStart(3)} Funktionen ${String(summe(hier)).padStart(4)} Prüfungen`);
    if (einzeln) aus.push(...hier.map((t) => `       ${t.name} (${t.pruefungen})`));
  }
  for (const t of rot) {
    aus.push("", `ROT  tests.${t.name} (${ort(t)}): ${t.fehler}`);
    aus.push(...(bloecke[t.name]?.zeilen ?? []).filter((z) => !z.startsWith("ok ")).map((z) => `     ${z}`));
  }
  aus.push("", `${rot.length ? `ROT: ${rot.length} von ` : "Alles grün: "}${stand.length} Funktionen${stand.length < tests.length ? ` (definiert: ${tests.length})` : ""}, ${summe(stand)} Prüfungen in ${s(Date.now() - start)} auf ${kopien.length} Kopien (davon Kopieren und Laden ${s(bereit - start)}).`);
  process.stdout.write(`${aus.join("\n")}\n`);
  return rot.length === 0;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  haupt(process.argv.slice(2)).then(
    (gruen) => { process.exitCode = gruen ? 0 : 1; },
    (e) => {
      process.stderr.write(`${e instanceof Abbruch ? e.message : e.stack}\n`);
      process.exit(1); // nicht auf Teile warten, die noch laufen
    },
  );
}
