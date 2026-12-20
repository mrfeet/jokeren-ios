// Een eenvoudige bot-client: speelt via de WebSocket mee, net als een app.
// Handig om een spel te simuleren zonder tweede telefoon, en om wegvallen te testen.
//
//   npm run bot -- --name Bram --join ABCD            meedoen aan tafel ABCD
//   npm run bot -- --name Bram --create --start 1      tafel maken, starten met 1 computer erbij
//   npm run bot -- --join ABCD --drop-after 2 --back-after 20
//       na 2 eigen beurten de verbinding verbreken en na 20 s terugkomen met het token
//
// Opties: --url ws://localhost:8080, --delay 800 (ms denkpauze), --quiet

import { analyze, type Card, cardName, isJoker, penalty } from "./cards.ts";
import { findMelds } from "./ai.ts";
import type { StateView } from "./room.ts";

function arg(name: string): string | undefined {
  const i = process.argv.indexOf(`--${name}`);
  if (i < 0) return undefined;
  const next = process.argv[i + 1];
  return next && !next.startsWith("--") ? next : "true";
}

const url = arg("url") ?? "ws://localhost:8080";
const name = arg("name") ?? "Bot";
const delay = Number(arg("delay") ?? 800);
const dropAfter = arg("drop-after") ? Number(arg("drop-after")) : undefined;
const backAfter = Number(arg("back-after") ?? 20);
const startBots = arg("start");
const quiet = arg("quiet") === "true";

let code = arg("join")?.toUpperCase();
let token: string | undefined;
let ws: WebSocket;
let turnsPlayed = 0;
let dropped = false;
let busy = false;
let lastLogSeen = "";
let started = false;

const say = (...a: unknown[]) => {
  if (!quiet) console.log(`[${name}]`, ...a);
};

function connect(first: boolean) {
  ws = new WebSocket(url);
  ws.addEventListener("open", () => {
    if (!first && code && token) ws.send(JSON.stringify({ type: "resume", code, token }));
    else if (code) ws.send(JSON.stringify({ type: "join", code, name }));
    else ws.send(JSON.stringify({ type: "create", name }));
  });
  ws.addEventListener("message", (event) => {
    const msg = JSON.parse(String(event.data));
    if (msg.type === "joined") {
      code = msg.code;
      token = msg.token;
      say(`aan tafel ${code}, stoel ${msg.seat}`);
      if (startBots !== undefined && !started) setTimeout(() => send({ type: "start", bots: Number(startBots) }), 300);
    } else if (msg.type === "error") {
      say("fout:", msg.code);
      busy = false;
    } else if (msg.type === "state") {
      onState(msg as StateView);
    }
  });
  ws.addEventListener("close", () => {
    if (!dropped) {
      say("verbinding gesloten");
      process.exit(0);
    }
  });
}

const send = (msg: unknown) => ws.send(JSON.stringify(msg));
const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

function printLog(state: StateView) {
  const top = JSON.stringify(state.log[0] ?? "");
  if (top !== lastLogSeen) {
    lastLogSeen = top;
    const e = state.log[0];
    if (e) say("verloop:", JSON.stringify(e, (k, v) => (k === "card" ? cardName(v) : v)));
  }
}

function onState(state: StateView) {
  printLog(state);
  if (state.phase !== "lobby") started = true;
  // Speelt de computer nog voor ons (we zijn net terug), dan wachten we tot we weer aan de beurt zijn.
  if (state.players[state.you]?.status === "computer") return;
  if (state.phase === "roundOver" && !state.players[state.you].ready) {
    say("ronde voorbij:", state.result?.rows.map((r) => `${state.players[r.p].name} ${r.points}/${r.total}`).join(", "));
    setTimeout(() => send({ type: "ready" }), delay);
    return;
  }
  if (state.phase === "gameOver") {
    say("spel voorbij, winnaar(s):", state.result?.champions.map((p) => state.players[p].name).join(", "));
    setTimeout(() => process.exit(0), 500);
    return;
  }
  if ((state.phase === "draw" || state.phase === "play") && state.current === state.you && !busy) {
    busy = true;
    playTurn(state).catch((e) => say(e)).finally(() => (busy = false));
  }
}

async function playTurn(state: StateView) {
  await wait(delay);
  if (state.phase === "draw") {
    send({ type: "draw", from: "stock" });
    return; // de volgende toestand brengt ons in de fase "play"
  }
  const me = state.players[state.you];
  let hand: Card[] = state.hand.slice();
  if (!me.opened) {
    const found = findMelds(hand);
    const total = found.reduce((t, m) => t + m.value, 0);
    if (total >= state.options.minOpen) {
      send({ type: "open", melds: found.map((m) => ({ cards: m.cards.map((c) => c.id) })) });
      const ids = new Set(found.flatMap((m) => m.cards.map((c) => c.id)));
      hand = hand.filter((c) => !ids.has(c.id));
      await wait(delay / 2);
    }
  } else {
    for (const m of findMelds(hand)) {
      send({ type: "meld", cards: m.cards.map((c) => c.id) });
      const ids = new Set(m.cards.map((c) => c.id));
      hand = hand.filter((c) => !ids.has(c.id));
    }
    for (const c of hand.slice()) {
      if (isJoker(c) || hand.length <= 1) continue;
      const meld = state.melds.find((m) => analyze([...m.layout.map((s) => s.card), c]));
      if (meld) {
        send({ type: "layoff", meld: meld.id, cards: [c.id] });
        hand = hand.filter((h) => h.id !== c.id);
        break; // na aanleggen verandert de tafel; de rest volgende beurt
      }
    }
  }
  if (hand.length === 0) return;
  await wait(delay / 2);
  const pool = hand.filter((c) => !isJoker(c) && c.id !== state.tookID);
  const pick = (pool.length ? pool : hand).reduce((a, b) => (penalty(b) > penalty(a) ? b : a));
  send({ type: "discard", card: pick.id });
  turnsPlayed++;
  if (dropAfter !== undefined && turnsPlayed === dropAfter && !dropped) {
    dropped = true;
    say(`verbreek de verbinding; terug over ${backAfter} s`);
    setTimeout(() => ws.close(), 200);
    setTimeout(() => {
      dropped = false;
      say("kom terug met token");
      connect(false);
    }, backAfter * 1000);
  }
}

connect(true);
