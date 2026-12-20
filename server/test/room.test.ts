import { beforeEach, describe, expect, it } from "./expect.ts";
import { seededRng } from "../src/cards.ts";
import { defaultOptions, RuleError } from "../src/game.ts";
import { Room } from "../src/room.ts";
import { FakeClock } from "./helpers.ts";

const GRACE = 10_000;
const AI = 500;

let clock: FakeClock;
let tokens = 0;

function makeRoom(seed = 1, options = defaultOptions) {
  clock = new FakeClock();
  tokens = 0;
  return new Room("ABCD", options, {
    graceMs: GRACE,
    aiDelayMs: AI,
    clock,
    rng: seededRng(seed),
    makeToken: () => `t${++tokens}`,
  });
}

/** Speelt de beurt van een mens: pak van de stapel, leg de eerste kaart af. */
function humanTurn(room: Room, seat: number) {
  room.act(seat, { type: "draw", from: "stock" });
  const hand = room.game!.players[seat].hand;
  room.act(seat, { type: "discard", card: hand[0].id });
}

describe("tafel en stoelen", () => {
  beforeEach(() => {
    tokens = 0;
  });

  it("spelers krijgen een stoel en een token; maximaal 4", () => {
    const room = makeRoom();
    expect(room.addPlayer("Mathieu")).toEqual({ seat: 0, token: "t1" });
    expect(room.addPlayer("Anna")).toEqual({ seat: 1, token: "t2" });
    room.addPlayer("C");
    room.addPlayer("D");
    expect(() => room.addPlayer("E")).toThrow(RuleError);
  });

  it("starten kan pas met twee spelers, of met computers erbij", () => {
    const room = makeRoom();
    room.addPlayer("Mathieu");
    expect(() => room.start(0)).toThrow("needTwoPlayers");
    room.start(0, { bots: 2 });
    expect(room.seats.map((s) => s.status)).toEqual(["human", "bot", "bot"]);
    expect(room.game!.players.every((p) => p.hand.length === 13)).toBe(true);
  });

  it("alleen de gastheer start", () => {
    const room = makeRoom();
    room.addPlayer("Mathieu");
    room.addPlayer("Anna");
    expect(() => room.start(1)).toThrow("onlyHost");
  });

  it("elke speler ziet alleen zijn eigen hand; van anderen het aantal", () => {
    const room = makeRoom();
    room.addPlayer("Mathieu");
    room.addPlayer("Anna");
    room.start(0);
    const view = room.viewFor(1);
    expect(view.hand).toEqual(room.game!.players[1].hand);
    expect(view.players.map((p) => p.cards)).toEqual([13, 13]);
    expect(JSON.stringify(view)).not.toContain(JSON.stringify(room.game!.players[0].hand[0]) + ",");
    expect(view).not.toHaveProperty("stockCards");
  });

  it("botbeurten lopen vanzelf met denkpauzes", () => {
    const room = makeRoom(2);
    room.addPlayer("Mathieu");
    room.start(0, { bots: 1 });
    const g = room.game!;
    if (g.current === 0) humanTurn(room, 0);
    expect(g.current).toBe(1);
    clock.advance(AI * 3);
    expect(g.current === 0 || g.phase === "roundOver").toBe(true);
  });
});

