import { describe, expect, it } from "./expect.ts";
import { analyze, analyzeAll, analyzeKeeping, cards, isJoker, jokerMeanings, makeDeck, penalty, seededRng } from "../src/cards.ts";

describe("kaarten", () => {
  it("deck heeft 108 kaarten met 4 jokers en unieke ids", () => {
    const deck = makeDeck(seededRng(7));
    expect(deck).toHaveLength(108);
    expect(deck.filter(isJoker)).toHaveLength(4);
    expect(new Set(deck.map((c) => c.id)).size).toBe(108);
  });

  it("strafpunten: joker 25, aas 11, plaatjes 10, rest de waarde", () => {
    expect(cards("* AS HS BS 7S").map(penalty)).toEqual([25, 11, 10, 10, 7]);
  });
});

describe("combinaties (zelfde regels als AnalyzeTests.swift)", () => {
  it("set van drie en vier", () => {
    expect(analyze(cards("9S 9H 9D"))).toMatchObject({ type: "set", value: 27 });
    expect(analyze(cards("BS BH BD BC"))?.value).toBe(40);
  });

  it("set van azen telt 11 per kaart", () => {
    expect(analyze(cards("AS AH AD"))?.value).toBe(33);
  });

  it("ongeldige sets", () => {
    expect(analyze(cards("9S 9S 9H"))).toBeNull();
    expect(analyze(cards("9S 9H 9D 9C *"))).toBeNull();
  });

  it("joker in een set neemt een ontbrekende kleur", () => {
    const info = analyze(cards("7S 7H *"))!;
    expect(info.value).toBe(21);
    const slot = info.layout.find((s) => isJoker(s.card))!;
    expect(slot.rank).toBe(7);
    expect([2, 3]).toContain(slot.suit);
  });

  it("rijen: volgorde maakt niet uit, aas laag en hoog, niet rond", () => {
    expect(analyze(cards("7H 5H 6H"))?.layout.map((s) => s.rank)).toEqual([5, 6, 7]);
    expect(analyze(cards("AD 2D 3D"))?.value).toBe(6);
    expect(analyze(cards("VS HS AS"))?.layout.map((s) => s.rank)).toEqual([12, 13, 14]);
    expect(analyze(cards("VS HS AS"))?.value).toBe(31);
    expect(analyze(cards("HS AS 2S"))).toBeNull();
    expect(analyze(cards("5H 6S 7H"))).toBeNull();
    expect(analyze(cards("5H 7H 9H"))).toBeNull();
  });

  it("joker vult een gat of verlengt de rij zo hoog mogelijk", () => {
    expect(analyze(cards("5H * 7H"))?.layout.map((s) => s.rank)).toEqual([5, 6, 7]);
    expect(analyze(cards("5H 6H *"))?.layout.map((s) => s.rank)).toEqual([5, 6, 7]);
  });

  it("minstens twee echte kaarten", () => {
    expect(analyze(cards("5H * *"))).toBeNull();
  });

  it("analyzeAll geeft elke betekenis van de joker", () => {
    expect(analyzeAll(cards("AD AS *")).map((o) => jokerMeanings(o))).toEqual([
      [{ rank: 1, suit: 1 }],
      [{ rank: 1, suit: 3 }],
    ]);
    expect(analyzeAll(cards("6H 7H *")).map((o) => jokerMeanings(o)[0].rank)).toEqual([5, 8]);
  });

  it("aanleggen houdt de betekenis van een joker die al lag", () => {
    const first = analyzeAll(cards("6H 7H *"))[0]; // joker als 5♥
    const added = analyzeKeeping([...cards("6H 7H *"), ...cards("8H", 10)], first)!;
    expect(added.layout.map((s) => s.rank)).toEqual([5, 6, 7, 8]);
  });
});
