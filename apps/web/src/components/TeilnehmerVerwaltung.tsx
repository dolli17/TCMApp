"use client";

import { useRouter } from "next/navigation";
import { useState, useTransition } from "react";
import { eventTagKurz, formatCents, stundenText, type EventRegistrationStatus } from "@tcm/core";
import {
  anwesenheitSetzen, stundenGutschreiben, teilnahmeAbmelden, teilnahmeAendern, teilnehmerHinzufuegen,
} from "@/app/admin/veranstaltungen/aktionen";
import { Rueckmeldung } from "@/components/Rueckmeldung";

export interface TeilnehmerZeileVoll {
  registration_id: string;
  member_id: string;
  member_name: string;
  companions: number;
  note: string | null;
  status: EventRegistrationStatus;
  attended: boolean;
  registered_at: string;
  waitlisted_at: string | null;
  cancelled_at: string | null;
  charge_cents: number | null;
  charge_gesperrt: boolean;
  /** Stand der Forderung: open, notified, submitted, settled, returned … */
  charge_status?: string | null;
  gutgeschrieben: boolean;
}

/**
 * Die Teilnehmer einer Veranstaltung mit allem, was der Vorstand korrigiert
 * (Entwurf AdminDetail): Begleitpersonen und Bemerkung ändern, abmelden, von
 * der Warteliste holen, jemanden nachtragen, Anwesende abhaken und beim
 * Arbeitsdienst die Stunden gutschreiben.
 *
 * Jede Korrektur zieht die Forderung in der Kasse mit; steckt sie schon in
 * einem Einzug, lehnt die Datenbank ab und die Meldung sagt es.
 */
