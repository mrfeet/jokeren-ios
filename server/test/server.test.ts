// De echte server over WebSockets: tafel maken, meedoen, starten, wegvallen en terugkomen.

import { after, before } from "node:test";
import { startServer } from "../src/server.ts";
import { describe, expect, it } from "./expect.ts";

type Msg = Record<string, any>;

let server: ReturnType<typeof startServer>;
let url = "";

before(async () => {
  server = startServer({ port: 0, graceMs: 300, aiDelayMs: 20, heartbeatMs: 60_000 });
  url = `ws://localhost:${await server.ready}`;
});

after(async () => {
  await server.close();
});

/** Een testclient die berichten bewaart en kan wachten op een bericht dat aan een voorwaarde voldoet. */
class Client {
  ws: WebSocket;
  messages: Msg[] = [];
  private waiters: { test: (m: Msg) => boolean; resolve: (m: Msg) => void }[] = [];

  constructor() {
    this.ws = new WebSocket(url);
    this.ws.addEventListener("message", (e) => {
      const m = JSON.parse(String(e.data));
      this.messages.push(m);
      this.waiters = this.waiters.filter((w) => {
        if (!w.test(m)) return true;
        w.resolve(m);
        return false;
      });
    });
  }

  open() {
    return new Promise<void>((r) => this.ws.addEventListener("open", () => r()));
  }

  send(m: Msg) {
    this.ws.send(JSON.stringify(m));
  }

  waitFor(test: (m: Msg) => boolean, ms = 3000): Promise<Msg> {
    const hit = this.messages.find(test);
    if (hit) return Promise.resolve(hit);
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => reject(new Error("bericht kwam niet")), ms);
      this.waiters.push({ test, resolve: (m) => (clearTimeout(timer), resolve(m)) });
    });
  }

  clear() {
    this.messages = [];
  }
}

describe("server", () => {
  it("tafel maken, meedoen met de code, starten; elke speler krijgt alleen zijn eigen hand", async () => {
    const a = new Client();
    await a.open();
    a.send({ type: "create", name: "Mathieu", options: { minOpen: 40 } });
    const joinedA = await a.waitFor((m) => m.type === "joined");
    expect(joinedA.code).toHaveLength(4);
    expect(joinedA.seat).toBe(0);

    const b = new Client();
    await b.open();
    b.send({ type: "join", code: joinedA.code.toLowerCase(), name: "Anna" });
    const joinedB = await b.waitFor((m) => m.type === "joined");
    expect(joinedB.seat).toBe(1);

    a.send({ type: "start", bots: 1 });
    const stateA = await a.waitFor((m) => m.type === "state" && m.phase !== "lobby");
    const stateB = await b.waitFor((m) => m.type === "state" && m.phase !== "lobby");
    expect(stateA.options.minOpen).toBe(40);
    expect(stateA.players.map((p: Msg) => p.status)).toEqual(["human", "human", "bot"]);
    expect(stateA.hand).toHaveLength(13);
    const idsA = new Set(stateA.hand.map((c: Msg) => c.id));
    expect(stateB.hand.some((c: Msg) => idsA.has(c.id))).toBe(false);
    expect(JSON.stringify(stateB)).not.toContain('"hands"');

    a.ws.close();
    b.ws.close();
  });

  it("een zet die niet mag, geeft een foutcode", async () => {
    const a = new Client();
    await a.open();
    a.send({ type: "join", code: "ZZZZ", name: "X" });
    const err = await a.waitFor((m) => m.type === "error");
    expect(err.code).toBe("roomNotFound");
    a.ws.close();
  });

  it("wegvallen: de anderen zien 'weg', daarna 'computer'; terug met het token geeft de plaats terug", async () => {
    const a = new Client();
    await a.open();
    a.send({ type: "create", name: "Mathieu" });
    const { code } = await a.waitFor((m) => m.type === "joined");
    const b = new Client();
    await b.open();
    b.send({ type: "join", code, name: "Anna" });
    const { token } = await b.waitFor((m) => m.type === "joined");
    a.send({ type: "start" });
    await a.waitFor((m) => m.type === "state" && m.phase !== "lobby");

    b.ws.close();
    await a.waitFor((m) => m.type === "state" && m.players[1]?.status === "away");
    await a.waitFor((m) => m.type === "state" && m.players[1]?.status === "computer");
    const withLog = await a.waitFor((m) => m.type === "state" && m.log.some((e: Msg) => e.t === "computerTakesOver" && e.p === 1));
    expect(withLog.players[1].name).toBe("Anna");

    const back = new Client();
    await back.open();
    back.send({ type: "resume", code, token });
    const rejoined = await back.waitFor((m) => m.type === "joined");
    expect(rejoined.seat).toBe(1);
    await back.waitFor((m) => m.type === "state" && m.hand.length > 0);
    await a.waitFor((m) => m.type === "state" && m.log.some((e: Msg) => e.t === "playerBack" && e.p === 1));
    // Staat de computer midden in Anna's beurt, dan maakt hij die af; daarna is ze weer mens.
    await a.waitFor((m) => m.type === "state" && m.players[1]?.status === "human" && m.log.some((e: Msg) => e.t === "playerBack"), 5000);

    a.ws.close();
    back.ws.close();
  });
});
