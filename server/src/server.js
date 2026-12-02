import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import QRCode from 'qrcode';
import { WebSocketServer } from 'ws';
import { RoomManager } from './roomManager.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const PUBLIC_DIR = path.resolve(__dirname, '../public');

export function buildIceServers(env = process.env) {
  const stunRaw = env.STUN_URLS || 'stun:stun.l.google.com:19302,stun:stun1.l.google.com:19302,stun:stun.cloudflare.com:3478';
  const stunUrls = stunRaw
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);

  const iceServers = [];
  if (stunUrls.length > 0) {
    iceServers.push({ urls: stunUrls });
  }

  if (env.TURN_URLS) {
    const turnUrls = env.TURN_URLS.split(',')
      .map((s) => s.trim())
      .filter(Boolean);
    if (turnUrls.length > 0) {
      const turnEntry = { urls: turnUrls };
      if (env.TURN_USERNAME) turnEntry.username = env.TURN_USERNAME;
      if (env.TURN_CREDENTIAL) turnEntry.credential = env.TURN_CREDENTIAL;
      iceServers.push(turnEntry);
    }
  }

  return iceServers;
}

export function createSignalingServer({
  port = 8080,
  host = '0.0.0.0',
  heartbeatIntervalMs = 10000,
  maxPeersPerRoom = 12,
  env = process.env,
} = {}) {
  const roomManager = new RoomManager({ maxPeersPerRoom });
  const startedAt = Date.now();

  const httpServer = http.createServer(async (req, res) => {
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

    if (req.method === 'OPTIONS') {
      res.writeHead(204);
      res.end();
      return;
    }

    const parsedUrl = new URL(req.url || '/', 'http://localhost');
    const urlPath = parsedUrl.pathname;

    if (urlPath === '/health') {
      const stats = roomManager.getStats();
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(
        JSON.stringify({
          ok: true,
          service: 'motolink-talk-signaling',
          uptimeSeconds: Math.floor((Date.now() - startedAt) / 1000),
          ...stats,
        })
      );
      return;
    }

    if (urlPath === '/ice-config') {
      res.writeHead(200, { 'Content-Type': 'application/json; charset=utf-8' });
      res.end(JSON.stringify({ iceServers: buildIceServers(env) }));
      return;
    }

    if (urlPath === '/qr.svg') {
      const data = (parsedUrl.searchParams.get('data') || '').trim();
      if (!data || data.length > 512) {
        res.writeHead(400, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ error: 'Invalid or missing data query parameter' }));
        return;
      }
      try {
        const svg = await QRCode.toString(data, {
          type: 'svg',
          margin: 2,
          width: 260,
        });
        res.writeHead(200, {
          'Content-Type': 'image/svg+xml; charset=utf-8',
          'Cache-Control': 'public, max-age=3600',
        });
        res.end(svg);
      } catch (_) {
        res.writeHead(500, { 'Content-Type': 'application/json; charset=utf-8' });
        res.end(JSON.stringify({ error: 'Failed to generate QR code' }));
      }
      return;
    }

    if (urlPath === '/join') {
      const htmlPath = path.join(PUBLIC_DIR, 'join.html');
      if (fs.existsSync(htmlPath)) {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        fs.createReadStream(htmlPath).pipe(res);
        return;
      }
    }

    if (urlPath === '/join.js') {
      const jsPath = path.join(PUBLIC_DIR, 'join.js');
      if (fs.existsSync(jsPath)) {
        res.writeHead(200, { 'Content-Type': 'application/javascript; charset=utf-8' });
        fs.createReadStream(jsPath).pipe(res);
        return;
      }
    }

    if (urlPath === '/guide' || urlPath === '/guide/') {
      const guidePath = path.join(PUBLIC_DIR, 'guide.html');
      if (fs.existsSync(guidePath)) {
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        fs.createReadStream(guidePath).pipe(res);
        return;
      }
    }

    if (urlPath.startsWith('/guide-images/')) {
      const fileName = path.basename(urlPath);
      if (/^[a-zA-Z0-9_-]+\.(jpg|jpeg|png)$/.test(fileName)) {
        const imgPath = path.join(PUBLIC_DIR, 'guide-images', fileName);
        if (fs.existsSync(imgPath)) {
          const contentType = fileName.endsWith('.png') ? 'image/png' : 'image/jpeg';
          res.writeHead(200, {
            'Content-Type': contentType,
            'Cache-Control': 'public, max-age=3600',
          });
          fs.createReadStream(imgPath).pipe(res);
          return;
        }
      }
    }

    if (urlPath === '/') {
      const stats = roomManager.getStats();
      res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
      res.end(`<!DOCTYPE html>
<html lang="ja">
<head><meta charset="utf-8"><title>MotoLink Talk Signaling</title>
<style>body{font-family:system-ui,sans-serif;background:#0d1117;color:#e6edf3;padding:2rem;line-height:1.6}
.card{background:#161b22;border:1px solid #30363d;border-radius:12px;padding:1.5rem;max-width:560px}
.badge{display:inline-block;background:#00e67622;color:#00e676;padding:0.2rem 0.6rem;border-radius:999px;font-weight:700}
.btn{display:inline-block;margin-top:0.8rem;margin-right:0.6rem;background:#ff9800;color:#000;padding:0.65rem 1.1rem;border-radius:10px;text-decoration:none;font-weight:800}
.btn.sec{background:#21262d;color:#e6edf3;border:1px solid #30363d}</style>
</head>
<body><div class="card">
<span class="badge">ONLINE</span>
<h1>MotoLink Talk Signaling Server</h1>
<p>Active touring rooms: <strong>${stats.rooms}</strong> / Riders connected: <strong>${stats.peers}</strong></p>
<p>WebSocket endpoint: <code>ws://&lt;host&gt;</code></p>
<a class="btn" href="/join">ブラウザ版で通話に参加する (/join)</a>
<a class="btn sec" href="/guide">導入・使い方ガイド (/guide)</a>
</div></body></html>`);
      return;
    }

    res.writeHead(404, { 'Content-Type': 'application/json; charset=utf-8' });
    res.end(JSON.stringify({ error: 'Not found' }));
  });

  const wss = new WebSocketServer({ server: httpServer });

  wss.on('connection', (ws) => {
    ws.isAlive = true;

    ws.on('pong', () => {
      ws.isAlive = true;
    });

    ws.on('message', (data) => {
      ws.isAlive = true;
      roomManager.handleMessage(ws, data);
    });

    ws.on('close', () => {
      roomManager.handleDisconnect(ws, 'disconnected');
    });

    ws.on('error', () => {
      roomManager.handleDisconnect(ws, 'disconnected');
    });
  });

  const heartbeatTimer = setInterval(() => {
    for (const ws of wss.clients) {
      if (ws.isAlive === false) {
        roomManager.handleDisconnect(ws, 'timeout');
        ws.terminate();
        continue;
      }
      ws.isAlive = false;
      try {
        ws.ping();
      } catch {
        // Ignore ping errors; next cycle or close handler will clean up.
      }
    }
  }, heartbeatIntervalMs);

  heartbeatTimer.unref?.();

  async function start() {
    await new Promise((resolve, reject) => {
      httpServer.once('error', reject);
      httpServer.listen(port, host, () => {
        httpServer.off('error', reject);
        resolve();
      });
    });
    const addr = httpServer.address();
    return typeof addr === 'object' && addr ? addr.port : port;
  }

  async function close() {
    clearInterval(heartbeatTimer);
    for (const ws of wss.clients) {
      try {
        ws.terminate();
      } catch {
        // ignore
      }
    }
    await new Promise((resolve) => wss.close(() => resolve()));
    await new Promise((resolve) => httpServer.close(() => resolve()));
  }

  return { httpServer, wss, roomManager, start, close };
}
