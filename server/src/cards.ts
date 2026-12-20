// Kaarten, het deck en de controle van sets en rijen.
// Overgezet uit Jokeren/Cards.swift; houd beide versies gelijk.

/** 0 ♠, 1 ♥, 2 ♦, 3 ♣ (zelfde volgorde als `Suit` in Swift). */
export type Suit = 0 | 1 | 2 | 3;
export const SUITS: Suit[] = [0, 1, 2, 3];

/** Een speelkaart. Een joker heeft geen kleur (`suit === null`) en rang 0. */
export interface Card {
  id: number;
  suit: Suit | null;
  rank: number;
}

export const isJoker = (c: Card): boolean => c.suit === null;

/** Strafpunten als de kaart aan het eind van de ronde nog in de hand zit. */
export function penalty(c: Card): number {
  if (isJoker(c)) return 25;
  if (c.rank === 1) return 11;
  return c.rank >= 11 ? 10 : c.rank;
}

/** Waarde van een rang in een combinatie. 14 is een hoge aas (11), 1 een lage aas (1). */
export function meldValue(rank: number): number {
  if (rank === 14) return 11;
  if (rank === 1) return 1;
  return rank >= 11 ? 10 : rank;
}

/** Toevalsgenerator: geeft een getal in [0, 1). */
export type Rng = () => number;

