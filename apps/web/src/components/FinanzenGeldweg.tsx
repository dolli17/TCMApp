import Link from "next/link";
import {
  formatCents, imEinzugKarte, type AbrechnungsQuelle, type BereitZumEinzug, type DebitBatchStatus,
} from "@tcm/core";
import { LaufListe, type LaufZeile } from "@/components/LaufListe";
import { Gruppenkopf } from "@/components/Listenzeile";

/** Kopf einer Spalte: Nummer, Titel, Anzahl. */
function SpaltenKopf({ nr, titel, anzahl, id }: { nr: number; titel: string; anzahl: number; id: string }) {
  return (
    <h2 className="geldweg-spalte-kopf" id={id}>
      <span className="nr" aria-hidden="true">{nr}</span>
      <span className="titel">{titel}</span>
      <span className="anzahl tnum">{anzahl}</span>
    </h2>
  );
}

/**
 * Die Übersicht der Finanzen als Weg des Geldes (TCM-69): drei Spalten von
 * links nach rechts, am Telefon untereinander. Darunter die letzten drei
 * abgeschlossenen Einzüge.
 *
 * Was in den Spalten steht, rechnet @tcm/core (abzurechnen, bereitZumEinzug,
 * imEinzugKarte); hier wird nur gezeichnet.
 */
export function FinanzenGeldweg({
  quellen,
  bereit,
  laufend,
  abgeschlossen,
  heute,
}: {
  quellen: AbrechnungsQuelle[];
  bereit: BereitZumEinzug[];
  laufend: LaufZeile[];
  abgeschlossen: LaufZeile[];
  heute: string;
}) {
  return (
    <>
      <div className="geldweg-spalten">
        <section className="geldweg-spalte" aria-labelledby="h-abzurechnen">
          <SpaltenKopf nr={1} titel="Abzurechnen" anzahl={quellen.length} id="h-abzurechnen" />
          {quellen.length === 0 ? (
            <p className="leer-klein">Nichts abzurechnen.</p>
          ) : (
            <ul className="geldweg-karten" aria-label="Abzurechnen">
              {quellen.map((q) => (
                <li key={q.key} className="karte geldweg-posten">
                  <span className={`marke-klein ${q.marke.ton}`}>{q.marke.text}</span>
                  <b>{q.titel}</b>
                  <small className="tnum">{q.umfang}</small>
                  <Link
                    className="knopf klein"
                    href={`/admin/finanzen?abschnitt=uebersicht&abrechnen=${encodeURIComponent(q.key)}`}
                    scroll={false}
                  >
                    Abrechnen
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </section>

        <section className="geldweg-spalte" aria-labelledby="h-bereit">
          <SpaltenKopf nr={2} titel="Bereit zum Einzug" anzahl={bereit.length} id="h-bereit" />
          {bereit.length === 0 ? (
            <p className="leer-klein">Nichts wartet auf einen Einzug.</p>
          ) : (
            <ul className="geldweg-karten" aria-label="Bereit zum Einzug">
              {bereit.map((g) => (
                <li key={g.key} className={`karte geldweg-posten${g.ruecklaeufer ? " ruecklaeufer" : ""}`}>
                  {g.ruecklaeufer && <span className="marke-klein rot">Rückläufer</span>}
                  <b>{g.titel}</b>
                  <small className="tnum">{g.umfang}</small>
                  {g.ruecklaeufer && <small>Mit den Mitgliedern klären, dann neu einziehen.</small>}
                  <Link className="knopf klein" href={g.href}>Einzug starten</Link>
                </li>
              ))}
            </ul>
          )}
        </section>

        <section className="geldweg-spalte" aria-labelledby="h-im-einzug">
          <SpaltenKopf nr={3} titel="Im Einzug" anzahl={laufend.length} id="h-im-einzug" />
          {laufend.length === 0 ? (
            <p className="leer-klein">Gerade läuft kein Einzug.</p>
          ) : (
            <ul className="geldweg-karten" aria-label="Im Einzug">
              {laufend.map((l) => {
                const k = imEinzugKarte({
                  status: l.status as DebitBatchStatus,
                  collection_date: l.collection_date,
                  item_count: l.item_count,
                  zurueck: l.zurueck,
                  today: heute,
                });
                return (
                  <li key={l.id}>
                    <Link href={`/admin/finanzen/einzuege/${l.id}`} className="karte geldweg-posten im-einzug">
                      <b>{l.title}</b>
                      <small className="tnum">
                        {l.item_count} {l.item_count === 1 ? "Mitglied" : "Mitglieder"} · {formatCents(l.total_cents)}
                      </small>
                      <ol className="geldweg-balken" aria-hidden="true">
                        {k.stand.schritte.map((s) => <li key={s.key} className={s.state} />)}
                      </ol>
                      <span className="stand">{k.standText}</span>
                      {k.naechsterText && <small>{k.naechsterText}</small>}
                    </Link>
                  </li>
                );
              })}
            </ul>
          )}
        </section>
      </div>

      <section className="liste-abschnitt" aria-labelledby="h-zuletzt">
        <Gruppenkopf
          titel="Zuletzt abgeschlossen"
          id="h-zuletzt"
          neben={<Link href="/admin/finanzen?abschnitt=einzuege">Alle Einzüge</Link>}
        />
        <LaufListe laeufe={abgeschlossen} heute={heute} leer="Noch kein Einzug abgeschlossen." />
      </section>
    </>
  );
}
