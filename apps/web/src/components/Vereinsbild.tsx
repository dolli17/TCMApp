import Image from "next/image";
import { berlinDay, localMinutes } from "@tcm/core";
import fruehling from "@tcm/ui/panoramen/tcm_fruehling.jpg";
import fest from "@tcm/ui/panoramen/tcm_fest.jpg";
import turnier from "@tcm/ui/panoramen/tcm_turnier.jpg";
import arbeit from "@tcm/ui/panoramen/tcm_arbeit.jpg";
import herbst from "@tcm/ui/panoramen/tcm_herbst.jpg";
import clubhaus from "@tcm/ui/panoramen/tcm_clubhaus.jpg";
import sommer from "@tcm/ui/panoramen/tcm_sommer.jpg";
import abend from "@tcm/ui/panoramen/tcm_abend.jpg";
import winter from "@tcm/ui/panoramen/tcm_winter.jpg";
import regen from "@tcm/ui/panoramen/tcm_regen.jpg";
import danke from "@tcm/ui/panoramen/tcm_danke.jpg";
import pflege from "@tcm/ui/panoramen/tcm_pflege.jpg";

const bilder = {
  fruehling, fest, turnier, arbeit, herbst, clubhaus, sommer, abend, winter, regen, danke, pflege,
};

type Motiv = keyof typeof bilder;

export function tagesmotiv(jetzt: Date): Motiv {
  const monat = Number(berlinDay(jetzt).slice(5, 7));
  if (localMinutes(jetzt) >= 17 * 60) return "abend";
  if (monat < 3 || monat === 12) return "winter";
  if (monat < 6) return "fruehling";
  return monat < 9 ? "sommer" : "herbst";
}

/** Die drei Veranstaltungsarten sind grob. Ein spezifischer Titel hat sein eigenes Motiv. */
export function veranstaltungsbild(e: { art: string; titel: string }): Motiv {
  if (e.art === "arbeitseinsatz") return "arbeit";
  if (/turnier|meisterschaft|medenspiel|cup\b/i.test(e.titel)) return "turnier";
  if (/saison(eröffnung|start)|an[ -]?spielen/i.test(e.titel)) return "fruehling";
  if (/saison(abschluss|ende)|ab[ -]?spielen/i.test(e.titel)) return "herbst";
  if (/versammlung|sitzung/i.test(e.titel)) return "clubhaus";
  return e.art === "fest" ? "fest" : "sommer";
}

export function Vereinsbild({ motiv, licht = false }: { motiv: Motiv; licht?: boolean }) {
  return (
    <div className={licht ? "vereinsbild mit-licht" : "vereinsbild"} aria-hidden="true">
      <Image src={bilder[motiv]} unoptimized alt="" />
    </div>
  );
}
