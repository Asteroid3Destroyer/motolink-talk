import { createSignalingServer } from './server.js';

const port = Number(process.env.PORT || 8080);
const host = process.env.HOST || '0.0.0.0';
const heartbeatIntervalMs = Number(process.env.HEARTBEAT_INTERVAL_MS || 10000);
const maxPeersPerRoom = Number(process.env.MAX_PEERS_PER_ROOM || 12);

const server = createSignalingServer({
  port,
  host,
  heartbeatIntervalMs,
  maxPeersPerRoom,
});

const boundPort = await server.start();
console.log(`[MotoLink] Signaling server listening on http://${host}:${boundPort}`);

for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, async () => {
    console.log(`[MotoLink] Received ${signal}, shutting down...`);
    await server.close();
    process.exit(0);
  });
}
