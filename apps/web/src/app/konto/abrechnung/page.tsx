import {
  formatCents,
  istOffeneForderung,
  ruecklastschriftText,
  sumOpenDrinks,
  translateDbError,
  CHARGE_KIND_LABEL,
  type ChargeKind,
} from "@tcm/core";
import Link from "next/link";
import { createServerSupabase, getCurrentMember } from "@/lib/supabase/server";
import { KontoUnterseite } from "@/components/KontoUnterseite";
import { Fehlerzustand } from "@/components/Fehlerzustand";

export const dynamic = "force-dynamic";

const STATUS_TEXT: Record<string, string> = {
  open: "offen",
  notified: "angekündigt",
  submitted: "im Einzug",
  settled: "bezahlt",
  returned: "zurückgebucht",
  waived: "erlassen",
};

const DATUM = new Intl.DateTimeFormat("de-DE", { day: "2-digit", month: "2-digit", year: "numeric" });
const MONAT = new Intl.DateTimeFormat("de-DE", { month: "long", timeZone: "Europe/Berlin" });

/**
 * Abrechnung im Einzelnen (docs/design/ios-stil.md, Abschnitt 4; TCM-42)
 *
 * Das Konto zeigt nur „Offen · N Posten“; hier stehen die Posten. „Abrechnung“
 * statt „Offene Forderungen“: der laufende Getränkemonat steht hier als
 * Normalfall („läuft noch“) und ist keine Schuld (U56).
 */
