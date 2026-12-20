// Spelverloop van één spel Jokeren: delen, beurten, zetten controleren en punten tellen.
// Overgezet uit Jokeren/Game.swift. Geen netwerkcode en geen timers: `Room` regelt wie er speelt.

import { bestMelds, type Difficulty, findMelds } from "./ai.ts";
import {
  analyze,
  analyzeAll,
  analyzeKeeping,
  type Card,
  isJoker,
  keptOptions,
  makeDeck,
  matchJokers,
  type MeldInfo,
  penalty,
  type Rng,
  shuffle,
  type Slot,
} from "./cards.ts";

export interface GameOptions {
  /** Punten die je nodig hebt om uit te komen (30, 40 of 51). */
  minOpen: number;
  /** Het spel eindigt als iemand dit aantal strafpunten heeft; 0 = één ronde. */
  endScore: number;
  /** Spelregel "Neem joker op hand". */
  jokerToHand: boolean;
  /** Spelregel "Zet joker alleen tegen gekozen kleur in". */
  exactSetSwap: boolean;
}

export const defaultOptions: GameOptions = { minOpen: 30, endScore: 100, jokerToHand: true, exactSetSwap: false };

export interface PlayerState {
  hand: Card[];
  opened: boolean;
  score: number;
  difficulty: Difficulty;
}

export interface Meld {
  id: number;
  owner: number;
  cards: Card[];
  info: MeldInfo;
}

export type Phase = "draw" | "play" | "roundOver" | "gameOver";

export interface JokerSwap {
  meldID: number;
  jokerID: number;
  cardID: number;
}

/**
 * Een regel in het verloop. De apps maken er tekst van in hun eigen taal;
 * `p` is altijd de stoel (0–3) van de speler.
 */
export type LogEntry =
  | { t: "roundStarts"; round: number; p: number }
  | { t: "reshuffled" }
  | { t: "outOfCards" }
  | { t: "wentOutAndWon"; p: number; round: number }
  | { t: "tookFromDiscard"; p: number; card: Card }
  | { t: "drewFromStock"; p: number }
  | { t: "laidMeld"; p: number; type: "set" | "run"; value: number }
  | { t: "laidMelds"; p: number; count: number }
  | { t: "wentDown"; p: number; total: number }
  | { t: "discarded"; p: number; card: Card }
  | { t: "putBack"; p: number }
  | { t: "swappedJoker"; p: number }
  | { t: "putJokerBack"; p: number }
  | { t: "addedCards"; p: number; cards: Card[] }
  | { t: "joined"; p: number }
  | { t: "disconnected"; p: number }
  | { t: "computerTakesOver"; p: number }
  | { t: "playerBack"; p: number };

export interface RoundResult {
  round: number;
  /** Stoel van de winnaar, of null als de kaarten op zijn. */
  winner: number | null;
  rows: { p: number; points: number; total: number }[];
  gameOver: boolean;
  /** Stoelen met de minste strafpunten als het spel voorbij is. */
  champions: number[];
}

/** Een ongeldige zet. `code` is een sleutel die de apps vertalen. */
export class RuleError extends Error {
  code: string;
  constructor(code: string) {
    super(code);
    this.code = code;
  }
}

/** Kaarten met de gekozen betekenis van de jokers: `{id, rank, suit}` per joker. */
export type JokerSpec = { id: number; rank: number; suit: number }[];

export class JokerenGame {
  players: PlayerState[];
  stock: Card[] = [];
  discard: Card[] = [];
  melds: Meld[] = [];
  current = 0;
  phase: Phase = "draw";
  /** De kaart die van de aflegstapel is gepakt en deze beurt gebruikt moet worden. */
  tookID: number | null = null;
  /** De laatst gepakte kaart (om hem in de app op te laten lichten). */
  newID: number | null = null;
  swaps: JokerSwap[] = [];
  round = 0;
  log: LogEntry[] = [];
  roundResult: RoundResult | null = null;
  dealer: number;
  private meldCounter = 0;
  options: GameOptions;
  private rng: Rng;

