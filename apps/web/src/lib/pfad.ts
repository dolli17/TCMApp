/**
 * Der Pfad der Anfrage als Kopfzeile. Die Middleware setzt ihn, das Layout
 * liest ihn - eine Server-Komponente kennt den Pfad sonst nicht.
 */
export const PFAD_KOPF = "x-tcm-pfad";

/**
 * Seiten der Anmeldung stehen als ganze Buehne fuer sich, auch wenn schon
 * jemand angemeldet ist - etwa wer nach dem Mitgliedskonto gleich den
 * Einladungslink fuer sein Admin-Konto oeffnet. Mit Menue darum waere die
 * Seite ein Bild im Bild.
 */
export const ANMELDESEITEN = [
  "/login", "/passwort-setzen", "/passwort-vergessen", "/kein-zugang",
];

/**
 * Ohne das Menue der App: die Anmeldeseiten und das Onboarding. Wer das
 * Onboarding noch nicht abgeschlossen hat, kann keine Funktion nutzen - ein
 * Menue mit Plan und Getraenken fuehrte nur in die Sperre. Das Onboarding hat
 * deshalb einen eigenen, schlanken Rahmen mit "Abmelden".
 */
export const OHNE_RAHMEN = [...ANMELDESEITEN, "/onboarding"];

/** Das Onboarding, solange es offen ist. Die Middleware leitet dorthin um. */
export const ONBOARDING = "/onboarding";

/** Der Hinweis "Kein Zugang mehr" (B22). Die Middleware meldet ab und leitet dorthin um. */
export const KEIN_ZUGANG = "/kein-zugang";

/** Der Kiosk. Das Thekenkonto kommt nur dorthin (Middleware). */
export const KIOSK = "/kiosk";

/**
 * Konto „Familie“ (Entscheidung 13.12.2026): /konto/familie/<id>/… zeigt die
 * Seiten unter /konto für eine vertretene Person oder eine, für die man zahlt
 * (echte Routen unter app/konto/familie/[id]). Die Middleware setzt die
 * Kennung in diesen Kopf; ein Kopf gleichen Namens aus der Anfrage wird
 * verworfen. Gelesen in lib/person.ts (familienPerson): eine Kennung, die
 * nicht erlaubt ist, führt auf /konto.
 */
export const WAHL_KOPF = "x-tcm-wahl";

/**
 * Die Adresse der Familie: Kennung und der Rest hinter ihr. Jede Kennung
 * zählt, auch eine ungültige: sonst zeigte /konto/familie/abc das eigene
 * Konto, statt auf /konto zurückzuführen.
 */
export const FAMILIE_PFAD = /^\/konto\/familie\/([^/]+)(\/.*)?$/;

/**
 * Welche Seite die Familie zeigt (für PFAD_KOPF): dieselbe unter /konto, das
 * Onboarding des Kindes (/konto/familie/<id>/onboarding) auf /onboarding.
 */
export function familienZiel(rest: string | undefined): string {
  if (rest === "/onboarding") return rest;
  return `/konto${rest ?? ""}`;
}
