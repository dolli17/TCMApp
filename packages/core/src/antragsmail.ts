/**
 * Die Mail mit dem Bestätigungslink zum Mitgliedsantrag (S22).
 *
 * Liegt aus demselben Grund wie mailvorlage.ts hier: in @tcm/core steht sie
 * unter Test, und neben der Edge Function mitgliedsantrag liegt ein Symlink
 * hierher. Stil und Farben wie die übrigen Mails (templates/einladung.html).
 *
 * Kurz und fast ohne Antragsdaten: wer die Adresse eines anderen eingetragen
 * hat, soll dem Empfänger nichts in den Mund legen können außer Vornamen. Der
 * Vorname des Antragstellers kommt aus der Rückgabe von antrag_beginnen
 * (`vorname`), die Vornamen der weiteren Personen aus p_daten (weitereVornamen),
 * wie die Datenbank sie angenommen hat (Entscheidung Lucas, Teil 9, 1.3.5).
 *
 * Der Text stimmt auch, wenn der Antragsteller selbst nicht Mitglied wird
 * (ein Elternteil meldet Kinder an): Er spricht von „deinem Antrag“, nicht
 * von „deiner Mitgliedschaft“.
 *
 * Keine Importe: neben der Function liegt ein Symlink hierher.
 */

/** So lange gilt der Link. Muss zur Datenbank passen (24 Stunden). */
export const ANTRAG_LINK_STUNDEN = 24;

export const ANTRAG_BETREFF = "Bitte bestätige deinen Mitgliedsantrag";

/** Der Link zur Bestätigungsseite im Web. */
export function antragsLink(siteUrl: string, token: string): string {
  return `${siteUrl.replace(/\/$/, "")}/antrag/bestaetigen?token=${encodeURIComponent(token)}`;
}

function escape(text: string): string {
  return text
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

/** Ein Vorname aus dem Formular, gekürzt: er ist ungeprüfte Eingabe. */
function kurz(vorname: string | null | undefined): string {
  return (vorname ?? "").trim().slice(0, 50);
}

function anrede(vorname: string | null): string {
  const name = kurz(vorname);
  return name ? `Hallo ${name},` : "Hallo,";
}

/** So viele weitere Vornamen nennt die Mail höchstens. */
const WEITERE_HOECHSTENS = 8;

/**
 * Die Vornamen der Personen in p_daten, die den Antrag nicht stellen, in der
 * Reihenfolge des Formulars. Wirft nie; leere Namen fallen weg.
 */
export function weitereVornamen(daten: unknown): string[] {
  if (typeof daten !== "object" || daten === null) return [];
  const personen = (daten as { personen?: unknown }).personen;
  if (!Array.isArray(personen)) return [];
  return personen
    .filter((p): p is Record<string, unknown> => typeof p === "object" && p !== null && !Array.isArray(p))
    .filter((p) => p.ist_antragsteller !== true)
    .map((p) => kurz(typeof p.vorname === "string" ? p.vorname : ""))
    .filter((v) => v !== "")
    .slice(0, WEITERE_HOECHSTENS);
}

/** „Finn“, „Finn und Mia“, „Finn, Mia und Lea“. */
function aufzaehlung(namen: readonly string[]): string {
  if (namen.length <= 1) return namen[0] ?? "";
  return `${namen.slice(0, -1).join(", ")} und ${namen.at(-1)}`;
}

/** Der erste Satz: „danke für deinen Antrag …“, bei weiteren Personen mit ihren Vornamen. */
function dankSatz(weitere: readonly string[]): string {
  const namen = weitere.map(kurz).filter(Boolean).slice(0, WEITERE_HOECHSTENS);
  const auch = namen.length > 0 ? `, auch für ${aufzaehlung(namen)}` : "";
  return `danke für deinen Antrag beim TC Muckensturm${auch}.`;
}

/**
 * @param vorname  `vorname` aus antrag_beginnen: der Antragsteller
 * @param link     antragsLink(SITE_URL, token) mit `token` aus antrag_beginnen
 * @param weitere  weitereVornamen(p_daten)
 */
export function antragsmailHtml(vorname: string | null, link: string, weitere: readonly string[] = []): string {
  const href = escape(link);
  return `<div style="font-family: Helvetica, Arial, sans-serif; font-size: 16px; line-height: 1.5; color: #16222e; max-width: 520px;">
  <h2 style="font-size: 20px; margin: 0 0 16px;">Fast geschafft</h2>

  <p>${escape(anrede(vorname))}</p>

  <p>
    ${escape(dankSatz(weitere))} Bitte bestätige noch, dass
    diese E-Mail-Adresse dir gehört. Erst dann geht der Antrag an den Vorstand.
  </p>

  <p style="margin: 24px 0;">
    <a href="${href}"
       style="background: #1f4e79; color: #ffffff; text-decoration: none;
              padding: 12px 20px; border-radius: 14px; display: inline-block;">
      Antrag bestätigen
    </a>
  </p>

  <p style="color: #5b6b7a; font-size: 14px;">
    Falls der Knopf nicht funktioniert, kopiere diese Adresse in deinen Browser:<br>
    <span style="word-break: break-all;">${href}</span>
  </p>

  <p style="color: #5b6b7a; font-size: 14px;">
    Der Link gilt ${ANTRAG_LINK_STUNDEN} Stunden. Danach löschen wir die Angaben
    wieder, und du kannst den Antrag einfach neu stellen.
  </p>

  <p style="color: #5b6b7a; font-size: 14px;">
    Du hast keinen Antrag gestellt? Dann ignoriere diese Nachricht einfach.
    Ohne Bestätigung passiert nichts.
  </p>

  <p style="margin-top: 32px;">Sportliche Grüße<br>TC Muckensturm</p>
</div>`;
}

/** Dieselbe Nachricht als reiner Text, für die Zustellbarkeit. */
export function antragsmailText(vorname: string | null, link: string, weitere: readonly string[] = []): string {
  return [
    anrede(vorname),
    "",
    `${dankSatz(weitere)} Bitte bestätige noch, dass`,
    "diese E-Mail-Adresse dir gehört. Erst dann geht der Antrag an den Vorstand.",
    "",
    `Antrag bestätigen: ${link}`,
    "",
    `Der Link gilt ${ANTRAG_LINK_STUNDEN} Stunden. Danach löschen wir die Angaben`,
    "wieder, und du kannst den Antrag einfach neu stellen.",
    "",
    "Du hast keinen Antrag gestellt? Dann ignoriere diese Nachricht einfach.",
    "Ohne Bestätigung passiert nichts.",
    "",
    "Sportliche Grüße",
    "TC Muckensturm",
  ].join("\n");
}
