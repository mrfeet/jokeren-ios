import { type Card, seededRng } from "../src/cards.ts";
import { defaultOptions, type GameOptions, JokerenGame, type Meld } from "../src/game.ts";
import { analyze, cards } from "../src/cards.ts";
import type { Clock } from "../src/room.ts";

/** Een spel in een bekende toestand: speler 0 is aan de beurt, niets geschud. */
export function makeGame(opts: {
  hands: Card[][];
  stock?: Card[];
  discard?: Card[];
  melds?: Meld[];
  opened?: boolean[];
  phase?: "draw" | "play";
  options?: Partial<GameOptions>;
}): JokerenGame {
  const g = new JokerenGame(opts.hands.length, { ...defaultOptions, ...opts.options }, seededRng(1));
  g.round = 1;
  g.players.forEach((p, i) => {
    p.hand = opts.hands[i];
    p.opened = opts.opened?.[i] ?? false;
  });
  g.stock = opts.stock ?? [];
  g.discard = opts.discard ?? [];
  g.melds = opts.melds ?? [];
  g.current = 0;
  g.phase = opts.phase ?? "draw";
  return g;
}

/** Een combinatie op tafel. */
export function meld(spec: string, id = 0, owner = 1, base = 500): Meld {
  const cs = cards(spec, base);
  const info = analyze(cs);
  if (!info) throw new Error(`Ongeldige combinatie in test: ${spec}`);
  return { id, owner, cards: cs, info };
}

/** Een klok die de test zelf vooruitzet. */
export class FakeClock implements Clock {
  now = 0;
  private timers: { at: number; fn: () => void; id: number }[] = [];
  private next = 1;

  setTimeout(fn: () => void, ms: number): unknown {
    const id = this.next++;
    this.timers.push({ at: this.now + ms, fn, id });
    return id;
  }

  clearTimeout(handle: unknown): void {
    this.timers = this.timers.filter((t) => t.id !== handle);
  }

  /** Zet de tijd `ms` vooruit en voert alle timers uit die dan aflopen (ook nieuwe). */
  advance(ms: number): void {
    const end = this.now + ms;
    for (;;) {
      this.timers.sort((a, b) => a.at - b.at || a.id - b.id);
      const t = this.timers[0];
      if (!t || t.at > end) break;
      this.timers.shift();
      this.now = t.at;
      t.fn();
    }
    this.now = end;
  }

  get pending(): number {
    return this.timers.length;
  }
}
