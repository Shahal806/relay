import { DurableObject } from "cloudflare:workers";
import { admit, limit, parse, freeCredentials } from "./policy.ts";
type Env = {
  ROOMS: DurableObjectNamespace<Room>;
  ASSETS: Fetcher;
  TURNIX_API_TOKEN?: string;
  ADMISSION: RateLimit;
};
type Peer = {
  role: string;
  code: string;
  ip: string;
  started: number;
  count: number;
  turn: boolean;
  fallback: boolean;
};
export default {
  async fetch(req: Request, env: Env) {
    const u = new URL(req.url);
    if (!/^\/(room|local)\//.test(u.pathname)) return env.ASSETS.fetch(req);
    if (req.headers.get("Upgrade")?.toLowerCase() !== "websocket")
      return new Response(null, { status: 426 });
    const origin = req.headers.get("Origin");
    if (origin && origin !== u.origin)
      return new Response(null, { status: 403 });
    const ip = req.headers.get("CF-Connecting-IP") || "127.0.0.1";
    const match = /^\/(room|local)\/(\d{8})\/(host|guest)$/.exec(u.pathname);
    if (!match) return new Response(null, { status: 400 });
    if (!(await env.ADMISSION.limit({ key: ip })).success)
      return new Response(null, { status: 429 });
    const contact = u.searchParams.get("contact");
    if (contact && !/^[a-f0-9]{64}$/.test(contact))
      return new Response(null, { status: 400 });
    const id =
      match[1] === "local"
        ? contact
          ? "pair:" + contact
          : "local:" + ip
        : "room:" + match[2];
    return env.ROOMS.get(env.ROOMS.idFromName(id)).fetch(req);
  },
};
export class Room extends DurableObject<Env> {
  async fetch(req: Request) {
    const [, kind, code, role] = new URL(req.url).pathname.split("/");
    const peers = this.ctx.getWebSockets();
    const now = Date.now();
    const local = kind === "local";
    const start = peers.length ? this.info(peers[0]).started : now;
    if (
      local
        ? peers.length >= 32
        : !admit(
            peers.map((p) => this.info(p).role),
            role,
            start,
            now,
          )
    ) {
      return new Response(null, { status: 409 });
    }
    const pair = new WebSocketPair();
    const socket = pair[1];
    const meta: Peer = {
      role: local ? "local" : role,
      code,
      ip: req.headers.get("CF-Connecting-IP") || "127.0.0.1",
      started: now,
      count: 0,
      turn: false,
      fallback: false,
    };
    socket.serializeAttachment(meta);
    this.ctx.acceptWebSocket(socket);
    if (local) this.updateLocal();
    else if (role === "guest") {
      for (const peer of [...peers, socket])
        peer.send(JSON.stringify({ type: "paired" }));
    } else socket.send(JSON.stringify({ type: "waiting" }));
    if (peers.length === 0) await this.ctx.storage.setAlarm(now + 300000);
    return new Response(null, { status: 101, webSocket: pair[0] });
  }
  info(ws: WebSocket): Peer {
    return ws.deserializeAttachment();
  }
  updateLocal(except?: WebSocket) {
    const all = this.ctx.getWebSockets().filter((p) => p !== except);
    for (const p of all)
      p.send(
        JSON.stringify({
          type: "near",
          codes: all.filter((q) => p !== q).map((q) => this.info(q).code),
        }),
      );
  }
  async webSocketMessage(ws: WebSocket, msg: string | ArrayBuffer) {
    const meta = this.info(ws);
    if (
      typeof msg !== "string" ||
      meta.role === "local" ||
      !limit(meta.count++, 512)
    ) {
      ws.close(1008, "Invalid signal");
      return;
    }
    ws.serializeAttachment(meta);
    const other = this.ctx.getWebSockets().find((s) => s !== ws);
    const signal = parse(msg);
    if (!other || !signal) return;
    if (signal.type === "retry") {
      if (meta.role !== "host" || meta.fallback) return;
      meta.fallback = true;
      ws.serializeAttachment(meta);
      other.serializeAttachment({ ...this.info(other), fallback: true });
      other.send(JSON.stringify(signal));
      return;
    }
    if (
      (signal.type === "offer" && meta.role !== "host") ||
      ((signal.type === "ready" || signal.type === "answer") &&
        meta.role !== "guest")
    )
      return;
    if (signal.type === "turn") {
      if (meta.turn) return;
      meta.turn = true;
      ws.serializeAttachment(meta);
      const iceServers = meta.fallback
        ? await freeCredentials(this.env.TURNIX_API_TOKEN, meta.code, meta.ip)
        : [];
      const response = JSON.stringify({ type: "servers", iceServers });
      if (ws.readyState === WebSocket.OPEN) ws.send(response);
      if (
        !iceServers.length &&
        meta.fallback &&
        other.readyState === WebSocket.OPEN
      )
        other.send(response);
    } else other.send(JSON.stringify(signal));
  }
  async alarm() {
    for (const ws of this.ctx.getWebSockets()) ws.close(1000, "Invite expired");
  }
  webSocketClose(ws: WebSocket) {
    if (this.info(ws).role === "local") {
      this.updateLocal(ws);
      return;
    }
    for (const p of this.ctx.getWebSockets())
      if (p !== ws) p.close(1000, "Peer left");
  }
  webSocketError(ws: WebSocket) {
    this.webSocketClose(ws);
  }
}
