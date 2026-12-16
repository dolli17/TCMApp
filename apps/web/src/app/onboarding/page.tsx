import { redirect } from "next/navigation";
import {
  meinBeitragLesen,
  meinOnboardingLesen,
  meinProfilLesen,
  minderjaehrigeErlaubtLesen,
  onboardingSchritte,
  translateDbError,
  type OnboardingSchrittKey,
  wartetAufElternteil,
} from "@tcm/core";
import { handelnAbgelehntBehandeln, kontoBasis, onboardingBasis, supabaseFuerAbrechnung, supabaseFuerPerson } from "@/lib/person";
import { ichHolen } from "@/lib/supabase/server";
import { OnboardingAssistent, type OnboardingDaten } from "@/components/OnboardingAssistent";
import { OnboardingWartet } from "@/components/OnboardingWartet";
import { NACH_ABSCHLUSS } from "@/lib/onboarding";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

export const metadata = { title: "Konto einrichten – TC Muckensturm" };

/** Code des Merkmals für die E-Mail-Benachrichtigungen (Migration benachrichtigungen, 4.3). */
const MAIL_MERKMAL = "mailbenachrichtigung";
/** Ohne Wahl gilt in der Datenbank „wichtige“ (private.mail_vorliebe). */
const MAIL_VORGABE = "wichtige";

/**
 * Das Pflicht-Onboarding nach dem ersten Login.
 *
 * Die Middleware leitet hierher, solange ich().onboarding_offen gilt. Welche
 * Schritte es gibt, was Pflicht und was erledigt ist, sagt mein_onboarding()
 * (für die gewählte Person; ein Elternteil richtet so auch das Konto seines
 * Kindes ein). Die Werte der Formulare kommen aus mein_profil,
 * meine_zustimmungen und meine_merkmale, der Beitrag aus mein_beitrag.
 *
 * Der Schritt steht in der Adresse (?schritt=…), damit Zurück im Browser und
 * ein Neuladen dort weitermachen, wo man war. Springen lässt sich nur zu
 * Schritten, deren Pflicht-Vorgänger erledigt sind. Die freiwilligen Schritte
 * nach dem Abschluss (NACH_ABSCHLUSS) kommen erst danach.
 */
