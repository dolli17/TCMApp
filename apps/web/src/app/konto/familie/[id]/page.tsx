/**
 * Konto „Familie“ (Entscheidung 13.12.2026): /konto/familie/<id>/… sind echte
 * Routen mit denselben Seiten wie /konto/…. Die Middleware setzt die Kennung
 * aus der Adresse in WAHL_KOPF (lib/pfad.ts); lib/person.ts prüft sie.
 * Frueher schrieb die Middleware nur um; dann gab der Router des Browsers beim
 * Klick die zwischengespeicherte Seite /konto (die eigene) wieder.
 */
export { default } from "@/app/konto/page";

export const dynamic = "force-dynamic";
