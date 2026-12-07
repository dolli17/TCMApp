"use client";

import { ZurueckKnopf } from "@/components/ZurueckKnopf";
import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import {
  CHARGE_KIND_LABEL, einzugStand, formatCents, isoDateLabel, isoPlusTage, sortChargeKinds,
} from "@tcm/core";
import {
  dateiErzeugen, einzugLoeschen, einzugMitgliedEntfernen, laufAbschliessen, laufEingereicht, ruecklaeuferErfassen,
} from "@/app/admin/finanzen/einzuege/aktionen";
import { ArtMarken } from "@/components/ArtMarke";
import { FensterKnopf } from "@/components/FensterKnopf";
import { Gruppenkopf, Listenzeile } from "@/components/Listenzeile";
import { Rueckfrage } from "./Rueckfrage";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { KnopfInhalt } from "@/components/KnopfInhalt";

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

const ART_TON: Record<string, string> = { fee: "blau", drinks: "gelb", event: "gruen", work_duty: "gruen", guest: "blau", deposit: "grau", misc: "grau" };
const ART_ZEICHEN: Record<string, string> = { fee: "€", drinks: "◫", event: "▦", work_duty: "⚒", guest: "◎", deposit: "↺", misc: "·" };

/** Was nicht im Einzug steckt und warum (Board VwEinzug „Nicht dabei“) */
export interface NichtDabei {
  text: string;
  anzahl: number;
  summe_cents: number;
  ton: "gelb" | "rot" | "grau";
  href: string;
}