  constructor(playerCount: number, options: GameOptions, rng: Rng, difficulty: Difficulty[] = []) {
    this.options = options;
    this.rng = rng;
    this.players = Array.from({ length: playerCount }, (_, i) => ({
      hand: [],
      opened: false,
      score: 0,
      difficulty: difficulty[i] ?? "normal",
    }));
    this.dealer = Math.floor(rng() * playerCount);
  }

  // MARK: Spelverloop

  newRound(): void {
    this.round++;
    this.dealer = (this.dealer + 1) % this.players.length;
    const deck = makeDeck(this.rng);
    this.melds = [];
    this.tookID = null;
    this.newID = null;
    this.swaps = [];
    this.roundResult = null;
    for (const p of this.players) {
      p.hand = deck.splice(0, 13);
      p.opened = false;
    }
    this.discard = [deck.pop() as Card];
    this.stock = deck;
    this.current = (this.dealer + 1) % this.players.length;
    this.addLog({ t: "roundStarts", round: this.round, p: this.current });
    this.startTurn();
  }

  private startTurn(): void {
    this.phase = "draw";
    this.tookID = null;
    this.swaps = [];
  }

  private nextTurn(): void {
    this.current = (this.current + 1) % this.players.length;
    this.startTurn();
  }

  addLog(entry: LogEntry): void {
    this.log.unshift(entry);
    if (this.log.length > 80) this.log.pop();
  }

  private drawFromStock(): Card | null {
    if (this.stock.length === 0) {
      const top = this.discard.pop();
      if (!top) return null;
      this.stock = shuffle(this.discard, this.rng);
      this.discard = [top];
      if (this.stock.length > 0) this.addLog({ t: "reshuffled" });
    }
    return this.stock.pop() ?? null;
  }

  private placeMeld(pi: number, cards: Card[], chosen?: MeldInfo | null): boolean {
    const info = chosen ?? analyze(cards);
    if (!info) return false;
    const ids = new Set(cards.map((c) => c.id));
    this.players[pi].hand = this.players[pi].hand.filter((c) => !ids.has(c.id));
    this.melds.push({ id: this.meldCounter++, owner: pi, cards, info });
    return true;
  }

  private addTo(pi: number, mi: number, cards: Card[], chosen?: MeldInfo | null): void {
    const meld = this.melds[mi];
    meld.cards = [...meld.cards, ...cards];
    const info = chosen ?? analyzeKeeping(meld.cards, meld.info);
    if (info) meld.info = info;
    const ids = new Set(cards.map((c) => c.id));
    this.players[pi].hand = this.players[pi].hand.filter((c) => !ids.has(c.id));
  }

  canSwap(meld: Meld, slot: Slot, card: Card): boolean {
    if (isJoker(card) || !isJoker(slot.card)) return false;
    if (meld.info.type === "set") {
      if (card.rank !== slot.rank) return false;
      if (this.options.exactSetSwap && card.suit !== slot.suit) return false;
      if (meld.cards.some((c) => !isJoker(c) && c.suit === card.suit)) return false;
    } else {
      if (card.suit !== slot.suit || card.rank !== (slot.rank === 14 ? 1 : slot.rank)) return false;
    }
    return analyze(meld.cards.map((c) => (c.id === slot.card.id ? card : c))) !== null;
  }

  private doSwap(pi: number, mi: number, slot: Slot, card: Card): void {
    const meld = this.melds[mi];
    meld.cards = meld.cards.map((c) => (c.id === slot.card.id ? card : c));
    // De echte kaart neemt precies de plek van de joker in; de andere jokers blijven wat ze waren.
    const layout = meld.info.layout.map((s) => (s.card.id === slot.card.id ? { card, rank: s.rank, suit: s.suit } : s));
    meld.info = { type: meld.info.type, layout, value: meld.info.value };
    const p = this.players[pi];
    p.hand = p.hand.filter((c) => c.id !== card.id);
    p.hand.push(slot.card);
    this.swaps.push({ meldID: meld.id, jokerID: slot.card.id, cardID: card.id });
  }

