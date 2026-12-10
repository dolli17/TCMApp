import Link from "next/link";
import { MANDATSSTAND, beschriftung, meinMandatLesen, translateDbError } from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { datumDe } from "@/lib/konto";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { KontoUnterseite } from "@/components/KontoUnterseite";

export const dynamic = "force-dynamic";

/**
 * Bankverbindung & Mandat - nur lesen (mein_mandat). Das Mandat gehört dem,
 * der zahlt: mein_mandat liest immer das angemeldete Konto, ohne Kopf, auch
 * wenn gerade für ein Kind gehandelt wird. Die IBAN steht ausschließlich mit
 * ihren letzten Stellen da; geändert wird sie über den Vorstand.
 */
export default async function BankSeite() {
  const supabase = await createServerSupabase();
  const { data, error } = await supabase.rpc("mein_mandat");
  const stand = error ? null : meinMandatLesen(data);
  const mandat = stand?.mandat ?? null;
  const marke = mandat ? beschriftung(MANDATSSTAND, mandat.stand) : null;
  const fuer = (stand?.zahlt_fuer ?? []).map((p) => p.vorname).join(", ");

  return (
    <KontoUnterseite pfad="/konto/bank" zuProfil titel="Bankverbindung & Mandat">
      {error ? (
        <Fehlerzustand kompakt titel="Dein Mandat ließ sich nicht laden." text={translateDbError(error)} />
      ) : !mandat ? (
        // Kein Mandat ist kein Fehler, aber die Person braucht einen Weg
        // dorthin (U56). Eine Vereinsadresse kennt die App nicht; sie steht im
        // Impressum, das der Vorstand pflegt.
        <div className="karte bank-ohne-mandat">
          <p>Es liegt noch kein SEPA-Mandat vor. Das Mandat legt der Vorstand mit dir an – schreib ihm oder sprich ihn im Verein an.</p>
          <p><Link href="/impressum#kontakt">So erreichst du den Vorstand</Link></p>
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
      {mandat && (
        <p className="beschreibung">
          Die Bankverbindung ändert der Vorstand – <Link href="/impressum#kontakt">schreib ihm</Link>, wenn sich
          etwas geändert hat.
        </p>
      )}
    </KontoUnterseite>
  );
}
