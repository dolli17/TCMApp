// Lädt der Server aus serverMitAbriss (hilfen.ts) vor dem Start. Steht in der Datei ABRISS ein Stück einer Adresse, kommt
// die Anfrage dorthin an, aber ihre Antwort reißt ab: Die Datenbank hat geschrieben, und der Server erfährt es nicht.
import { readFileSync } from "node:fs";
import process from "node:process";

const echt = globalThis.fetch;
globalThis.fetch = async (wohin, optionen) => {
  const antwort = await echt(wohin, optionen);
  const wo = readFileSync(process.env.ABRISS, "utf8");
  if (!wo || !String(wohin.url ?? wohin).includes(wo)) return antwort;
  await antwort.arrayBuffer();
  throw new TypeError("fetch failed");
};
