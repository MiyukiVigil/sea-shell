import { DurableObject } from "cloudflare:workers";

export interface Env {
  RELAY_ROOM: DurableObjectNamespace<RelayRoom>;
  PAIR_BROKER: DurableObjectNamespace<PairBroker>;
}

interface WsMeta {
  device_id: string;
  device_type: string; // "desktop" | "phone" | "tablet"
  device_name: string;
  lan_addrs: string[];
  connected_at: number;
}

interface PairRecord {
  code: string;
  room_id: string;
  room_token: string;
  room_secret_b64: string;
  desktop_id: string;
  desktop_name: string;
  lan_addrs: string[];
  created_at: number;
  expires_at: number;
}

async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const hash = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(hash))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function corsHeaders(): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": "*",
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Content-Type, Authorization",
  };
}

function jsonResp(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...corsHeaders() },
  });
}

/**
 * Short-lived 6-digit pairing broker (one DO per pairing code, 2-minute TTL).
 * Allows pairing by QR code OR typing a 6-character code from anywhere on Earth.
 */
export class PairBroker extends DurableObject<Env> {
  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.blockConcurrencyWhile(async () => {
      this.ctx.storage.sql.exec(`
        CREATE TABLE IF NOT EXISTS pair_ticket (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          payload TEXT NOT NULL,
          expires_at INTEGER NOT NULL
        )
      `);
    });
  }

  async createTicket(rec: PairRecord): Promise<void> {
    this.ctx.storage.sql.exec(
      "INSERT OR REPLACE INTO pair_ticket (id, payload, expires_at) VALUES (1, ?, ?)",
      JSON.stringify(rec),
      rec.expires_at
    );
    await this.ctx.storage.setAlarm(rec.expires_at + 5000);
  }

  async claimTicket(): Promise<PairRecord | null> {
    const rows = this.ctx.storage.sql
      .exec<{ payload: string; expires_at: number }>(
        "SELECT payload, expires_at FROM pair_ticket WHERE id = 1"
      )
      .toArray();
    if (rows.length === 0) return null;
    const row = rows[0];
    this.ctx.storage.sql.exec("DELETE FROM pair_ticket WHERE id = 1");
    if (Date.now() > row.expires_at) return null;
    return JSON.parse(row.payload) as PairRecord;
  }

  async alarm(): Promise<void> {
    this.ctx.storage.sql.exec("DELETE FROM pair_ticket");
  }
}

/**
 * Per-household / per-user E2EE Relay Room with WebSocket Hibernation.
 * - Routes opaque ChaCha20-Poly1305 encrypted envelopes between PC and all Android phones.
 * - Persists Sea Guard policy & CRDT daily usage so Phone 1 <-> Phone 2 sync even when PC is off.
 * - Brokers WebRTC / LAN QUIC signaling for ultra-low-latency Rust screen casting.
 */
