/**
 * Golden Files, Bereich veranstaltungen: Veranstaltungen (veranstaltungen-mitglieder.test.ts, veranstaltungen.test.ts). Paket 3.
 */

import { type GoldenEingabe } from "../hilfen";

const fest = {
  id: "fest",
  stand: "veroeffentlicht",
  beginn: "2026-11-06T18:00:00.000Z",
  ende: "2026-11-06T22:30:00.000Z",
};
const dienst = { ...fest, id: "dienst", beginn: "2026-11-14T08:00:00.000Z", ende: "2026-11-14T12:00:00.000Z" };
const dezember = { ...fest, id: "dez", beginn: "2026-12-11T18:00:00.000Z", ende: null };
const oktober = { ...fest, id: "okt", beginn: "2026-10-10T16:00:00.000Z", ende: null };

const eventMonatsGruppenFaelle: GoldenEingabe[] = [
  {
    name: "Kommendes der Reihe nach",
    input: { liste: [dezember, dienst, fest, oktober], now: "2026-10-20T10:00:00.000Z" },
  },
  {
    name: "Vergangenes neueste zuerst",
    input: { liste: [oktober, fest, dienst], now: "2026-11-08T10:00:00.000Z", vergangen: true },
  },
];

// ---------------------------------------------------------------------------
// Veranstaltungen im Detail (veranstaltungen-mitglieder.test.ts, veranstaltungen.test.ts)
// ---------------------------------------------------------------------------

/** Das Fest aus veranstaltungen-mitglieder.test.ts, vollstaendig */
const festVoll = {
  id: "fest",
  art: "fest",
  titel: "Saisonabschlussfest",
  beschreibung: null,
  ort: "Clubhaus",
  stand: "veroeffentlicht",
  beginn: "2026-11-06T18:00:00.000Z",
  ende: "2026-11-06T22:30:00.000Z",
  mit_anmeldung: true,
  anmeldeschluss: "2026-10-30T22:59:00.000Z",
  plaetze: 80,
  begleitpersonen_erlaubt: true,
  gebuehr_cent: 1800,
  stunden: null,
  personen: 62,
  warteliste: 0,
  mein_stand: null,
  meine_begleitpersonen: null,
  meine_bemerkung: null,
};
const dienstVoll = {
  ...festVoll,
  id: "dienst",
  art: "arbeitseinsatz",
  titel: "Frühjahrsputz",
  ort: "Anlage",
  beginn: "2026-11-14T08:00:00.000Z",
  ende: "2026-11-14T12:00:00.000Z",
  plaetze: 25,
  gebuehr_cent: null,
  stunden: 3,
  personen: 14,
};
const angemeldet = { ...festVoll, mein_stand: "angemeldet", meine_begleitpersonen: 1 };
const VORHER = "2026-10-20T10:00:00.000Z";
const NACH_SCHLUSS = "2026-11-02T10:00:00.000Z";
const DANACH = "2026-11-08T10:00:00.000Z";

const eventLangeZeitFaelle: GoldenEingabe[] = [
  { name: "Fest am Abend", input: { beginn: festVoll.beginn, ende: festVoll.ende } },
  { name: "ohne Ende", input: { beginn: festVoll.beginn, ende: null } },
  { name: "Arbeitsdienst am Vormittag", input: { beginn: dienstVoll.beginn, ende: dienstVoll.ende } },
];

const eventZeitTextFaelle: GoldenEingabe[] = [
  { name: "an einem Tag", input: { beginn: festVoll.beginn, ende: festVoll.ende } },
  { name: "ohne Ende", input: { beginn: festVoll.beginn, ende: null } },
];

const eventStatusMarkeFaelle: GoldenEingabe[] = [
  { name: "Anmeldung offen", input: { e: festVoll, now: VORHER } },
  { name: "Anmeldung geschlossen", input: { e: festVoll, now: NACH_SCHLUSS } },
  { name: "Abgeschlossen", input: { e: festVoll, now: DANACH } },
  { name: "Abgesagt", input: { e: { ...festVoll, stand: "abgesagt" }, now: VORHER } },
  {
    name: "Veroeffentlicht ohne Anmeldung",
    input: { e: { ...festVoll, mit_anmeldung: false, anmeldeschluss: null }, now: VORHER },
  },
  {
    name: "ohne Anmeldeschluss zaehlt der Beginn",
    input: { e: { ...festVoll, anmeldeschluss: null }, now: NACH_SCHLUSS },
  },
  { name: "Laeuft", input: { e: { ...festVoll, anmeldeschluss: null }, now: "2026-11-06T18:30:00.000Z" } },
];

