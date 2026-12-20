import { describe, expect, it } from "./expect.ts";
import { cards, isJoker, seededRng } from "../src/cards.ts";
import { defaultOptions, JokerenGame, RuleError } from "../src/game.ts";
import { makeGame, meld } from "./helpers.ts";

const code = (fn: () => unknown) => {
  try {
    fn();
  } catch (e) {
    if (e instanceof RuleError) return e.code;
    throw e;
  }
  return null;
};

describe("spelverloop (zelfde regels als GameTests.swift)", () => {
  it("nieuwe ronde: 13 kaarten per speler, één aflegkaart, 108 kaarten in totaal", () => {
    const g = new JokerenGame(3, defaultOptions, seededRng(3));
    g.newRound();
    expect(g.players.map((p) => p.hand.length)).toEqual([13, 13, 13]);
    expect(g.discard).toHaveLength(1);
    expect(g.stock).toHaveLength(108 - 39 - 1);
    expect(g.phase).toBe("draw");
  });

  it("pakken van de stapel, en niet twee keer", () => {
    const g = makeGame({ hands: [cards("2C 3D 4S"), cards("5S", 50)], stock: cards("HS 3C", 100) });
    g.draw(0, false);
    expect(g.players[0].hand).toHaveLength(4);
    expect(g.phase).toBe("play");
    expect(code(() => g.draw(0, false))).toBe("alreadyDrew");
  });

  it("niet aan de beurt", () => {
    const g = makeGame({ hands: [cards("2C"), cards("5S", 50)], stock: cards("HS", 100) });
    expect(code(() => g.draw(1, false))).toBe("notYourTurn");
  });

  it("lege stapel: aflegstapel wordt geschud, bovenste blijft liggen", () => {
    const g = makeGame({ hands: [cards("2C"), cards("5S", 50)], discard: cards("3D 4D 5D", 100) });
    g.draw(0, false);
    expect(g.discard.map((c) => c.id)).toEqual([102]);
    expect(g.stock).toHaveLength(1);
  });

  it("geen kaarten meer: ronde zonder winnaar", () => {
    const g = makeGame({ hands: [cards("2C"), cards("AS", 50)] });
    g.draw(0, false);
    expect(g.roundResult?.winner).toBeNull();
    expect(g.players.map((p) => p.score)).toEqual([2, 11]);
  });

  it("aflegkaart moet gebruikt worden, of terug", () => {
    const g = makeGame({ hands: [cards("5H 6H 2C"), cards("5S", 50)], discard: cards("7H", 100) });
    g.draw(0, true);
    expect(g.tookID).toBe(100);
    expect(code(() => g.discardCard(0, 2))).toBe("mustUseTakenCard");
    expect(code(() => g.discardCard(0, 100))).toBe("mustUseTakenCard");
    g.undoTake(0);
    expect(g.phase).toBe("draw");
    expect(g.discard.map((c) => c.id)).toEqual([100]);
  });

  it("uitkomen met de aflegkaart, daarna afleggen mag", () => {
    const g = makeGame({
      hands: [cards("BH VH 2C 9S"), cards("5S", 50)],
      discard: cards("HH", 100),
      options: { minOpen: 30 },
    });
    g.draw(0, true);
    g.open(0, [{ cards: [0, 1, 100] }]);
    expect(g.players[0].opened).toBe(true);
    expect(g.melds).toHaveLength(1);
    g.discardCard(0, 2);
    expect(g.current).toBe(1);
  });

  it("uitkomen onder de drempel en ongeldige combinaties worden geweigerd", () => {
    const g = makeGame({ hands: [cards("2H 3H 4H 9S 9D 9C"), cards("5S", 50)], phase: "play" });
    expect(code(() => g.open(0, [{ cards: [0, 1, 2] }]))).toBe("needPointsToOpen");
    expect(code(() => g.open(0, [{ cards: [0, 1, 3] }]))).toBe("invalidMeld");
    g.open(0, [{ cards: [0, 1, 2] }, { cards: [3, 4, 5] }]); // 9 + 27 = 36
    expect(g.players[0].opened).toBe(true);
  });

  it("hogere drempel (51)", () => {
    const g = makeGame({ hands: [cards("BH VH HH 2C"), cards("5S", 50)], phase: "play", options: { minOpen: 51 } });
    expect(code(() => g.open(0, [{ cards: [0, 1, 2] }]))).toBe("needPointsToOpen");
  });

  it("aanleggen kan pas na uitkomen, en alleen als het past", () => {
    const g = makeGame({ hands: [cards("8H 2C 3C"), cards("5S", 50)], melds: [meld("5H 6H 7H")], phase: "play" });
    expect(code(() => g.layOff(0, 0, [0]))).toBe("mustOpenFirst");
    g.players[0].opened = true;
    expect(code(() => g.layOff(0, 0, [1]))).toBe("doesNotFit");
    g.layOff(0, 0, [0]);
    expect(g.melds[0].cards).toHaveLength(4);
  });

  it("combinatie leggen na uitkomen gaat direct op tafel", () => {
    const g = makeGame({ hands: [cards("2S 3S 4S 9C"), cards("5S", 50)], opened: [true], phase: "play" });
    g.meld(0, [0, 1, 2]);
    expect(g.melds).toHaveLength(1);
    expect(g.players[0].hand).toHaveLength(1);
  });

  it("joker ruilen in een rij en in een set", () => {
    const g = makeGame({
      hands: [cards("6H 9D 2C"), cards("5S", 50)],
      melds: [meld("5H * 7H", 0), meld("9S 9H *", 1, 1, 600)],
      opened: [true],
      phase: "play",
    });
    g.swap(0, 0, 501, 0);
    expect(g.players[0].hand.some(isJoker)).toBe(true);
    g.swap(0, 1, 602, 1);
    expect(g.players[0].hand.filter(isJoker)).toHaveLength(2);
    expect(code(() => g.swap(0, 0, 501, 2))).toBe("cannotSwap");
  });

  it("met 'Zet joker alleen tegen gekozen kleur in' alleen de gekozen kleur", () => {
    const g = makeGame({
      hands: [cards("9C 9D"), cards("5S", 50)],
      melds: [meld("9S 9H *", 0)],
      opened: [true],
      phase: "play",
      options: { exactSetSwap: true },
    });
    const slot = g.melds[0].info.layout.find((s) => isJoker(s.card))!;
    const wrong = slot.suit === 2 ? 0 : 1; // 9C of 9D
    const right = wrong === 0 ? 1 : 0;
    expect(code(() => g.swap(0, 0, 502, wrong))).toBe("cannotSwap");
    g.swap(0, 0, 502, right);
  });

  it("zonder 'Neem joker op hand' moet de joker terug op tafel", () => {
    const g = makeGame({
      hands: [cards("6H 2C 3C"), cards("5S", 50)],
      melds: [meld("5H * 7H", 0)],
      opened: [true],
      phase: "play",
      options: { jokerToHand: false },
    });
    g.swap(0, 0, 501, 0);
    expect(code(() => g.discardCard(0, 1))).toBe("mustPlaceSwappedJoker");
    g.undoSwaps(0);
    expect(g.melds[0].cards.some(isJoker)).toBe(true);
    g.discardCard(0, 1);
  });

  it("uitgaan: strafpunten voor de anderen, einde spel bij de eindscore", () => {
    const g = makeGame({
      hands: [cards("4S"), cards("AS * HS", 50)],
      opened: [true],
      phase: "play",
      options: { endScore: 40 },
    });
    g.discardCard(0, 0);
    expect(g.roundResult?.winner).toBe(0);
    expect(g.players[1].score).toBe(46);
    expect(g.phase).toBe("gameOver");
    expect(g.roundResult?.champions).toEqual([0]);
  });

  it("één ronde (eindscore 0) eindigt het spel na de ronde", () => {
    const g = makeGame({ hands: [cards("4S"), cards("2C", 50)], opened: [true], phase: "play", options: { endScore: 0 } });
    g.discardCard(0, 0);
    expect(g.phase).toBe("gameOver");
  });

  it("een kaart die niet in je hand zit, kun je niet spelen", () => {
    const g = makeGame({ hands: [cards("4S 5S"), cards("2C", 50)], phase: "play" });
    expect(code(() => g.discardCard(0, 50))).toBe("unknownCard");
    expect(code(() => g.open(0, [{ cards: [0, 0, 1] }]))).toBe("unknownCard");
  });
});

