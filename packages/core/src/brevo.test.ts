import { describe, expect, it, vi } from "vitest";
import { absender, BREVO_URL, beiBrevoSenden, brevoKoerper, type Holen, type Mail } from "./brevo";

function mail(n: number): Mail {
  return { to: `m${n}@tcm.local`, subject: `Betreff ${n}`, html: `<p>${n}</p>`, text: `Text ${n}` };
}

describe("absender", () => {
  it("liest Name und Adresse", () => {
    expect(absender("TC Muckensturm <dev-noreply@tcm.local>")).toEqual({
      name: "TC Muckensturm",
      email: "dev-noreply@tcm.local",
    });
  });

  it("nimmt Anführungszeichen um den Namen weg", () => {
    expect(absender('"TC Muckensturm" <noreply@tcm.local>')).toEqual({
      name: "TC Muckensturm",
      email: "noreply@tcm.local",
    });
  });

  it("nur eine Adresse: ohne Name", () => {
    expect(absender(" noreply@tcm.local ")).toEqual({ email: "noreply@tcm.local" });
    expect(absender("<noreply@tcm.local>")).toEqual({ email: "noreply@tcm.local" });
  });
});

describe("brevoKoerper", () => {
  it("eine Mail: einfacher Aufruf mit to", () => {
    expect(brevoKoerper([mail(1)], "TC <noreply@tcm.local>")).toEqual({
      sender: { name: "TC", email: "noreply@tcm.local" },
      to: [{ email: "m1@tcm.local" }],
      subject: "Betreff 1",
      htmlContent: "<p>1</p>",
      textContent: "Text 1",
    });
  });

  it("mehrere Mails: je eine Version mit eigenem Empfänger, Betreff und Text", () => {
    const k = brevoKoerper([mail(1), mail(2)], "noreply@tcm.local", "6f1c2c43-6d5e-4b8e-9a43-2f0b1c7d8e9f");
    expect(k.to).toBeUndefined();
    expect(k.messageVersions).toEqual([
      { to: [{ email: "m1@tcm.local" }], subject: "Betreff 1", htmlContent: "<p>1</p>", textContent: "Text 1" },
      { to: [{ email: "m2@tcm.local" }], subject: "Betreff 2", htmlContent: "<p>2</p>", textContent: "Text 2" },
    ]);
    // Brevo verlangt Betreff und Inhalt auch oben.
    expect(k.subject).toBe("Betreff 1");
    expect(k.htmlContent).toBe("<p>1</p>");
    expect(k.headers).toEqual({ idempotencyKey: "6f1c2c43-6d5e-4b8e-9a43-2f0b1c7d8e9f" });
  });

  it("ohne Mail: Fehler statt leerem Aufruf", () => {
    expect(() => brevoKoerper([], "noreply@tcm.local")).toThrow();
  });
});

describe("beiBrevoSenden", () => {
  it("schickt an Brevo mit dem Schlüssel im Kopf api-key", async () => {
    const holen = vi.fn<Holen>(async () => ({ ok: true, status: 201, text: async () => "" }));
    await beiBrevoSenden(holen, "xkeysib-test", [mail(1)], "noreply@tcm.local");

    expect(holen).toHaveBeenCalledTimes(1);
    const [adresse, init] = holen.mock.calls[0]!;
    expect(adresse).toBe(BREVO_URL);
    expect(init.method).toBe("POST");
    expect(init.headers["api-key"]).toBe("xkeysib-test");
    expect(JSON.parse(init.body).to).toEqual([{ email: "m1@tcm.local" }]);
  });

  it("lehnt Brevo ab, wirft es mit Status und Antwort", async () => {
    const holen: Holen = async () => ({ ok: false, status: 401, text: async () => '{"code":"unauthorized"}' });
    await expect(beiBrevoSenden(holen, "x", [mail(1)], "noreply@tcm.local")).rejects.toThrow(
      'Brevo antwortete mit 401: {"code":"unauthorized"}',
    );
  });
});
