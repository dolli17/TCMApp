/**
 * Sitzung erneuern
 *
 * Supabase-Tokens laufen nach einer Stunde ab. Ohne diese Middleware wuerde ein
 * Mitglied mitten im Buchen abgemeldet. Hier wird das Token erneuert und die
 * Cookies werden weitergereicht.
 *
 * Ausserdem vier Weichen: ohne Anmeldung zur Loginseite, ohne Zugang
 * (keine Person, geloescht, gesperrt, pausiert; zugang.ts) abmelden und auf
 * /kein-zugang, das Thekenkonto nur auf /kiosk, und solange das Onboarding
 * offen ist, auf /onboarding. Alles aus einem Aufruf von ich() ohne den Kopf
 * x-tcm-person.
 *
 * Konto „Familie“: unter /konto/familie/<id>/… (echte Routen) steht die
 * Kennung aus der Adresse im Kopf WAHL_KOPF (lib/pfad.ts). Den Umschalter mit
 * seinem Cookie gibt es nicht mehr; ein altes Cookie wird gelöscht.
 *
 * Und die Content-Security-Policy mit einer Nonce je Anfrage
 * (lib/sicherheit.ts).
 */

import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { ichLesen, sichererWeiterPfad, zugangsGrund, type Database } from "@tcm/core";
import { AKTIV_COOKIE, istAbgelaufen } from "@/lib/inaktivitaet";
import { FAMILIE_PFAD, KEIN_ZUGANG, KIOSK, ONBOARDING, PFAD_KOPF, WAHL_KOPF, familienZiel } from "@/lib/pfad";
import { NONCE_KOPF, inhaltsRichtlinie, neueNonce } from "@/lib/sicherheit";

/** Das Cookie des frueheren Umschalters (bis 13.12.2026); wird nur noch geloescht. */
const ALTES_PERSON_COOKIE = "tcm-person";

/**
 * Seiten, die ohne Anmeldung erreichbar sind.
 *
 * Bewusst eine kurze, ausdrückliche Liste statt einer Regel: wer hier etwas
 * einträgt, öffnet die Seite für das offene Netz und soll das auch merken.
 * Der Mitgliedsantrag steht darauf, weil ein künftiges Mitglied naturgemäß
 * noch keinen Login hat; die beiden Passwortseiten, weil man sonst einen
 * Login bräuchte, um an seinen Login zu kommen.
 */
const OEFFENTLICH = [
  "/login",
  "/_next",
  "/antrag",
  "/passwort-setzen",
  "/passwort-vergessen",
  // Datenschutz und Impressum stehen in App Store Connect und im Konto-Tab der
  // App - sie muessen fuer jeden lesbar sein, auch fuer Apples Pruefer.
  "/datenschutz",
  "/impressum",
  // Satzung und Beitragsordnung: der Antrag und das Onboarding verweisen
  // darauf, und die App verlinkt sie ebenfalls.
  "/satzung",
  "/beitragsordnung",
  // Der Hinweis fuer Ausgeschiedene: sie sind dort schon abgemeldet.
  "/kein-zugang",
  // Universal Links und App Links (app/.well-known): Apple und Google holen
  // die Dateien ohne Anmeldung und folgen keiner Umleitung.
  "/.well-known",
];

/**
 * Der Pfad fuer das Layout (lib/pfad.ts): Anmeldeseiten ohne Menue. Dazu die
 * Nonce: Next.js findet sie im CSP-Kopf der Anfrage, das Layout in NONCE_KOPF.
 * Beide werden hier ueberschrieben, ein Aufrufer kann sie nicht vorgeben.
 */
function weiter(request: NextRequest, nonce: string) {
  const richtlinie = inhaltsRichtlinie(nonce);
  const kopf = new Headers(request.headers);
  kopf.set(PFAD_KOPF, request.nextUrl.pathname);
  kopf.set(NONCE_KOPF, nonce);
  kopf.set("Content-Security-Policy", richtlinie);
  // Die Wahl der Familie kommt nur aus der Adresse, nie aus der Anfrage.
  kopf.delete(WAHL_KOPF);
  // Konto „Familie“: echte Routen unter app/konto/familie/[id]; hier nur die
  // Kennung aus der Adresse und der Pfad der Seite, die gezeigt wird (etwa das
  // Onboarding ohne Rahmen). Kein Umschreiben: sonst gibt der Router des
  // Browsers beim Klick die zwischengespeicherte Seite /konto wieder.
  const familie = FAMILIE_PFAD.exec(request.nextUrl.pathname);
  if (familie) {
    kopf.set(WAHL_KOPF, familie[1]!);
    kopf.set(PFAD_KOPF, familienZiel(familie[2]));
  }
  const response = NextResponse.next({ request: { headers: kopf } });
  response.headers.set("Content-Security-Policy", richtlinie);
  if (request.cookies.has(ALTES_PERSON_COOKIE)) response.cookies.delete(ALTES_PERSON_COOKIE);
  return response;
}

