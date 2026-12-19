/**
 * Die Vorlage der Benachrichtigungs-Mail.
 *
 * Liegt in @tcm/core und nicht neben der Edge Function, aus einem einzigen
 * Grund: hier ist sie testbar. Die Function läuft in Deno und lässt sich in
 * dieser Werkbank nicht aufrufen; die Vorlage dagegen ist reines TypeScript,
 * und sie ist der Teil mit dem meisten Text — Pluralformen, Maskierung,
 * Kürzung. Genau dort entstehen die Fehler, die man sonst erst im Postfach
 * sieht. Neben der Function liegt ein Symlink hierher — eine Kopie wären zwei
 * Wahrheiten, und getestet würde die falsche. Deshalb keine Importe.
 *
 * Wer welche Mail bekommt, hat die Datenbank schon entschieden
 * (mails_abholen, private.mail_zustellbar). Die Vorlage filtert nicht, sie
 * beschriftet: Einleitung, Knopf und Ziel nach der Gruppe der Einträge.
 *
 * Bewusst nicht in supabase/templates/: dort liegen die Go-Vorlagen, die
 * Supabase Auth selbst rendert. Eine Datei dort hätte die Erwartung geweckt,
 * sie würde automatisch benutzt.
 *
 * Stil und Farben stammen aus templates/einladung.html — Inline-Stile, weil
 * Mailprogramme mit einem <style>-Block bis heute unzuverlässig umgehen.
 */

/** Ein Eintrag aus mails_abholen.eintraege. Felder heißen wie in der Datenbank. */
export interface Posten {
  art: string;
  /** buchung, veranstaltung, geld, mitgliedschaft oder verwaltung; Unbekanntes bleibt stehen */
  gruppe: string;
  titel: string;
  text: string;
  angelegt_am: string;
  /** Immer als Mail, auch ohne Einwilligung (benachrichtigungsarten.pflichtmail) */
  pflichtmail: boolean;
  /** Gesetzt, wenn die Nachricht eine andere Person betrifft (etwa an die Verwaltung) */
  betrifft_name: string | null;
  /** Der Vorname dazu; davor im Titel, wenn gesetzt */
  betrifft_vorname: string | null;
  veranstaltung_id: string | null;
  belegung_id: string | null;
}

function textOderLeer(wert: unknown): string {
  return typeof wert === "string" ? wert : "";
}

function textOderNull(wert: unknown): string | null {
  return typeof wert === "string" ? wert : null;
}

/** Liest mails_abholen.eintraege. Wirft nie; Fehlendes wird "", null oder false. */
export function postenLesen(json: unknown): Posten[] {
  if (!Array.isArray(json)) return [];
  return json.map((e) => {
    const o = (typeof e === "object" && e !== null && !Array.isArray(e) ? e : {}) as Record<string, unknown>;
    return {
      art: textOderLeer(o.art),
      gruppe: textOderLeer(o.gruppe),
      titel: textOderLeer(o.titel),
      text: textOderLeer(o.text),
      angelegt_am: textOderLeer(o.angelegt_am),
      pflichtmail: o.pflichtmail === true,
      betrifft_name: textOderNull(o.betrifft_name),
      betrifft_vorname: textOderNull(o.betrifft_vorname),
      veranstaltung_id: textOderNull(o.veranstaltung_id),
      belegung_id: textOderNull(o.belegung_id),
    };
  });
}

export type MailGruppe = "buchung" | "veranstaltung" | "geld" | "mitgliedschaft" | "verwaltung";

interface MailText {
  ueberschrift: string;
  einleitung: string;
  knopf: string;
  /** Linktext im Textteil */
  kurz: string;
  pfad: string;
}

/**
 * Sind alle Einträge aus einer Gruppe, gelten ihr Satz und ihr Knopf; sonst
 * der allgemeine. Veranstaltungen führen auf die eine Veranstaltung, wenn alle
 * Einträge dieselbe nennen (mailZiel).
 */
