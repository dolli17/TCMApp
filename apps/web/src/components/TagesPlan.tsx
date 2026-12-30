"use client";

import { useSearchParams } from "next/navigation";
import { useEffect, useLayoutEffect, useReducer, useRef, useState, type ComponentProps, type MouseEvent, type ReactNode } from "react";
import { berlinDay, translateDbError } from "@tcm/core";
import { finanzenNeuLaden } from "@/app/admin/finanzen/aktionen";
import { Belegungsplan, Legende } from "@/components/Belegungsplan";
import { Fehlerzustand } from "@/components/Fehlerzustand";
import { meldungZeigen } from "@/components/Rueckmeldung";
import { TagImBlick } from "@/components/TagImBlick";
import { onRouterTransitionStart } from "@/instrumentation-client";
import { createClient } from "@/lib/supabase/client";
import { andereEigene, ereignisAus, FRISCH_MS, Tagesplaene, verschiebe, type Ereignis } from "@/lib/tagesplaene";

/** Höchstens so oft laden Ereignisse den Plan nach: Eine Serie mit sechzig Terminen löst sechzig aus. */
const DROSSEL_MS = 1000;
/** So lange gilt, was mit der Seite kam: Plätze, Regeln, Arten, Verzeichnis, Kontingent und „stehen an“. */
const SEITE_MS = 5 * 60_000;

/** Die Serverzeit der neuesten Seite, die dieser Reiter gezeigt hat. */
let neuesteSeite = "";
let kanalNr = 0;

const tagDerAdresse = () => new URLSearchParams(window.location.search).get("tag");

async function tagHolen(tag: string) {
  const { data, error } = await createClient().rpc("tagesplan", { p_tag: tag });
  return error || !data ? translateDbError(error) : data;
}

type Plan = ComponentProps<typeof Belegungsplan>;

/**
 * Der Belegungsplan mit der Wahl des Tages, für Mitglieder und Verwaltung.
 *
 * Die Seite bringt den ersten Tag mit. Danach holt der Browser nur noch den Tagesplan (Tagesplaene): Ein bekannter Tag
 * steht sofort da und wird still aufgefrischt, die Tage daneben liegen schon bereit. Ein unbekannter erscheint, sobald
 * er da ist, bis dahin bleibt der bisherige stehen. Die Adresse wechselt mit, ohne die Seite neu zu laden.
 *
 * Realtime hält alle gemerkten Tage aktuell. Nach dem Aufwachen und nach einer Unterbrechung gilt keiner mehr. Alles
 * andere auf der Seite kommt neu nach jeder eigenen Aktion, nach fünf Minuten und wenn der Plan andere eigene Termine
 * zeigt als `meine`.
 */
