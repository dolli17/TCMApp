import type { ReactNode } from "react";
import { EinstellungenNav } from "@/components/EinstellungenNav";

/** Einstellungen mit eigener zweiter Navigation (Board VwBuchen) */
export default function EinstellungenLayout({ children }: { children: ReactNode }) {
  return (
    <div className="einstellungen-rahmen">
      <EinstellungenNav />
      <div className="einstellungen-inhalt">{children}</div>
    </div>
  );
}
