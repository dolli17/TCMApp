/** Golden Files, Adapter des Bereichs versand (Paket 3b). */

import { benachrichtigungTitel, notificationSymbol, notificationZiel } from "../../benachrichtigungen";
import { pushMeldung, type PushPosten } from "../../pushvorlage";
import type { Aufruf } from "../hilfen";

export const aufrufe: Record<string, Aufruf> = {
  notificationSymbol: (i) => notificationSymbol(i.n as { art: string; gruppe: string | null }),
  notificationZiel: (i) => notificationZiel(i.n as { veranstaltung_id?: string | null }),
  pushMeldung: (i) => pushMeldung(i.items as PushPosten[]),
  benachrichtigungTitel: (i) => benachrichtigungTitel(i.n as { titel: string; betrifft_name?: string | null; betrifft_vorname?: string | null }),
};
