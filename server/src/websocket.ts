// Een kleine WebSocket-server (RFC 6455) zonder externe pakketten: alleen tekstberichten,
// ping/pong en sluiten. Genoeg voor de JSON-berichten van Jokeren.
// Draait de server later op Cloudflare, dan levert die de WebSocket zelf en vervalt dit bestand.

import { createHash } from "node:crypto";
import { EventEmitter } from "node:events";
import type { IncomingMessage, Server } from "node:http";
import type { Duplex } from "node:stream";

const GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
const MAX_MESSAGE = 1 << 20;

export class Socket extends EventEmitter {
  static readonly OPEN = 1;
  static readonly CLOSED = 3;
  readyState = Socket.OPEN;
  private buffer = Buffer.alloc(0);
  private fragments: Buffer[] = [];
  private socket: Duplex;

  constructor(socket: Duplex) {
    super();
    this.socket = socket;
    socket.on("data", (chunk: Buffer) => this.onData(chunk));
    socket.on("close", () => this.finish());
    socket.on("error", () => this.finish());
  }

  send(text: string): void {
    if (this.readyState !== Socket.OPEN) return;
    this.write(0x1, Buffer.from(text, "utf8"));
  }

  ping(): void {
    if (this.readyState === Socket.OPEN) this.write(0x9, Buffer.alloc(0));
  }

  close(code = 1000, reason = ""): void {
    if (this.readyState !== Socket.OPEN) return;
    const r = Buffer.from(reason, "utf8");
    const payload = Buffer.alloc(2 + r.length);
    payload.writeUInt16BE(code, 0);
    r.copy(payload, 2);
    this.write(0x8, payload);
    this.socket.end();
    this.finish();
  }

  terminate(): void {
    this.socket.destroy();
    this.finish();
  }

  private finish(): void {
    if (this.readyState === Socket.CLOSED) return;
    this.readyState = Socket.CLOSED;
    this.emit("close");
  }

  private write(opcode: number, payload: Buffer): void {
    const len = payload.length;
    let header: Buffer;
    if (len < 126) {
      header = Buffer.from([0x80 | opcode, len]);
    } else if (len < 65536) {
      header = Buffer.alloc(4);
      header[0] = 0x80 | opcode;
      header[1] = 126;
      header.writeUInt16BE(len, 2);
    } else {
      header = Buffer.alloc(10);
      header[0] = 0x80 | opcode;
      header[1] = 127;
      header.writeBigUInt64BE(BigInt(len), 2);
    }
    this.socket.write(Buffer.concat([header, payload]));
  }

  private onData(chunk: Buffer): void {
    this.buffer = Buffer.concat([this.buffer, chunk]);
    for (;;) {
      if (this.buffer.length < 2) return;
      const fin = (this.buffer[0] & 0x80) !== 0;
      const opcode = this.buffer[0] & 0x0f;
      const masked = (this.buffer[1] & 0x80) !== 0;
      let len = this.buffer[1] & 0x7f;
      let offset = 2;
      if (len === 126) {
        if (this.buffer.length < 4) return;
        len = this.buffer.readUInt16BE(2);
        offset = 4;
      } else if (len === 127) {
        if (this.buffer.length < 10) return;
        len = Number(this.buffer.readBigUInt64BE(2));
        offset = 10;
      }
      if (len > MAX_MESSAGE) {
        this.close(1009, "too big");
        return;
      }
      const maskEnd = offset + (masked ? 4 : 0);
      if (this.buffer.length < maskEnd + len) return;
      const payload = Buffer.from(this.buffer.subarray(maskEnd, maskEnd + len));
      if (masked) {
        const mask = this.buffer.subarray(offset, offset + 4);
        for (let i = 0; i < payload.length; i++) payload[i] ^= mask[i & 3];
      }
      this.buffer = this.buffer.subarray(maskEnd + len);
      this.onFrame(fin, opcode, payload);
      if (this.readyState !== Socket.OPEN) return;
    }
  }

  private onFrame(fin: boolean, opcode: number, payload: Buffer): void {
    switch (opcode) {
      case 0x0: // vervolg
      case 0x1: // tekst
      case 0x2: // binair
        this.fragments.push(payload);
        if (fin) {
          const data = Buffer.concat(this.fragments);
          this.fragments = [];
          this.emit("message", data.toString("utf8"));
        }
        break;
      case 0x8:
        this.close();
        break;
      case 0x9:
        if (this.readyState === Socket.OPEN) this.write(0xa, payload);
        break;
      case 0xa:
        this.emit("pong");
        break;
    }
  }
}

/** Neemt WebSocket-verbindingen aan op een bestaande HTTP-server. */
export function acceptWebSockets(http: Server, onConnection: (socket: Socket) => void): void {
  http.on("upgrade", (req: IncomingMessage, socket: Duplex) => {
    const key = req.headers["sec-websocket-key"];
    if (typeof key !== "string" || (req.headers.upgrade ?? "").toLowerCase() !== "websocket") {
      socket.end("HTTP/1.1 400 Bad Request\r\n\r\n");
      return;
    }
    const accept = createHash("sha1").update(key + GUID).digest("base64");
    socket.write(
      "HTTP/1.1 101 Switching Protocols\r\n" +
        "Upgrade: websocket\r\n" +
        "Connection: Upgrade\r\n" +
        `Sec-WebSocket-Accept: ${accept}\r\n\r\n`,
    );
    onConnection(new Socket(socket));
  });
}