  /** Geruilde jokers die nog in de hand zitten terwijl ze terug op tafel moeten. */
  pendingSwaps(pi: number): JokerSwap[] {
    if (this.options.jokerToHand || !this.players[pi]) return [];
    return this.swaps.filter((s) => this.players[pi].hand.some((c) => c.id === s.jokerID));
  }

  private reverseSwap(pi: number, swap: JokerSwap): void {
    const meld = this.melds.find((m) => m.id === swap.meldID);
    const p = this.players[pi];
    const card = meld?.cards.find((c) => c.id === swap.cardID);
    const joker = p.hand.find((c) => c.id === swap.jokerID);
    if (!meld || !card || !joker) return;
    meld.cards = meld.cards.map((c) => (c.id === card.id ? joker : c));
    const layout = meld.info.layout.map((s) => (s.card.id === card.id ? { card: joker, rank: s.rank, suit: s.suit } : s));
    meld.info = { type: meld.info.type, layout, value: meld.info.value };
    p.hand = p.hand.filter((c) => c.id !== joker.id);
    p.hand.push(card);
    this.swaps = this.swaps.filter((s) => s !== swap);
  }

  tookCardPending(pi: number): boolean {
    return this.tookID !== null && this.players[pi].hand.some((c) => c.id === this.tookID);
  }

  /** Eindigt de ronde als de speler geen kaarten meer heeft. */
  private checkOut(pi: number): boolean {
    if (this.players[pi].hand.length > 0) return false;
    this.endRound(pi);
    return true;
  }

  private endRoundNoCards(): void {
    this.addLog({ t: "outOfCards" });
    this.endRound(null);
  }

  private endRound(winner: number | null): void {
    const rows: RoundResult["rows"] = [];
    this.players.forEach((p, i) => {
      const points = i === winner ? 0 : p.hand.reduce((t, c) => t + penalty(c), 0);
      p.score += points;
      rows.push({ p: i, points, total: p.score });
    });
    if (winner !== null) this.addLog({ t: "wentOutAndWon", p: winner, round: this.round });
    const over = this.options.endScore === 0 || this.players.some((p) => p.score >= this.options.endScore);
    const lowest = Math.min(...this.players.map((p) => p.score));
    this.roundResult = {
      round: this.round,
      winner,
      rows,
      gameOver: over,
      champions: over ? this.players.map((p, i) => (p.score === lowest ? i : -1)).filter((i) => i >= 0) : [],
    };
    this.phase = over ? "gameOver" : "roundOver";
  }

  // MARK: Zetten van een speler (mens of app). Gooien `RuleError` bij een ongeldige zet.

  private requireTurn(pi: number, phase?: Phase): void {
    if (this.phase === "roundOver" || this.phase === "gameOver") throw new RuleError("roundOver");
    if (pi !== this.current) throw new RuleError("notYourTurn");
    if (phase && this.phase !== phase) throw new RuleError(phase === "draw" ? "alreadyDrew" : "drawFirst");
  }

  private handCards(pi: number, ids: number[]): Card[] {
    const hand = this.players[pi].hand;
    if (new Set(ids).size !== ids.length) throw new RuleError("unknownCard");
    return ids.map((id) => {
      const c = hand.find((x) => x.id === id);
      if (!c) throw new RuleError("unknownCard");
      return c;
    });
  }

  draw(pi: number, fromDiscard: boolean): Card | null {
    this.requireTurn(pi, "draw");
    let card: Card;
    if (fromDiscard) {
      const top = this.discard.pop();
      if (!top) throw new RuleError("discardEmpty");
      card = top;
      this.tookID = top.id;
      this.addLog({ t: "tookFromDiscard", p: pi, card });
    } else {
      const top = this.drawFromStock();
      if (!top) {
        this.endRoundNoCards();
        return null;
      }
      card = top;
      this.addLog({ t: "drewFromStock", p: pi });
    }
    this.players[pi].hand.push(card);
    this.newID = card.id;
    this.phase = "play";
    return card;
  }

