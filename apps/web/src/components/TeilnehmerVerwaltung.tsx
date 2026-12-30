"use client";

import { useRouter } from "next/navigation";
import { useRef, useState, useTransition } from "react";
import {
  eventTagKurz, FORDERUNGSSTAND, formatCents, stundenText, type EventRegistrationStatus, type TeilnehmerZeile,
} from "@tcm/core";
import {
  teilnahmeAbmelden, teilnahmeAendern, teilnahmeBestaetigen, teilnehmerHinzufuegen, veranstaltungNeuLaden,
} from "@/app/admin/veranstaltungen/aktionen";
import { KnopfInhalt } from "@/components/KnopfInhalt";
import { Rueckmeldung } from "@/components/Rueckmeldung";
import { useAbschluss, useGehalten } from "@/lib/abschluss";
import { mitNeuemStand } from "@/lib/finanzen";

/**
 * Die Teilnehmer einer Veranstaltung mit allem, was der Vorstand korrigiert
 * (Entwurf AdminDetail): Begleitpersonen und Bemerkung ändern, abmelden, von
 * der Warteliste holen, jemanden nachtragen und beim Arbeitseinsatz die
 * Teilnahme bestätigen (damit stehen die Stunden im Arbeitsdienst).
 *
 * Gebühren entstehen erst nach dem Anmeldeschluss. Danach zieht jede
 * Korrektur die Forderung mit; steckt sie schon in einem Einzug, lehnt die
 * Datenbank ab und die Meldung sagt es.
 */
