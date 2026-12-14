import { meinProfilLesen, tennisKurzfassung } from "@tcm/core";
import { handelndePerson, handelnAbgelehntBehandeln, kontoBasis, supabaseFuerPerson } from "@/lib/person";
import { kontoLink } from "@/lib/konto-link";
import { ichHolen } from "@/lib/supabase/server";
import { Gruppe, GruppenZeile, IconKachel } from "@/components/Gruppe";
import { KontoSymbol, type KontoSymbolName } from "@/components/KontoSymbole";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Stammdatenkarte } from "@/components/Stammdatenkarte";
import { ThemeUmschalter } from "@/components/ThemeUmschalter";
import { ZugangPausieren } from "@/components/ZugangPausieren";
import { kindZugangEinrichten } from "../aktionen";

export const dynamic = "force-dynamic";

/**
 * Persönlich und Einstellungen. Die Seite trägt den Namen der Person
 * (docs/begriffe.md, „Konto“) (docs/design/ios-stil.md, Abschnitt 4;
 * TCM-42). Hinter der Profilzeile des Kontos, wie die Apple-ID-Seite in den
 * Einstellungen von iOS. Jeder Eintrag hat eine eigene Unterseite.
 *
 * Handelt ein Elternteil für ein minderjähriges Kind, steht hier auch der
 * Zugang des Kindes: ohne eigenen Zugang die Adresse, an die die Einladung
 * geht (kind_zugang_vorbereiten, danach kind_einladen).
 */
export default async function ProfilSeite() {
  const angemeldet = await ichHolen();
  const basis = await kontoBasis(angemeldet?.ich);
  const handelnd = angemeldet ? await handelndePerson(angemeldet.ich) : null;
  const name = [handelnd?.vorname, handelnd?.nachname].filter(Boolean).join(" ") || "Konto";
  const fuerKind = Boolean(handelnd && handelnd.id !== angemeldet?.ich.person?.id && handelnd.minderjaehrig);

  const supabase = await supabaseFuerPerson();
  const { data, error } = await supabase.rpc("mein_profil");
  await handelnAbgelehntBehandeln(error);
  // Ließ sich das Profil nicht laden, steht die Zeile ohne Kurzfassung da -
  // "Noch keine Angaben" wäre dann falsch (B14).
  const profil = error ? null : meinProfilLesen(data);

  return (
    <KontoUnterseite zuProfil pfad="/konto/profil" titel={name}>
      <Gruppe kopf="Persönlich" id="h-persoenlich" als="nav" label="Persönlich">
        <Eintrag href={kontoLink(basis, "/konto/daten")} titel="Meine Daten" symbol="person" />
        <Eintrag href={kontoLink(basis, "/konto/notfall")} titel="Notfallkontakt" symbol="notfall" />
        <Eintrag href={kontoLink(basis, "/konto/tennis")} titel="Tennis" symbol="tennis" text={profil ? tennisKurzfassung(profil) : undefined} />
        <Eintrag href={kontoLink(basis, "/konto/bank")} titel="Bankverbindung & Mandat" symbol="karte" />
        <Eintrag href={kontoLink(basis, "/konto/einwilligungen")} titel="Einwilligungen" symbol="hand" />
      </Gruppe>

      {fuerKind && profil && (
        <Gruppe kopf={`Zugang für ${profil.vorname}`} id="h-kind-zugang" als="div">
          {profil.hat_zugang ? (
            <ZugangPausieren vorname={profil.vorname} pausiert={Boolean(profil.zugang_pausiert_am)} />
          ) : (
            <Stammdatenkarte
              titel={`Zugang für ${profil.vorname}`}
              ohneTitel
              text={`Mit einem eigenen Zugang meldet sich ${profil.vorname} selbst an. Die Einladung geht an diese Adresse.`}
              felder={[{ name: "email", label: "E-Mail", art: "email", wert: profil.email }]}
              aktion={kindZugangEinrichten}
              knopfText="Einladung senden"
            />
          )}
        </Gruppe>
      )}

      <Gruppe kopf="Einstellungen" id="h-einstellungen" als="div">
        <div className="erscheinungsbild-zeile">
          <span className="titel" id="erscheinungsbild-titel">Erscheinungsbild</span>
          <span className="beschreibung">Hell, dunkel oder so, wie dein Gerät eingestellt ist.</span>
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