export function TagesPlan({ heute: heuteServer, meine, children, ...plan }: Plan & {
  heute: string;
  /** Aus meine_buchungen; ohne wird nicht verglichen. */
  meine?: { belegung_id: string; beginn: string; ende: string }[];
  /** Zwischen der Datumsleiste und dem Plan */
  children?: ReactNode;
}) {
  const { datum, jetzt, verwaltung } = plan, pfad = verwaltung ? "/admin/plaetze" : "/plan";
  const [, zeichne] = useReducer((n: number) => n + 1, 0);
  // Um Mitternacht springt nichts von selbst um, erst beim nächsten Klick, beim Zurückkommen oder mit der neuen Seite.
  const [heuteHier, setHeute] = useState(heuteServer);
  const heute = heuteHier > heuteServer ? heuteHier : heuteServer;
  const adresse = useSearchParams().get("tag");
  /**
   * Beim Zurückblättern holt Next oft erst die ganze Seite, und während einer eigenen Aktion hält React sie zurück: Erst
   * danach meldet Next die neue Adresse. So lange gilt diese, außer es geht vorher woanders hin.
   */
  const [unterwegs, setUnterwegs] = useState<{ von: string | null; auf: string | null } | null>(null);
  useEffect(() => {
    if (unterwegs && (adresse !== unterwegs.von || tagDerAdresse() !== unterwegs.auf)) setUnterwegs(null);
  });
  const parameter = unterwegs?.von === adresse ? unterwegs.auf : adresse;
  const ziel = parameter && /^\d{4}-\d{2}-\d{2}$/.test(parameter) ? parameter : heute;

  /** Next zeigt beim Zurückblättern die alte Seite noch einmal. */
  const [alteSeite] = useState(() => jetzt <= neuesteSeite);
  const seiteUm = useRef(alteSeite ? 0 : Date.now());
  /** Seit wann eine neue Seite unterwegs ist: selbst geholt, oder als Antwort auf eine eigene Aktion. */
  const geholt = useRef(0);
  const vorgang = useRef(0);
  const beendet = useRef(false);
  /** Wie oft hier schon der Tag wechselte. */
  const wechsel = useRef(0);
  const gemeldet = useRef("");
  const seiteHolen = async (hoechstens = 0) => {
    if (Date.now() - seiteUm.current < hoechstens) return;
    seiteUm.current = Date.now();
    geholt.current ||= Date.now();
    const vorher = wechsel.current, kam = await finanzenNeuLaden().catch(() => false);
    if (beendet.current) return;
    // Wechselt derweil der Tag, verwirft Next die Seite.
    if (wechsel.current > vorher) return void seiteHolen();
    if (!kam) { seiteUm.current = geholt.current = 0; gemeldet.current = ""; }
  };

  const aktuell = useRef({ meine, heute, ziel, adresse });
  const [plaene] = useState(() => new Tagesplaene(tagHolen, (tag, antwort) => {
    zeichne();
    const { meine: m, heute: h } = aktuell.current;
    if (beendet.current || !antwort || !m || tag < h || !andereEigene(tag, antwort, m)) return;
    // Je Abweichung einmal: Bleibt sie danach bestehen, hilft auch die nächste Seite nicht.
    const was = JSON.stringify([tag, antwort.filter((b) => b.ist_eigene || b.bin_dabei).map((b) => b.belegung_id), m]);
    if (gemeldet.current === was) return;
    gemeldet.current = was;
    void seiteHolen();
  }, ziel));
  // Beim Zeichnen und nicht danach: Mit dem Ende einer eigenen Aktion muss auch der neue Plan dastehen.
  const seit = Math.min(geholt.current || Infinity, vorgang.current || Infinity);
  plaene.vomServer(datum, plan.belegungen, jetzt, seit < Infinity ? seit : 0);

  const zuletzt = useRef(datum);
  const da = (tag: string) => plaene.tag(tag).belegungen || plaene.tag(tag).fehler;
  const tag = da(ziel) ? ziel : zuletzt.current;
  const { belegungen, fehler } = plaene.tag(tag);
  const schonDa = useRef(false);

  useLayoutEffect(() => {
    aktuell.current = { meine, heute, ziel, adresse };
    zuletzt.current = tag;
  });

  useEffect(() => {
    if (jetzt > neuesteSeite) {
      neuesteSeite = jetzt;
      seiteUm.current = Date.now();
      geholt.current = 0;
    }
  }, [jetzt]);

  useLayoutEffect(() => {
    plaene.waehle(ziel);
    if (alteSeite && !schonDa.current) plaene.veraltet();
    void plaene.hole(ziel);
    void seiteHolen(SEITE_MS);
  }, [ziel]);
  // Eine neue Seite kann offenlassen, ob sie das Neueste ist (vomServer).
  useEffect(() => { void plaene.hole(ziel); }, [jetzt]);

  // Die Tage daneben, sobald dieser dasteht; beim Öffnen erst, wenn die Seite zur Ruhe kommt.
  const letzter = verschiebe(heute, plan.vorlaufTage);
  useEffect(() => {
    if (tag !== ziel || fehler) return;
    const uhr = setTimeout(() => {
      for (const t of [verschiebe(tag, 1), verschiebe(tag, -1)]) {
        if (verwaltung || (t >= heute && t <= letzter)) void plaene.hole(t, Infinity);
      }
    }, schonDa.current ? 0 : 500);
    return () => clearTimeout(uhr);
  }, [tag, ziel, !fehler]);
  useEffect(() => { schonDa.current = true; }, []);

  const abarbeiten = useRef(() => {});
  /** Wechselt jemand derweil den Tag, holt der Belegungsplan die Seite selbst neu (erledige). */
  function beiVorgang(laeuft: boolean) {
    vorgang.current = laeuft ? Date.now() : 0;
    if (!laeuft) abarbeiten.current();
  }

  useEffect(() => {
    const supabase = createClient();
    let offen: Ereignis[] = [], uhr: ReturnType<typeof setTimeout> | undefined;
    let geladen = 0, gezeigt = 0, selbst = 0, verborgen = 0, weg = false;
    beendet.current = false;

    // Nach der eigenen Aktion kommt der Plan ohnehin neu. Erst danach zeigt sich, ob ein Ereignis noch etwas ändert.
    abarbeiten.current = () => {
      clearTimeout(uhr);
      if (!offen.length) return;
      const rest = Math.max(geladen + DROSSEL_MS, vorgang.current ? vorgang.current + FRISCH_MS : 0) - Date.now();
      if (rest > 0) return void (uhr = setTimeout(abarbeiten.current, rest));
      const betroffen = plaene.melde(offen);
      offen = [];
      if (!betroffen) return;
      geladen = Date.now();
      void plaene.hole(aktuell.current.ziel);
      // Ein Slot, der wortlos unter dem Finger verschwindet, ist schlimmer als einer, der belegt ist. Wer eben selbst
      // etwas getan hat, bekommt dafür schon seine eigene Rückmeldung.
      if (Date.now() - gezeigt > 4000 && Date.now() - selbst > 8000) {
        gezeigt = Date.now();
        meldungZeigen({ ok: true, text: "Der Plan wurde aktualisiert." });
      }
    };

    /** Was inzwischen geschah, hat Realtime nicht gemeldet. */
    const verpasst = () => {
      setHeute(berlinDay(new Date()));
      plaene.veraltet();
      void plaene.hole(aktuell.current.ziel);
      void seiteHolen(SEITE_MS);
    };
    const sichtbar = () => {
      if (document.visibilityState === "hidden") verborgen = Date.now();
      else if (Date.now() - verborgen > FRISCH_MS) verpasst();
    };
    const merke = () => { selbst = Date.now(); };
    const blaettern = () => {
      // Mit `ansicht` sind es Serien oder Sperrungen.
      if (window.location.pathname !== pfad || window.location.search.includes("ansicht=")) return;
      setHeute(berlinDay(new Date()));
      wechsel.current++;
      setUnterwegs({ von: aktuell.current.adresse, auf: tagDerAdresse() });
    };

    // Ein Kanal für alle Tage. Jeder heißt anders: Sonst nähme der alte beim Abmelden den neuen mit.
    const kanal = supabase
      .channel(`plan-${++kanalNr}`)
      .on("postgres_changes", { event: "*", schema: "public", table: "belegungen" }, (e) => {
        offen.push(ereignisAus(e));
        abarbeiten.current();
      })
      // Erst ab hier kommt etwas an, beim Öffnen und nach jeder Unterbrechung. „SUBSCRIBED“ meldet der Kanal schon vorher.
      .on("system", {}, (e: { extension: string; status: string }) => {
        if (e.extension === "postgres_changes" && e.status === "ok") verpasst();
      });
    // Erst mit der Anmeldung beitreten: Sonst gilt der Kanal als anonym, und die Ereignisse kommen ohne Kennung und Zeit.
    void supabase.realtime.setAuth().catch(() => {}).then(() => {
      if (!weg) kanal.subscribe();
    });
    document.addEventListener("visibilitychange", sichtbar);
    window.addEventListener("popstate", blaettern);
    window.addEventListener("pointerdown", merke, true);
    window.addEventListener("keydown", merke, true);
    return () => {
      beendet.current = weg = true;
      clearTimeout(uhr);
      void supabase.removeChannel(kanal);
      document.removeEventListener("visibilitychange", sichtbar);
      window.removeEventListener("popstate", blaettern);
      window.removeEventListener("pointerdown", merke, true);
      window.removeEventListener("keydown", merke, true);
    };
  }, []);

  /** Ein echter Link: Ohne JavaScript, im neuen Reiter und beim Neuladen kommt der Tag vom Server. */
  const link = (t: string) => ({
    href: t === heute ? pfad : `${pfad}?tag=${t}`,
    onClick: (e: MouseEvent<HTMLAnchorElement>) => {
      if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
      e.preventDefault();
      setHeute(berlinDay(new Date()));
      onRouterTransitionStart(); // Next meldet nur eigene Wechsel
      if (t === ziel) return void plaene.hole(t, 0);
      wechsel.current++;
      setUnterwegs({ von: adresse, auf: t === heute ? null : t });
      window.history.pushState(null, "", e.currentTarget.href);
    },
  });
  const nachladen = () => plaene.hole(tag, 0);

  return (
    <>
      {verwaltung ? <LeisteVerwaltung tag={tag} ziel={ziel} heute={heute} link={link} /> : <Leiste tag={tag} ziel={ziel} heute={heute} letzter={letzter} link={link} />}
      {children}
      {fehler && <Fehlerzustand kompakt={!!belegungen} titel="Die Belegung ließ sich nicht laden." text={fehler} nachladen={nachladen} />}
      {belegungen && (
        <Belegungsplan
          {...plan}
          datum={tag}
          belegungen={belegungen}
          jetzt={alteSeite || schonDa.current ? new Date().toISOString() : jetzt}
          beiVorgang={beiVorgang}
        />
      )}
    </>
  );
}

