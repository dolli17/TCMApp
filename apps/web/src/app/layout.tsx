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
import type { Metadata, Viewport } from "next";
import { headers } from "next/headers";
import Image from "next/image";
import Link from "next/link";
import logo from "@tcm/ui/logo.png";
import logoWeiss from "@tcm/ui/logo-weiss.png";
import { ROLLEN } from "@tcm/core";
import { createServerSupabase, darfPlaetze, getCurrentMember, isAdmin } from "@/lib/supabase/server";
import { ANMELDESEITEN, OHNE_RAHMEN, PFAD_KOPF } from "@/lib/pfad";
import { NONCE_KOPF } from "@/lib/sicherheit";
import { AbmeldeKnopf } from "@/components/AbmeldeKnopf";
import { Benachrichtigungen } from "@/components/Benachrichtigungen";
import { Inaktivitaet } from "@/components/Inaktivitaet";
import { KontoWaechter } from "@/components/KontoWaechter";
import { Fussmenue, Seitenmenue, Symbol, type NavEintrag } from "@/components/Navigation";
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
  const angemeldet = await getCurrentMember();
  const rollen = angemeldet?.roles ?? [];
  const kopf = await headers();
  const pfad = kopf.get(PFAD_KOPF) ?? "";
  // Ohne die Nonce der Middleware blockiert die CSP das Theme-Skript (S4).
  // headers() macht zugleich jede Seite dynamisch - Voraussetzung dafür, dass
  // Next die Nonce an seine Skripte hängt (lib/sicherheit.ts).
  const nonce = kopf.get(NONCE_KOPF) ?? undefined;
  // Mit Menue nur fuer Mitglieder - und nicht auf den Anmeldeseiten.
  const mitRahmen = Boolean(angemeldet?.member) && !OHNE_RAHMEN.includes(pfad);
  const istMitglied = Boolean(angemeldet?.member);

  // Nur der Zaehler, nicht die Liste: die Glocke steht auf jeder Seite, und
  // eine Zeilenzahl aus dem Teilindex notifications_unread_idx kostet
  // praktisch nichts. Den Inhalt holt die Glocke selbst, wenn jemand aufmacht.
  // Ueber die RPC statt direkt auf der Tabelle: RLS zeigt Admins alle
  // Benachrichtigungen, gezaehlt werden sollen nur die eigenen.
  let ungelesen = 0;
  if (istMitglied) {
    const supabase = await createServerSupabase();
    const { data } = await supabase.rpc("my_unread_notification_count");
    ungelesen = data ?? 0;
  }

  const eintraege: NavEintrag[] = [
    { href: "/", label: "Start", kurz: "Start", symbol: "home" },
    { href: "/plan", label: "Plätze", kurz: "Plätze", symbol: "platz" },
    { href: "/verein", label: "Verein", kurz: "Verein", symbol: "verein", bereich: true },
    { href: "/konto", label: "Konto", kurz: "Konto", symbol: "konto" },
  ];

  // Die Bereiche der Vorstandsverwaltung (docs/design/clubhaus/verwaltung,
  // Regel 1): in der Seitenleiste einzeln, am Telefon ein fuenfter Tab
  // "Verwaltung", der auf die Uebersicht fuehrt (docs/begriffe.md). Bei den Mitgliedern steht die
  // Zahl der offenen Antraege. Der Platzwart (nur Platzrechte) sieht allein
  // "Plaetze & Serien", sein Verwaltungs-Tab fuehrt direkt dorthin.
  const admin = isAdmin(rollen);
  const platzwart = !admin && darfPlaetze(rollen);
  let offeneAntraege = 0;
  if (admin) {
    const supabase = await createServerSupabase();
    const { count } = await supabase
      .from("membership_applications")
      .select("id", { count: "exact", head: true })
      .eq("status", "new");
    offeneAntraege = count ?? 0;
  }
  const verwaltung: NavEintrag[] = admin
    ? [
        { href: "/admin", label: "Übersicht", kurz: "Übersicht", symbol: "uebersicht" },
        {
          href: "/admin/mitglieder", label: "Mitglieder", kurz: "Mitglieder", symbol: "mitglieder",
          zahl: offeneAntraege || undefined,
        },
        { href: "/admin/plaetze", label: "Plätze & Serien", kurz: "Plätze", symbol: "serie" },
        { href: "/admin/veranstaltungen", label: "Veranstaltungen", kurz: "Termine", symbol: "veranstaltung" },
        { href: "/admin/arbeitsdienst", label: "Arbeitsdienst", kurz: "Dienst", symbol: "dienst" },
        { href: "/admin/finanzen", label: "Finanzen", kurz: "Finanzen", symbol: "kasse" },
        { href: "/admin/getraenke", label: "Getränke", kurz: "Getränke", symbol: "getraenk" },
      ]
    : platzwart
      ? [{ href: "/admin/plaetze", label: "Plätze & Serien", kurz: "Plätze", symbol: "serie" }]
      : [];
  // Abgesetzt unter den Bereichen (TCM-72): was man einmal einrichtet.
  const einstellungen: NavEintrag[] = admin
    ? [{ href: "/admin/einstellungen", label: "Einstellungen", kurz: "Einstellungen", symbol: "einstellung" }]
    : [];
  const telefon: NavEintrag[] = admin
    ? [...eintraege, { href: "/admin", label: "Verwaltung", kurz: "Verwaltung", symbol: "admin", bereich: true }]
    : platzwart
      ? [...eintraege, { href: "/admin/plaetze", label: "Verwaltung", kurz: "Verwaltung", symbol: "admin", bereich: true }]
      : eintraege;

  const vorname = angemeldet?.member?.first_name ?? "";
  const nachname = angemeldet?.member?.last_name ?? "";
  const initialen = (vorname.charAt(0) + nachname.charAt(0)).toUpperCase();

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
        {/* Ein Konto pro Browser (lib/konto-kanal.ts) - auch am Kiosk. Nicht
            auf den Anmeldeseiten: dort findet der Wechsel gerade statt. */}
        {angemeldet && !ANMELDESEITEN.includes(pfad) && <KontoWaechter kontoId={angemeldet.user.id} />}
        {mitRahmen ? (
          <div className="huelle">
            <aside className="seitenleiste">
              {/* Zwei Logos, die CSS zeigt das passende: auf dunklem Grund die
                  weisse Variante mit gelbem Ball. */}
              <Link href="/" className="marke">
                <Image src={logo} alt="TC Muckensturm" height={34} priority className="logo-hell" />
                <Image src={logoWeiss} alt="TC Muckensturm" height={34} priority className="logo-dunkel" />
              </Link>

              <Link href="/plan?buchen=jetzt" className="knopf block buchen-gross">
                <Symbol name="plus" />
                Platz buchen
              </Link>

              <Seitenmenue eintraege={eintraege} verwaltung={verwaltung} einstellungen={einstellungen} />

              <div className="nutzerkarte">
                <span className="avatar" aria-hidden="true">{initialen}</span>
                <span className="wer">
                  <span className="name">
                    {vorname} {nachname}
                  </span>
                  <span className="rolle">{ROLLEN.find((r) => rollen.includes(r.rolle))?.label ?? "Mitglied"}</span>
                </span>
                <AbmeldeKnopf />
              </div>
            </aside>

            <div className="inhalt">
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
