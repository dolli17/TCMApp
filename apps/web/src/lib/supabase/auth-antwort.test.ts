import { describe, expect, it } from "vitest";
import { nurVonAuth } from "./auth-antwort";

const status = async (inhalt: string | null, s: number) => (await nurVonAuth(new Response(inhalt, { status: s }))).status;

describe("nurVonAuth", () => {
  it("lässt durch, was Auth selbst sagt", async () => {
    expect(await status("{}", 200)).toBe(200); // so antwortet /recover
    expect(await status(null, 204)).toBe(204); // so antwortet /logout
    expect(await status('{"code":"invalid_credentials"}', 400)).toBe(400);
    expect(await status('{"code":"unexpected_failure"}', 500)).toBe(500);
    const antwort = await nurVonAuth(new Response('{"user":{"id":"1"}}'));
    expect(await antwort.json()).toEqual({ user: { id: "1" } }); // der Inhalt bleibt lesbar
  });

  it("macht aus allem anderen „keine Antwort“, auch mit Status 200", async () => {
    for (const inhalt of ["<html>Bitte anmelden</html>", "null", ""]) expect(await status(inhalt, 200), inhalt).toBe(503);
    expect(await status("<html>", 500)).toBe(503);
    expect(await status("<html>", 401)).toBe(503);
  });

  it("nimmt ein gespeichertes Passwort erst an, wenn das Konto dabei ist", async () => {
    for (const inhalt of ["{}", '{"id":null}', '{"id":"1","user":{}}']) expect((await nurVonAuth(new Response(inhalt), true)).status, inhalt).toBe(503);
    for (const inhalt of ['{"id":"1"}', '{"user":{"id":"1"}}']) expect((await nurVonAuth(new Response(inhalt), true)).status, inhalt).toBe(200);
    expect((await nurVonAuth(new Response('{"code":"same_password"}', { status: 422 }), true)).status).toBe(422);
  });

  it("behält „zu viele Versuche“, auch von einem Gateway", async () => {
    const antwort = await nurVonAuth(new Response("<html>", { status: 429 }));
    expect(antwort.status).toBe(429);
    expect(await antwort.json()).toEqual({ code: "over_request_rate_limit" });
  });
});
