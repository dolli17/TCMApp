import { describe, expect, it } from "vitest";
import { groupNotifications, notificationSymbol, notificationWebZiel, notificationZiel } from "./benachrichtigungen";

describe("notificationSymbol", () => {
  it("ordnet die Arten einem Symbol zu", () => {
    expect(notificationSymbol("booking_added")).toBe("platz");
    expect(notificationSymbol("player_left")).toBe("platz");
    expect(notificationSymbol("booking_displaced")).toBe("storno");
    expect(notificationSymbol("booking_cancelled")).toBe("storno");
    expect(notificationSymbol("charge_announced")).toBe("geld");
    expect(notificationSymbol("application_new")).toBe("person");
    expect(notificationSymbol("etwas_neues")).toBe("glocke");
    expect(notificationSymbol("event_cancelled")).toBe("storno");
    expect(notificationSymbol("event_promoted")).toBe("glocke");
  });
});

describe("notificationZiel", () => {
  it("fuehrt zur Veranstaltung, in Web und App mit eigenem Pfad", () => {
    expect(notificationZiel({ event_id: "e1" })).toEqual({
      web: "/verein/veranstaltungen/e1",
      app: "/verein/veranstaltung/e1",
    });
  });

  it("ohne Veranstaltung nirgends hin", () => {
    expect(notificationZiel({ event_id: null })).toBeNull();
    expect(notificationZiel({})).toBeNull();
  });
});

describe("groupNotifications", () => {
  // Montag, 28.09.2026, 10:00 in Berlin
  const jetzt = new Date("2026-09-28T08:00:00Z");
  const n = (iso: string) => ({ created_at: iso });

  it("gruppiert nach Kalendertagen in Berlin", () => {
    const g = groupNotifications(
      [
        n("2026-09-28T07:00:00Z"),
        // 00:30 Berlin am 28. - in UTC noch der 27.
        n("2026-09-27T22:30:00Z"),
        n("2026-09-27T10:00:00Z"),
        n("2026-09-23T10:00:00Z"),
        n("2026-09-10T10:00:00Z"),
      ],
      jetzt,
    );
    expect(g.map((x) => [x.label, x.items.length])).toEqual([
      ["Heute", 2], ["Gestern", 1], ["Diese Woche", 1], ["Früher", 1],
    ]);
  });

  it("laesst leere Gruppen weg", () => {
    expect(groupNotifications([n("2026-09-01T10:00:00Z")], jetzt).map((x) => x.label)).toEqual(["Früher"]);
    expect(groupNotifications([], jetzt)).toEqual([]);
  });
});

describe("notificationWebZiel", () => {
  it("fuehrt zur Veranstaltung, sonst nirgends", () => {
    expect(notificationWebZiel({ kind: "event_promoted", event_id: "e1" })).toEqual({
      href: "/verein/veranstaltungen/e1",
      text: "Zur Veranstaltung",
    });
    expect(notificationWebZiel({ kind: "booking_added" })).toBeNull();
  });

  it("Mannschaften gibt es nicht mehr: kein eigenes Ziel", () => {
    expect(notificationWebZiel({ kind: "team_invited" })).toBeNull();
  });
});