type Link = (tag: string) => { href: string; onClick: (e: MouseEvent<HTMLAnchorElement>) => void };

const KURZ = new Intl.DateTimeFormat("de-DE", { weekday: "short", timeZone: "UTC" });
const LANG = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "2-digit", month: "long", timeZone: "UTC" });
const LANG_VERWALTUNG = new Intl.DateTimeFormat("de-DE", { weekday: "long", day: "numeric", month: "long", timeZone: "UTC" });

/** Board Plätze: Kacheln von heute bis zum letzten buchbaren Tag, dieselbe Zahl, gegen die buchung_anlegen prüft. */
function Leiste({ tag, ziel, heute, letzter, link }: { tag: string; /** Davon gehen die Pfeile aus: Der zweite von zwei schnellen Klicks zählt auch. */ ziel: string; heute: string; letzter: string; link: Link }) {
  const tage: string[] = [];
  for (let t = heute; t <= letzter; t = verschiebe(t, 1)) tage.push(t);
  // Ein Tag außerhalb (über die Adresse erreicht) kommt dazu, damit die Auswahl sichtbar bleibt.
  if (!tage.includes(tag)) tage.unshift(tag);
  return (
    <div className="plan-leiste">
      <div className="tag-wahl">
        {ziel > heute
          ? <a className="tag-pfeil" {...link(verschiebe(ziel, -1))} aria-label="Vorheriger Tag"><Pfeil links /></a>
          : <span className="tag-pfeil" aria-hidden="true"><Pfeil links /></span>}
        <nav className="datums-kacheln" aria-label="Tag wählen">
          {tage.map((t) => (
            <a key={t} {...link(t)} aria-current={t === tag ? "date" : undefined} className={t === heute ? "heute" : undefined}>
              {/* Vorgelesen wird das ganze Datum statt „DO 22“ - als Text und
                  nicht als aria-label, sonst weicht der Name vom Sichtbaren ab. */}
              <small aria-hidden="true">{KURZ.format(new Date(t)).replace(".", "")}</small>
              <b className="tnum" aria-hidden="true">{Number(t.slice(8))}</b>
              <span className="sr-only">{LANG.format(new Date(t))}{t === heute ? ", heute" : ""}</span>
            </a>
          ))}
        </nav>
        <TagImBlick datum={tag} />
        {ziel < letzter
          ? <a className="tag-pfeil" {...link(verschiebe(ziel, 1))} aria-label="Nächster Tag"><Pfeil /></a>
          : <span className="tag-pfeil" aria-hidden="true"><Pfeil /></span>}
      </div>
      <div className="plan-gross plan-legende"><Legende /></div>
    </div>
  );
}

