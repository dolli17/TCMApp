import "./globals.css";
// Nach globals.css: das Grundgerüst im iOS-Stil überschreibt die alten Formen (TCM-35).
import "./ios-stil.css";
// Verein und Konto im iOS-Stil (TCM-42)
import "./ios-stil-verein-konto.css";
// Verwaltung im iOS-Stil (TCM-44)
import "./ios-stil-verwaltung.css";
// Formularfelder als Zeilen wie in iOS (TCM-54), gilt für die ganze App
import "./ios-stil-formulare.css";
// Knöpfe und Rückfragen im iOS-Stil, nach allen anderen (TCM-55)
import "./ios-stil-knoepfe.css";
// Blätter, Meldungen, Abschnittsköpfe und Reste (TCM-57)
import "./ios-stil-reste.css";
// Anmeldung, Passwort, Antrag und Onboarding im iOS-Stil, zuletzt, weil auf .auth begrenzt (TCM-56)
import "./ios-stil-anmeldung.css";
// Neues Webdesign: Rahmen für alle, Inhalt für Seiten mit der Klasse "neu"
import "./neues-design.css";
// Knöpfe, Zurück-Knopf und Auswahlfelder aus einer Quelle, ganz zuletzt
import "./knoepfe-felder.css";
import "./kasten-felder.css";
import "./neue-seiten.css";
// Bewegung und Rückmeldung (Kreisel, Toast, Ladebalken, Reiter), ganz zuletzt
import "./bewegung.css";
import type { Metadata, Viewport } from "next";
import { Suspense } from "react";
import { headers } from "next/headers";
import { ROLLEN, abrechnungsPersonen, buchbarePersonen, hatPlatzRechte, umschalterText } from "@tcm/core";
import { abrechnungsPerson, handeltFuerAndere, handelndePerson } from "@/lib/person";
import { createServerSupabase, ichHolen } from "@/lib/supabase/server";
import { ANMELDESEITEN, OHNE_RAHMEN, PFAD_KOPF } from "@/lib/pfad";
import { NONCE_KOPF } from "@/lib/sicherheit";
import { Benachrichtigungen } from "@/components/Benachrichtigungen";
import { Inaktivitaet } from "@/components/Inaktivitaet";
import { KontoWaechter } from "@/components/KontoWaechter";
import { MenueSchliessen } from "@/components/MenueSchliessen";
import { Bewegung } from "@/components/Bewegung";
import { ToastOrt } from "@/components/Rueckmeldung";
import { Fussmenue, Seitenmenue, type NavEintrag } from "@/components/Navigation";
import { HandelnHinweis, PersonUmschalter } from "@/components/PersonUmschalter";
import { THEME_SKRIPT } from "@/components/ThemeUmschalter";

export const metadata: Metadata = {
  title: "TC Muckensturm",
  description: "Platzbuchung, Getränke und Mitgliederverwaltung des TC Muckensturm",
};