export default async function AbrechnungSeite() {
  const supabase = await createServerSupabase();
  const angemeldet = await getCurrentMember();
  const meineId = angemeldet?.member?.id;
  const [forderungenRes, getraenkeRes, mandatRes] = await Promise.all([
    supabase.rpc("my_charges"),
    supabase.rpc("my_drink_purchases"),
    meineId
      ? supabase
          .from("sepa_mandates")
          .select("status, bank_accounts(iban_last4)")
          .eq("member_id", meineId)
          .eq("status", "active")
          .limit(1)
          .maybeSingle()
      : Promise.resolve({ data: null }),
  ]);
  const mandat = mandatRes.data;
  const konto = mandat ? (Array.isArray(mandat.bank_accounts) ? mandat.bank_accounts[0] : mandat.bank_accounts) : null;

  // Eine gescheiterte Abfrage ist nicht "Nichts offen" (B14).
  const fehler = forderungenRes.error ?? getraenkeRes.error;
  const forderungen = forderungenRes.data ?? [];
  const offen = forderungen.filter(istOffeneForderung);
  const frueher = forderungen.filter((f) => !istOffeneForderung(f));
  const zurueck = offen.filter((f) => f.status === "returned");
  // Die Getränke des laufenden Monats sind noch keine Forderung - sie stehen
  // trotzdem da, damit "Zusammen" die ehrliche Zahl ist.
  const getraenkeLaufend = sumOpenDrinks(getraenkeRes.data ?? []);
  const summe = offen.reduce((s, f) => s + f.amount_cents, 0) + getraenkeLaufend;

  const einzug = offen.filter((f) => f.status === "notified" && f.due_date).map((f) => f.due_date as string).sort()[0];
  const posten = offen.length + (getraenkeLaufend > 0 ? 1 : 0);

  return (
    <KontoUnterseite reiter="abrechnung" titel="Abrechnung">
      <div className="abr-raster">
      <div className="abr-links">
        {!fehler && (
          <section className="konto-geld" aria-label="Summe">
            <p className="geld-kicker">{posten === 0 ? "Nichts offen" : `Offen · ${posten} Posten`}</p>
            <p className="geld-summe tnum">{formatCents(summe)}</p>
            {posten > 0 && (
              <p className="geld-einzug">
                {einzug ? `Einzug am ${DATUM.format(new Date(einzug)).slice(0, 6)} per Lastschrift` : mandat ? "Per Lastschrift beim nächsten Einzug" : "Ohne Mandat: bitte überweisen"}
              </p>
            )}
          </section>
        )}
        <Link href="/konto/bank" className="abr-mandat">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M3 10h18M5 10v8M9.5 10v8M14.5 10v8M19 10v8M3 20h18M12 3l9 5H3z" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinejoin="round" /></svg>
          <span>
            <b>SEPA-Lastschrift</b>
            <small>{mandat ? `Mandat aktiv${konto?.iban_last4 ? ` · IBAN •••• ${konto.iban_last4}` : ""}` : "Noch kein Mandat erteilt"}</small>
          </span>
          <span aria-hidden="true" className="pfeil">›</span>
        </Link>
      </div>
      <div className="abr-rechts">
      <section className="gruppen-abschnitt" aria-labelledby="h-offen">
        <h2 className="gruppen-kopf" id="h-offen">Offen</h2>
        {fehler && (
          <Fehlerzustand kompakt titel="Deine Abrechnung ließ sich nicht laden." text={translateDbError(fehler)} />
        )}
        {!fehler && zurueck.length > 0 && (
          <div className="hinweis fehler">{ruecklastschriftText(zurueck.length)}</div>
        )}
        {!fehler && (
          <ul className="gruppe forderungen">
            {offen.map((f) => (
              <li key={f.id} className="forderung">
                <span className="was">
                  <b>
                    {CHARGE_KIND_LABEL[f.kind as ChargeKind] ?? f.kind}
                    {f.period_label ? ` ${f.period_label}` : ""}
                  </b>
                  <span className="was-zeile">
                    <Statusmarke status={f.status} faellig={f.due_date} />
                    {f.description && <small>{f.description}</small>}
                  </span>
                </span>
                <span className="betrag tnum">{formatCents(f.amount_cents)}</span>
              </li>
            ))}
            {getraenkeLaufend > 0 && (
              <li className="forderung">
                <span className="was">
                  <b>Getränke {MONAT.format(new Date())}</b>
                  <span className="was-zeile"><Statusmarke status="laufend" /></span>
                </span>
                <span className="betrag tnum">{formatCents(getraenkeLaufend)}</span>
              </li>
            )}
            {offen.length === 0 && getraenkeLaufend === 0 ? (
              <li className="gruppen-zeile leer-zeile">Nichts offen.</li>
            ) : (
              <li className="summe">
                <span>Zusammen</span>
                <span className="betrag tnum">{formatCents(summe)}</span>
              </li>
            )}
          </ul>
        )}
      </section>

      {frueher.length > 0 && (
        <section className="gruppen-abschnitt frueher" aria-labelledby="h-frueher">
          <h2 className="gruppen-kopf" id="h-frueher">Frühere Posten</h2>
          <ul className="gruppe forderungen">
            {frueher.map((f) => (
              <li key={f.id} className="forderung">
                <span className="was">
                  <b>
                    {CHARGE_KIND_LABEL[f.kind as ChargeKind] ?? f.kind}
                    {f.period_label ? ` ${f.period_label}` : ""}
                  </b>
                  <span className="was-zeile">
                    <span className="statusmarke">{STATUS_TEXT[f.status] ?? f.status}</span>
                    {f.description && <small>{f.description}</small>}
                  </span>
                </span>
                <span className="betrag tnum">{formatCents(f.amount_cents)}</span>
              </li>
            ))}
          </ul>
        </section>
      )}
      </div>
      </div>
    </KontoUnterseite>
  );
}

/** Der Stand einer Forderung - zurückgebucht in rot, denn da muss das Mitglied etwas tun. */
function Statusmarke({ status, faellig }: { status: string; faellig?: string | null }) {
  if (status === "notified") {
    return <span className="statusmarke gelb">{faellig ? `Einzug am ${DATUM.format(new Date(faellig))}` : "angekündigt"}</span>;
  }
  if (status === "returned") return <span className="statusmarke rot">zurückgebucht</span>;
  if (status === "laufend") return <span className="statusmarke">läuft noch</span>;
  return <span className="statusmarke">offen</span>;
}