const eventBelegungTextFaelle: GoldenEingabe[] = [
  { name: "noch frei", input: { e: festVoll } },
  { name: "ausgebucht mit Warteliste", input: { e: { ...festVoll, personen: 80, warteliste: 3 } } },
  { name: "ohne Grenze", input: { e: { ...festVoll, plaetze: null } } },
];

const eventAenderbarFaelle: GoldenEingabe[] = [
  { name: "vor dem Schluss", input: { e: angemeldet, now: VORHER } },
  { name: "nach dem Schluss nicht", input: { e: angemeldet, now: NACH_SCHLUSS } },
  { name: "nicht dabei", input: { e: festVoll, now: VORHER } },
];

const eventAbmeldbarFaelle: GoldenEingabe[] = [
  { name: "nach dem Schluss noch", input: { e: angemeldet, now: NACH_SCHLUSS } },
  { name: "nach dem Beginn nicht", input: { e: angemeldet, now: DANACH } },
  { name: "abgesagt nicht", input: { e: { ...angemeldet, stand: "abgesagt" }, now: VORHER } },
];

const eventNurWartelisteFaelle: GoldenEingabe[] = [
  { name: "mit Begleitung zu viele", input: { e: { ...festVoll, personen: 79 }, begleitpersonen: 1 } },
  { name: "allein passt es", input: { e: { ...festVoll, personen: 79 }, begleitpersonen: 0 } },
  { name: "ohne Grenze nie", input: { e: { ...festVoll, plaetze: null }, begleitpersonen: 5 } },
];

const eventPersonenTextFaelle: GoldenEingabe[] = [0, 1, 2].map((begleitpersonen) => ({
  name: `${begleitpersonen} Begleitpersonen`,
  input: { begleitpersonen },
}));

const eventAnmeldenKnopfFaelle: GoldenEingabe[] = [
  { name: "mit Betrag", input: { e: festVoll, begleitpersonen: 1 } },
  { name: "ohne Gebuehr", input: { e: dienstVoll, begleitpersonen: 0 } },
  { name: "nur noch Warteliste", input: { e: { ...festVoll, personen: 79 }, begleitpersonen: 1 } },
];

const eventAbmeldenKnopfFaelle: GoldenEingabe[] = [
  { name: "vor dem Schluss kostenlos", input: { e: angemeldet, now: VORHER } },
  { name: "nach dem Schluss bleibt die Gebuehr", input: { e: angemeldet, now: NACH_SCHLUSS } },
  { name: "von der Warteliste", input: { e: { ...angemeldet, mein_stand: "wartend" }, now: NACH_SCHLUSS } },
];

const eventGebuehrHinweisFaelle: GoldenEingabe[] = [
  { name: "mit Gebuehr und Begleitung", input: { e: festVoll, begleitpersonen: 0 } },
  { name: "ohne Gebuehr", input: { e: dienstVoll, begleitpersonen: 0 } },
  { name: "zu zweit nur auf die Warteliste", input: { e: { ...festVoll, personen: 79 }, begleitpersonen: 1 } },
  {
    name: "letzter Platz schon zugesagt",
    input: { e: { ...festVoll, personen: 80, mein_stand: "angemeldet" }, begleitpersonen: 0 },
  },
];

const eventWartelisteTextFaelle: GoldenEingabe[] = [
  { name: "mit Platz", input: { platz: 2, laenge: 3 } },
  { name: "ohne Platz", input: { platz: null, laenge: 0 } },
];

export const faelle: Record<string, GoldenEingabe[]> = {
  eventMonatsGruppen: eventMonatsGruppenFaelle,
  eventLangeZeit: eventLangeZeitFaelle,
  eventZeitText: eventZeitTextFaelle,
  eventStatusMarke: eventStatusMarkeFaelle,
  eventBelegungText: eventBelegungTextFaelle,
  eventAenderbar: eventAenderbarFaelle,
  eventAbmeldbar: eventAbmeldbarFaelle,
  eventNurWarteliste: eventNurWartelisteFaelle,
  eventPersonenText: eventPersonenTextFaelle,
  eventAnmeldenKnopf: eventAnmeldenKnopfFaelle,
  eventAbmeldenKnopf: eventAbmeldenKnopfFaelle,
  eventGebuehrHinweis: eventGebuehrHinweisFaelle,
  eventWartelisteText: eventWartelisteTextFaelle,
};
