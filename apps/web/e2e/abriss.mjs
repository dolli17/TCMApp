// Lädt der Server aus serverMitAbriss (hilfen.ts) vor dem Start. Steht in der Datei ABRISS ein Stück einer Adresse, kommt
// die Anfrage dorthin an, aber ihre Antwort reißt ab: Die Datenbank hat geschrieben, und der Server erfährt es nicht.
// Mit „502 “ davor antwortet statt ihrer der Verteiler dazwischen.
import { readFileSync } from "node:fs";
import process from "node:process";

const echt = globalThis.fetch;
globalThis.fetch = async (wohin, optionen) => {
  const antwort = await echt(wohin, optionen);
  const [, statt, wo] = /^(502 )?(.*)$/.exec(readFileSync(process.env.ABRISS, "utf8"));
  if (!wo || !String(wohin.url ?? wohin).includes(wo)) return antwort;
  await antwort.arrayBuffer();
  if (statt) return new globalThis.Response("<html><h1>502 Bad Gateway</h1></html>", { status: 502 });
  throw new TypeError("fetch failed");
};
