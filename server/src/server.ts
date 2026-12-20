// WebSocket-server voor online Jokeren. Alle netwerkcode staat hier; de spellogica in `Room`.
//
// Start: `npm start` of `node src/server.ts` (poort 8080, of PORT=...). Geen npm-pakketten nodig. Wachttijd voor de computer overneemt:
// GRACE_SECONDS (standaard 10). Denkpauze van de computer: AI_DELAY_MS (standaard 900).

import { randomBytes, randomInt } from "node:crypto";
import { createServer, type Server } from "node:http";
import type { Difficulty } from "./ai.ts";
import { defaultOptions, type GameOptions, RuleError } from "./game.ts";
import { type Action, realClock, Room } from "./room.ts";
import { acceptWebSockets, Socket } from "./websocket.ts";

export interface ServerConfig {
  port: number;
  graceMs: number;
  aiDelayMs: number;
  /** Hoe vaak de server controleert of een verbinding nog leeft. */
  heartbeatMs: number;
}

interface Client {
  ws: Socket;
  room?: Room;
  seat?: number;
  alive: boolean;
}

const CODE_LETTERS = "ABCDEFGHJKLMNPQRSTUVWXYZ"; // zonder I en O, die lijken op 1 en 0

export function startServer(config: ServerConfig): { http: Server; rooms: Map<string, Room>; ready: Promise<number>; close: () => Promise<void> } {
  const rooms = new Map<string, Room>();
  const clients = new Set<Client>();

  const http = createServer((req, res) => {
    res.writeHead(200, { "content-type": "text/plain; charset=utf-8" });
    res.end(`Jokeren-server: ${rooms.size} tafel(s)\n`);
  });
  const send = (ws: Socket, msg: unknown) => {
    if (ws.readyState === Socket.OPEN) ws.send(JSON.stringify(msg));
  };

  const broadcast = (room: Room) => {
    for (const c of clients) {
      if (c.room === room && c.seat !== undefined) send(c.ws, room.viewFor(c.seat));
    }
  };

  const newCode = () => {
    for (;;) {
      const code = Array.from({ length: 4 }, () => CODE_LETTERS[randomInt(CODE_LETTERS.length)]).join("");
      if (!rooms.has(code)) return code;
    }
  };

  const makeRoom = (options: GameOptions) => {
    const room = new Room(newCode(), options, {
      graceMs: config.graceMs,
      aiDelayMs: config.aiDelayMs,
      clock: realClock,
      rng: Math.random,
      makeToken: () => randomBytes(16).toString("hex"),
    });
    room.onChange = () => {
      broadcast(room);
      // Een tafel zonder mensen wordt na een tijdje opgeruimd.
      if (!room.hasHumans) {
        setTimeout(() => {
          if (!room.hasHumans && rooms.get(room.code) === room) {
            room.dispose();
            rooms.delete(room.code);
          }
        }, 60_000).unref();
      }
    };
    rooms.set(room.code, room);
    return room;
  };

  /** Bindt de verbinding aan een stoel; een eerdere verbinding van dezelfde stoel wordt gesloten. */
  const bind = (client: Client, room: Room, seat: number, token: string) => {
    for (const other of clients) {
      if (other !== client && other.room === room && other.seat === seat) {
        other.room = undefined;
        other.seat = undefined;
        other.ws.close(4000, "replaced");
      }
    }
    client.room = room;
    client.seat = seat;
    send(client.ws, { type: "joined", code: room.code, seat, token });
  };

  const handle = (client: Client, msg: Record<string, unknown>) => {
    const type = msg.type;
    if (type === "create") {
      const o = (msg.options ?? {}) as Partial<GameOptions>;
      const options: GameOptions = {
        minOpen: [30, 40, 51].includes(Number(o.minOpen)) ? Number(o.minOpen) : defaultOptions.minOpen,
        endScore: Number.isInteger(o.endScore) && Number(o.endScore) >= 0 ? Number(o.endScore) : defaultOptions.endScore,
        jokerToHand: o.jokerToHand ?? defaultOptions.jokerToHand,
        exactSetSwap: o.exactSetSwap ?? defaultOptions.exactSetSwap,
      };
      const room = makeRoom(options);
      const { seat, token } = room.addPlayer(String(msg.name ?? ""));
      bind(client, room, seat, token);
      broadcast(room);
      return;
    }
    if (type === "join") {
      const room = rooms.get(String(msg.code ?? "").toUpperCase().trim());
      if (!room) throw new RuleError("roomNotFound");
      const { seat, token } = room.addPlayer(String(msg.name ?? ""));
      bind(client, room, seat, token);
      broadcast(room);
      return;
    }
    if (type === "resume") {
      const room = rooms.get(String(msg.code ?? "").toUpperCase().trim());
      if (!room) throw new RuleError("roomNotFound");
      const token = String(msg.token ?? "");
      const seat = room.seats.findIndex((s) => s.token === token);
      if (seat < 0) throw new RuleError("badToken");
      bind(client, room, seat, token);
      room.resume(token);
      return;
    }
    if (type === "ping") {
      send(client.ws, { type: "pong" });
      return;
    }
    const room = client.room;
    const seat = client.seat;
    if (!room || seat === undefined) throw new RuleError("notInRoom");
    if (type === "start") {
      room.start(seat, { bots: Number(msg.bots ?? 0), difficulty: (msg.difficulty as Difficulty) ?? "normal" });
      return;
    }
    if (type === "leave") {
      client.room = undefined;
      client.seat = undefined;
      room.leave(seat);
      return;
    }
    room.act(seat, msg as unknown as Action);
  };

  acceptWebSockets(http, (ws) => {
    const client: Client = { ws, alive: true };
    clients.add(client);
    ws.on("pong", () => {
      client.alive = true;
    });
    ws.on("message", (data: string) => {
      client.alive = true;
      let msg: Record<string, unknown>;
      try {
        msg = JSON.parse(String(data));
      } catch {
        send(ws, { type: "error", code: "badMessage" });
        return;
      }
      try {
        handle(client, msg);
      } catch (e) {
        const code = e instanceof RuleError ? e.code : "serverError";
        if (!(e instanceof RuleError)) console.error(e);
        send(ws, { type: "error", code });
        // Stuur de echte toestand terug, zodat de app zijn eigen voorspelling herstelt.
        if (client.room && client.seat !== undefined) send(ws, client.room.viewFor(client.seat));
      }
    });
    ws.on("close", () => {
      clients.delete(client);
      if (client.room && client.seat !== undefined) client.room.disconnect(client.seat);
    });
  });

  // Hartslag: een verbinding die niet meer antwoordt (bijv. telefoon zonder netwerk), wordt gesloten.
  const heartbeat = setInterval(() => {
    for (const c of clients) {
      if (!c.alive) {
        c.ws.terminate();
        continue;
      }
      c.alive = false;
      c.ws.ping();
    }
  }, config.heartbeatMs);

  const ready = new Promise<number>((resolve) => {
    http.listen(config.port, () => {
      const addr = http.address();
      resolve(typeof addr === "object" && addr ? addr.port : config.port);
    });
  });

  return {
    http,
    rooms,
    ready,
    close: () =>
      new Promise<void>((resolve) => {
        clearInterval(heartbeat);
        for (const room of rooms.values()) room.dispose();
        for (const c of clients) c.ws.terminate();
        http.close(() => resolve());
      }),
  };
}

// Direct gestart (npm start): luister op de poort uit de omgeving.
if (process.argv[1] && /server\.(ts|js)$/.test(process.argv[1])) {
  const port = Number(process.env.PORT ?? 8080);
  startServer({
    port,
    graceMs: Number(process.env.GRACE_SECONDS ?? 10) * 1000,
    aiDelayMs: Number(process.env.AI_DELAY_MS ?? 900),
    heartbeatMs: 5000,
  });
  console.log(`Jokeren-server luistert op ws://localhost:${port}`);
}
