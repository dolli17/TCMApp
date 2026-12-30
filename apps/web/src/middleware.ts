/**
 * Sitzung erneuern
 *
 * Supabase-Tokens laufen nach einer Stunde ab. Ohne diese Middleware wuerde ein
 * Mitglied mitten im Buchen abgemeldet. Hier wird das Token erneuert und die
 * Cookies werden weitergereicht.
 *
 * Ausserdem vier Weichen: ohne Anmeldung zur Loginseite, ohne Zugang
 * (keine Person, geloescht, gesperrt; zugang.ts) abmelden und auf
 * /kein-zugang, das Thekenkonto nur auf /kiosk, und solange das Onboarding
 * offen ist, auf /onboarding. Alles aus einem Aufruf von ich(). Das Ergebnis
 * geht im Kopf an die Seite weiter (lib/konto-kopf.ts).
 *
 * Und die Content-Security-Policy mit einer Nonce je Anfrage
 * (lib/sicherheit.ts).
 */

import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { ichLesen, sichererWeiterPfad, zugangsGrund, type Database } from "@tcm/core";
import { AKTIV_COOKIE, istAbgelaufen } from "@/lib/inaktivitaet";
import { KONTO_KOPF, kontoSchreiben, type GeprueftesKonto } from "@/lib/konto-kopf";
import { KEIN_ZUGANG, KIOSK, ONBOARDING, PFAD_KOPF } from "@/lib/pfad";
import { NONCE_KOPF, inhaltsRichtlinie, neueNonce } from "@/lib/sicherheit";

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
 * Ebenso das gepruefte Konto: ohne konto wird sein Kopf geloescht.
 */
function weiter(request: NextRequest, nonce: string, konto?: GeprueftesKonto) {
  const richtlinie = inhaltsRichtlinie(nonce);
  const kopf = new Headers(request.headers);
  kopf.set(PFAD_KOPF, request.nextUrl.pathname);
  kopf.set(NONCE_KOPF, nonce);
  if (konto) kopf.set(KONTO_KOPF, kontoSchreiben(konto));
  else kopf.delete(KONTO_KOPF);
  kopf.set("Content-Security-Policy", richtlinie);
  const response = NextResponse.next({ request: { headers: kopf } });
  response.headers.set("Content-Security-Policy", richtlinie);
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

  const untaetig = !oeffentlich && istAbgelaufen(request.cookies.get(AKTIV_COOKIE)?.value, Date.now());

  // Erneuert ein abgelaufenes Token, sonst liest es nur das Cookie. Danach
  // laufen beide Fragen gleichzeitig. Massgeblich ist getUser(): Ohne user
  // wird die Antwort von ich() verworfen, etwa nach dem Abmelden auf einem
  // anderen Geraet, wenn das Token selbst noch gilt. Wirft getSession() bei
  // einem kaputten Cookie, raeumt getUser() es gleich weg.
  const {
    data: { session },
  } = await supabase.auth.getSession().catch(() => ({ data: { session: null } }));
  const [
    {
      data: { user },
    },
    ichAntwort,
  ] = await Promise.all([
    supabase.auth.getUser(),
    session && !untaetig ? supabase.rpc("ich") : null,
  ]);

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
  if (untaetig) {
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

  const ich = !ichAntwort || ichAntwort.error || ichAntwort.data == null ? null : ichLesen(ichAntwort.data);

  // Zugang, Theke und Onboarding in einem Aufruf (ich()). Faellt
  // er aus, geht es weiter wie ohne die Weichen - die Datenbank sperrt
  // ohnehin selbst.
  if (!oeffentlich) {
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

  // Nur beim Laden: Nach einer Aktion liest die Seite selbst neu. Ein
  // erneuertes Token muss mit auf die neue Antwort.
  if (request.method === "GET") {
    const bisher = response.cookies.getAll();
    response = weiter(request, nonce, { id: user.id, ich: ich ?? undefined });
    for (const c of bisher) response.cookies.set(c);
  }
  return response;
}

/**
 * Ausgelassen wird neben den Dateien nur die Vorab-Ladung eines Links. Next
 * antwortet darauf mit dem Baum der Route, ohne eine Seite zu rendern: Es gibt
 * nichts zu schuetzen, der Klick kommt selbst wieder hier vorbei. Das gilt,
 * solange es weder loading.tsx (docs/design/web.md) noch generateMetadata
 * gibt; beides liefe sonst ohne diese Pruefung.
 *
 * Next erkennt sie an "rsc: 1" und "next-router-prefetch: 1" zusammen. Beide
 * kann jeder mitschicken, und in der Middleware selbst sind sie nicht mehr zu
 * sehen. Darum laeuft sie, sobald eine der Zeilen unten zutrifft. Next liest
 * sie beim Build, deshalb stehen hier nur feste Werte.
 */
export const config = {
  matcher: [
    {
      source: "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg)$).*)",
      missing: [{ type: "header", key: "next-router-prefetch", value: "1" }],
    },
    {
      source: "/((?!_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg)$).*)",
      missing: [{ type: "header", key: "rsc", value: "1" }],
    },
    // Aktionen: per fetch oder als Formular.
    { source: "/(.*)", has: [{ type: "header", key: "next-action" }] },
    { source: "/(.*)", has: [{ type: "header", key: "content-type" }] },
    // Downloads hinter der Anmeldung (route.ts) antworten auch auf eine Vorab-Ladung ganz.
    { source: "/admin/(.*)/(datei|export)" },
    // Ein mitgeschicktes Konto (KONTO_KOPF) wird immer geloescht, auch vor einer Datei.
    { source: "/(.*)", has: [{ type: "header", key: "x-tcm-konto" }] },
  ],
};