export const viewport: Viewport = {
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#FFFFFF" },
    { media: "(prefers-color-scheme: dark)", color: "#07111D" },
  ],
};

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const angemeldet = await ichHolen();
  const ich = angemeldet?.ich ?? null;
  const kopf = await headers();
  const pfad = kopf.get(PFAD_KOPF) ?? "";
  // Ohne die Nonce der Middleware blockiert die CSP das Theme-Skript (S4).
  // headers() macht zugleich jede Seite dynamisch - Voraussetzung dafür, dass
  // Next die Nonce an seine Skripte hängt (lib/sicherheit.ts).
  const nonce = kopf.get(NONCE_KOPF) ?? undefined;
  // Mit Menue nur fuer Personen mit Zugang - nicht fuer das Thekengeraet und
  // nicht auf den Anmeldeseiten.
  const mitPerson = Boolean(ich?.zugang && ich.person && !ich.theke);
  const mitRahmen = mitPerson && !OHNE_RAHMEN.includes(pfad);
  const inVerwaltung = pfad === "/admin" || pfad.startsWith("/admin/");

  // Fuer wen gehandelt wird (lib/person.ts). Buchen und Getraenke richten sich
  // nach der handelnden Person: ein Elternteil ohne Mitgliedschaft bucht fuer
  // sein Kind, das Mitglied ist.
  const handelnd = ich && mitPerson ? await handelndePerson(ich) : null;
  // Plätze und Verein kennen keinen Umschalter mehr (Entscheidung 13.12.2026):
  // dort wählt die Seite „Buchen für“ bzw. „Für“, deshalb kein Hinweis „Du
  // handelst für …“.
  const ohneUmschalter = ["/plan", "/verein"].some((p) => pfad === p || pfad.startsWith(`${p}/`));
  const fuerAndere = ich && mitPerson && !inVerwaltung && !ohneUmschalter ? await handeltFuerAndere(ich) : null;
  const mitglied = handelnd?.mitglied ?? ich?.mitglied ?? false;
  // „Plätze“ steht im Menü, sobald jemand im Kreis buchen kann.
  const kannBuchen = ich && mitPerson ? buchbarePersonen(ich).length > 0 : false;
  const umschalterPersonen = ich && mitPerson
    ? abrechnungsPersonen(ich).map((p) => ({ id: p.id, text: umschalterText(ich, p), nurAbrechnung: p.art === "zahler" }))
    : [];
  const umschalterGewaehlt = ich && umschalterPersonen.length > 1 ? (await abrechnungsPerson(ich))?.id ?? "" : "";

  // Nur der Zaehler, nicht die Liste: die Glocke steht auf jeder Seite. Den
  // Inhalt holt die Glocke selbst, wenn jemand aufmacht. meine_ungelesenen
  // zaehlt fuer das angemeldete Konto (handelnde_person), deshalb ohne Kopf.
  let ungelesen = 0;
  if (mitRahmen) {
    const supabase = await createServerSupabase();
    const { data } = await supabase.rpc("meine_ungelesenen");
    ungelesen = typeof data === "number" ? data : 0;
  }

  const eintraege: NavEintrag[] = [
    { href: "/", label: "Start", kurz: "Start", symbol: "homeNeu" },
    // Buchen nur fuer Mitglieder; wer keins ist, sieht Konto, Nachrichten,
    // Veranstaltungen (Verein) und den Weg zum Antrag.
    ...(kannBuchen ? [{ href: "/plan", label: "Plätze", kurz: "Plätze", symbol: "platzNeu" } as NavEintrag] : []),
    { href: "/verein", label: "Verein", kurz: "Verein", symbol: "vereinNeu", bereich: true },
    { href: "/konto", label: "Konto", kurz: "Konto", symbol: "kontoNeu" },
    ...(!mitglied ? [{ href: "/antrag", label: "Mitglied werden", kurz: "Antrag", symbol: "plus" } as NavEintrag] : []),
  ];

  // Die Bereiche der Verwaltung: in der Seitenleiste einzeln, am Telefon ein
  // fuenfter Tab "Verwaltung", der auf die Uebersicht fuehrt
  // (docs/begriffe.md). Bei den Mitgliedern steht die Zahl der offenen
  // Antraege. Der Platzwart (nur Platzrechte) sieht allein die Plaetze, sein
  // Verwaltungs-Tab fuehrt direkt dorthin. Ohne Kopf: die Verwaltung handelt
  // nie fuer eine andere Person.
  const admin = Boolean(ich?.volle_rechte);
  const platzwart = !admin && hatPlatzRechte(ich?.rollen ?? []);
  let offeneAntraege = 0;
  if (admin && mitRahmen) {
    const supabase = await createServerSupabase();
    const { data } = await supabase.rpc("antraege_uebersicht", { p_filter: "offen" });
    offeneAntraege = (data ?? []).filter((a) => a.offene > 0 && !a.spam).length;
  }
  const plaetzeUnter = [
    { href: "/admin/plaetze", label: "Belegung" },
    { href: "/admin/plaetze?ansicht=serien", label: "Serien" },
    { href: "/admin/plaetze?ansicht=sperrungen", label: "Sperrungen" },
  ];
  // Board „TCM Web – neues Design“, Verwaltung: fünf Bereiche, im aktiven
  // die Unterpunkte; Einstellungen stehen unten für sich.
  const verwaltung: NavEintrag[] = admin
    ? [
        { href: "/admin", label: "Eingang", kurz: "Eingang", symbol: "eingang" },
        {
          href: "/admin/mitglieder", label: "Mitglieder", kurz: "Mitglieder", symbol: "vereinNeu",
          auch: ["/admin/arbeitsdienst"],
          unter: [
            { href: "/admin/mitglieder", label: "Alle Mitglieder" },
            { href: "/admin/mitglieder/antraege", label: "Anträge", zahl: offeneAntraege || undefined },
            { href: "/admin/arbeitsdienst", label: "Arbeitsdienst" },
          ],
        },
        { href: "/admin/plaetze", label: "Plätze", kurz: "Plätze", symbol: "platzNeu", unter: plaetzeUnter },
        { href: "/admin/veranstaltungen", label: "Veranstaltungen", kurz: "Termine", symbol: "kalender" },
        {
          href: "/admin/finanzen", label: "Finanzen", kurz: "Finanzen", symbol: "euro",
          auch: ["/admin/getraenke", "/admin/kasse"],
          unter: [
            { href: "/admin/finanzen?abschnitt=forderungen", label: "Forderungen" },
            { href: "/admin/finanzen?abschnitt=einzuege", label: "Einzüge" },
            { href: "/admin/getraenke", label: "Getränkemonate" },
            { href: "/admin/finanzen?abschnitt=beitraege", label: "Beitragslauf" },
          ],
        },
        { href: "/admin/einstellungen", label: "Einstellungen", kurz: "Einstellungen", symbol: "einstellung" },
      ]
    : platzwart
      ? [{ href: "/admin/plaetze", label: "Plätze", kurz: "Plätze", symbol: "platzNeu", unter: plaetzeUnter }]
      : [];
  const verwaltungHref = admin ? "/admin" : platzwart ? "/admin/plaetze" : null;
  const telefon: NavEintrag[] = verwaltungHref
    ? [...eintraege, { href: verwaltungHref, label: "Verwaltung", kurz: "Verwaltung", symbol: "admin", bereich: true }]
    : eintraege;

  const vorname = ich?.person?.vorname ?? "";
  const nachname = ich?.person?.nachname ?? "";
  const initialen = (vorname.charAt(0) + nachname.charAt(0)).toUpperCase();
  const rolle = ROLLEN.find((r) => ich?.rollen.includes(r.rolle))?.label ?? (ich?.mitglied ? "Mitglied" : "Person");

  return (
    <html lang="de" suppressHydrationWarning>
      <head>
        {/* Muss vor dem ersten Zeichnen laufen, sonst blitzt das helle Theme auf.
            Der Browser blendet die Nonce nach dem Laden aus; daher ohne
            Hydrationswarnung. */}
        <script nonce={nonce} suppressHydrationWarning dangerouslySetInnerHTML={{ __html: THEME_SKRIPT }} />
      </head>
      <body>
        {/* Erstes fokussierbares Element: an Seitenleiste und Menü vorbei
            direkt zum Inhalt. Sichtbar erst bei Fokus (U57). */}
        <a href="#inhalt" className="sprunglink">Zum Inhalt springen</a>
        <MenueSchliessen />
        {/* Ladebalken, Einblenden, gleitende Reiter; ein Toast-Ort für alle */}
        <Suspense>
          <Bewegung />
        </Suspense>
        <ToastOrt />
        {/* Ein Konto pro Browser (lib/konto-kanal.ts) - auch am Kiosk. Nicht
            auf den Anmeldeseiten: dort findet der Wechsel gerade statt. */}
        {angemeldet && !ANMELDESEITEN.includes(pfad) && <KontoWaechter kontoId={angemeldet.user.id} />}
        {mitRahmen ? (
          <div className="huelle">
            <aside className="seitenleiste">
              {/* Board „TCM Web – neues Design“: Marke, Menü; in der Verwaltung
                  dazu Suche, Einstellungen und wer angemeldet ist. Abmelden
                  steht im Konto. */}
              <Suspense>
                <Seitenmenue
                  eintraege={eintraege}
                  verwaltung={verwaltung}
                  verwaltungHref={verwaltungHref}
                  nutzer={{ initialen, name: `${vorname} ${nachname}`.trim(), rolle }}
                  umschalter={umschalterPersonen.length > 1
                    ? <PersonUmschalter personen={umschalterPersonen} gewaehlt={umschalterGewaehlt} />
                    : undefined}
                />
              </Suspense>
            </aside>

            <div className="inhalt">
              {/* Für eine andere Person gehandelt (lib/person.ts): auf jeder
                  Mitgliederseite ein schmaler Hinweis mit dem Weg zurück. */}
              {fuerAndere && ich?.person && (
                <HandelnHinweis vorname={fuerAndere.vorname} eigeneId={ich.person.id} />
              )}
              {/* Rechts im Kopf steht nur die Glocke, ohne Kreis (iOS-Stil,
                  TCM-35). Das Konto erreicht man über seinen Tab. Ein
                  Exemplar fuer alle Breiten. */}
              <div className="seitenkopf">
                <Benachrichtigungen ungelesen={ungelesen} label="Benachrichtigungen" />
                <Inaktivitaet />
              </div>
              <main id="inhalt" tabIndex={-1}>{children}</main>
            </div>
            <Fussmenue eintraege={telefon} />
          </div>
        ) : (
          // Auch ohne Menü genau ein main - Anmeldung, Kiosk, Rechtstexte.
          <main id="inhalt" tabIndex={-1}>{children}</main>
        )}
      </body>
    </html>
  );
}
