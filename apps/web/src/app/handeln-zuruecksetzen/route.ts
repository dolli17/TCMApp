import { sichererWeiterPfad } from "@tcm/core";
import { NextResponse, type NextRequest } from "next/server";
import { PERSON_COOKIE } from "@/lib/person";

/**
 * Die Datenbank hat das Handeln für die gewählte Person abgelehnt
 * (handelnAbgelehntBehandeln in lib/person.ts): Wahl vergessen und die Seite
 * neu laden, jetzt für die eigene Person. Als Route, weil eine
 * Server-Komponente das Cookie nicht löschen darf. Das Ziel bleibt auf der
 * eigenen Seite (sichererWeiterPfad).
 */
export function GET(request: NextRequest) {
  const ziel = request.nextUrl.clone();
  const [pfad = "/", suche = ""] = sichererWeiterPfad(request.nextUrl.searchParams.get("weiter")).split("?");
  ziel.pathname = pfad;
  ziel.search = suche;
  const antwort = NextResponse.redirect(ziel);
  antwort.cookies.delete(PERSON_COOKIE);
  return antwort;
}
