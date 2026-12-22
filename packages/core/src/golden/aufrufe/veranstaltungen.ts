/** Golden Files, Adapter des Bereichs veranstaltungen (Paket 3). */

import { eventStatusMarke, eventZeitText } from "../../veranstaltungen";
import {
  eventAbmeldbar, eventAbmeldenKnopf, eventAenderbar, eventAnmeldenKnopf, eventBelegungText, eventGebuehrHinweis,
  eventLangeZeit, eventMonatsGruppen, eventNurWarteliste, eventPersonenText, eventWartelisteText, type MitgliedEvent,
} from "../../veranstaltungen-mitglieder";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  eventMonatsGruppen: (i) =>
    eventMonatsGruppen(
      i.liste as Parameters<typeof eventMonatsGruppen>[0],
      new Date(i.now as string),
      i.vergangen as boolean | undefined,
    ),
  eventLangeZeit: (i) => eventLangeZeit(i.beginn as string, i.ende as string | null),
  eventZeitText: (i) => eventZeitText(i.beginn as string, i.ende as string | null),
  eventStatusMarke: (i) => eventStatusMarke(i.e as MitgliedEvent, new Date(i.now as string)),
  eventBelegungText: (i) => eventBelegungText(i.e as MitgliedEvent),
  eventAenderbar: (i) => eventAenderbar(i.e as MitgliedEvent, new Date(i.now as string)),
  eventAbmeldbar: (i) => eventAbmeldbar(i.e as MitgliedEvent, new Date(i.now as string)),
  eventNurWarteliste: (i) => eventNurWarteliste(i.e as MitgliedEvent, i.begleitpersonen as number),
  eventPersonenText: (i) => eventPersonenText(i.begleitpersonen as number),
  eventAnmeldenKnopf: (i) => eventAnmeldenKnopf(i.e as MitgliedEvent, i.begleitpersonen as number),
  eventAbmeldenKnopf: (i) => eventAbmeldenKnopf(i.e as MitgliedEvent, new Date(i.now as string)),
  eventGebuehrHinweis: (i) => eventGebuehrHinweis(i.e as MitgliedEvent, i.begleitpersonen as number),
  eventWartelisteText: (i) => eventWartelisteText(i.platz as number | null, i.laenge as number),
};
