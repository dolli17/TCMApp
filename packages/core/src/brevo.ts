/**
 * Mails über die Transaktions-API von Brevo verschicken.
 *
 * Alle drei Edge Functions, die mailen (notification-mails, mitgliedsantrag,
 * member-login), schicken über diesen einen Weg. Wie dienstschluessel.ts hier
 * statt neben den Functions, damit es testbar ist; neben jeder der drei liegt
 * ein Symlink hierher. Keine Importe: die Functions laufen in Deno.
 *
 * Brevo statt Resend, weil das kostenlose Kontingent von Resend (100 Mails am
 * Tag) für den Verein nicht reicht. Supabase Auth verschickt Einladung und
 * Passwortlink weiter selbst, über SMTP bei Brevo; das steht nicht im Code,
 * sondern in den Auth-Einstellungen des Projekts.
 *
 * Ein Aufruf geht an POST /v3/smtp/email. Mehrere Mails mit je eigenem
 * Empfänger, Betreff und Text passen als `messageVersions` in einen Aufruf.
 * Den Idempotenzschlüssel (eine UUID, 30 Minuten gültig) prüft Brevo je
 * Aufruf, also je Stapel.
 */

export const BREVO_URL = "https://api.brevo.com/v3/smtp/email";

/** Eine fertige Mail an genau einen Empfänger. */
export interface Mail {
  to: string;
  subject: string;
  html: string;
  text: string;
}

export interface Adresse {
  email: string;
  name?: string;
}

/** Was Brevo als Körper erwartet, so weit wir es nutzen. */
export interface BrevoKoerper {
  sender: Adresse;
  subject: string;
  htmlContent: string;
  textContent: string;
  to?: Adresse[];
  messageVersions?: { to: Adresse[]; subject: string; htmlContent: string; textContent: string }[];
  headers?: { idempotencyKey: string };
}

/** Das Nötigste von fetch, damit der Test ohne Netz auskommt. */
export type Holen = (
  adresse: string,
  init: { method: string; headers: Record<string, string>; body: string },
) => Promise<{ ok: boolean; status: number; text(): Promise<string> }>;

/** "Name <adresse>" oder nur "adresse" in Brevos Form. */
export function absender(von: string): Adresse {
  const t = /^\s*(.*?)\s*<([^>]+)>\s*$/.exec(von);
  if (!t) return { email: von.trim() };
  const name = t[1]!.replace(/^"(.*)"$/, "$1").trim();
  return name ? { email: t[2]!.trim(), name } : { email: t[2]!.trim() };
}

/**
 * Der Körper für eine oder mehrere Mails.
 *
 * Eine Mail geht als einfacher Aufruf mit `to`. Mehrere gehen als
 * `messageVersions`, jede mit allem, was sie ausmacht. Betreff und Inhalt
 * stehen trotzdem auch oben: Brevo verlangt sie dort, und die erste Mail ist
 * so gut wie jede andere als Vorgabe – jede Version überschreibt sie ohnehin.
 */
export function brevoKoerper(mails: readonly Mail[], von: string, idempotenz?: string): BrevoKoerper {
  const [erste] = mails;
  if (!erste) throw new Error("Keine Mail zum Verschicken.");

  const koerper: BrevoKoerper = {
    sender: absender(von),
    subject: erste.subject,
    htmlContent: erste.html,
    textContent: erste.text,
  };
  if (mails.length === 1) {
    koerper.to = [{ email: erste.to }];
  } else {
    koerper.messageVersions = mails.map((m) => ({
      to: [{ email: m.to }],
      subject: m.subject,
      htmlContent: m.html,
      textContent: m.text,
    }));
  }
  if (idempotenz) koerper.headers = { idempotencyKey: idempotenz };
  return koerper;
}

/**
 * Verschickt die Mails in einem Aufruf. Wirft, wenn Brevo nicht annimmt;
 * die Meldung nennt Status und Antwort, damit sie im Log etwas sagt.
 */
export async function beiBrevoSenden(
  holen: Holen,
  schluessel: string,
  mails: readonly Mail[],
  von: string,
  idempotenz?: string,
): Promise<void> {
  const res = await holen(BREVO_URL, {
    method: "POST",
    headers: {
      "api-key": schluessel,
      "Content-Type": "application/json",
      Accept: "application/json",
    },
    body: JSON.stringify(brevoKoerper(mails, von, idempotenz)),
  });
  if (!res.ok) throw new Error(`Brevo antwortete mit ${res.status}: ${await res.text()}`);
}
