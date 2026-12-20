// Eén speltafel: de stoelen, wie er verbonden is, wanneer de computer een plaats overneemt,
// en wat elke speler te zien krijgt. Geen netwerkcode: de server (of later een Cloudflare
// Durable Object) roept de methoden aan en stuurt `viewFor(seat)` naar elke speler.

import type { Difficulty } from "./ai.ts";
import type { Card, Rng } from "./cards.ts";
import { defaultOptions, type GameOptions, JokerenGame, type JokerSpec, type LogEntry, RuleError } from "./game.ts";

/**
 * Hoe een stoel gespeeld wordt:
 * - `human`: een speler die nu verbonden is;
 * - `away`: de speler is weg, maar de wachttijd loopt nog;
 * - `computer`: de computer speelt voor de weggevallen speler;
 * - `bot`: een computertegenstander vanaf het begin.
 */
export type SeatStatus = "human" | "away" | "computer" | "bot";

export interface Seat {
  name: string;
  token: string;
  status: SeatStatus;
  /** Klaar voor de volgende ronde. */
  ready: boolean;
  /** De speler is terug, maar de computer maakt zijn beurt nog af. */
  returning: boolean;
}

/** Klok, zodat tests de tijd kunnen sturen. */
export interface Clock {
  setTimeout(fn: () => void, ms: number): unknown;
  clearTimeout(handle: unknown): void;
}

export const realClock: Clock = {
  setTimeout: (fn, ms) => setTimeout(fn, ms),
  clearTimeout: (h) => clearTimeout(h as ReturnType<typeof setTimeout>),
};

export interface RoomConfig {
  /** Hoe lang een weggevallen speler heeft om terug te komen voordat de computer overneemt. */
  graceMs: number;
  /** Denkpauze tussen de stappen van een computerbeurt. */
  aiDelayMs: number;
  clock: Clock;
  rng: Rng;
  makeToken: () => string;
}

/** Een zet van een speler, zoals de apps hem sturen. */
export type Action =
  | { type: "draw"; from: "stock" | "discard" }
  | { type: "undoTake" }
  | { type: "open"; melds: { cards: number[]; jokers?: JokerSpec }[] }
  | { type: "meld"; cards: number[]; jokers?: JokerSpec }
  | { type: "layoff"; meld: number; cards: number[]; jokers?: JokerSpec }
  | { type: "swap"; meld: number; joker: number; card: number }
  | { type: "undoSwaps" }
  | { type: "discard"; card: number }
  | { type: "ready" };

export const MAX_PLAYERS = 4;

/** Wat één speler ziet. Van de anderen alleen het aantal kaarten. */
export interface StateView {
  type: "state";
  code: string;
  you: number;
  host: number;
  phase: "lobby" | "draw" | "play" | "roundOver" | "gameOver";
  options: GameOptions;
  round: number;
  current: number;
  players: {
    seat: number;
    name: string;
    status: SeatStatus;
    cards: number;
    opened: boolean;
    score: number;
    ready: boolean;
  }[];
  hand: Card[];
  stock: number;
  discard: Card[];
  melds: { id: number; owner: number; type: "set" | "run"; value: number; layout: { card: Card; rank: number; suit: number }[] }[];
  tookID: number | null;
  newID: number | null;
  swaps: { meldID: number; jokerID: number; cardID: number }[];
  log: LogEntry[];
  result: JokerenGame["roundResult"];
}

export class Room {
  seats: Seat[] = [];
  game: JokerenGame | null = null;
  /** Regels in het verloop van voor het spel begon (wie er binnenkwam). */
  private lobbyLog: LogEntry[] = [];
  private graceTimers = new Map<number, unknown>();
  private aiTimer: unknown = null;
  /** Waar de computer is in zijn beurt: 0 = nog niet begonnen, 1 = gepakt, 2 = gespeeld. */
  private aiStep = 0;
  private aiCard: Card | null = null;
  private aiMustUse = false;
  /** Wordt aangeroepen na elke verandering; de server stuurt dan de nieuwe toestand rond. */
  onChange: () => void = () => {};

  code: string;
  options: GameOptions;
  private config: RoomConfig;

  constructor(code: string, options: GameOptions = defaultOptions, config: RoomConfig) {
    this.code = code;
    this.options = options;
    this.config = config;
  }

  get started(): boolean {
    return this.game !== null;
  }

  private log(entry: LogEntry): void {
    if (this.game) this.game.addLog(entry);
    else this.lobbyLog.unshift(entry);
  }

  // MARK: Spelers