describe("wegvallen en terugkomen", () => {
  function twoHumans(seed = 4) {
    const room = makeRoom(seed);
    room.addPlayer("Mathieu");
    room.addPlayer("Anna");
    room.start(0);
    return room;
  }

  it("na de wachttijd speelt de computer voor de weggevallen speler, en iedereen ziet dat", () => {
    const room = twoHumans();
    const g = room.game!;
    const away = g.current === 0 ? 1 : 0;
    room.disconnect(away);
    expect(room.viewFor(1 - away).players[away].status).toBe("away");
    expect(room.viewFor(1 - away).log[0]).toEqual({ t: "disconnected", p: away });
    clock.advance(GRACE - 1);
    expect(room.seats[away].status).toBe("away");
    clock.advance(1);
    expect(room.seats[away].status).toBe("computer");
    expect(room.viewFor(1 - away).players[away].status).toBe("computer");
    expect(room.viewFor(1 - away).log[0]).toEqual({ t: "computerTakesOver", p: away });

    // De mens speelt zijn beurt; daarna speelt de computer de beurt van de weggevallen speler.
    humanTurn(room, 1 - away);
    expect(g.current).toBe(away);
    clock.advance(AI * 3);
    expect(g.current === 1 - away || g.phase === "roundOver").toBe(true);
  });

  it("de app kan niet spelen terwijl de computer zijn plaats heeft", () => {
    const room = twoHumans();
    const seat = room.game!.current;
    room.disconnect(seat);
    clock.advance(GRACE);
    expect(() => room.act(seat, { type: "draw", from: "stock" })).toThrow("computerPlaying");
  });

  it("terug binnen de wachttijd: er verandert niets", () => {
    const room = twoHumans();
    room.disconnect(1);
    clock.advance(GRACE / 2);
    room.resume("t2");
    clock.advance(GRACE);
    expect(room.seats[1].status).toBe("human");
  });

  it("terug als de computer nog niet begonnen is: meteen weer zelf spelen", () => {
    const room = twoHumans();
    const seat = room.game!.current;
    room.disconnect(seat);
    clock.advance(GRACE); // computer neemt over, zijn eerste stap staat gepland
    expect(room.seats[seat].status).toBe("computer");
    room.resume(seat === 0 ? "t1" : "t2");
    expect(room.seats[seat].status).toBe("human");
    expect(room.viewFor(seat).log[0]).toEqual({ t: "playerBack", p: seat });
    clock.advance(AI * 5);
    expect(room.game!.current).toBe(seat); // de computer heeft niets gedaan
    expect(room.game!.phase).toBe("draw");
    humanTurn(room, seat);
  });

  it("terug terwijl de computer al gepakt heeft: hij maakt de beurt af en geeft de plaats terug", () => {
    const room = twoHumans();
    const seat = room.game!.current;
    room.disconnect(seat);
    clock.advance(GRACE + AI); // computer neemt over en pakt
    expect(room.game!.phase).toBe("play");
    room.resume(seat === 0 ? "t1" : "t2");
    expect(room.seats[seat].status).toBe("computer");
    expect(room.seats[seat].returning).toBe(true);
    clock.advance(AI * 2);
    if (room.game!.phase !== "roundOver") {
      expect(room.game!.current).toBe(1 - seat);
      expect(room.seats[seat].status).toBe("human");
    }
  });

  it("een speler die het spel verlaat, wordt meteen door de computer vervangen", () => {
    const room = twoHumans();
    room.leave(1);
    expect(room.seats[1].status).toBe("computer");
  });

  it("onbekend token wordt geweigerd", () => {
    const room = twoHumans();
    expect(() => room.resume("nope")).toThrow("badToken");
  });

  it("een heel spel met één mens en een weggevallen speler loopt door tot het einde", () => {
    const room = makeRoom(9);
    room.addPlayer("Mathieu");
    room.addPlayer("Anna");
    room.start(0, { bots: 1 });
    room.disconnect(1);
    clock.advance(GRACE);
    const g = room.game!;
    // De mens gaat ook weg: alles speelt de computer, de ronden gaan vanzelf verder.
    room.leave(0);
    for (let i = 0; i < 20000 && g.phase !== "gameOver"; i++) clock.advance(AI);
    expect(g.phase).toBe("gameOver");
  });

  it("na de ronde wacht de tafel tot alle mensen klaar zijn; een overgenomen plaats is vanzelf klaar", () => {
    const room = makeRoom(5, { ...defaultOptions, endScore: 1000 });
    room.addPlayer("Mathieu");
    room.addPlayer("Anna");
    room.addPlayer("Bram");
    room.start(0);
    const g = room.game!;
    // Laat de speler die aan de beurt is uitgaan met zijn laatste kaart.
    const pi = g.current;
    g.players[pi].opened = true;
    g.players[pi].hand = g.players[pi].hand.slice(0, 1);
    g.phase = "play";
    room.act(pi, { type: "discard", card: g.players[pi].hand[0].id });
    expect(g.phase).toBe("roundOver");
    expect(g.round).toBe(1);
    room.act(0, { type: "ready" });
    room.act(1, { type: "ready" });
    expect(g.round).toBe(1);
    room.disconnect(2);
    clock.advance(GRACE); // de computer neemt Bram over en is meteen klaar
    expect(g.round).toBe(2);
    expect(g.phase).toBe("draw");
    expect(room.seats.map((s) => s.ready)).toEqual([false, false, false]);
  });
});
