"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  CHARGE_KIND_LABEL, einzugStand, einzugUmfang, formatCents, isoDateLabel, isoPlusTage, sortChargeKinds,
  type EinzugAktion,
} from "@tcm/core";
import {
  dateiErzeugen, einzugLoeschen, einzugMitgliedEntfernen, laufAbschliessen, laufEingereicht, ruecklaeuferErfassen,
} from "@/app/admin/finanzen/einzuege/aktionen";
import { ArtMarken } from "@/components/ArtMarke";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Geldweg } from "@/components/Geldweg";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { Rueckfrage } from "./Rueckfrage";

export interface PostenZeile {
  end_to_end_id: string;
  payer_name: string;
  mitglieder: string;
  positionen: number;
  kinds: string[];
  amount_cents: number;
  mandate_reference: string;
  result: "pending" | "settled" | "returned";
  return_reason: string | null;
  returned_on: string | null;
}

export interface LaufKopf {
  id: string;
  title: string;
  collection_date: string;
  /** Die Arten, die der Einzug enthält; null = alle */
  kinds: string[] | null;
  status: "draft" | "generated" | "submitted" | "completed";
  total_cents: number;
  item_count: number;
  storage_path: string | null;
}

/** Summe je Art im Einzug (debit_batch_kinds) */
export interface ArtSumme {
  kind: string;
  positionen: number;
  summe_cents: number;
}

const AUSSCHNITT = 25;

/**
 * Ein Einzug (Entwurf Kasse neu, Ansicht 3; TCM-70).
 *
 * Oben die vier Stände untereinander, darunter der Kasten „Als Nächstes“ mit
 * genau einem Hauptknopf je Stand (und höchstens einem leisen daneben), dann
 * je Mitglied eine Zeile - eine Lastschrift je Mitglied, wie sie auf dem
 * Kontoauszug steht. Welche Knöpfe es gibt, rechnet @tcm/core (einzugStand).
 *
 * Ein Einzug entsteht angekündigt (einzug_vorbereiten). Die Datei darf sofort
 * erzeugt werden: der Abbuchungstag steht in ihr, und die Bank bucht erst dann
 * ab. Früher stand hier "Vorabankündigung läuft", obwohl längst etwas zu tun
 * war. Nach dem Erzeugen ist der Einzug zu: die Datei ist ein Buchungsbeleg.
 *
 * Datei und "eingereicht" gehen erst nach einer Rückfrage mit Anzahl, Summe
 * und Abbuchungstag (U10). Abschließen lässt sich erst nach der
 * Rückbuchungsfrist; Rückläufer lassen sich auch danach noch erfassen (U9).
 */