  /** Een nieuwe speler aan tafel. Geeft zijn stoel en zijn token om later terug te komen. */
  addPlayer(name: string): { seat: number; token: string } {
    if (this.started) throw new RuleError("gameStarted");
    if (this.seats.length >= MAX_PLAYERS) throw new RuleError("roomFull");
    const clean = name.trim().slice(0, 20) || `Speler ${this.seats.length + 1}`;
    const token = this.config.makeToken();
    this.seats.push({ name: clean, token, status: "human", ready: false, returning: false });
    const seat = this.seats.length - 1;
    this.log({ t: "joined", p: seat });
    this.changed();
    return { seat, token };
  }

  /** Een speler komt terug met zijn token. Geeft zijn stoel. */
  resume(token: string): number {
    const seat = this.seats.findIndex((s) => s.token === token);
    if (seat < 0) throw new RuleError("badToken");
    this.connect(seat);
    return seat;
  }

  /** De verbinding van een stoel is (weer) open. */
  connect(seat: number): void {
    const s = this.seats[seat];
    this.cancelGrace(seat);
    if (s.status === "away") {
      s.status = "human";
    } else if (s.status === "computer") {
      this.log({ t: "playerBack", p: seat });
      if (this.game && this.game.current === seat && this.aiStep > 0 && this.isPlaying()) {
        // De computer heeft al gepakt: hij maakt deze beurt af, daarna speelt de speler weer zelf.
        s.returning = true;
      } else {
        if (this.game && this.game.current === seat) this.cancelAi();
        s.status = "human";
      }
    }
    this.changed();
  }

  /** De verbinding van een stoel is weg. Na `graceMs` neemt de computer zijn plaats over. */
  disconnect(seat: number): void {
    const s = this.seats[seat];
    if (!s || s.status !== "human") return;
    s.status = "away";
    this.log({ t: "disconnected", p: seat });
    this.cancelGrace(seat);
    this.graceTimers.set(seat, this.config.clock.setTimeout(() => this.takeOver(seat), this.config.graceMs));
    this.changed();
  }

  private cancelGrace(seat: number): void {
    const t = this.graceTimers.get(seat);
    if (t !== undefined) this.config.clock.clearTimeout(t);
    this.graceTimers.delete(seat);
  }

  private takeOver(seat: number): void {
    this.graceTimers.delete(seat);
    const s = this.seats[seat];
    if (s.status !== "away") return;
    s.status = "computer";
    s.returning = false;
    this.log({ t: "computerTakesOver", p: seat });
    this.changed();
  }

  /** Speelt de computer nu deze stoel (een bot, of voor een weggevallen speler)? */
  isComputer(seat: number): boolean {
    const st = this.seats[seat]?.status;
    return st === "bot" || st === "computer";
  }

  /** De speler die het spel start: de eerste die nog aan tafel zit. */
  get host(): number {
    const i = this.seats.findIndex((s) => s.status === "human");
    return i < 0 ? 0 : i;
  }

  /** Een speler verlaat de tafel: de computer neemt zijn plaats meteen over. */
  leave(seat: number): void {
    const s = this.seats[seat];
    if (!s || s.status === "bot" || s.status === "computer") return;
    this.cancelGrace(seat);
    s.status = "computer";
    s.returning = false;
    this.log({ t: "computerTakesOver", p: seat });
    this.changed();
  }

  /** Zijn er nog mensen die het spel volgen? */
  get hasHumans(): boolean {
    return this.seats.some((s) => s.status === "human" || s.status === "away");
  }

  // MARK: Spel

  start(by: number, fill: { bots?: number; difficulty?: Difficulty } = {}): void {
    if (this.started) throw new RuleError("gameStarted");
    if (by !== this.host) throw new RuleError("onlyHost");
    const bots = Math.max(0, Math.min(fill.bots ?? 0, MAX_PLAYERS - this.seats.length));
    const botNames = ["Anna", "Bram", "Cor", "Dirk"].filter((n) => !this.seats.some((s) => s.name === n));
    for (let i = 0; i < bots; i++) {
      this.seats.push({ name: botNames[i] ?? `Computer ${i + 1}`, token: "", status: "bot", ready: true, returning: false });
    }
    if (this.seats.length < 2) throw new RuleError("needTwoPlayers");
    const difficulty = this.seats.map(() => fill.difficulty ?? "normal");
    this.game = new JokerenGame(this.seats.length, this.options, this.config.rng, difficulty);
    for (const entry of this.lobbyLog.slice().reverse()) this.game.addLog(entry);
    this.game.newRound();
    this.changed();
  }

  private isPlaying(): boolean {
    return !!this.game && (this.game.phase === "draw" || this.game.phase === "play");
  }