/** Voorspelbare toevalsgenerator (mulberry32), zodat tests herhaalbaar zijn. */
export function seededRng(seed: number): Rng {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

export function shuffle<T>(items: T[], rng: Rng): T[] {
  const out = items.slice();
  for (let i = out.length - 1; i > 0; i--) {
    const j = Math.floor(rng() * (i + 1));
    [out[i], out[j]] = [out[j], out[i]];
  }
  return out;
}

/** Twee spellen van 52 kaarten plus 4 jokers (108 kaarten), geschud. */
export function makeDeck(rng: Rng): Card[] {
  const cards: Card[] = [];
  let id = 0;
  for (let d = 0; d < 2; d++) {
    for (const suit of SUITS) {
      for (let rank = 1; rank <= 13; rank++) cards.push({ id: id++, suit, rank });
    }
  }
  for (let j = 0; j < 4; j++) cards.push({ id: id++, suit: null, rank: 0 });
  return shuffle(cards, rng);
}

// MARK: Combinaties

export type MeldType = "set" | "run";

/** Een plek in een combinatie: welke kaart ligt er en welke kaart stelt hij voor. */
export interface Slot {
  card: Card;
  rank: number;
  suit: Suit;
}

export interface MeldInfo {
  type: MeldType;
  layout: Slot[];
  value: number;
}

/**
 * Controleert of kaarten een geldige set of rij vormen.
 * Set: 3–4 gelijke rangen in verschillende kleuren. Rij: minstens 3 opeenvolgend in één kleur,
 * aas laag (A-2-3) of hoog (V-H-A). Minstens twee echte kaarten per combinatie.
 */
export function analyze(cards: Card[]): MeldInfo | null {
  if (cards.length < 3) return null;
  const naturals = cards.filter((c) => !isJoker(c));
  const jokers = cards.filter(isJoker);
  if (naturals.length < 2) return null;

  // Set
  if (naturals.every((c) => c.rank === naturals[0].rank) && cards.length <= 4) {
    const suits = new Set(naturals.map((c) => c.suit as Suit));
    if (suits.size !== naturals.length) return null;
    const rank = naturals[0].rank;
    const missing = SUITS.filter((s) => !suits.has(s));
    const layout: Slot[] = naturals
      .slice()
      .sort((a, b) => (a.suit as number) - (b.suit as number))
      .map((c) => ({ card: c, rank, suit: c.suit as Suit }));
    jokers.forEach((joker, i) => layout.push({ card: joker, rank, suit: missing[i] }));
    const each = rank === 1 ? 11 : meldValue(rank);
    return { type: "set", layout, value: each * cards.length };
  }

  // Rij
  const suit = naturals[0].suit as Suit;
  if (!naturals.every((c) => c.suit === suit) || cards.length > 13) return null;
  const hasAce = naturals.some((c) => c.rank === 1);
  let best: MeldInfo | null = null;

  for (const aceHigh of hasAce ? [false, true] : [false]) {
    const ranks = naturals.map((c) => (c.rank === 1 && aceHigh ? 14 : c.rank));
    if (new Set(ranks).size !== ranks.length) continue;
    let low = 1;
    let high = 14;
    if (hasAce) {
      if (aceHigh) low = 2;
      else high = 13;
    }
    let lo = Math.min(...ranks);
    let hi = Math.max(...ranks);
    const gaps = hi - lo + 1 - ranks.length;
    if (gaps > jokers.length) continue;
    let extra = jokers.length - gaps;
    while (extra > 0 && hi < high) { hi++; extra--; }
    while (extra > 0 && lo > low) { lo--; extra--; }
    if (extra !== 0) continue;

    const byRank = new Map<number, Card>();
    naturals.forEach((c, i) => byRank.set(ranks[i], c));
    const jokerQueue = jokers.slice();
    const layout: Slot[] = [];
    let value = 0;
    for (let r = lo; r <= hi; r++) {
      const card = byRank.get(r) ?? jokerQueue.shift();
      if (!card) break;
      layout.push({ card, rank: r, suit });
      value += meldValue(r);
    }
    if (layout.length === cards.length && value > (best?.value ?? -1)) {
      best = { type: "run", layout, value };
    }
  }
  return best;
}

/** De kaart die een joker in een combinatie voorstelt. */
export interface JokerMeaning {
  rank: number;
  suit: Suit;
}

const compareMeaning = (a: JokerMeaning, b: JokerMeaning) => a.rank - b.rank || a.suit - b.suit;

/** Welke kaarten de jokers voorstellen, gesorteerd. */
export function jokerMeanings(info: MeldInfo): JokerMeaning[] {
  return info.layout
    .filter((s) => isJoker(s.card))
    .map((s) => ({ rank: s.rank, suit: s.suit }))
    .sort(compareMeaning);
}

function compareMeanings(a: JokerMeaning[], b: JokerMeaning[]): number {
  for (let i = 0; i < Math.min(a.length, b.length); i++) {
    const c = compareMeaning(a[i], b[i]);
    if (c !== 0) return c;
  }
  return a.length - b.length;
}

function combinations<T>(items: T[], size: number): T[][] {
  if (size === 0) return [[]];
  if (items.length < size) return [];
  const [head, ...tail] = items;
  return [...combinations(tail, size - 1).map((c) => [head, ...c]), ...combinations(tail, size)];
}

/**
 * Alle geldige manieren om de kaarten als combinatie te leggen: één per mogelijke betekenis van de jokers.
 * Geordend van lage naar hoge jokerwaarde; zonder jokers is er hoogstens één mogelijkheid.
 */
export function analyzeAll(cards: Card[]): MeldInfo[] {
  if (!analyze(cards)) return [];
  const naturals = cards.filter((c) => !isJoker(c));
  const jokers = cards.filter(isJoker);
  const options: MeldInfo[] = [];

  if (naturals.every((c) => c.rank === naturals[0].rank)) {
    const rank = naturals[0].rank;
    const suits = new Set(naturals.map((c) => c.suit as Suit));
    const missing = SUITS.filter((s) => !suits.has(s));
    const base: Slot[] = naturals
      .slice()
      .sort((a, b) => (a.suit as number) - (b.suit as number))
      .map((c) => ({ card: c, rank, suit: c.suit as Suit }));
    const each = rank === 1 ? 11 : meldValue(rank);
    for (const chosen of combinations(missing, jokers.length)) {
      const layout = [...base, ...jokers.map((j, i) => ({ card: j, rank, suit: chosen[i] }))];
      options.push({ type: "set", layout, value: each * cards.length });
    }
  } else if (naturals[0].suit !== null) {
    const suit = naturals[0].suit;
    const hasAce = naturals.some((c) => c.rank === 1);
    const n = cards.length;
    for (const aceHigh of hasAce ? [false, true] : [false]) {
      const ranks = naturals.map((c) => (c.rank === 1 && aceHigh ? 14 : c.rank));
      if (new Set(ranks).size !== ranks.length) continue;
      let low = 1;
      let high = 14;
      if (hasAce) {
        if (aceHigh) low = 2;
        else high = 13;
      }
      const lo = Math.min(...ranks);
      const hi = Math.max(...ranks);
      if (hi - lo + 1 > n) continue;
      const byRank = new Map<number, Card>();
      naturals.forEach((c, i) => byRank.set(ranks[i], c));
      for (let start = Math.max(low, hi - n + 1); start <= lo; start++) {
        if (start + n - 1 > high) continue;
        const jokerQueue = jokers.slice();
        const layout: Slot[] = [];
        let value = 0;
        for (let r = start; r < start + n; r++) {
          const card = byRank.get(r) ?? jokerQueue.shift();
          if (!card) break;
          layout.push({ card, rank: r, suit });
          value += meldValue(r);
        }
        if (layout.length === n) options.push({ type: "run", layout, value });
      }
    }
  }

  // Dubbele mogelijkheden (zelfde kaarten voor de jokers) maar één keer.
  const seen = new Set<string>();
  return options
    .filter((o) => {
      const key = JSON.stringify(jokerMeanings(o));
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    })
    .sort((a, b) => compareMeanings(jokerMeanings(a), jokerMeanings(b)));
}

/** De mogelijkheden waarin elke joker uit `previous` nog dezelfde kaart voorstelt. */
export function keptOptions(options: MeldInfo[], previous: MeldInfo): MeldInfo[] {
  const old = new Map<number, Slot>();
  for (const s of previous.layout) if (isJoker(s.card) && !old.has(s.card.id)) old.set(s.card.id, s);
  return options.filter((o) =>
    o.layout.every((slot) => {
      const was = old.get(slot.card.id);
      return !was || (was.rank === slot.rank && was.suit === slot.suit);
    }),
  );
}

/**
 * Analyseert de kaarten opnieuw (bijvoorbeeld na aanleggen) en laat de jokers die al in de
 * combinatie lagen zo veel mogelijk dezelfde kaart voorstellen als in `previous`.
 */
export function analyzeKeeping(cards: Card[], previous: MeldInfo): MeldInfo | null {
  const kept = keptOptions(analyzeAll(cards), previous);
  let best: MeldInfo | null = null;
  for (const k of kept) if (!best || k.value > best.value) best = k;
  return best ?? analyze(cards);
}

/** Kies de mogelijkheid waarin de jokers de gevraagde kaarten voorstellen. */
export function matchJokers(options: MeldInfo[], wanted: { id: number; rank: number; suit: number }[]): MeldInfo | null {
  return (
    options.find((o) =>
      wanted.every((w) => o.layout.some((s) => s.card.id === w.id && s.rank === w.rank && s.suit === w.suit)),
    ) ?? null
  );
}

const RANK_NAMES: Record<number, string> = { 1: "A", 11: "B", 12: "V", 13: "H", 14: "A" };
const SUIT_SYMBOLS = ["♠", "♥", "♦", "♣"];

/** Korte kaartnaam voor logs en tests, bijvoorbeeld "10♥" of "joker". */
export function cardName(c: Card): string {
  if (isJoker(c)) return "joker";
  return (RANK_NAMES[c.rank] ?? String(c.rank)) + SUIT_SYMBOLS[c.suit as number];
}

/**
 * Kaarten uit een korte notatie, zoals in de Swift-tests: `"5H 6H 7H * AS"`.
 * Rang: A, 2–10, B, V, H. Kleur: S ♠, H ♥, D ♦, C ♣. `*` is een joker. Ids vanaf `base`.
 */
export function cards(spec: string, base = 0): Card[] {
  return spec
    .split(" ")
    .filter((t) => t.length > 0)
    .map((token, offset) => {
      const id = base + offset;
      if (token === "*") return { id, suit: null, rank: 0 };
      const suit = "SHDC".indexOf(token.slice(-1));
      if (suit < 0) throw new Error(`Onbekende kleur in ${token}`);
      const r = token.slice(0, -1);
      const rank = r === "A" ? 1 : r === "B" ? 11 : r === "V" ? 12 : r === "H" ? 13 : Number(r);
      if (!(rank >= 1 && rank <= 13)) throw new Error(`Onbekende rang in ${token}`);
      return { id, suit: suit as Suit, rank };
    });
}