/**
 * Ein Einzug (Entwurf Kasse neu, Ansicht 3).
 *
 * Oben der nächste Schritt auf Vereinsblau, darunter die vier Stände mit den
 * Terminen, dann je Mitglied eine Zeile - eine Lastschrift je Mitglied, wie
 * sie auf dem Kontoauszug steht.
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
  lauf, posten, jeArt, angekuendigtAm, fristTage, heute, nichtDabei,
}: {
  nichtDabei?: NichtDabei[];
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
  const [laeuft, starte] = useTransition();

  const zurueckgebucht = posten.filter((p) => p.result === "returned").length;
  const stand = einzugStand({
    status: lauf.status,
    collectionDate: lauf.collection_date,
    itemCount: lauf.item_count,
    returned: zurueckgebucht,
    announcedOn: angekuendigtAm,
    today: heute,
  });
  const offen = lauf.status === "draft";
  const nachFrist = heute >= stand.abschliessbarAb;
  const eckdaten = `${posten.length} ${posten.length === 1 ? "Lastschrift" : "Lastschriften"}, ${formatCents(
    lauf.total_cents,
  )}, Abbuchung am ${isoDateLabel(lauf.collection_date)}`;
  const zeige = alle ? posten : posten.slice(0, AUSSCHNITT);
  const auswahl = posten.find((p) => p.end_to_end_id === gewaehlt) ?? null;

  function melde(e: { ok: boolean; meldung: string }) {
    setMeldung({ ok: e.ok, text: e.meldung });
  }

  function bestaetigt(f: "datei" | "eingereicht") {
    starte(async () => {
      melde(f === "datei" ? await dateiErzeugen(lauf.id) : await laufEingereicht(lauf.id, null));
      setFrage(null);
    });
  }

  const tagLang = (iso: string) =>
    new Intl.DateTimeFormat("de-DE", { day: "numeric", month: "long", timeZone: "UTC" }).format(new Date(`${iso.slice(0, 10)}T12:00:00Z`));
  const lastschriften = jeArt.reduce((s, a) => s + a.positionen, 0);
  const arten = sortChargeKinds(lauf.kinds ?? jeArt.map((a) => a.kind));
  const artenText = arten.map((k) => CHARGE_KIND_LABEL[k as keyof typeof CHARGE_KIND_LABEL] ?? k);
  const stufe = lauf.status === "draft" ? 1 : lauf.status === "completed" ? 3 : 2;
  const fruehestens = angekuendigtAm ? isoPlusTage(angekuendigtAm, fristTage) : null;

  function csv() {
    const zeilen = [["Mitglied", "Mandat", "Kennung", "Forderungen", "Betrag", "Stand"]].concat(
      posten.map((p) => [
        p.payer_name, p.mandate_reference, p.end_to_end_id, String(p.positionen),
        (p.amount_cents / 100).toFixed(2).replace(".", ","),
        p.result === "returned" ? "zurückgebucht" : p.result === "settled" ? "eingezogen" : "Lastschrift",
      ]),
    );
    const text = zeilen.map((z) => z.map((w) => `"${String(w).replace(/"/g, '""')}"`).join(";")).join("\n");
    const url = URL.createObjectURL(new Blob(["\ufeff" + text], { type: "text/csv;charset=utf-8" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = `einzug-${lauf.collection_date}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  }

  return (
    <div className="verwaltung lastschriftlauf ez">
      <header className="verwaltung-kopf ez-kopf">
        <div>
          <div className="titel-mit-zurueck">
            <ZurueckKnopf href="/admin/finanzen?abschnitt=einzuege" label="Zurück zu den Einzügen" />
            <h1 className="pagetitle">Einzug am {tagLang(lauf.collection_date)}</h1>
          </div>
          <p className="unterzeile lauf-arten">
            {lauf.title} · Lastschriften für {artenText.length > 1 ? `${artenText.slice(0, -1).join(", ")} und ${artenText.at(-1)}` : artenText[0] ?? "alles Offene"}
            {" "}<span className={`statusmarke ${stand.ton}`}>{stand.label}</span>
          </p>
        </div>
        <div className="knopfreihe">
          {lauf.storage_path && (
            <a className="knopf leise" href={`/admin/finanzen/einzuege/${lauf.id}/datei`}>Bankdatei herunterladen</a>
          )}
          {posten.length > 0 && (
            <button type="button" className="knopf leise" onClick={csv}>
              <svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" focusable="false"><path d="M12 4v11M7 10l5 5 5-5M5 20h14" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
              Liste als CSV
            </button>
          )}
        </div>
      </header>

      <ol className="ez-stufen" aria-label="Stand">
        {["Prüfen", "Bei der Bank", "Erledigt"].map((s, i) => (
          <li key={s} aria-current={stufe === i + 1 ? "step" : undefined} className={stufe > i + 1 ? "fertig" : undefined}>
            <span>{stufe > i + 1 ? "✓" : i + 1}</span> {s}
          </li>
        ))}
      </ol>

      {meldung && (
        <Rueckmeldung bleibt meldung={meldung} />
      )}

      <div className="ez-raster">
        <div className="ez-links">
          <section className="ez-karte" aria-label="Summe">
            <p className="ez-kicker">Am {tagLang(lauf.collection_date)} ziehen wir ein</p>
            <p className="ez-summe tnum">{formatCents(lauf.total_cents)}</p>
            <p className="ez-unter">
              von {posten.length} {posten.length === 1 ? "Mitglied" : "Mitgliedern"}, in {lastschriften}{" "}
              {lastschriften === 1 ? "Lastschrift" : "Lastschriften"}
            </p>
            <ul className="ez-arten" aria-label="Je Art">
              {sortChargeKinds(jeArt.map((a) => a.kind)).map((k) => {
                const a = jeArt.find((x) => x.kind === k)!;
                return (
                  <li key={k}>
                    <span className={`ez-symbol ${ART_TON[k] ?? "grau"}`} aria-hidden="true">{ART_ZEICHEN[k] ?? "€"}</span>
                    <span className="ez-art"><b>{CHARGE_KIND_LABEL[k as keyof typeof CHARGE_KIND_LABEL] ?? k}</b><small>{lauf.title}</small></span>
                    <span className="ez-anzahl tnum">{a.positionen} ×</span>
                    <b className="ez-betrag tnum">{formatCents(a.summe_cents)}</b>
                  </li>
                );
              })}
            </ul>
          </section>

          {nichtDabei && nichtDabei.length > 0 && (
            <section className="ez-karte" aria-labelledby="h-nicht-dabei">
              <h2 id="h-nicht-dabei">Nicht dabei</h2>
              <ul className="ez-nicht">
                {nichtDabei.map((n) => (
                  <li key={n.text}>
                    <a href={n.href}>
                      <span className={`ez-zahl ${n.ton}`}>{n.anzahl}</span>
                      <span>{n.text}</span>
                      <b className="tnum">{formatCents(n.summe_cents)}</b>
                      <span aria-hidden="true" className="pfeil">›</span>
                    </a>
                  </li>
                ))}
              </ul>
            </section>
          )}

          <section className="ez-karte je-zahler" aria-labelledby="h-zahler">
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
                  const kannZurueck =
                    p.result !== "returned" && (lauf.status === "submitted" || lauf.status === "completed");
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
                        onClick={klickbar ? () => { setGewaehlt(p.end_to_end_id); setGrund(""); } : undefined}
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
        </div>

        <aside className="ez-karte ez-bereit" aria-labelledby="h-naechster">
          <h2 id="h-naechster">{stand.naechster ? (offen && lauf.item_count > 0 ? "Alles bereit" : stand.naechster.titel) : "Abgeschlossen"}</h2>
          <p className="ez-text">
            {stand.naechster
              ? offen && lauf.item_count > 0 ? "Prüfe die Summe links. Wenn sie stimmt, erstelle die Bankdatei." : stand.naechster.text
              : "Die Bankdatei bleibt als Beleg am Einzug."}
          </p>
          <ul className="ez-pruefung">
            {angekuendigtAm && (
              <li className="ok"><b>Angekündigt am {tagLang(angekuendigtAm)}</b><small>{fristTage} Tage vorher, wie vorgeschrieben</small></li>
            )}
            <li className="ok"><b>Alle {posten.length} Mandate gültig</b><small>Jede Lastschrift hat ihr eigenes Mandat</small></li>
            {fruehestens && (
              <li className={heute >= fruehestens ? "ok" : "warte"}>
                <b>Einzug frühestens am {isoDateLabel(fruehestens)}</b>
                <small>Abbuchung am {isoDateLabel(lauf.collection_date)}</small>
              </li>
            )}
            <li className={lauf.status === "completed" ? "ok" : "warte"}>
              <b>Rückläufer möglich bis {isoDateLabel(stand.ruecklaeuferBis)}</b>
              <small>Danach lässt sich der Einzug abschließen</small>
            </li>
          </ul>
          <div className="ez-knoepfe">
            {offen && lauf.item_count > 0 && frage !== "datei" && (
              <button data-laden type="button" className="knopf haupt breit" disabled={laeuft} onClick={() => setFrage("datei")}>
                Bankdatei erzeugen
              </button>
            )}
            {offen && lauf.item_count === 0 && (
              <button data-laden
                type="button"
                className="knopf leise breit"
                disabled={laeuft}
                onClick={() =>
                  starte(async () => {
                    const e = await einzugLoeschen(lauf.id);
                    melde(e);
                    if (e.ok) router.push("/admin/finanzen?abschnitt=einzuege");
                  })
                }
              >
                Leeren Einzug löschen
              </button>
            )}
            {lauf.status === "generated" && frage !== "eingereicht" && (
              <button data-laden type="button" className="knopf haupt breit" disabled={laeuft} onClick={() => setFrage("eingereicht")}>
                Im Onlinebanking eingereicht
              </button>
            )}
            {lauf.status === "submitted" && (
              // Erst abschließen, wenn nichts mehr zurückkommt; der Server prüft dieselbe Frist.
              <button data-laden
                type="button"
                className={`knopf breit ${nachFrist ? "haupt" : "leise"}`}
                disabled={laeuft || !nachFrist}
                onClick={() => starte(async () => melde(await laufAbschliessen(lauf.id)))}
              >
                {nachFrist ? "Einzug abschließen" : `Abschließen ab ${isoDateLabel(stand.abschliessbarAb)}`}
              </button>
            )}
          </div>
          {frage && (
            <Rueckfrage name="Rückfrage" onAbbrechen={() => setFrage(null)}>
              <span>
                {frage === "datei"
                  ? `${eckdaten} – Bankdatei jetzt erzeugen? Danach ist der Einzug zu, niemand lässt sich mehr herausnehmen.`
                  : `${eckdaten} – wirklich als eingereicht vermerken? Erst bestätigen, wenn die Bankdatei im Onlinebanking hochgeladen ist.`}
              </span>
              <span className="knopfreihe">
                <button type="button" className="knopf haupt klein" disabled={laeuft} onClick={() => bestaetigt(frage)}>
                  <KnopfInhalt laedt={laeuft} ladetext={frage === "datei" ? "Wird erzeugt…" : "Wird vermerkt…"}>
                    {frage === "datei" ? "Ja, Bankdatei erzeugen" : "Ja, eingereicht"}
                  </KnopfInhalt>
                </button>
                <button type="button" className="knopf leise klein" disabled={laeuft} onClick={() => setFrage(null)}>
                  Abbrechen
                </button>
              </span>
            </Rueckfrage>
          )}
          {offen && (
            <p className="ez-fuss">Wer nicht mitgezogen werden soll, nimmst du unten bei „Je Mitglied“ heraus, bevor du die Datei erstellst.</p>
          )}
        </aside>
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
          <button data-laden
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

      {auswahl && !offen && (
        <FensterKnopf
          titel="Rücklastschrift erfassen"
          unterzeile={`${auswahl.payer_name} · ${formatCents(auswahl.amount_cents)}`}
          offen
          onSchliessen={() => setGewaehlt(null)}
        >
          <p className="unterzeile">
            Der Grund geht unverändert an das Mitglied – „Konto nicht gedeckt" und
            „Widerspruch" führen zu ganz verschiedenen nächsten Schritten.
            {auswahl.result === "settled" ? " Der Einzug ist abgeschlossen; die Forderungen stehen danach wieder offen." : ""}
          </p>
          <div className="formraster">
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
          <button data-laden
            type="button"
            className="knopf gefahr block gross"
            disabled={laeuft || grund.trim() === ""}
            onClick={() =>
              starte(async () => {
                const e = await ruecklaeuferErfassen({
                  kennung: auswahl.end_to_end_id,
                  grund,
                  am: null,
                  batchId: lauf.id,
                });
                melde(e);
                if (e.ok) setGewaehlt(null);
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