describe("de computer", () => {
  it("speelt hele spellen zonder fouten; elke kaart blijft precies één keer bestaan", () => {
    for (let seed = 1; seed <= 20; seed++) {
      const g = new JokerenGame(4, { ...defaultOptions, jokerToHand: seed % 2 === 0 }, seededRng(seed), [
        "easy",
        "normal",
        "hard",
        "normal",
      ]);
      let rounds = 0;
      while (g.phase !== "gameOver" && rounds < 30) {
        g.newRound();
        rounds++;
        let turns = 0;
        while ((g.phase === "draw" || g.phase === "play") && turns < 2000) {
          g.aiTurn(g.current);
          turns++;
          const all = [...g.players.flatMap((p) => p.hand), ...g.stock, ...g.discard, ...g.melds.flatMap((m) => m.cards)];
          expect(new Set(all.map((c) => c.id)).size).toBe(108);
          expect(all).toHaveLength(108);
        }
        expect(turns).toBeLessThan(2000);
      }
      expect(g.phase).toBe("gameOver");
    }
  });

  it("neemt midden in een beurt over: een gepakte aflegkaart gaat eerst terug", () => {
    const g = makeGame({ hands: [cards("5H 6H 2C 9S"), cards("5S", 50)], discard: cards("HD", 100), stock: cards("3S", 200) });
    g.draw(0, true);
    expect(g.tookID).toBe(100);
    g.aiTurn(0);
    expect(g.current).toBe(1);
    expect(g.players[0].hand).toHaveLength(4);
  });
});