  undoTake(pi: number): void {
    this.requireTurn(pi, "play");
    const t = this.tookID;
    const card = this.players[pi].hand.find((c) => c.id === t);
    if (t === null || !card) throw new RuleError("nothingToUndo");
    this.players[pi].hand = this.players[pi].hand.filter((c) => c.id !== t);
    this.discard.push(card);
    this.tookID = null;
    this.phase = "draw";
    this.addLog({ t: "putBack", p: pi });
  }

  /** Uitkomen: alle klaargelegde combinaties tegelijk, samen minstens `minOpen` punten. */
  open(pi: number, melds: { cards: number[]; jokers?: JokerSpec }[]): void {
    this.requireTurn(pi, "play");
    if (this.players[pi].opened) throw new RuleError("alreadyOpened");
    if (melds.length === 0) throw new RuleError("needPointsToOpen");
    const all = melds.flatMap((m) => m.cards);
    this.handCards(pi, all); // controleert dat elke kaart één keer in de hand zit
    const infos = melds.map((m) => this.chooseInfo(this.handCards(pi, m.cards), m.jokers));
    const total = infos.reduce((t, i) => t + i.value, 0);
    if (total < this.options.minOpen) throw new RuleError("needPointsToOpen");
    melds.forEach((m, i) => this.placeMeld(pi, this.handCards(pi, m.cards), infos[i]));
    this.players[pi].opened = true;
    this.addLog({ t: "wentDown", p: pi, total });
    this.checkOut(pi);
  }

  private chooseInfo(cards: Card[], jokers?: JokerSpec): MeldInfo {
    const options = analyzeAll(cards);
    if (options.length === 0) throw new RuleError("invalidMeld");
    if (jokers && jokers.length > 0) {
      const match = matchJokers(options, jokers);
      if (!match) throw new RuleError("invalidMeld");
      return match;
    }
    return analyze(cards) as MeldInfo;
  }

  /** Een nieuwe combinatie leggen, nadat je bent uitgekomen. */
  meld(pi: number, cardIDs: number[], jokers?: JokerSpec): void {
    this.requireTurn(pi, "play");
    if (!this.players[pi].opened) throw new RuleError("mustOpenFirst");
    const cards = this.handCards(pi, cardIDs);
    const info = this.chooseInfo(cards, jokers);
    this.placeMeld(pi, cards, info);
    this.addLog({ t: "laidMeld", p: pi, type: info.type, value: info.value });
    this.checkOut(pi);
  }

  /** Aanleggen bij een combinatie op tafel. */
  layOff(pi: number, meldID: number, cardIDs: number[], jokers?: JokerSpec): void {
    this.requireTurn(pi, "play");
    if (!this.players[pi].opened) throw new RuleError("mustOpenFirst");
    const mi = this.melds.findIndex((m) => m.id === meldID);
    if (mi < 0) throw new RuleError("unknownMeld");
    const cards = this.handCards(pi, cardIDs);
    if (cards.length === 0) throw new RuleError("selectCardsFirst");
    const all = analyzeAll([...this.melds[mi].cards, ...cards]);
    if (all.length === 0) throw new RuleError("doesNotFit");
    const kept = keptOptions(all, this.melds[mi].info);
    let info: MeldInfo | null = kept.length === 1 ? kept[0] : null;
    if (jokers && jokers.length > 0) {
      info = matchJokers(kept.length > 0 ? kept : all, jokers);
      if (!info) throw new RuleError("doesNotFit");
    }
    this.addTo(pi, mi, cards, info);
    this.addLog({ t: "addedCards", p: pi, cards });
    this.checkOut(pi);
  }

