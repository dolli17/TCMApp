/** Golden Files, Adapter des Bereichs plaetze (Paket 1). */

import {
  bookingActions, canStartAt, checkPlayers, freeCourtsNow, missingPlayers, otherPlayersLabel, umsetzZiele,
  type BookingTypeInfo,
} from "../../booking";
import { courtStatusAt, type CourtSlot } from "../../courtStatus";
import { freeGaps, freeSlotsOfDay, occupancyLabel, startInGap, type FreeGap } from "../../freeSlots";
import {
  blockingLabel, eventFuerText, namenVerborgen, occupancyKind, sumOpenDrinks, terminNamen, termineImKreis, upcomingBookings,
  type OccupancyFlags, type TerminPerson,
} from "../../home";
import { offenesSpielText } from "../../offeneSpiele";
import { jetzt, type Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  upcomingBookings: (i) =>
    upcomingBookings(i.termine as { beginn: string; ende: string }[], new Date(i.now as string)),
  termineImKreis: (i) =>
    termineImKreis(
      i.listen as { person: TerminPerson; termine: { id: string; beginn: string; ende: string }[] }[],
      (t) => t.id,
      new Date(i.now as string),
    ),
  terminNamen: (i) => terminNamen(i.t as Parameters<typeof terminNamen>[0]),
  eventFuerText: (i) => eventFuerText(i.fuer as Parameters<typeof eventFuerText>[0]),
  canStartAt: (i) => canStartAt({ ...(i as Parameters<typeof canStartAt>[0]), ...jetzt(i) }),
  freeCourtsNow: (i) => freeCourtsNow({ ...(i as Parameters<typeof freeCourtsNow>[0]), ...jetzt(i) }),
  freeSlotsOfDay: (i) =>
    freeSlotsOfDay({ ...(i as Parameters<typeof freeSlotsOfDay<CourtSlot>>[0]), ...jetzt(i) }),
  courtStatusAt: (i) =>
    courtStatusAt({ ...(i as Parameters<typeof courtStatusAt<CourtSlot>>[0]), ...jetzt(i) }),
  occupancyKind: (i) => occupancyKind(i.b as OccupancyFlags),
  bookingActions: (i) => bookingActions({ ...(i as Parameters<typeof bookingActions>[0]), ...jetzt(i) }),
  freeGaps: (i) => freeGaps({ ...(i as Parameters<typeof freeGaps>[0]), ...jetzt(i) }),
  startInGap: (i) =>
    startInGap(i.gap as FreeGap, i.minute as number, i.slotMinutes as number, i.durationMinutes as number),
  occupancyLabel: (i) => occupancyLabel(i.b as Parameters<typeof occupancyLabel>[0]),
  namenVerborgen: (i) => namenVerborgen(i.b as Parameters<typeof namenVerborgen>[0]),
  blockingLabel: (i) => blockingLabel(i.b as Parameters<typeof blockingLabel>[0]),
  checkPlayers: (i) =>
    checkPlayers(
      i.type as BookingTypeInfo, i.memberCount as number, i.guestCount as number, i.partnerWanted as boolean | undefined,
    ),
  missingPlayers: (i) => missingPlayers(i.type as BookingTypeInfo, i.memberCount as number, i.guestCount as number),
  otherPlayersLabel: (i) => otherPlayersLabel(i.type as BookingTypeInfo),
  umsetzZiele: (i) => umsetzZiele({ ...(i as Parameters<typeof umsetzZiele>[0]), ...jetzt(i) }),
  sumOpenDrinks: (i) => sumOpenDrinks(i.kaeufe as Parameters<typeof sumOpenDrinks>[0]),
  offenesSpielText: (i) =>
    offenesSpielText(i.spiel as Parameters<typeof offenesSpielText>[0], i.eigenes as boolean | undefined),
};