export async function middleware(request: NextRequest) {
  const nonce = neueNonce();
  let response = weiter(request, nonce);

  const pfad = request.nextUrl.pathname;
  const oeffentlich = OEFFENTLICH.some((p) => pfad === p || pfad.startsWith(p + "/"));

  // Ohne Supabase-Konfiguration laesst sich niemand pruefen. Dann bleiben nur
  // die oeffentlichen Seiten offen; alles andere wird abgewiesen statt
  // ungeprueft ausgeliefert (fail-closed). Geprueft wird erst hier zur
  // Laufzeit, der Build braucht die Variablen nicht.
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;
  if (!url || !key) {
    if (oeffentlich) return response;
    console.error("Middleware: NEXT_PUBLIC_SUPABASE_URL oder NEXT_PUBLIC_SUPABASE_ANON_KEY fehlt.");
    return new NextResponse("Der Dienst ist gerade nicht verfügbar.", {
      status: 503,
      headers: { "Content-Type": "text/plain; charset=utf-8", "Cache-Control": "no-store" },
    });
  }

  const supabase = createServerClient<Database>(url, key, {
    cookies: {
      getAll: () => request.cookies.getAll(),
      setAll: (list) => {
        for (const { name, value } of list) request.cookies.set(name, value);
        response = weiter(request, nonce);
        for (const { name, value, options } of list) {
          response.cookies.set(name, value, options);
        }
      },
    },
  });

  // Ruft den Benutzer ab und erneuert dabei das Token.
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user && !oeffentlich) {
    const ziel = request.nextUrl.clone();
    ziel.pathname = "/login";
    ziel.searchParams.set("weiter", sichererWeiterPfad(pfad));
    return NextResponse.redirect(ziel);
  }

  // Ohne Sitzung gilt ein alter Aktivitaetsstempel nichts mehr - er wuerde
  // sonst den naechsten Login gleich wieder abmelden.
  if (!user) {
    if (request.cookies.has(AKTIV_COOKIE)) response.cookies.delete(AKTIV_COOKIE);
    return response;
  }

  // Zu lange nichts getan (lib/inaktivitaet.ts): abmelden, bevor eine Seite
  // gerendert wird. signOut schreibt die geleerten Auth-Cookies ueber setAll
  // in response; die muessen auf die Umleitung mit.
  if (!oeffentlich && istAbgelaufen(request.cookies.get(AKTIV_COOKIE)?.value, Date.now())) {
    // Nur dieser Browser - die App auf dem Telefon bleibt angemeldet.
    await supabase.auth.signOut({ scope: "local" });
    const ziel = request.nextUrl.clone();
    ziel.pathname = "/login";
    ziel.search = "";
    ziel.searchParams.set("grund", "inaktiv");
    ziel.searchParams.set("weiter", sichererWeiterPfad(pfad));
    const umleitung = NextResponse.redirect(ziel);
    for (const c of response.cookies.getAll()) umleitung.cookies.set(c);
    umleitung.cookies.delete(AKTIV_COOKIE);
    return umleitung;
  }

  // Zugang, Theke und Onboarding in einem Aufruf (ich(), ohne Kopf). Faellt
  // er aus, geht es weiter wie ohne die Weichen - die Datenbank sperrt
  // ohnehin selbst.
  if (!oeffentlich) {
    const { data, error } = await supabase.rpc("ich");
    const ich = error || data == null ? null : ichLesen(data);

    // Ohne Zugang liefert die Datenbank nichts mehr, jede Seite waere leer.
    // Stattdessen abmelden und sagen, warum. Das Thekenkonto hat keine
    // Person und behaelt den Zugang.
    if (ich && !ich.zugang && !ich.theke) {
      await supabase.auth.signOut({ scope: "local" });
      const ziel = request.nextUrl.clone();
      ziel.pathname = KEIN_ZUGANG;
      ziel.search = "";
      ziel.searchParams.set("grund", zugangsGrund(ich.grund));
      const umleitung = NextResponse.redirect(ziel);
      for (const c of response.cookies.getAll()) umleitung.cookies.set(c);
      umleitung.cookies.delete(AKTIV_COOKIE);
      return umleitung;
    }

    // Das Thekengeraet hat nur den Kiosk. Bisher leitete allein die
    // Startseite dorthin, die uebrigen Seiten blieben leer; jetzt fuehrt
    // jede Seite ausser den oeffentlichen dorthin.
    const imKiosk = pfad === KIOSK || pfad.startsWith(KIOSK + "/");
    if (ich?.theke && !imKiosk) {
      const ziel = request.nextUrl.clone();
      ziel.pathname = KIOSK;
      ziel.search = "";
      const umleitung = NextResponse.redirect(ziel);
      for (const c of response.cookies.getAll()) umleitung.cookies.set(c);
      return umleitung;
    }

    // Die Sperre bis zum Ende des Onboardings: alles ausser den oeffentlichen
    // Seiten und dem Onboarding selbst fuehrt dorthin. Die Datenbank sperrt
    // ohnehin; das hier erspart leere Seiten und Fehlermeldungen.
    const imOnboarding = pfad === ONBOARDING || pfad.startsWith(ONBOARDING + "/");
    if (ich?.onboarding_offen && !ich.theke && !imOnboarding) {
      const ziel = request.nextUrl.clone();
      ziel.pathname = ONBOARDING;
      ziel.search = "";
      const umleitung = NextResponse.redirect(ziel);
      // Ein erneuertes Token muss mit auf die Umleitung.
      for (const c of response.cookies.getAll()) umleitung.cookies.set(c);
      return umleitung;
    }
  }

  return response;
}

export const config = {
  matcher: ["/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg)$).*)"],
};