  /** Een joker op tafel ruilen tegen de echte kaart die hij voorstelt. */
  swap(pi: number, meldID: number, jokerID: number, cardID: number): void {
    this.requireTurn(pi, "play");
    if (!this.players[pi].opened) throw new RuleError("mustOpenFirst");
    const mi = this.melds.findIndex((m) => m.id === meldID);
    if (mi < 0) throw new RuleError("unknownMeld");
    const slot = this.melds[mi].info.layout.find((s) => s.card.id === jokerID);
    const [card] = this.handCards(pi, [cardID]);
    if (!slot || !this.canSwap(this.melds[mi], slot, card)) throw new RuleError("cannotSwap");
    this.doSwap(pi, mi, slot, card);
    this.addLog({ t: "swappedJoker", p: pi });
  }

  /** Zonder "Neem joker op hand": de geruilde jokers terugleggen. */
  undoSwaps(pi: number): void {
    this.requireTurn(pi, "play");
    const pending = this.pendingSwaps(pi);
    if (pending.length === 0) throw new RuleError("nothingToUndo");
    for (const s of pending.slice().reverse()) this.reverseSwap(pi, s);
    this.addLog({ t: "putJokerBack", p: pi });
  }

  discardCard(pi: number, cardID: number): void {
    this.requireTurn(pi, "play");
    const [card] = this.handCards(pi, [cardID]);
    if (this.tookCardPending(pi) || card.id === this.tookID) throw new RuleError("mustUseTakenCard");
    if (this.pendingSwaps(pi).length > 0) throw new RuleError("mustPlaceSwappedJoker");
    this.players[pi].hand = this.players[pi].hand.filter((c) => c.id !== card.id);
    this.discard.push(card);
    this.addLog({ t: "discarded", p: pi, card });
    if (this.checkOut(pi)) return;
    this.nextTurn();
  }

  // MARK: De computer (ook als hij de plaats van een weggevallen speler inneemt)

  /** Stap 1 van een computerbeurt: een kaart pakken. Geeft de gepakte kaart en of hij gebruikt moet worden. */
  aiDraw(pi: number): { card: Card; mustUse: boolean } | null {
    const p = this.players[pi];
    // Neemt de computer het midden in een beurt over, dan gaat een gepakte aflegkaart eerst terug.
    if (this.phase === "play" && this.tookCardPending(pi)) this.undoTake(pi);
    if (this.phase === "play") return { card: p.hand[p.hand.length - 1], mustUse: false };
    const level = p.difficulty;
    let mustUse = false;
    let takeDiscard = false;
    const top = this.discard[this.discard.length - 1];
    if (level !== "easy" && top && !isJoker(top)) {
      const melds = findMelds([...p.hand, top]);
      const uses = melds.some((m) => m.cards.includes(top));
      const total = melds.reduce((t, m) => t + m.value, 0);
      const canLayOff = p.opened && this.melds.some((m) => analyze([...m.cards, top]) !== null);
      if (uses && (p.opened || total >= this.options.minOpen)) {
        takeDiscard = true;
        mustUse = true;
      } else if (canLayOff && p.hand.length > 2) {
        takeDiscard = true;
      }
    }
    const card = this.draw(pi, takeDiscard);
    if (!card) return null;
    return { card, mustUse };
  }

