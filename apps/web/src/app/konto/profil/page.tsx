import {
  mannschaftEintragSichtbar,
  mannschaftKurzfassung,
  meineMannschaftLesen,
  tennisKurzfassung,
  type OnboardingZustand,
} from "@tcm/core";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { Gruppe, GruppenZeile, IconKachel } from "@/components/Gruppe";
import { KontoSymbol, type KontoSymbolName } from "@/components/KontoSymbole";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { ThemeUmschalter } from "@/components/ThemeUmschalter";

export const dynamic = "force-dynamic";

/**
 * Persönlich und Einstellungen. Die Seite trägt den Namen des Mitglieds
 * (docs/begriffe.md, „Konto“) (docs/design/ios-stil.md, Abschnitt 4;
 * TCM-42). Hinter der Profilzeile des Kontos, wie die Apple-ID-Seite in den
 * Einstellungen von iOS. Jeder Eintrag hat eine eigene Unterseite.
 */
export default async function ProfilSeite() {
  const supabase = await createServerSupabase();
  const angemeldet = await getCurrentMember();
  const name = [angemeldet?.member?.first_name, angemeldet?.member?.last_name].filter(Boolean).join(" ") || "Konto";
  const [onboardingRes, mannschaftRes, einladungenRes] = await Promise.all([
    // Für die Kurzfassung unter "Tennis"; liefert die Angaben auch nach dem Onboarding.
    supabase.rpc("my_onboarding"),
    // Für den Eintrag "Mannschaft": sichtbar mit Mannschaft oder Einladung.
    supabase.rpc("meine_mannschaft"),
    supabase.rpc("meine_mannschaft_einladungen"),
  ]);

  // Ließ sich der Stand nicht laden, steht die Zeile ohne Kurzfassung da -
  // "Noch keine Angaben" wäre dann falsch (B14).
  const tennisStand = onboardingRes.error
    ? undefined
    : tennisKurzfassung((onboardingRes.data as unknown as OnboardingZustand | null)?.tennis);
  // Ohne Antwort der Datenbank fehlt der Eintrag lieber, als falsch zu stehen.
  const mannschaft = mannschaftRes.error ? null : meineMannschaftLesen(mannschaftRes.data);
  const offeneEinladungen = einladungenRes.error ? 0 : (einladungenRes.data ?? []).length;
  const mannschaftSichtbar = mannschaftEintragSichtbar(mannschaft, offeneEinladungen);

  return (
    <KontoUnterseite zuProfil pfad="/konto/profil" titel={name}>
      <Gruppe kopf="Persönlich" id="h-persoenlich" als="nav" label="Persönlich">
        <Eintrag href="/konto/daten" titel="Meine Daten" symbol="person" />
        <Eintrag href="/konto/notfall" titel="Notfallkontakt" symbol="notfall" />
        <Eintrag href="/konto/tennis" titel="Tennis" symbol="tennis" text={tennisStand} />
        {mannschaftSichtbar && (
          <Eintrag
            href="/konto/mannschaft"
            titel="Mannschaft"
            symbol="mannschaft"
            text={mannschaftKurzfassung(mannschaft, offeneEinladungen)}
          />
        )}
        <Eintrag href="/konto/bank" titel="Bankverbindung & Mandat" symbol="karte" />
      </Gruppe>

      <Gruppe kopf="Einstellungen" id="h-einstellungen" als="div">
        <nav aria-label="Einstellungen">
          <Eintrag href="/konto/einwilligungen" titel="Einwilligungen" symbol="hand" />
        </nav>
        <div className="gruppen-zeile erscheinungsbild-zeile">
          <IconKachel><KontoSymbol name="halbkreis" /></IconKachel>
          <span className="titel">Erscheinungsbild</span>
          <ThemeUmschalter />
        </div>
      </Gruppe>
    </KontoUnterseite>
  );
}

function Eintrag({ href, titel, text, symbol }: { href: string; titel: string; text?: string; symbol: KontoSymbolName }) {
  return (
    <GruppenZeile
      href={href}
      titel={titel}
      wert={text || undefined}
      kachel={<IconKachel><KontoSymbol name={symbol} /></IconKachel>}
    />
  );
}
