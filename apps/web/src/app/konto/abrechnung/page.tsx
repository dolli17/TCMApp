import {
  formatCents,
  sumOpenDrinks,
  translateDbError,
  CHARGE_KIND_LABEL,
  type ChargeKind,
} from "@tcm/core";
import { createServerSupabase } from "@/lib/supabase/server";
import { istOffen } from "@/lib/konto";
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
  const [forderungenRes, getraenkeRes] = await Promise.all([
    supabase.rpc("my_charges"),
    supabase.rpc("my_drink_purchases"),
  ]);

  // Eine gescheiterte Abfrage ist nicht "Nichts offen" (B14).
  const fehler = forderungenRes.error ?? getraenkeRes.error;
  const forderungen = forderungenRes.data ?? [];
  const offen = forderungen.filter(istOffen);
  const frueher = forderungen.filter((f) => !istOffen(f));
  const zurueck = offen.filter((f) => f.status === "returned");
  // Die Getränke des laufenden Monats sind noch keine Forderung - sie stehen
  // trotzdem da, damit "Zusammen" die ehrliche Zahl ist.
  const getraenkeLaufend = sumOpenDrinks(getraenkeRes.data ?? []);
  const summe = offen.reduce((s, f) => s + f.amount_cents, 0) + getraenkeLaufend;

  return (
    <KontoUnterseite titel="Abrechnung">
      <section className="gruppen-abschnitt" aria-labelledby="h-offen">
        <h2 className="gruppen-kopf" id="h-offen">Offen</h2>
        {fehler && (
          <Fehlerzustand kompakt titel="Deine Abrechnung ließ sich nicht laden." text={translateDbError(fehler)} />
        )}
        {!fehler && zurueck.length > 0 && (
          <div className="hinweis fehler">
            {zurueck.length === 1 ? "Eine Lastschrift kam zurück" : `${zurueck.length} Lastschriften kamen zurück`}{" "}
            – die Beträge sind wieder offen. Bitte melde dich beim Verein, damit wir das klären können.
          </div>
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