export function TeilnehmerVerwaltung({
  eventId, zeilen, mitglieder, begonnen, abgesagt, mitBegleitung, mitGebuehr, stunden,
}: {
  eventId: string;
  zeilen: TeilnehmerZeileVoll[];
  mitglieder: { id: string; name: string }[];
  begonnen: boolean;
  abgesagt: boolean;
  mitBegleitung: boolean;
  mitGebuehr: boolean;
  /** Stunden je Teilnahme beim Arbeitsdienst, sonst null */
  stunden: number | null;
}) {
  const router = useRouter();
  const [meldung, setMeldung] = useState<{ ok: boolean; text: string } | null>(null);
  const [bearbeiten, setBearbeiten] = useState<{ id: string; begleitung: string; bemerkung: string } | null>(null);
  const [abmelden, setAbmelden] = useState<string | null>(null);
  const [name, setName] = useState("");
  const [begleitung, setBegleitung] = useState("0");
  const [bemerkung, setBemerkung] = useState("");
  const [da, setDa] = useState<Record<string, boolean>>({});
  const [laeuft, starte] = useTransition();

  const angemeldet = zeilen.filter((z) => z.status === "registered");
  const offeneStunden = angemeldet.filter((z) => z.attended && !z.gutgeschrieben).length;
  const schon = new Set(zeilen.filter((z) => z.status !== "cancelled").map((z) => z.member_id));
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

  function hinzufuegen() {
    const m = waehlbar.find((x) => x.name === name.trim());
    if (!m) {
      setMeldung({ ok: false, text: "Bitte ein Mitglied aus der Liste wählen." });
      return;
    }
    tue(
      () => teilnehmerHinzufuegen({
        eventId, mitgliedId: m.id, begleitpersonen: Number(begleitung) || 0, bemerkung,
      }),
      () => { setName(""); setBegleitung("0"); setBemerkung(""); },
    );
  }

  function seit(z: TeilnehmerZeileVoll): string {
    if (z.status === "cancelled") return `abgemeldet ${z.cancelled_at ? eventTagKurz(z.cancelled_at) : ""}`;
    if (z.status === "waitlisted") return `Warteliste seit ${eventTagKurz(z.waitlisted_at ?? z.registered_at)}`;
    return eventTagKurz(z.registered_at);
  }

  function betrag(z: TeilnehmerZeileVoll): string {
    if (z.charge_cents != null) {
      return `${formatCents(z.charge_cents)}${z.charge_gesperrt ? " · im Einzug" : ""}`;
    }
    if (!mitGebuehr) return "–";
    if (z.status === "cancelled") return "Forderung gelöscht";
    if (z.status === "waitlisted") return "erst beim Nachrücken";
    return "–";
  }

  const [reiter, setReiter] = useState<EventRegistrationStatus>("registered");
  const [suche, setSuche] = useState("");
  const zahl = (s: EventRegistrationStatus) => zeilen.filter((z) => z.status === s).length;
  const sichtbar = zeilen.filter((z) => z.status === reiter && z.member_name.toLowerCase().includes(suche.trim().toLowerCase()));
  const kuerzel = (n: string) => {
    const [nach, vor] = n.split(",").map((x) => x.trim());
    return `${(vor ?? "").charAt(0)}${(nach ?? "").charAt(0)}`.toUpperCase();
  };
  const anzeigeName = (n: string) => {
    const [nach, vor] = n.split(",").map((x) => x.trim());
    return vor ? `${vor} ${nach}` : n;
  };
  function zahlung(z: TeilnehmerZeileVoll): { text: string; ton: string } | null {
    if (z.charge_cents == null) {
      const b = betrag(z);
      return b === "–" ? null : { text: b, ton: "grau" };
    }
    const geld = formatCents(z.charge_cents).replace(",00", "");
    switch (z.charge_status) {
      case "settled": return { text: `${geld} bezahlt`, ton: "gruen" };
      case "notified": return { text: `${geld} angekündigt`, ton: "blau" };
      case "submitted": return { text: `${geld} im Einzug`, ton: "blau" };
      case "returned": return { text: `${geld} zurückgebucht`, ton: "rot" };
      default: return { text: `${geld} offen`, ton: "gelb" };
    }
  }

  return (
    <section className="va-karte teilnehmer" aria-labelledby="h-tn">
      <div className="tn-kopf">
        <h2 id="h-tn">Teilnehmer</h2>
        <nav className="serien-reiter" aria-label="Teilnehmer filtern">
          {([["registered", "Angemeldet"], ["waitlisted", "Warteliste"], ["cancelled", "Abgemeldet"]] as const).map(([s, l]) => (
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
            const imBearbeiten = bearbeiten?.id === z.registration_id;
            const geld = zahlung(z);
            return (
              <li key={z.registration_id} className={z.status === "cancelled" ? "abgemeldet" : z.status === "waitlisted" ? "wartend" : undefined}>
                <span className="avatar" aria-hidden="true">{kuerzel(z.member_name)}</span>
                <span className="tn-name">
                  <b>{anzeigeName(z.member_name)}</b>
                  <small>{z.status === "registered" ? `angemeldet ${seit(z)}` : seit(z)}</small>
                </span>
                <span className="tn-mit">
                  {imBearbeiten ? (
                    <span className="tn-bearbeiten">
                      {mitBegleitung && (
                        <input
                          className="klein-zahl" inputMode="numeric" value={bearbeiten.begleitung}
                          aria-label={`Begleitpersonen von ${z.member_name}`}
                          onChange={(e) => setBearbeiten({ ...bearbeiten, begleitung: e.target.value })}
                        />
                      )}
                      <input
                        value={bearbeiten.bemerkung} maxLength={500} placeholder="Bemerkung"
                        aria-label={`Bemerkung von ${z.member_name}`}
                        onChange={(e) => setBearbeiten({ ...bearbeiten, bemerkung: e.target.value })}
                      />
                    </span>
                  ) : (
                    [z.companions > 0 ? `+${z.companions} Begleitung` : null, z.note].filter(Boolean).join(" · ") || "–"
                  )}
                </span>
                <span className="tn-geld">
                  {geld && <span className={`statusmarke ${geld.ton}`}>{geld.text}</span>}
                  {z.status === "registered" && begonnen && !abgesagt && (
                    <label className="tn-da">
                      <input
                        type="checkbox"
                        checked={da[z.registration_id] ?? z.attended}
                        disabled={laeuft || z.gutgeschrieben}
                        aria-label={`${z.member_name} war da`}
                        onChange={(e) => {
                          const an = e.target.checked;
                          setDa((alt) => ({ ...alt, [z.registration_id]: an }));
                          tue(
                            () => anwesenheitSetzen(eventId, z.registration_id, an),
                            undefined,
                            () => setDa((alt) => ({ ...alt, [z.registration_id]: !an })),
                          );
                        }}
                      />
                      da{z.gutgeschrieben ? " · Std. ✓" : ""}
                    </label>
                  )}
                  {!(z.status === "registered" && begonnen && !abgesagt) && z.attended && <small className="leise">war da</small>}
                </span>
                <span className="zeilen-knoepfe">
                  {abgesagt || z.status === "cancelled" ? null : imBearbeiten ? (
                    <>
                      <button data-laden
                        type="button" className="knopf klein" disabled={laeuft}
                        onClick={() => tue(
                          () => teilnahmeAendern({
                            eventId, anmeldungId: z.registration_id,
                            begleitpersonen: Number(bearbeiten.begleitung) || 0, bemerkung: bearbeiten.bemerkung,
                          }),
                          () => setBearbeiten(null),
                        )}
                      >
                        Sichern
                      </button>
                      <button type="button" className="knopf leise klein" onClick={() => setBearbeiten(null)}>Abbrechen</button>
                    </>
                  ) : abmelden === z.registration_id ? (
                    <>
                      <button data-laden
                        type="button" className="knopf gefahr klein" disabled={laeuft}
                        onClick={() => tue(() => teilnahmeAbmelden(eventId, z.registration_id), () => setAbmelden(null))}
                      >
                        Ja, abmelden
                      </button>
                      <button type="button" className="knopf leise klein" onClick={() => setAbmelden(null)}>Nein</button>
                    </>
                  ) : (
                    <details className="mehr-menue">
                      <summary aria-label={`Aktionen für ${z.member_name}`}><span aria-hidden="true">···</span></summary>
                      <div role="menu">
                        {z.status === "waitlisted" && (
                          <button data-laden
                            type="button" role="menuitem" disabled={laeuft}
                            onClick={() => tue(() => teilnehmerHinzufuegen({
                              eventId, mitgliedId: z.member_id, begleitpersonen: z.companions, bemerkung: z.note ?? "",
                            }))}
                          >
                            Aufnehmen
                          </button>
                        )}
                        <button data-laden
                          type="button" role="menuitem" disabled={laeuft}
                          aria-label={`${z.member_name} ändern`}
                          onClick={() => setBearbeiten({ id: z.registration_id, begleitung: String(z.companions), bemerkung: z.note ?? "" })}
                        >
                          Ändern
                        </button>
                        <button data-laden
                          type="button" role="menuitem" className="gefahr" disabled={laeuft}
                          aria-label={`${z.member_name} abmelden`}
                          onClick={() => setAbmelden(z.registration_id)}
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

      {!abgesagt && (
        <form
          id="nachtragen"
          className="teilnehmer-hinzu"
          onSubmit={(e) => { e.preventDefault(); hinzufuegen(); }}
          aria-label="Teilnehmer nachtragen"
        >
          <label className="breit">
            <span>Mitglied nachtragen</span>
            <input list="event-mitglieder" value={name} onChange={(e) => setName(e.target.value)} placeholder="Name" />
            <datalist id="event-mitglieder">
              {waehlbar.map((m) => <option key={m.id} value={m.name} />)}
            </datalist>
          </label>
          {mitBegleitung && (
            <label>
              <span>Begleitpersonen</span>
              <input inputMode="numeric" value={begleitung} onChange={(e) => setBegleitung(e.target.value)} />
            </label>
          )}
          <label>
            <span>Bemerkung</span>
            <input value={bemerkung} onChange={(e) => setBemerkung(e.target.value)} maxLength={500} />
          </label>
          <button data-laden type="submit" className="knopf haupt" disabled={laeuft}>Anmelden</button>
          <small className="unterzeile">
            Der Vorstand darf auch nach dem Anmeldeschluss und über die Plätze hinaus nachtragen.
          </small>
        </form>
      )}

      {stunden != null && !abgesagt && (
        <div className="stunden-gutschreiben">
          <div>
            <b>Stunden gutschreiben</b>
            <span className="unterzeile">
              {begonnen
                ? offeneStunden > 0
                  ? `${offeneStunden} ${offeneStunden === 1 ? "Anwesender" : "Anwesende"} × ${stundenText(stunden)} Std. Die Stunden landen bestätigt im Arbeitsdienst.`
                  : angemeldet.some((z) => z.attended)
                    ? "Alle Anwesenden haben ihre Stunden. Wer noch abgehakt wird, kann danach gutgeschrieben werden."
                    : "Erst die Anwesenden in der Spalte „Da“ abhaken."
                : "Möglich, sobald der Arbeitsdienst begonnen hat."}
            </span>
          </div>
          <button data-laden
            type="button" className="knopf haupt" disabled={laeuft || !begonnen || offeneStunden === 0}
            onClick={() => tue(() => stundenGutschreiben(eventId))}
          >
            Stunden gutschreiben
          </button>
        </div>
      )}
    </section>
  );
}