export function LastschriftLauf({
  lauf, posten, jeArt, angekuendigtAm, fristTage, heute,
}: {
  lauf: LaufKopf;
  posten: PostenZeile[];
  jeArt: ArtSumme[];
  /** Wann die Mitglieder informiert wurden, ISO */
  angekuendigtAm: string | null;
  fristTage: number;
  heute: string;
}) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [gewaehlt, setGewaehlt] = useState<string | null>(null);
  const [grund, setGrund] = useState("");
  const [alle, setAlle] = useState(false);
  const [frage, setFrage] = useState<"datei" | "eingereicht" | null>(null);
  // Rückläufer aus dem Kasten: erst die Lastschrift wählen, dann den Grund
  const [rueckWahl, setRueckWahl] = useState(false);
  const [laeuft, starte] = useTransition();

  const zurueckgebucht = posten.filter((p) => p.result === "returned").length;
  const stand = einzugStand({
    status: lauf.status,
    collectionDate: lauf.collection_date,
    itemCount: lauf.item_count,
    returned: zurueckgebucht,
    today: heute,
  });
  const offen = lauf.status === "draft";
  const eingereicht = lauf.status === "submitted" || lauf.status === "completed";
  const eckdaten = `${posten.length} ${posten.length === 1 ? "Lastschrift" : "Lastschriften"}, ${formatCents(
    lauf.total_cents,
  )}, Abbuchung am ${isoDateLabel(lauf.collection_date)}`;
  const zeige = alle ? posten : posten.slice(0, AUSSCHNITT);
  const auswahl = posten.find((p) => p.end_to_end_id === gewaehlt) ?? null;
  const zurueckMoeglich = posten.filter((p) => p.result !== "returned");

  function schliesseRueckfenster() {
    setGewaehlt(null);
    setRueckWahl(false);
  }

  function melde(e: { ok: boolean; meldung: string }) {
    setMeldung({ ok: e.ok, text: e.meldung });
  }

  function bestaetigt(f: "datei" | "eingereicht") {
    starte(async () => {
      melde(f === "datei" ? await dateiErzeugen(lauf.id) : await laufEingereicht(lauf.id, null));
      setFrage(null);
    });
  }

  /**
   * Ein Knopf des Kastens. Die Aktionen sind die vorhandenen; Datei und
   * „eingereicht“ gehen erst nach der Rückfrage mit Anzahl, Summe und Tag.
   */
  function knopf(a: EinzugAktion, art: "haupt" | "auf-blau") {
    if (a.key === "datei_herunterladen") {
      return (
        <a key={a.key} className={`knopf ${art}`} href={`/admin/finanzen/einzuege/${lauf.id}/datei`}>
          {a.label}
        </a>
      );
    }
    const klick: Record<Exclude<EinzugAktion["key"], "datei_herunterladen">, () => void> = {
      datei_erzeugen: () => setFrage("datei"),
      eingereicht: () => setFrage("eingereicht"),
      ruecklaeufer: () => { setGewaehlt(null); setGrund(""); setRueckWahl(true); },
      abschliessen: () => starte(async () => melde(await laufAbschliessen(lauf.id))),
      leer_loeschen: () =>
        starte(async () => {
          const e = await einzugLoeschen(lauf.id);
          melde(e);
          if (e.ok) router.push("/admin/finanzen?abschnitt=einzuege");
        }),
    };
    return (
      <button key={a.key} type="button" className={`knopf ${art}`} disabled={laeuft} onClick={klick[a.key]}>
        {a.label}
      </button>
    );
  }

  return (
    <div className="verwaltung lastschriftlauf">
      <header className="lauf-titel">
        <div className="titelzeile">
          <h1 className="pagetitle">{lauf.title}</h1>
          <span className={`statusmarke gross ${stand.ton}`}>{stand.label}</span>
        </div>
        <p className="unterzeile lauf-arten">
          <ArtMarken arten={lauf.kinds ?? jeArt.map((a) => a.kind)} />{" "}
          <span className="tnum">{einzugUmfang(posten.length, lauf.total_cents)}</span>
        </p>
      </header>

      {meldung && (
        <div className={`hinweis ${meldung.ok ? "erfolg" : "fehler"}`} role="status">
          {meldung.text}
        </div>
      )}

      <section className="karte gross" aria-labelledby="h-stand">
        <h2 className="dpl" id="h-stand">Stand</h2>
        <Geldweg schritte={stand.schritte} senkrecht />
        <dl className="einzug-termine">
          {angekuendigtAm && (
            <>
              <div><dt>Informiert</dt><dd className="tnum">{isoDateLabel(angekuendigtAm)}</dd></div>
              <div><dt>Frühestens abbuchbar</dt><dd className="tnum">{isoDateLabel(isoPlusTage(angekuendigtAm, fristTage))}</dd></div>
            </>
          )}
          <div><dt>Abbuchung</dt><dd className="tnum">{isoDateLabel(lauf.collection_date)}</dd></div>
          <div><dt>Rückläufer möglich bis</dt><dd className="tnum">{isoDateLabel(stand.ruecklaeuferBis)}</dd></div>
          {/* Nach dem Einreichen schlägt der Kasten anderes vor; die Datei bleibt erreichbar */}
          {lauf.storage_path && lauf.status === "submitted" && (
            <div><dt>Bankdatei</dt><dd><a href={`/admin/finanzen/einzuege/${lauf.id}/datei`}>herunterladen</a></dd></div>
          )}
        </dl>
      </section>

      {stand.naechster && (
        <section className="naechster-schritt" aria-labelledby="h-naechster">
          <svg className="linien" viewBox="0 0 350 196" preserveAspectRatio="xMaxYMin slice" aria-hidden="true">
            <path d="M170 196 L225 0 M350 55 L225 196 M200 95 H350 M218 36 H350" />
          </svg>
          <div className="kicker" id="h-naechster">Als Nächstes</div>
          <b className="titel">{stand.naechster.titel}</b>
          <p>{stand.naechster.text}</p>
          {(stand.naechster.haupt || stand.naechster.neben) && !frage && (
            <div className="knopfreihe">
              {stand.naechster.haupt && knopf(stand.naechster.haupt, "haupt")}
              {stand.naechster.neben && knopf(stand.naechster.neben, "auf-blau")}
            </div>
          )}
          {frage && (
            <Rueckfrage name="Rückfrage" onAbbrechen={() => setFrage(null)}>
              <span>
                {frage === "datei"
                  ? `${eckdaten} – Bankdatei jetzt erzeugen? Danach ist der Einzug zu, niemand lässt sich mehr herausnehmen.`
                  : `${eckdaten} – wirklich als eingereicht vermerken? Erst bestätigen, wenn die Bankdatei im Onlinebanking hochgeladen ist.`}
              </span>
              <span className="knopfreihe">
                <button type="button" className="knopf haupt klein" disabled={laeuft} onClick={() => bestaetigt(frage)}>
                  {laeuft
                    ? frage === "datei" ? "Wird erzeugt…" : "Wird vermerkt…"
                    : frage === "datei" ? "Ja, Bankdatei erzeugen" : "Ja, eingereicht"}
                </button>
                <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setFrage(null)}>
                  Abbrechen
                </button>
              </span>
            </Rueckfrage>
          )}
        </section>
      )}
      {!stand.naechster && lauf.storage_path && (
        <p className="mit">
          Abgeschlossen. Die Bankdatei bleibt als Beleg am Einzug:{" "}
          <a href={`/admin/finanzen/einzuege/${lauf.id}/datei`}>herunterladen</a>.
        </p>
      )}

      <div className="verwaltung-raster">
        <section className="je-zahler" aria-labelledby="h-zahler">
          <Gruppenkopf
            titel="Je Mitglied"
            id="h-zahler"
            neben={`${posten.length} · ${formatCents(lauf.total_cents)}`}
          />
          <p className="unterzeile">
            Eine Lastschrift je Mitglied, jedes mit eigenem Mandat.
            {offen ? " Bis zur Bankdatei lässt sich ein Mitglied noch herausnehmen." : ""}
          </p>

          {posten.length === 0 ? (
            <p className="leer-klein">In diesem Einzug steht keine Lastschrift.</p>
          ) : (
            <ul className="liste-gruppe" aria-label="Je Mitglied">
              {zeige.map((p) => {
                // Rückläufer erst nach dem Einreichen: vorher ist noch nichts
                // unterwegs, das zurückkommen könnte. Auch nach dem Abschluss
                // noch - eine Bank meldet manches erst spät (U9).
                const kannZurueck = p.result !== "returned" && eingereicht;
                const klickbar = (offen || kannZurueck) && !laeuft;
                return (
                  <li key={p.end_to_end_id}>
                    <Listenzeile
                      titel={p.payer_name}
                      kontext={
                        <>
                          <ArtMarken arten={p.kinds} />{" "}
                          {p.positionen > 1 ? `${p.positionen} Posten · ` : ""}Mandat {p.mandate_reference}
                          <br />
                          <span className="kennung">{p.end_to_end_id}</span>
                        </>
                      }
                      neben={
                        <span className="neben">
                          <span className="betrag tnum">{formatCents(p.amount_cents)}</span>
                          {p.result === "returned" ? (
                            <span className="statusmarke rot" title={p.return_reason ?? undefined}>zurückgebucht</span>
                          ) : (
                            <span className="statusmarke gruen">{p.result === "settled" ? "eingezogen" : "Lastschrift"}</span>
                          )}
                        </span>
                      }
                      label={
                        offen
                          ? `${p.payer_name}: aus dem Einzug nehmen`
                          : kannZurueck ? `${p.payer_name}: Rücklastschrift erfassen` : undefined
                      }
                      onClick={klickbar ? () => { setGewaehlt(p.end_to_end_id); setGrund(""); setRueckWahl(false); } : undefined}
                    />
                  </li>
                );
              })}
              {posten.length > zeige.length && (
                <li>
                  <Listenzeile
                    titel={`Alle ${posten.length} zeigen`}
                    hinweis={`${posten.length - zeige.length} weitere`}
                    onClick={() => setAlle(true)}
                  />
                </li>
              )}
            </ul>
          )}
        </section>

        <dl className="karte gross zusammenfassung">
          <div><dt>Mitglieder</dt><dd className="dpl tnum">{posten.length}</dd></div>
          <div><dt>Summe</dt><dd className="dpl tnum">{formatCents(lauf.total_cents)}</dd></div>
          <div><dt>Abbuchung</dt><dd className="dpl tnum">{isoDateLabel(lauf.collection_date)}</dd></div>
          {/* Aufschlüsselung: was davon Beitrag, was Getränke, was Arbeitsdienst ist */}
          {sortChargeKinds(jeArt.map((a) => a.kind)).map((k) => {
            const a = jeArt.find((x) => x.kind === k)!;
            return (
              <div key={k}>
                <dt>{CHARGE_KIND_LABEL[k]}</dt>
                <dd className="dpl tnum">{formatCents(a.summe_cents)}</dd>
              </div>
            );
          })}
        </dl>
      </div>

      {auswahl && offen && (
        <FensterKnopf
          titel="Aus dem Einzug nehmen"
          unterzeile={`${auswahl.payer_name} · ${formatCents(auswahl.amount_cents)}`}
          offen
          onSchliessen={() => setGewaehlt(null)}
        >
          <p className="unterzeile">
            Die Forderungen werden wieder offen. Angekündigt war der{" "}
            {isoDateLabel(lauf.collection_date)} – ein späterer Einzug kündigt neu an.
          </p>
          <button
            type="button"
            className="knopf gefahr block gross"
            disabled={laeuft}
            onClick={() =>
              starte(async () => {
                const e = await einzugMitgliedEntfernen(lauf.id, auswahl.end_to_end_id);
                melde(e);
                if (e.ok) setGewaehlt(null);
              })
            }
          >
            Aus dem Einzug nehmen
          </button>
        </FensterKnopf>
      )}

      {((auswahl && !offen) || (rueckWahl && eingereicht)) && (
        <FensterKnopf
          titel="Rücklastschrift erfassen"
          unterzeile={auswahl ? `${auswahl.payer_name} · ${formatCents(auswahl.amount_cents)}` : undefined}
          offen
          onSchliessen={schliesseRueckfenster}
        >
          <p className="unterzeile">
            Der Grund geht unverändert an das Mitglied – „Konto nicht gedeckt" und
            „Widerspruch" führen zu ganz verschiedenen nächsten Schritten.
            {auswahl?.result === "settled" ? " Der Einzug ist abgeschlossen; die Forderungen stehen danach wieder offen." : ""}
          </p>
          <div className="formraster">
            {rueckWahl && (
              <label>
                <span>Lastschrift</span>
                <select value={gewaehlt ?? ""} onChange={(e) => setGewaehlt(e.target.value || null)}>
                  <option value="">Bitte wählen</option>
                  {zurueckMoeglich.map((p) => (
                    <option key={p.end_to_end_id} value={p.end_to_end_id}>
                      {p.payer_name} · {formatCents(p.amount_cents)}
                    </option>
                  ))}
                </select>
              </label>
            )}
            <label>
              <span>Grund der Rückgabe</span>
              <input
                type="text"
                value={grund}
                placeholder="z. B. Konto nicht gedeckt"
                onChange={(e) => setGrund(e.target.value)}
              />
            </label>
          </div>
          <button
            type="button"
            className="knopf gefahr block gross"
            disabled={laeuft || !auswahl || grund.trim() === ""}
            onClick={() =>
              auswahl &&
              starte(async () => {
                const e = await ruecklaeuferErfassen({
                  kennung: auswahl.end_to_end_id,
                  grund,
                  am: null,
                  batchId: lauf.id,
                });
                melde(e);
                if (e.ok) schliesseRueckfenster();
              })
            }
          >
            Als zurückgebucht vermerken
          </button>
        </FensterKnopf>
      )}
    </div>
  );
}