  /** Stap 2: uitkomen, combinaties leggen, aanleggen en jokers ruilen. Geeft true als de ronde voorbij is. */
  aiPlay(pi: number, card: Card, mustUse: boolean): boolean {
    const p = this.players[pi];
    const level = p.difficulty;
    if (!p.opened) {
      const found = level === "hard" ? bestMelds(p.hand) : findMelds(p.hand);
      const total = found.reduce((t, m) => t + m.value, 0);
      if (total >= this.options.minOpen) {
        for (const m of found) this.placeMeld(pi, m.cards);
        p.opened = true;
        this.addLog({ t: "wentDown", p: pi, total });
      }
    }
    if (p.opened) {
      for (let pass = 0; pass < (level === "easy" ? 1 : 30); pass++) {
        let changed = false;

        if (level !== "easy") {
          swapSearch: for (let mi = 0; mi < this.melds.length; mi++) {
            for (const slot of this.melds[mi].info.layout) {
              if (!isJoker(slot.card)) continue;
              const c = p.hand.find((h) => this.canSwap(this.melds[mi], slot, h));
              if (c) {
                this.doSwap(pi, mi, slot, c);
                this.addLog({ t: "swappedJoker", p: pi });
                changed = true;
                break swapSearch;
              }
            }
          }
        }

        const found = findMelds(p.hand);
        if (found.length > 0) {
          for (const m of found) this.placeMeld(pi, m.cards);
          this.addLog({ t: "laidMelds", p: pi, count: found.length });
          changed = true;
        }

        let laidOff = 0;
        for (const c of p.hand.slice()) {
          if (level === "easy" && laidOff >= 1) break;
          if (!p.hand.some((h) => h.id === c.id)) continue;
          if (isJoker(c) && p.hand.length > 1) continue;
          const mi = this.melds.findIndex((m) => analyze([...m.cards, c]) !== null);
          if (mi >= 0) {
            this.addTo(pi, mi, [c]);
            this.addLog({ t: "addedCards", p: pi, cards: [c] });
            laidOff++;
            changed = true;
          }
        }
        if (!changed || p.hand.length === 0) break;
      }
    }
    for (const swap of this.pendingSwaps(pi)) {
      const joker = p.hand.find((c) => c.id === swap.jokerID);
      if (!joker) continue;
      const mi = this.melds.findIndex((m) => analyze([...m.cards, joker]) !== null);
      if (mi >= 0) {
        this.addTo(pi, mi, [joker]);
        this.addLog({ t: "addedCards", p: pi, cards: [joker] });
      } else {
        this.reverseSwap(pi, swap);
        this.addLog({ t: "putJokerBack", p: pi });
      }
    }
    if (mustUse && p.hand.some((c) => c.id === card.id)) {
      const m = findMelds(p.hand).find((x) => x.cards.some((c) => c.id === card.id));
      if (m) this.placeMeld(pi, m.cards);
    }
    // Kon de gepakte aflegkaart toch niet gebruikt worden, dan telt hij als gewone kaart.
    this.tookID = null;
    return this.checkOut(pi);
  }

  /** Stap 3: een kaart afleggen. */
  aiDiscard(pi: number, avoid: Card): void {
    const d = this.chooseDiscard(pi, avoid);
    this.discardCard(pi, d.id);
  }

  /** Een hele computerbeurt in één keer (voor tests en simulaties). */
  aiTurn(pi: number): void {
    const drawn = this.aiDraw(pi);
    if (!drawn) return;
    if (this.aiPlay(pi, drawn.card, drawn.mustUse)) return;
    this.aiDiscard(pi, drawn.card);
  }

  chooseDiscard(pi: number, avoid: Card): Card {
    const p = this.players[pi];
    const hand = p.hand;
    const options = hand.filter((c) => !isJoker(c) && c.id !== avoid.id);
    const pool = options.length > 0 ? options : hand;
    const level = p.difficulty;
    if (level === "easy") return pool[Math.floor(this.rng() * pool.length)];
    const almostOut = this.players.some((o, i) => i !== pi && o.hand.length <= 5);
    let best = pool[0];
    let bestScore = Number.MAX_VALUE;
    for (const c of pool) {
      let use = 0;
      for (const o of hand) {
        if (o.id === c.id || isJoker(o) || isJoker(c)) continue;
        if (o.rank === c.rank && o.suit !== c.suit) use += 3;
        if (o.suit === c.suit) {
          const d = Math.abs(o.rank - c.rank);
          if (d === 1) use += 3;
          else if (d === 2) use += 1.5;
        }
      }
      const fitsTable = this.melds.some((m) => analyze([...m.cards, c]) !== null);
      if (p.opened && fitsTable) use += 5;
      const weight = level === "hard" && almostOut ? 4 : 1;
      const score = use * 10 - penalty(c) * weight;
      if (score < bestScore) {
        bestScore = score;
        best = c;
      }
    }
    return best;
  }
}