export function TeilnehmerVerwaltung({ veranstaltungId, ...neu }: {
  veranstaltungId: string;
  /** veranstaltung_teilnehmer() */
  zeilen: TeilnehmerZeile[];
  mitglieder: { id: string; name: string }[];
  begonnen: boolean;
  abgesagt: boolean;
  mitBegleitung: boolean;
  mitGebuehr: boolean;
  /** Ein Arbeitseinsatz: nur dort wird die Teilnahme bestätigt. */
  arbeitseinsatz: boolean;
  /** Stunden je Teilnahme beim Arbeitseinsatz, sonst null (auch ohne Stunden bestätigbar) */
  stunden: number | null;
}) {
  const router = useRouter();
  /** Mitglied nachtragen. Bis der Haken stand, bleibt die Liste darüber, wie sie war: Sonst rutschte der Knopf weg. */
  const nachtrag = useAbschluss("Teilnehmer nachtragen");
  const {
    zeilen, mitglieder, begonnen, abgesagt, mitBegleitung, mitGebuehr, arbeitseinsatz, stunden,
  } = useGehalten(neu, nachtrag.meldung);
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [bearbeiten, setBearbeiten] = useState<{ id: string; begleitung: string; bemerkung: string } | null>(null);
  const [abmelden, setAbmelden] = useState<string | null>(null);
  const [name, setName] = useState("");
  const [begleitung, setBegleitung] = useState("0");
  const begleitungsfeld = mitBegleitung || Number(begleitung) !== 0; // sonst ließe es sich nach einem Nein nicht mehr auf 0 stellen
  /** Wen der letzte Versuch meinte. Ist er schon eingetragen oder kein Mitglied mehr, träfe derselbe Name sonst jemand anderen, der auch so heißt. */
  const gemeint = useRef("");
  const [bemerkung, setBemerkung] = useState("");
  const [da, setDa] = useState<Record<string, boolean>>({});
  // Eingegebene Stunden je Anmeldung; ohne Eingabe die bestätigten bzw. die des Einsatzes.
  const [stdEingabe, setStdEingabe] = useState<Record<string, string>>({});
  const [zeileLaeuft, starte] = useTransition();
  const laeuft = zeileLaeuft || nachtrag.laeuft;

  const angemeldet = zeilen.filter((z) => z.stand === "angemeldet");
  const offenBestaetigt = angemeldet.filter((z) => !z.bestaetigt_am).length;
  const schon = new Set(zeilen.filter((z) => z.stand !== "abgemeldet").map((z) => z.person_id));
  const waehlbar = mitglieder.filter((m) => !schon.has(m.id));

  function tue(
    aktion: () => Promise<{ ok: boolean; meldung: string }>,
    danach?: () => void,
    fehlgeschlagen?: () => void,
  ) {
    starte(async () => {
      const e = await aktion();
      setMeldung({ ok: e.ok, text: e.meldung });
      if (e.ok) {
        danach?.();
        router.refresh();
      } else {
        fehlgeschlagen?.();
      }
    });
  }

  /** Vorbelegung des Stundenfelds: schon bestätigte Stunden, sonst die des Einsatzes. */
  function stdVorgabe(z: TeilnehmerZeile): string {
    const n = z.bestaetigt_am && z.stunden != null ? z.stunden : stunden;
    return n == null ? "" : String(n).replace(".", ",");
  }

  /** Die Eingabe als Zahl; leer heißt „die des Einsatzes“, keine Zahl heißt null. */
  function stdLesen(text: string): number | undefined | null {
    const t = text.trim();
    if (!t) return undefined;
    // Arbeitsstunden sind ganze Stunden (Teil 21, S5).
    const n = Number(t.replace(",", "."));
    return Number.isInteger(n) && n >= 1 ? n : null;
  }

  function bestaetigen(z: TeilnehmerZeile, an: boolean, berichtigen = false) {
    const std = stdLesen(stdEingabe[z.anmeldung_id] ?? stdVorgabe(z));
    if (an && std === null) {
      setMeldung({ ok: false, text: "Arbeitsstunden sind immer ganze Stunden." });
      return;
    }
    if (!berichtigen) setDa((alt) => ({ ...alt, [z.anmeldung_id]: an }));
    tue(
      () => teilnahmeBestaetigen(veranstaltungId, z.anmeldung_id, an, std ?? undefined, berichtigen),
      () => setStdEingabe((alt) => {
        const { [z.anmeldung_id]: _weg, ...rest } = alt;
        return rest;
      }),
      berichtigen ? undefined : () => setDa((alt) => ({ ...alt, [z.anmeldung_id]: !an })),
    );
  }

  function hinzufuegen() {
    const gleiche = mitglieder.filter((x) => x.name === name.trim());
    const m = gleiche.find((x) => (gemeint.current ? x.id === gemeint.current : !schon.has(x.id)));
    if (!m || schon.has(m.id)) {
      const weg = !m && !!gemeint.current && gleiche.length > 0; // da ist nur noch jemand, der auch so heißt
      if (weg) setName("");
      nachtrag.setMeldung({ ok: false, text: weg
        ? `${anzeigeName(name.trim())} steht nicht mehr zur Wahl. Bitte wähle das Mitglied neu aus der Liste.`
        : gleiche.length ? `${anzeigeName(name.trim())} steht schon in der Liste.` : "Bitte ein Mitglied aus der Liste wählen." });
      return;
    }
    gemeint.current = m.id;
    nachtrag.abschicken(async () => {
      const e = await mitNeuemStand(
        teilnehmerHinzufuegen({ veranstaltungId, personId: m.id, begleitpersonen: Number(begleitung) || 0, bemerkung }),
        "Steht der Name in der Liste, ist die Anmeldung da. Ein zweiter Versuch meldet niemanden doppelt an.",
        true, () => veranstaltungNeuLaden(veranstaltungId),
      );
      return { ...e, meldung: `${anzeigeName(m.name)}: ${e.meldung}` };
    }, () => { setMeldung(null); setName(""); setBegleitung("0"); setBemerkung(""); });
  }

  function seit(z: TeilnehmerZeile): string {
    if (z.stand === "abgemeldet") return `abgemeldet ${z.abgemeldet_am ? eventTagKurz(z.abgemeldet_am) : ""}`;
    if (z.stand === "wartend") return `Warteliste seit ${eventTagKurz(z.wartend_seit ?? z.angemeldet_am)}`;
    return eventTagKurz(z.angemeldet_am);
  }

  const [reiter, setReiter] = useState<EventRegistrationStatus>("angemeldet");
  const [suche, setSuche] = useState("");
  const zahl = (s: EventRegistrationStatus) => zeilen.filter((z) => z.stand === s).length;
  const sichtbar = zeilen.filter((z) => z.stand === reiter && z.name.toLowerCase().includes(suche.trim().toLowerCase()));
  const kuerzel = (n: string) => {
    const [nach, vor] = n.split(",").map((x) => x.trim());
    return `${(vor ?? "").charAt(0)}${(nach ?? "").charAt(0)}`.toUpperCase();
  };
  const anzeigeName = (n: string) => {
    const [nach, vor] = n.split(",").map((x) => x.trim());
    return vor ? `${vor} ${nach}` : n;
  };
  /** Die Gebühr mit dem Stand der Forderung (FORDERUNGSSTAND); vor dem Lauf gibt es noch keine. */
  function zahlung(z: TeilnehmerZeile): { text: string; ton: string } | null {
    if (z.forderung_cent == null || !z.forderung_stand) {
      if (!mitGebuehr || z.stand !== "angemeldet") return null;
      return { text: "nach dem Anmeldeschluss", ton: "grau" };
    }
    const geld = formatCents(z.forderung_cent);
    const stand = FORDERUNGSSTAND[z.forderung_stand as keyof typeof FORDERUNGSSTAND];
    // gold ist im Web "deins" und keine Marke: offen wird gelb.
    const ton = stand?.ton === "gold" ? "gelb" : stand?.ton ?? "grau";
    return { text: `${geld} ${(stand?.bezeichnung ?? z.forderung_stand).toLowerCase()}`, ton };
  }

  return (
    // Kein <section>: Beim Nachtragen soll nur das Formular ruhen (stilllegen), nicht auch Suche und Liste.
    <div role="region" className="va-karte teilnehmer" aria-labelledby="h-tn">
      <div className="tn-kopf">
        <h2 id="h-tn">Teilnehmer</h2>
        <nav className="serien-reiter" aria-label="Teilnehmer filtern">
          {([["angemeldet", "Angemeldet"], ["wartend", "Warteliste"], ["abgemeldet", "Abgemeldet"]] as const).map(([s, l]) => (
            <button key={s} type="button" aria-current={reiter === s ? "page" : undefined} onClick={() => setReiter(s)}>
              {l} <span>{zahl(s)}</span>
            </button>
          ))}
        </nav>
        <label className="tn-suche">
          <svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path d="M11 18a7 7 0 1 0 0-14 7 7 0 0 0 0 14zM20 20l-4-4" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" /></svg>
          <input value={suche} onChange={(e) => setSuche(e.target.value)} placeholder="Name" aria-label="Teilnehmer suchen" />
        </label>
      </div>
      <p className="tn-hinweis">Mitglieder sehen nur die Anzahl, nicht die Namen.</p>

      {meldung && (
        <Rueckmeldung meldung={meldung} />
      )}

      {sichtbar.length === 0 ? (
        <p className="leer-klein">{zeilen.length === 0 ? "Noch niemand angemeldet." : "Hier steht niemand."}</p>
      ) : (
        <ul className="tn-liste teilnehmer-tabelle" aria-label="Teilnehmer">
          {sichtbar.map((z) => {
            const imBearbeiten = bearbeiten?.id === z.anmeldung_id;
            const geld = zahlung(z);
            return (
              <li key={z.anmeldung_id} className={z.stand === "abgemeldet" ? "abgemeldet" : z.stand === "wartend" ? "wartend" : undefined}>
                <span className="avatar" aria-hidden="true">{kuerzel(z.name)}</span>
                <span className="tn-name">
                  <b>{anzeigeName(z.name)}</b>
                  <small>{z.stand === "angemeldet" ? `angemeldet ${seit(z)}` : seit(z)}</small>
                </span>
                <span className={imBearbeiten ? "tn-mit kasten-felder" : "tn-mit"}>
                  {imBearbeiten ? (
                    <span className="tn-bearbeiten formraster">
                      {mitBegleitung && (
                        <label className="halb">
                          <span>Begleitpersonen</span>
                          <input
                            placeholder=" "
                            inputMode="numeric" value={bearbeiten.begleitung}
                            aria-label={`Begleitpersonen von ${z.name}`}
                            onChange={(e) => setBearbeiten({ ...bearbeiten, begleitung: e.target.value })}
                          />
                        </label>
                      )}
                      <label className={mitBegleitung ? "halb" : undefined}>
                        <span>Bemerkung</span>
                        <input
                          placeholder=" "
                          value={bearbeiten.bemerkung} maxLength={500}
                          aria-label={`Bemerkung von ${z.name}`}
                          onChange={(e) => setBearbeiten({ ...bearbeiten, bemerkung: e.target.value })}
                        />
                      </label>
                    </span>
                  ) : (
                    [z.begleitpersonen > 0 ? `+${z.begleitpersonen} Begleitung` : null, z.bemerkung].filter(Boolean).join(" · ") || "–"
                  )}
                </span>
                <span className="tn-geld">
                  {geld && <span className={`statusmarke ${geld.ton}`}>{geld.text}</span>}
                  {arbeitseinsatz && z.stand === "angemeldet" && begonnen && !abgesagt && (() => {
                    const eingabe = stdEingabe[z.anmeldung_id] ?? stdVorgabe(z);
                    const geaendert = Boolean(z.bestaetigt_am) && eingabe !== stdVorgabe(z);
                    return (
                      <span className="tn-da">
                        <label>
                          <input
                            type="checkbox"
                            checked={da[z.anmeldung_id] ?? Boolean(z.bestaetigt_am)}
                            disabled={laeuft}
                            aria-label={`Teilnahme von ${z.name} bestätigen`}
                            onChange={(e) => bestaetigen(z, e.target.checked)}
                          />
                          da
                        </label>
                        <input
                          className="klein-zahl" type="number" min={1} max={24} step={1} inputMode="numeric" value={eingabe} disabled={laeuft}
                          aria-label={`Stunden von ${z.name}`}
                          onChange={(e) => setStdEingabe((alt) => ({ ...alt, [z.anmeldung_id]: e.target.value }))}
                          onKeyDown={(e) => {
                            if (e.key === "Enter" && geaendert) { e.preventDefault(); bestaetigen(z, true, true); }
                          }}
                        />
                        <span aria-hidden="true">Std.</span>
                        {geaendert && (
                          <button data-laden type="button" className="knopf klein" disabled={laeuft}
                            onClick={() => bestaetigen(z, true, true)}>
                            Sichern
                          </button>
                        )}
                      </span>
                    );
                  })()}
                  {!(arbeitseinsatz && z.stand === "angemeldet" && begonnen && !abgesagt) && z.bestaetigt_am && <small className="leise">war da</small>}
                </span>
                <span className="zeilen-knoepfe">
                  {abgesagt || z.stand === "abgemeldet" ? null : imBearbeiten ? (
                    <>
                      <button data-laden
                        type="button" className="knopf klein" disabled={laeuft}
                        onClick={() => tue(
                          () => teilnahmeAendern({
                            veranstaltungId, anmeldungId: z.anmeldung_id,
                            begleitpersonen: Number(bearbeiten.begleitung) || 0, bemerkung: bearbeiten.bemerkung,
                          }),
                          () => setBearbeiten(null),
                        )}
                      >
                        Sichern
                      </button>
                      <button type="button" className="knopf leise klein" onClick={() => setBearbeiten(null)}>Abbrechen</button>
                    </>
                  ) : abmelden === z.anmeldung_id ? (
                    <>
                      <button data-laden
                        type="button" className="knopf gefahr klein" disabled={laeuft}
                        onClick={() => tue(() => teilnahmeAbmelden(veranstaltungId, z.anmeldung_id), () => setAbmelden(null))}
                      >
                        Ja, abmelden
                      </button>
                      <button type="button" className="knopf leise klein" onClick={() => setAbmelden(null)}>Nein</button>
                    </>
                  ) : (
                    <details className="mehr-menue">
                      <summary aria-label={`Aktionen für ${z.name}`}><span aria-hidden="true">···</span></summary>
                      <div role="menu">
                        {z.stand === "wartend" && (
                          <button data-laden
                            type="button" role="menuitem" disabled={laeuft}
                            onClick={() => tue(() => teilnehmerHinzufuegen({
                              veranstaltungId, personId: z.person_id, begleitpersonen: z.begleitpersonen, bemerkung: z.bemerkung ?? "",
                            }))}
                          >
                            Aufnehmen
                          </button>
                        )}
                        <button data-laden
                          type="button" role="menuitem" disabled={laeuft}
                          aria-label={`${z.name} ändern`}
                          onClick={() => setBearbeiten({ id: z.anmeldung_id, begleitung: String(z.begleitpersonen), bemerkung: z.bemerkung ?? "" })}
                        >
                          Ändern
                        </button>
                        <button data-laden
                          type="button" role="menuitem" className="gefahr" disabled={laeuft}
                          aria-label={`${z.name} abmelden`}
                          onClick={() => setAbmelden(z.anmeldung_id)}
                        >
                          Abmelden
                        </button>
                      </div>
                    </details>
                  )}
                </span>
              </li>
            );
          })}
        </ul>
      )}

      {(!abgesagt || nachtrag.meldung) && (
        <form
          id="nachtragen"
          className="teilnehmer-hinzu kasten-felder"
          onSubmit={(e) => { e.preventDefault(); hinzufuegen(); }}
          aria-label="Teilnehmer nachtragen"
        >
          {nachtrag.meldung && <Rueckmeldung meldung={nachtrag.meldung} />}
          <div className="formraster">
            <label className={begleitungsfeld ? undefined : "halb"}>
              <span>Mitglied nachtragen</span>
              <input list="event-mitglieder" value={name} onChange={(e) => { if (e.target.value.trim() !== name.trim()) gemeint.current = ""; setName(e.target.value); }} placeholder=" " />
              <datalist id="event-mitglieder">
                {waehlbar.map((m) => <option key={m.id} value={m.name} />)}
              </datalist>
            </label>
            {begleitungsfeld && (
              <label className="halb">
                <span>Begleitpersonen</span>
                <input placeholder=" " inputMode="numeric" value={begleitung} onChange={(e) => setBegleitung(e.target.value)} />
              </label>
            )}
            <label className="halb">
              <span>Bemerkung</span>
              <input placeholder=" " value={bemerkung} onChange={(e) => setBemerkung(e.target.value)} maxLength={500} />
            </label>
          </div>
          <button type="submit" className="knopf haupt" disabled={laeuft}>
            <KnopfInhalt laedt={nachtrag.laeuft} erfolg={nachtrag.meldung} ladetext="Wird angemeldet…">Anmelden</KnopfInhalt>
          </button>
          <small className="unterzeile">
            Der Vorstand darf auch nach dem Anmeldeschluss und über die Plätze hinaus nachtragen.
          </small>
        </form>
      )}

      {arbeitseinsatz && !abgesagt && (
        <div className="stunden-gutschreiben">
          <div>
            <b>Teilnahme bestätigen</b>
            <span className="unterzeile">
              {begonnen
                ? offenBestaetigt > 0
                  ? `${offenBestaetigt} ${offenBestaetigt === 1 ? "Anmeldung" : "Anmeldungen"} noch ohne Bestätigung. Mit dem Haken bei „da“ stehen die Stunden aus dem Feld daneben im Arbeitsdienst${stunden != null ? `, vorbelegt mit ${stundenText(stunden)} Std.` : ""}. Bestätigte Stunden lassen sich dort berichtigen.`
                  : angemeldet.length > 0
                    ? "Alle Angemeldeten sind bestätigt."
                    : "Niemand ist angemeldet."
                : "Möglich, sobald der Arbeitseinsatz begonnen hat."}
            </span>
          </div>
        </div>
      )}
    </div>
  );
}