export const MAIL_GRUPPEN: Record<MailGruppe, MailText> = {
  buchung: {
    ueberschrift: "Neues zu deinen Platzbuchungen",
    einleitung: "an deinen Platzbuchungen hat sich etwas geändert:",
    knopf: "Meine Buchungen ansehen",
    kurz: "Meine Buchungen",
    pfad: "/plan/meine",
  },
  veranstaltung: {
    ueberschrift: "Neues zu Veranstaltungen",
    einleitung: "es gibt Neues zu Veranstaltungen im Verein:",
    knopf: "Veranstaltungen ansehen",
    kurz: "Veranstaltungen",
    pfad: "/verein/veranstaltungen",
  },
  geld: {
    ueberschrift: "Zu deinem Beitragskonto",
    einleitung: "das betrifft dein Konto beim Verein:",
    knopf: "Konto ansehen",
    kurz: "Konto",
    pfad: "/konto",
  },
  mitgliedschaft: {
    ueberschrift: "Neues zu deiner Mitgliedschaft",
    einleitung: "es gibt Neues zu deiner Mitgliedschaft:",
    knopf: "Konto ansehen",
    kurz: "Konto",
    pfad: "/konto",
  },
  verwaltung: {
    ueberschrift: "Aus der Verwaltung",
    einleitung: "in der Verwaltung gibt es etwas zu tun:",
    knopf: "Zur Verwaltung",
    kurz: "Zur Verwaltung",
    pfad: "/admin",
  },
};

const GEMISCHT: MailText = {
  ueberschrift: "Neues aus dem Verein",
  einleitung: "es gibt Neues aus dem Verein:",
  knopf: "In der App ansehen",
  kurz: "Zur App",
  pfad: "",
};

/** Die eine Gruppe aller Einträge, sonst null (gemischt, leer oder unbekannt). */
function eineGruppe(posten: Posten[]): MailGruppe | null {
  const gruppen = new Set(posten.map((p) => p.gruppe));
  const [g] = [...gruppen];
  return gruppen.size === 1 && g !== undefined && Object.hasOwn(MAIL_GRUPPEN, g) ? (g as MailGruppe) : null;
}

function mailText(posten: Posten[]): MailText {
  const g = eineGruppe(posten);
  if (!g) return GEMISCHT;
  const t = MAIL_GRUPPEN[g];
  // Wie bisher: bei einer einzelnen Buchung in der Einzahl.
  if (g === "buchung" && posten.length === 1) {
    return { ...t, einleitung: "an deiner Platzbuchung hat sich etwas geändert:" };
  }
  return t;
}

/** Wohin der Knopf führt, mit Beschriftung im HTML (knopf) und im Text (kurz). */
export function mailZiel(posten: Posten[], siteUrl: string): { href: string; knopf: string; kurz: string } {
  const g = eineGruppe(posten);
  if (g === "veranstaltung") {
    const ids = new Set(posten.map((p) => p.veranstaltung_id ?? ""));
    const [id] = [...ids];
    if (ids.size === 1 && id) {
      return { href: `${siteUrl}/verein/veranstaltungen/${id}`, knopf: "Veranstaltung ansehen", kurz: "Zur Veranstaltung" };
    }
  }
  const t = mailText(posten);
  return { href: `${siteUrl}${t.pfad}`, knopf: t.knopf, kurz: t.kurz };
}

/**
 * Der Titel mit dem Namen der betroffenen Person davor, wie
 * benachrichtigungTitel: der Vorname, sonst der volle Name.
 */
export function postenTitel(p: { titel: string; betrifft_name?: string | null; betrifft_vorname?: string | null }): string {
  const name = p.betrifft_vorname?.trim() || p.betrifft_name?.trim();
  return name ? `${name}: ${p.titel}` : p.titel;
}

/** Welche Fußzeile: nur Pflichtmails, gemischt oder gewöhnlich. */
export type Fussart = "pflicht" | "gemischt" | "gewoehnlich";

export function fussart(posten: Pick<Posten, "pflichtmail">[]): Fussart {
  const pflicht = posten.filter((p) => p.pflichtmail).length;
  if (pflicht === 0) return "gewoehnlich";
  return pflicht === posten.length ? "pflicht" : "gemischt";
}

const FUSS_PFLICHT = "Diese E-Mail bekommst du immer: Eine Lastschrift müssen wir dir vorher ankündigen.";
const FUSS_GEMISCHT_ZUSATZ = "Die Ankündigung einer Lastschrift kommt immer per E-Mail.";
const FUSS_WEG = "Konto → Einwilligungen → E-Mail-Benachrichtigungen";

function fussHtml(art: Fussart): string {
  if (art === "pflicht") return FUSS_PFLICHT;
  const satz = `Welche E-Mails du bekommst, stellst du unter <em>${FUSS_WEG}</em> ein. In der App stehen immer alle.`;
  return art === "gemischt" ? `${satz} ${FUSS_GEMISCHT_ZUSATZ}` : satz;
}

