// Lädt der Server aus serverMitAbriss (hilfen.ts) vor dem Start. Steht in der Datei ABRISS ein Stück einer Adresse, kommt
// die Anfrage dorthin an, aber ihre Antwort reißt ab: Die Datenbank hat geschrieben, und der Server erfährt es nicht.
// Mit „502 “ davor antwortet statt ihrer der Verteiler dazwischen, mit „leer “ kommt eine Antwort ohne Fehler und Inhalt,
// mit „kurz “ fehlt die letzte Zeile, wie bei einer Liste über der Zeilengrenze. „$“ am Schluss: Hier endet die Adresse.
import { readFileSync } from "node:fs";
import process from "node:process";

const echt = globalThis.fetch;
globalThis.fetch = async (wohin, optionen) => {
  const antwort = await echt(wohin, optionen);
  const [, statt, wo] = /^(502 |leer |kurz )?(.*)$/.exec(readFileSync(process.env.ABRISS, "utf8"));
  if (!wo || !`${wohin.url ?? wohin}$`.includes(wo)) return antwort;
  if (statt === "kurz ") return new globalThis.Response(JSON.stringify((await antwort.json()).slice(0, -1)), antwort);
  await antwort.arrayBuffer();
  if (statt) return globalThis.Response.json(statt === "leer " ? null : { code: "ERROR", message: "Bad Gateway" }, { status: 502 });
  throw new TypeError("fetch failed");
};
