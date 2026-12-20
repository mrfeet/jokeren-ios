// Hoe de computer combinaties in zijn hand zoekt, en de moeilijkheidsgraden.
// Overgezet uit Jokeren/AI.swift; houd beide versies gelijk.

import { analyze, type Card, isJoker, SUITS, type Suit } from "./cards.ts";

export type Difficulty = "easy" | "normal" | "hard";

/** Een mogelijke combinatie in een hand. */
export interface Candidate {
  cards: Card[];
  value: number;
  jokers: number;
}

export const candidateScore = (c: Candidate) => c.value - c.jokers * 12 + c.cards.length;

/** Alle sets en rijen die in deze hand te maken zijn (met hooguit één joker). */
export function candidates(hand: Card[]): Candidate[] {
  const out: Candidate[] = [];
  const naturals = hand.filter((c) => !isJoker(c));
  const joker = hand.find(isJoker);

  const add = (cards: Card[]) => {
    if (new Set(cards.map((c) => c.id)).size !== cards.length) return;
    const info = analyze(cards);
    if (!info) return;
    out.push({ cards, value: info.value, jokers: cards.filter(isJoker).length });
  };

  // Sets
  for (let rank = 1; rank <= 13; rank++) {
    const seen = new Set<Suit>();
    const group: Card[] = [];
    for (const card of naturals) {
      if (card.rank === rank && card.suit !== null && !seen.has(card.suit)) {
        seen.add(card.suit);
        group.push(card);
      }
    }
    if (group.length >= 3) add(group.slice(0, 4));
    if (group.length === 2 && joker) add([...group, joker]);
  }

  // Rijen
  for (const suit of SUITS) {
    const byRank = new Map<number, Card>();
    for (const card of naturals) if (card.suit === suit && !byRank.has(card.rank)) byRank.set(card.rank, card);
    const ace = byRank.get(1);
    if (ace) byRank.set(14, ace);

    const segments: { start: number; cards: Card[] }[] = [];
    let current: Card[] = [];
    for (let r = 1; r <= 15; r++) {
      const card = byRank.get(r);
      if (card) current.push(card);
      else {
        if (current.length > 0) segments.push({ start: r - current.length, cards: current });
        current = [];
      }
    }
    segments.forEach((seg, i) => {
      if (seg.cards.length >= 3) add(seg.cards.slice(0, 13));
      if (!joker) return;
      if (seg.cards.length === 2) add([...seg.cards, joker]);
      const next = segments[i + 1];
      if (next && next.start === seg.start + seg.cards.length + 1) {
        add([...seg.cards, joker, ...next.cards].slice(0, 13));
      }
    });
  }
  return out;
}

function maxBy<T>(items: T[], score: (t: T) => number): T | undefined {
  let best: T | undefined;
  for (const item of items) if (best === undefined || score(item) > score(best)) best = item;
  return best;
}

/** Kiest steeds de beste combinatie uit de resterende kaarten. */
export function findMelds(hand: Card[]): Candidate[] {
  let rest = hand.slice();
  const result: Candidate[] = [];
  for (;;) {
    const pick = maxBy(candidates(rest), candidateScore);
    if (!pick) break;
    result.push(pick);
    const ids = new Set(pick.cards.map((c) => c.id));
    rest = rest.filter((c) => !ids.has(c.id));
  }
  return result;
}

/**
 * Voor de moeilijke computer: alle combinaties die in de hand te maken zijn, ook kortere
 * stukken van een rij en sets van drie uit een set van vier.
 */
export function allCandidates(hand: Card[]): Candidate[] {
  const out: Candidate[] = [];
  const seen = new Set<string>();
  const add = (cards: Card[]) => {
    const key = cards.map((c) => c.id).sort((a, b) => a - b).join(",");
    if (seen.has(key)) return;
    const info = analyze(cards);
    if (!info) return;
    seen.add(key);
    out.push({ cards, value: info.value, jokers: cards.filter(isJoker).length });
  };
  for (const c of candidates(hand)) {
    add(c.cards);
    const type = analyze(c.cards)?.type;
    if (c.cards.length === 4 && type === "set") {
      c.cards.forEach((_, skip) => add(c.cards.filter((_, i) => i !== skip)));
    }
    if (c.cards.length > 3 && type === "run") {
      const n = c.cards.length;
      for (let len = 3; len < n; len++) {
        for (let start = 0; start <= n - len; start++) add(c.cards.slice(start, start + len));
      }
    }
  }
  return out;
}

/** Zoekt de verdeling van de hand in combinaties met de hoogste totale score. */
export function bestMelds(hand: Card[]): Candidate[] {
  const memo = new Map<string, { score: number; picks: Candidate[] }>();
  let budget = 20_000;

  const search = (rest: Card[]): { score: number; picks: Candidate[] } => {
    const key = rest.map((c) => c.id).sort((a, b) => a - b).join(",");
    const hit = memo.get(key);
    if (hit) return hit;
    let best = { score: 0, picks: [] as Candidate[] };
    budget--;
    if (budget > 0) {
      for (const c of allCandidates(rest)) {
        const ids = new Set(c.cards.map((x) => x.id));
        const sub = search(rest.filter((x) => !ids.has(x.id)));
        const score = candidateScore(c) + sub.score;
        if (score > best.score) best = { score, picks: [c, ...sub.picks] };
      }
    }
    memo.set(key, best);
    return best;
  };

  const found = search(hand).picks;
  const greedy = findMelds(hand);
  const sum = (cs: Candidate[]) => cs.reduce((t, c) => t + candidateScore(c), 0);
  return sum(greedy) > sum(found) ? greedy : found;
}