function fussText(art: Fussart): string {
  if (art === "pflicht") return FUSS_PFLICHT;
  const satz = `Welche E-Mails du bekommst, stellst du unter ${FUSS_WEG} ein. In der App stehen immer alle.`;
  return art === "gemischt" ? `${satz} ${FUSS_GEMISCHT_ZUSATZ}` : satz;
}

const ZEIT = new Intl.DateTimeFormat("de-DE", {
  day: "2-digit",
  month: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  timeZone: "Europe/Berlin",
});

function zeit(iso: string): string {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : `${ZEIT.format(d)} Uhr`;
}

/** Höchstens so viele Einzelposten in einer Mail; der Rest wird gezählt. */
const HOECHSTENS = 20;

function escape(text: string): string {
  return text
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;");
}

/**
 * Der Betreff.
 *
 * Bei einem einzelnen Posten dessen eigener Titel — „Deine Platzbuchung wurde
 * aufgehoben" sagt im Posteingang mehr als „1 Hinweis vom TC Muckensturm".
 */
export function betreff(posten: Posten[]): string {
  if (posten.length === 1) return postenTitel(posten[0]!);
  return `${posten.length} Hinweise vom TC Muckensturm`;
}

export function html(vorname: string | null, posten: Posten[], siteUrl: string): string {
  const gezeigt = posten.slice(0, HOECHSTENS);
  const rest = posten.length - gezeigt.length;
  const t = mailText(posten);
  const ziel = mailZiel(posten, siteUrl);

  const zeilen = gezeigt
    .map(
      (p) => `
      <li style="margin-bottom: 14px;">
        <strong>${escape(postenTitel(p))}</strong><br>
        <span>${escape(p.text)}</span><br>
        <span style="color: #5b6b7a; font-size: 13px;">
          ${zeit(p.angelegt_am)}
        </span>
      </li>`,
    )
    .join("");

  return `<div style="font-family: Helvetica, Arial, sans-serif; font-size: 16px; line-height: 1.5; color: #16222e; max-width: 520px;">
  <h2 style="font-size: 20px; margin: 0 0 16px;">${t.ueberschrift}</h2>

  <p>Hallo${vorname ? ` ${escape(vorname)}` : ""},</p>

  <p>${t.einleitung}</p>

  <ul style="padding-left: 20px; margin: 20px 0;">${zeilen}
  </ul>
${
  rest > 0
    ? `  <p style="color: #5b6b7a; font-size: 14px;">… und ${rest} weitere. Alle stehen in der App.</p>\n`
    : ""
}
  <p style="margin: 24px 0;">
    <a href="${escape(ziel.href)}"
       style="background: #1f4e79; color: #ffffff; text-decoration: none;
              padding: 12px 20px; border-radius: 14px; display: inline-block;">
      ${ziel.knopf}
    </a>
  </p>

  <p style="color: #5b6b7a; font-size: 14px;">
    ${fussHtml(fussart(posten))}
  </p>

  <p style="margin-top: 32px;">Sportliche Grüße<br>TC Muckensturm</p>
</div>`;
}

/**
 * Dieselbe Nachricht als reiner Text.
 *
 * Nicht Zierde, sondern Zustellbarkeit: eine Mail ohne Textteil landet bei
 * manchen Filtern schneller im Spam-Ordner.
 */
export function text(vorname: string | null, posten: Posten[], siteUrl: string): string {
  const gezeigt = posten.slice(0, HOECHSTENS);
  const rest = posten.length - gezeigt.length;
  const t = mailText(posten);
  const ziel = mailZiel(posten, siteUrl);

  const zeilen = gezeigt
    .map((p) => `- ${postenTitel(p)}\n  ${p.text}\n  ${zeit(p.angelegt_am)}`)
    .join("\n\n");

  return [
    `Hallo${vorname ? ` ${vorname}` : ""},`,
    "",
    t.einleitung,
    "",
    zeilen,
    rest > 0 ? `\n… und ${rest} weitere. Alle stehen in der App.` : "",
    "",
    `${ziel.kurz}: ${ziel.href}`,
    "",
    fussText(fussart(posten)),
    "",
    "Sportliche Grüße",
    "TC Muckensturm",
  ].join("\n");
}