export class RelayRoom extends DurableObject<Env> {
  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    // Reply to static "ping" -> "pong" at the edge WITHOUT waking the hibernated DO
    // or generating Observability events / DO invocation charges!
    this.ctx.setWebSocketAutoResponse(
      new WebSocketRequestResponsePair("ping", "pong")
    );
    ctx.blockConcurrencyWhile(async () => {
      this.ctx.storage.sql.exec(`
        CREATE TABLE IF NOT EXISTS room_meta (
          k TEXT PRIMARY KEY,
          v TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS guard_usage (
          day TEXT NOT NULL,
          device_id TEXT NOT NULL,
          secs INTEGER NOT NULL,
          PRIMARY KEY (day, device_id)
        );
      `);
    });
  }

  private getMeta(key: string): string | null {
    const rows = this.ctx.storage.sql
      .exec<{ v: string }>("SELECT v FROM room_meta WHERE k = ?", key)
      .toArray();
    return rows.length > 0 ? rows[0].v : null;
  }

  private setMeta(key: string, val: string): void {
    this.ctx.storage.sql.exec(
      "INSERT OR REPLACE INTO room_meta (k, v) VALUES (?, ?)",
      key,
      val
    );
  }

  private buildPresence(): Array<{
    device_id: string;
    device_type: string;
    device_name: string;
    lan_addrs: string[];
    online: boolean;
  }> {
    const seen = new Map<string, WsMeta>();
    for (const ws of this.ctx.getWebSockets()) {
      const meta = ws.deserializeAttachment() as WsMeta | null;
      if (meta) seen.set(meta.device_id, meta);
    }
    return Array.from(seen.values()).map((m) => ({
      device_id: m.device_id,
      device_type: m.device_type,
      device_name: m.device_name,
      lan_addrs: m.lan_addrs,
      online: true,
    }));
  }

  private broadcast(payload: string, exceptDeviceId?: string): void {
    for (const ws of this.ctx.getWebSockets()) {
      const meta = ws.deserializeAttachment() as WsMeta | null;
      if (exceptDeviceId && meta?.device_id === exceptDeviceId) continue;
      try {
        ws.send(payload);
      } catch {
        // Stale socket cleaned up on close/error
      }
    }
  }

  private sendTo(deviceId: string, payload: string): boolean {
    let sent = false;
    for (const ws of this.ctx.getWebSockets()) {
      const meta = ws.deserializeAttachment() as WsMeta | null;
      if (meta?.device_id === deviceId) {
        try {
          ws.send(payload);
          sent = true;
        } catch {
          // ignore
        }
      }
    }
    return sent;
  }

  private broadcastPresence(): void {
    const msg = JSON.stringify({
      type: "presence",
      peers: this.buildPresence(),
      ts: Date.now(),
    });
    this.broadcast(msg);
  }

  private getGuardUsage(day: string): Record<string, number> {
    const rows = this.ctx.storage.sql
      .exec<{ device_id: string; secs: number }>(
        "SELECT device_id, secs FROM guard_usage WHERE day = ?",
        day
      )
      .toArray();
    const out: Record<string, number> = {};
    for (const r of rows) out[r.device_id] = r.secs;
    return out;
  }

  private mergeGuardUsage(day: string, devices: Record<string, number>): Record<string, number> {
    const entries = Object.entries(devices).slice(0, 32);
    for (const [dev, secs] of entries) {
      if (!dev || dev.length > 64) continue;
      if (typeof secs !== "number" || !Number.isFinite(secs) || secs < 0) continue;
      const clamped = Math.min(86400, Math.floor(secs));
      const existing = this.ctx.storage.sql
        .exec<{ secs: number }>(
          "SELECT secs FROM guard_usage WHERE day = ? AND device_id = ?",
          day,
          dev
        )
        .toArray();
      const cur = existing.length > 0 ? existing[0].secs : 0;
      if (clamped > cur) {
        this.ctx.storage.sql.exec(
          "INSERT OR REPLACE INTO guard_usage (day, device_id, secs) VALUES (?, ?, ?)",
          day,
          dev,
          clamped
        );
      }
    }
    return this.getGuardUsage(day);
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    const token = url.searchParams.get("token") ?? "";
    const existingHash = this.getMeta("token_hash");

    if (request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
      if (!token || !existingHash || (await sha256Hex(token)) !== existingHash) {
        return jsonResp({ ok: false, error: "unauthorized" }, 403);
      }
      return jsonResp({ ok: true, peers: this.buildPresence() });
    }

    const deviceId = url.searchParams.get("device_id") ?? "";
    const deviceType = url.searchParams.get("device_type") ?? "phone";
    const deviceName = (url.searchParams.get("name") ?? deviceId).slice(0, 64);
    const lanParam = url.searchParams.get("lan") ?? "";
    const lanAddrs = lanParam
      .split(",")
      .map((s) => s.trim())
      .filter(Boolean)
      .slice(0, 8);

    if (token.length < 12 || !deviceId || deviceId.length > 64) {
      return jsonResp({ ok: false, error: "missing or invalid token or device_id" }, 400);
    }

    const tokenHash = await sha256Hex(token);
    if (!existingHash) {
      this.setMeta("token_hash", tokenHash);
    } else if (existingHash !== tokenHash) {
      return jsonResp({ ok: false, error: "unauthorized room token" }, 403);
    }

    // Close any previous stale connection for the same device_id
    for (const old of this.ctx.getWebSockets(deviceId)) {
      try {
        old.close(1000, "replaced by new session");
      } catch {
        // ignore
      }
    }

    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);

    const meta: WsMeta = {
      device_id: deviceId,
      device_type: deviceType,
      device_name: deviceName,
      lan_addrs: lanAddrs,
      connected_at: Date.now(),
    };

    this.ctx.acceptWebSocket(server, [deviceId]);
    server.serializeAttachment(meta);

    // Send cached Sea Guard policy + latest day usage immediately on connect
    const cachedPolicy = this.getMeta("guard_policy_json");
    if (cachedPolicy) {
      server.send(
        JSON.stringify({
          type: "guard_policy_sync",
          policy_json: cachedPolicy,
        })
      );
    }
    const lastDay = this.getMeta("guard_last_day");
    if (lastDay) {
      server.send(
        JSON.stringify({
          type: "guard_usage_sync",
          day: lastDay,
          devices: this.getGuardUsage(lastDay),
        })
      );
    }

    this.broadcastPresence();
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(ws: WebSocket, message: string | ArrayBuffer): Promise<void> {
    const meta = ws.deserializeAttachment() as WsMeta | null;
    if (!meta) return;

    if (typeof message !== "string") {
      // Binary pass-through (reserved for small encrypted chunks if needed)
      for (const peer of this.ctx.getWebSockets()) {
        const pm = peer.deserializeAttachment() as WsMeta | null;
        if (pm && pm.device_id !== meta.device_id) {
          try {
            peer.send(message);
          } catch {
            // ignore
          }
        }
      }
      return;
    }

    if (message.length > 262_144) {
      return;
    }

    let msg: Record<string, unknown>;
    try {
      msg = JSON.parse(message) as Record<string, unknown>;
    } catch {
      return;
    }

    const type = String(msg.type ?? "");
    if (type === "ping") {
      ws.send(JSON.stringify({ type: "pong", ts: msg.ts ?? Date.now() }));
      return;
    }

    if (type === "update_lan" && Array.isArray(msg.lan_addrs)) {
      meta.lan_addrs = msg.lan_addrs.map(String).filter(Boolean).slice(0, 8);
      ws.serializeAttachment(meta);
      this.broadcastPresence();
      return;
    }

    // Persist Sea Guard policy (version-monotonic) and fan out to all devices
    if (type === "guard_policy_sync" && typeof msg.policy_json === "string" && msg.policy_json.length <= 65_536) {
      try {
        const incoming = JSON.parse(msg.policy_json) as { version?: number };
        const existingRaw = this.getMeta("guard_policy_json");
        const existingVer = existingRaw
          ? ((JSON.parse(existingRaw) as { version?: number }).version ?? 0)
          : 0;
        if ((incoming.version ?? 0) >= existingVer) {
          this.setMeta("guard_policy_json", msg.policy_json);
        }
      } catch {
        // ignore invalid json
      }
      this.broadcast(
        JSON.stringify({
          type: "guard_policy_sync",
          from: meta.device_id,
          policy_json: this.getMeta("guard_policy_json") ?? msg.policy_json,
        }),
        meta.device_id
      );
      return;
    }

    // CRDT merge Sea Guard shared daily pool across all devices (works even when PC is offline!)
    if (
      type === "guard_usage_sync" &&
      typeof msg.day === "string" &&
      /^\d{4}-\d{2}-\d{2}$/.test(msg.day) &&
      typeof msg.devices === "object" &&
      msg.devices !== null
    ) {
      const merged = this.mergeGuardUsage(
        msg.day,
        msg.devices as Record<string, number>
      );
      this.setMeta("guard_last_day", msg.day);
      const out = JSON.stringify({
        type: "guard_usage_sync",
        day: msg.day,
        devices: merged,
      });
      this.broadcast(out);
      return;
    }

    // Standard envelope routing (E2EE control messages, WebRTC/QUIC signaling, PC actions, ACKs)
    const routed = JSON.stringify({
      ...msg,
      from: meta.device_id,
      from_name: meta.device_name,
      from_type: meta.device_type,
      relay_ts: Date.now(),
    });

    const target = typeof msg.to === "string" ? msg.to : "";
    if (target && target !== "*") {
      const delivered = this.sendTo(target, routed);
      if (!delivered && typeof msg.req_id === "string") {
        ws.send(
          JSON.stringify({
            type: "route_error",
            req_id: msg.req_id,
            to: target,
            error: "peer offline",
          })
        );
      }
    } else {
      this.broadcast(routed, meta.device_id);
    }
  }

  async webSocketClose(ws: WebSocket): Promise<void> {
    try {
      ws.close();
    } catch {
      // ignore
    }
    this.broadcastPresence();
  }

  async webSocketError(ws: WebSocket): Promise<void> {
    try {
      ws.close();
    } catch {
      // ignore
    }
    this.broadcastPresence();
  }
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: corsHeaders() });
    }

    const url = new URL(request.url);
    const path = url.pathname;

    if (path === "/" || path === "/health") {
      return jsonResp({
        ok: true,
        service: "sea-relay",
        version: "2.0.0",
        edge: true,
      });
    }

    // POST /v2/pair/create -> register a 6-character pairing code (TTL 2m)
    if (path === "/v2/pair/create" && request.method === "POST") {
      try {
        const body = (await request.json()) as Partial<PairRecord>;
        const code = String(body.code ?? "")
          .trim()
          .toUpperCase()
          .replace(/[^A-Z0-9]/g, "");
        if (code.length < 4 || code.length > 10 || !body.room_id || !body.room_token) {
          return jsonResp({ ok: false, error: "invalid pair payload" }, 400);
        }
        const now = Date.now();
        const rec: PairRecord = {
          code,
          room_id: String(body.room_id),
          room_token: String(body.room_token),
          room_secret_b64: String(body.room_secret_b64 ?? ""),
          desktop_id: String(body.desktop_id ?? ""),
          desktop_name: String(body.desktop_name ?? "sea-shell"),
          lan_addrs: Array.isArray(body.lan_addrs) ? body.lan_addrs.map(String) : [],
          created_at: now,
          expires_at: now + 120_000,
        };
        const broker = env.PAIR_BROKER.getByName(`code:${code}`);
        await broker.createTicket(rec);
        return jsonResp({ ok: true, code, expires_at: rec.expires_at });
      } catch (e) {
        return jsonResp({ ok: false, error: String(e) }, 400);
      }
    }

    // POST /v2/pair/claim -> phone claims the 6-character code (or QR code)
    if (path === "/v2/pair/claim" && request.method === "POST") {
      try {
        const body = (await request.json()) as { code?: string };
        const code = String(body.code ?? "")
          .trim()
          .toUpperCase()
          .replace(/[^A-Z0-9]/g, "");
        if (!code) return jsonResp({ ok: false, error: "missing code" }, 400);
        const broker = env.PAIR_BROKER.getByName(`code:${code}`);
        const rec = await broker.claimTicket();
        if (!rec) {
          return jsonResp({ ok: false, error: "Pairing code expired or invalid" }, 404);
        }
        return jsonResp({ ok: true, ticket: rec });
      } catch (e) {
        return jsonResp({ ok: false, error: String(e) }, 400);
      }
    }

    // GET /v2/room/:room_id/ws -> hibernating WebSocket room
    const roomMatch = path.match(/^\/v2\/room\/([a-zA-Z0-9_-]{8,64})\/ws$/);
    if (roomMatch) {
      const roomId = roomMatch[1];
      const stub = env.RELAY_ROOM.getByName(`room:${roomId}`);
      return stub.fetch(request);
    }

    return jsonResp({ ok: false, error: "not found" }, 404);
  },
};
