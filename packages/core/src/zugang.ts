/**
 * Kein Zugang (B22)
 *
 * public.ich() sagt, ob das angemeldete Konto Zugang hat. Hat es keinen,
 * liefert es zugang: false und einen Grund (ich.ts). Web und App zeigen dann
 * statt leerer Seiten einen Hinweis. Hier stehen die Gruende und die Saetze
 * dazu, damit beide dasselbe sagen.
 *
 * Wer keine laufende Mitgliedschaft hat, behaelt den Zugang und ist nur kein
 * Mitglied mehr (ich().mitglied = false). Gruende wie "archiviert" oder
 * "ausgetreten" gibt es deshalb nicht mehr.
 */

export type ZugangsGrund = "keine_person" | "geloescht" | "gesperrt" | "pausiert" | "unbekannt";

const GRUENDE: readonly ZugangsGrund[] = ["keine_person", "geloescht", "gesperrt", "pausiert", "unbekannt"];

/**
 * Der Grund aus der Datenbank oder aus der Adresse (?grund=). Was dort sonst
 * steht, wird zu "unbekannt" - der Satz bleibt dann allgemein.
 */
export function zugangsGrund(wert: string | null | undefined): ZugangsGrund {
  return GRUENDE.find((g) => g === wert) ?? "unbekannt";
}

export const KEIN_ZUGANG_TITEL = "Kein Zugang mehr";

/** Ein Satz, warum. */
export function keinZugangText(grund: ZugangsGrund): string {
  switch (grund) {
    case "keine_person":
      return "Zu diesem Konto gehört keine Person im Verein.";
    case "geloescht":
      return "Dieses Konto wurde gelöscht.";
    case "gesperrt":
      return "Der Verein hat deinen Zugang gesperrt.";
    case "pausiert":
      return "Dein Zugang ist im Moment pausiert. Bitte sprich mit deinen Eltern.";
    case "unbekannt":
      return "Mit diesem Konto ist im Moment keine Anmeldung möglich.";
  }
}

/** Was man tun kann - fuer alle Gruende derselbe Weg, ausser bei "pausiert". */
export const KEIN_ZUGANG_KONTAKT =
  "Wenn das nicht stimmt oder du wieder einsteigen möchtest, melde dich beim Vorstand.";

/**
 * Der Kontakt-Satz unter dem Grund. Bei "pausiert" entscheiden die Eltern,
 * nicht der Vorstand: dann keiner.
 */
export function keinZugangKontakt(grund: ZugangsGrund): string | null {
  return grund === "pausiert" ? null : KEIN_ZUGANG_KONTAKT;
}