  /** Een zet van een speler. Gooit `RuleError` als de zet niet mag. */
  act(seat: number, action: Action): void {
    const game = this.game;
    if (!game) throw new RuleError("notStarted");
    if (action.type === "ready") {
      if (game.phase !== "roundOver") throw new RuleError("notRoundOver");
      this.seats[seat].ready = true;
      this.changed();
      return;
    }
    if (this.isComputer(seat)) throw new RuleError("computerPlaying");
    switch (action.type) {
      case "draw":
        game.draw(seat, action.from === "discard");
        break;
      case "undoTake":
        game.undoTake(seat);
        break;
      case "open":
        game.open(seat, action.melds);
        break;
      case "meld":
        game.meld(seat, action.cards, action.jokers);
        break;
      case "layoff":
        game.layOff(seat, action.meld, action.cards, action.jokers);
        break;
      case "swap":
        game.swap(seat, action.meld, action.joker, action.card);
        break;
      case "undoSwaps":
        game.undoSwaps(seat);
        break;
      case "discard":
        game.discardCard(seat, action.card);
        break;
      default:
        throw new RuleError("unknownAction");
    }
    this.changed();
  }

  /** Na elke verandering: computerbeurten plannen, volgende ronde starten en iedereen bijwerken. */
  private changed(): void {
    const game = this.game;
    if (game) {
      if (game.phase === "roundOver") {
        this.cancelAi();
        for (const s of this.seats) if (s.status === "bot" || s.status === "computer") s.ready = true;
        if (this.seats.every((s) => s.ready)) {
          for (const s of this.seats) s.ready = s.status === "bot";
          this.finishReturns();
          game.newRound();
        }
      }
      if (game.phase === "gameOver") this.cancelAi();
      this.scheduleAi();
    }
    this.onChange();
  }

  /** Spelers die terugkwamen terwijl de computer hun beurt afmaakte, spelen weer zelf. */
  private finishReturns(): void {
    for (const s of this.seats) {
      if (s.returning) {
        s.returning = false;
        if (s.status === "computer") s.status = "human";
      }
    }
  }

  private cancelAi(): void {
    if (this.aiTimer !== null) this.config.clock.clearTimeout(this.aiTimer);
    this.aiTimer = null;
    this.aiStep = 0;
    this.aiCard = null;
  }

  private scheduleAi(): void {
    const game = this.game;
    if (!game || !this.isPlaying() || this.aiTimer !== null) return;
    if (!this.isComputer(game.current)) return;
    this.aiTimer = this.config.clock.setTimeout(() => this.aiStepNow(), this.config.aiDelayMs);
  }

  /** Eén stap van een computerbeurt: pakken, spelen of afleggen. */
  private aiStepNow(): void {
    this.aiTimer = null;
    const game = this.game;
    if (!game || !this.isPlaying() || !this.isComputer(game.current)) {
      this.aiStep = 0;
      return;
    }
    const pi = game.current;
    if (this.aiStep === 0) {
      const drawn = game.aiDraw(pi);
      if (drawn) {
        this.aiCard = drawn.card;
        this.aiMustUse = drawn.mustUse;
        this.aiStep = 1;
      } else {
        this.aiStep = 0;
      }
    } else if (this.aiStep === 1) {
      const over = game.aiPlay(pi, this.aiCard as Card, this.aiMustUse);
      this.aiStep = over ? 0 : 2;
    } else {
      game.aiDiscard(pi, this.aiCard as Card);
      this.aiStep = 0;
      this.aiCard = null;
      const s = this.seats[pi];
      if (s.returning) {
        s.returning = false;
        s.status = "human";
      }
    }
    this.changed();
  }

  // MARK: Wat elke speler ziet

  viewFor(seat: number): StateView {
    const game = this.game;
    return {
      type: "state",
      code: this.code,
      you: seat,
      host: this.host,
      phase: game ? game.phase : "lobby",
      options: this.options,
      round: game?.round ?? 0,
      current: game?.current ?? 0,
      players: this.seats.map((s, i) => ({
        seat: i,
        name: s.name,
        status: s.status,
        cards: game?.players[i].hand.length ?? 0,
        opened: game?.players[i].opened ?? false,
        score: game?.players[i].score ?? 0,
        ready: s.ready,
      })),
      hand: game?.players[seat]?.hand ?? [],
      stock: game?.stock.length ?? 0,
      discard: game?.discard.slice(-3) ?? [],
      melds:
        game?.melds.map((m) => ({
          id: m.id,
          owner: m.owner,
          type: m.info.type,
          value: m.info.value,
          layout: m.info.layout.map((s) => ({ card: s.card, rank: s.rank, suit: s.suit })),
        })) ?? [],
      tookID: game && game.current === seat ? game.tookID : null,
      newID: game && game.current === seat ? game.newID : null,
      swaps: game && game.current === seat ? game.swaps : [],
      log: game ? game.log.slice(0, 60) : this.lobbyLog.slice(0, 60),
      result: game?.roundResult ?? null,
    };
  }

  dispose(): void {
    this.cancelAi();
    for (const seat of this.graceTimers.keys()) this.cancelGrace(seat);
  }
}
