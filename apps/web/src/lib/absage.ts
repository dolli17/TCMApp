import { translateDbError, VERBINDUNGSFEHLER_TEXT } from "@tcm/core";
import type { Ergebnis } from "@/components/Rueckmeldung";

/**
 * Warum eine RPC nicht getan hat, was sie sollte. Ohne Code von Postgres oder PostgREST kam die Absage von unterwegs (502,
 * Zeit abgelaufen), und ohne Fehler (null) fehlt, was die Datenbank sonst zum Erfolg sagt: Geschehen sein kann es beide Male
 * trotzdem. Daraus macht `mitAntwort` den Satz, was zuerst zu prüfen ist.
 */
export const absage = (error: { code?: string; message: string } | null): Ergebnis =>
  ({ ok: false, meldung: /^(PGRST[1-9]\d\d|(?=.*\d)[0-9A-Z]{5})$/.test(error?.code ?? "") ? translateDbError(error) : VERBINDUNGSFEHLER_TEXT });
