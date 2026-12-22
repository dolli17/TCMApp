import Link from "next/link";
import { KEIN_ZUGANG_KONTAKT, KEIN_ZUGANG_TITEL, keinZugangText, zugangsGrund } from "@tcm/core";
import { AnmeldeBuehne } from "@/components/AnmeldeBuehne";

/**
 * Kein Zugang mehr (B22)
 *
 * Hierher leitet die Middleware, wessen Konto keinen Zugang hat (ich():
 * keine Person, geloescht, gesperrt) - schon abgemeldet. Sonst stuende
 * hinter der Anmeldung nur eine Reihe leerer Seiten. Der Grund kommt aus der
 * Adresse; was dort nicht hingehoert, wird zum allgemeinen Satz
 * (zugangsGrund).
 */
export default async function KeinZugangSeite({
  searchParams,
}: {
  searchParams: Promise<{ grund?: string }>;
}) {
  const { grund } = await searchParams;
  const g = zugangsGrund(grund);

  return (
    <AnmeldeBuehne karte bild="tor" titel={KEIN_ZUGANG_TITEL} unterzeile={keinZugangText(g)}>
      <div className="kein-zugang anmelde-knoepfe">
        <p>{KEIN_ZUGANG_KONTAKT} Du bist abgemeldet.</p>
        <Link className="knopf haupt gross block" href="/impressum#kontakt">
          Vorstand kontaktieren
        </Link>
        <Link className="leiser-verweis" href="/login">
          Mit einem anderen Konto anmelden
        </Link>
      </div>
    </AnmeldeBuehne>
  );
}