export default async function OnboardingSeite({
  searchParams,
}: {
  searchParams: Promise<{ schritt?: string }>;
}) {
  const { schritt: gewuenscht } = await searchParams;
  const angemeldet = await ichHolen();
  // Kein Konto mit Person, etwa ein Thekengerät: hier gibt es nichts einzurichten.
  if (!angemeldet?.ich.person) redirect("/");

  // Das eigene Onboarding, oder das eines Kindes über Konto „Familie“.
  const basis = await onboardingBasis(angemeldet.ich);
  const kind = basis !== "/onboarding";
  const fertigZiel = kind ? await kontoBasis(angemeldet.ich) : "/";
  const supabase = await supabaseFuerPerson();
  const abrechnung = await supabaseFuerAbrechnung();
  const [onboardingRes, profilRes, zustimmungenRes, merkmaleRes, beitragRes] = await Promise.all([
    supabase.rpc("mein_onboarding"),
    supabase.rpc("mein_profil"),
    supabase.rpc("meine_zustimmungen"),
    supabase.rpc("meine_merkmale"),
    abrechnung.rpc("mein_beitrag"),
  ]);
  for (const r of [onboardingRes, profilRes, zustimmungenRes, merkmaleRes, beitragRes]) {
    await handelnAbgelehntBehandeln(r.error);
  }
  const fehler = onboardingRes.error ?? profilRes.error ?? zustimmungenRes.error ?? merkmaleRes.error;
  if (fehler) return <Fehlerzustand text={translateDbError(fehler)} />;

  const onboarding = meinOnboardingLesen(onboardingRes.data);
  const profil = meinProfilLesen(profilRes.data);
  const merkmale = merkmaleRes.data ?? [];

  const abgeschlossen = Boolean(onboarding.abgeschlossen_am);
  const alle = onboardingSchritte(onboarding);
  const passwort = alle.find((s) => s.schluessel === "passwort");

  // Ein Kind, das sein Konto nicht selbst einrichten darf (TCM-111): kein
  // Formular, das die Datenbank abweist, sondern ein Hinweis. Ob es darf,
  // sagt die Einstellung minderjaehrige.erlaubt; die RLS zeigt sie nur
  // Mitgliedern, sonst gilt sie als leer (wie in private.darf_selbst ohne
  // Eintrag). Nur gelesen, wenn es darauf ankommt.
  if (!abgeschlossen && onboarding.minderjaehrig && onboarding.person_id === angemeldet.ich.person.id) {
    const { data: einstellung } = await supabase
      .from("einstellungen")
      .select("wert")
      .eq("schluessel", "minderjaehrige.erlaubt")
      .maybeSingle();
    const erlaubt = minderjaehrigeErlaubtLesen(einstellung?.wert);
    if (wartetAufElternteil(onboarding, angemeldet.ich.person.id, erlaubt)) {
      // Das Passwort setzt das Kind selbst, das verlangt kein Recht.
      if (passwort?.pflicht && !passwort.erledigt) redirect("/passwort-setzen");
      return <OnboardingWartet />;
    }
  }
  // Das Passwort ist mit dem Einladungslink erledigt und kein eigener Schritt hier.
  const schritte = alle.filter((s) => s.schluessel !== "passwort");
  const nachher = (key: string) => (NACH_ABSCHLUSS as readonly string[]).includes(key);

  const erreichbar = (key: string): boolean => {
    if (nachher(key)) return abgeschlossen;
    if (abgeschlossen) return false;
    const i = schritte.findIndex((s) => s.schluessel === key);
    return i >= 0 && schritte.slice(0, i).every((s) => !s.pflicht || s.erledigt);
  };

  let aktuell: string | null =
    gewuenscht && schritte.some((s) => s.schluessel === gewuenscht) && erreichbar(gewuenscht) ? gewuenscht : null;

  if (!aktuell) {
    // Fertig und ohne ausdrücklichen Wunsch: zurück in die App.
    if (abgeschlossen) redirect(fertigZiel);
    // Das Passwort fehlt nur, wenn jemand den Link geöffnet, aber nichts
    // gesetzt hat. Dann zuerst dorthin.
    if (!kind && passwort?.pflicht && !passwort.erledigt) redirect("/passwort-setzen");
    aktuell =
      schritte.find((s) => !nachher(s.schluessel) && s.pflicht && !s.erledigt)?.schluessel ??
      [...schritte].reverse().find((s) => !nachher(s.schluessel))?.schluessel ??
      null;
    if (!aktuell) redirect(fertigZiel);
  }

  // Pro Merkmal eine Zeile ohne Optionen; bei mehreren Werten mehrere Zeilen.
  const einwilligungen = [...new Map(
    merkmale
      .filter((m) => m.einwilligung && m.wertart === "ja_nein")
      .map((m) => [m.code, {
        code: m.code,
        name: m.name,
        beschreibung: m.beschreibung ?? null,
        gesetzt: Boolean(m.gesetzt_am),
        darfIch: m.darf_ich,
      }]),
  ).values()];
  const mailZeile = merkmale.find((m) => m.code === MAIL_MERKMAL);
  const beitrag = beitragRes.error ? null : meinBeitragLesen(beitragRes.data).beitragsart?.name ?? null;

  const daten: OnboardingDaten = {
    onboarding,
    profil,
    fuerAndere: onboarding.person_id !== angemeldet.ich.person.id,
    zustimmungen: (zustimmungenRes.data ?? []).map((z) => ({
      code: z.code,
      titel: z.titel,
      fassung: z.fassung,
      offen: z.offen,
    })),
    einwilligungen,
    mail: mailZeile
      ? { code: MAIL_MERKMAL, optionen: mailZeile.optionen, gewaehlt: onboarding.mailbenachrichtigung ?? MAIL_VORGABE }
      : null,
    beitrag,
  };

  return (
    <OnboardingAssistent
      key={aktuell}
      basis={basis}
      fertig={fertigZiel}
      daten={daten}
      schritte={schritte.map((s) => ({ ...s, erreichbar: erreichbar(s.schluessel) }))}
      aktuell={aktuell as OnboardingSchrittKey}
    />
  );
}