/** Board VwBelegung: ein Tag mit Pfeilen, beliebig weit vor und zurück */
function LeisteVerwaltung({ tag, ziel, heute, link }: { tag: string; ziel: string; heute: string; link: Link }) {
  return (
    <div className="belegung-leiste">
      <div className="tag-schieber">
        <a {...link(verschiebe(ziel, -1))} aria-label="Vorheriger Tag"><Pfeil links verwaltung /></a>
        <b>{LANG_VERWALTUNG.format(new Date(tag))}</b>
        <a {...link(verschiebe(ziel, 1))} aria-label="Nächster Tag"><Pfeil verwaltung /></a>
      </div>
      {tag !== heute && <a className="knopf leise klein heute-knopf" {...link(heute)}>Heute</a>}
      <div className="plan-legende"><Legende verwaltung /></div>
    </div>
  );
}

function Pfeil({ links, verwaltung }: { links?: boolean; verwaltung?: boolean }) {
  return (
    <svg viewBox="0 0 24 24" {...(verwaltung && { width: 18, height: 18 })} aria-hidden="true" focusable="false">
      <path d={links ? "m15 6-6 6 6 6" : "m9 6 6 6-6 6"} fill="none" stroke="currentColor" strokeWidth={verwaltung ? 1.8 : 2} strokeLinecap="round" strokeLinejoin="round" />
    </svg>
  );
}
