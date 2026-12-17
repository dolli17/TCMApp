import Link from "next/link";
import {
  MANDATSSTAND,
  MANDAT_FEHLT,
  beschriftung,
  laufendeEinzuegeText,
  mandatAktion,
  mandatVorschauLesen,
  meinBeitragLesen,
  meinMandatLesen,
  translateDbError,
  zahlerWechselText,
} from "@tcm/core";
import { kontoBasis } from "@/lib/person";
import { createServerSupabase } from "@/lib/supabase/server";
import { datumDe } from "@/lib/konto";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { MandatBlatt } from "@/components/MandatBlatt";

export const dynamic = "force-dynamic";

/**
 * Bankverbindung & Mandat (mein_mandat). Das Mandat gehört dem, der zahlt:
 * Alles hier liest und schreibt das angemeldete Konto, ohne Kopf, auch im
 * Konto eines Kindes. Die IBAN steht ausschließlich mit ihren letzten Stellen
 * da. Hinzufügen und wechseln geht im Blatt (TCM-123), im eigenen Konto;
 * ?mandat=neu öffnet es gleich. Was geht, sagt mandatAktion im Kern.
 */
export default async function BankSeite({ searchParams }: { searchParams: Promise<{ mandat?: string }> }) {
  const supabase = await createServerSupabase();
  const [mandatRes, vorschauRes, beitragRes, basis, suche] = await Promise.all([
    supabase.rpc("mein_mandat"),
    supabase.rpc("mandat_vorschau"),
    supabase.rpc("mein_beitrag"),
    kontoBasis(),
    searchParams,
  ]);
  const { error } = mandatRes;
  const stand = error ? null : meinMandatLesen(mandatRes.data);
  const mandat = stand?.mandat ?? null;
  const marke = mandat ? beschriftung(MANDATSSTAND, mandat.stand) : null;
  const fuer = (stand?.zahlt_fuer ?? []).map((p) => p.vorname).join(", ");

  const vorschau = vorschauRes.error ? null : mandatVorschauLesen(vorschauRes.data);
  const aktion = mandatAktion({ stand: mandat?.stand ?? null, vorschau });
  const zahlerText = beitragRes.error ? null : zahlerWechselText(meinBeitragLesen(beitragRes.data).zahler);
  const laeuftVorher = stand && laufendeEinzuegeText(stand, true);
  const laeuftNoch = stand && laufendeEinzuegeText(stand, false);

  return (
    <KontoUnterseite pfad="/konto/bank" zuProfil titel="Bankverbindung & Mandat">
      {error ? (
        <Fehlerzustand kompakt titel="Dein Mandat ließ sich nicht laden." text={translateDbError(error)} />
      ) : !mandat ? (
        <div className="karte bank-ohne-mandat">
          <p>{MANDAT_FEHLT}</p>
        </div>
      ) : (
        <dl className="gruppe angaben mandat">
          {/* Entwurf "Bank und Mandat": Kopfzeile mit dem Stand des Mandats */}
          <div className="kopf"><dt>SEPA-Lastschrift</dt><dd><span className={`marke-klein ${marke?.ton === "gruen" ? "blau" : "grau"}`}>Mandat {marke?.bezeichnung.toLowerCase()}</span></dd></div>
          <div><dt>Kontoinhaber</dt><dd>{mandat.inhaber ?? "–"}</dd></div>
          <div><dt>IBAN</dt><dd className="tnum">{mandat.iban_ende ? `•••• ${mandat.iban_ende}` : "–"}</dd></div>
          <div><dt>Bank</dt><dd>{mandat.bank ?? "–"}</dd></div>
          <div><dt>Mandatsreferenz</dt><dd className="tnum">{mandat.referenz}</dd></div>
          <div><dt>Erteilt am</dt><dd className="tnum">{datumDe(mandat.erteilt_am)}</dd></div>
          {mandat.beendet_am && <div><dt>Beendet am</dt><dd className="tnum">{datumDe(mandat.beendet_am)}</dd></div>}
          {fuer && <div><dt>Zahlt auch für</dt><dd>{fuer}</dd></div>}
        </dl>
      )}
      {!error && (
        <div className="bank-aktion">
          {laeuftNoch && <p className="hinweis">{laeuftNoch}</p>}
          {basis !== "/konto" ? (
            <p className="beschreibung">
              Hier steht dein eigenes Mandat. Du änderst es in <Link href="/konto/bank">deinem Konto</Link>.
            </p>
          ) : aktion.knopf && vorschau ? (
            <MandatBlatt
              titel={aktion.knopf}
              vorschau={vorschau}
              hinweise={[
                mandat?.stand === "aktiv" ? "Mit dem neuen Mandat wird dein bisheriges automatisch widerrufen." : null,
                laeuftVorher,
                zahlerText,
              ].filter((h): h is string => Boolean(h))}
              offen={suche.mandat === "neu"}
            />
          ) : (
            // Eine Vereinsadresse kennt die App nicht; sie steht im Impressum, das der Vorstand pflegt (U56).
            <p className="beschreibung">
              {aktion.text} <Link href="/impressum#kontakt">So erreichst du den Vorstand</Link>
            </p>
          )}
        </div>
      )}
    </KontoUnterseite>
  );
}
