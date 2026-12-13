import Link from "next/link";
import { KEIN_ZUGANG_TITEL, keinZugangKontakt, keinZugangText, zugangsGrund } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";

/**
 * Kein Zugang mehr (B22)
 *
 * Hierher leitet die Middleware, wessen Konto keinen Zugang hat (ich():
 * keine Person, geloescht, gesperrt, pausiert) - schon abgemeldet. Sonst
 * stuende hinter der Anmeldung nur eine Reihe leerer Seiten. Der Grund kommt
 * aus der Adresse; was dort nicht hingehoert, wird zum allgemeinen Satz
 * (zugangsGrund). Ist der Zugang eines Kindes pausiert, entscheiden die
 * Eltern: dann kein Satz und kein Knopf zum Vorstand (keinZugangKontakt).
 */
export default async function KeinZugangSeite({
  searchParams,
}: {
  searchParams: Promise<{ grund?: string }>;
}) {
  const { grund } = await searchParams;
  const g = zugangsGrund(grund);
  const kontakt = keinZugangKontakt(g);

  return (
    <AnmeldeBuehne karte titel={KEIN_ZUGANG_TITEL} unterzeile={keinZugangText(g)}>
      <div className="kein-zugang anmelde-knoepfe">
        <p>{kontakt ? `${kontakt} ` : ""}Du bist abgemeldet.</p>
        {kontakt && (
          <Link className="knopf haupt gross block" href="/impressum#kontakt">
            Vorstand kontaktieren
          </Link>
        )}
        <Link className="leiser-verweis" href="/login">
          Mit einem anderen Konto anmelden
        </Link>
      </div>
    </AnmeldeBuehne>
  );
}
