import { describe, it, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import WebSocket from 'ws';
import { createSignalingServer } from '../src/server.js';

function connectClient(url) {
  return new Promise((resolve, reject) => {
    const ws = new WebSocket(url);
    const queue = [];
    const waiters = [];

    ws.on('message', (data) => {
      const msg = JSON.parse(data.toString('utf8'));
      if (waiters.length > 0) {
        const waiter = waiters.shift();
        waiter.resolve(msg);
      } else {
        queue.push(msg);
      }
    });

    ws.nextMessage = (timeoutMs = 2000) => {
      if (queue.length > 0) return Promise.resolve(queue.shift());
      return new Promise((res, rej) => {
        const timer = setTimeout(() => {
          rej(new Error('Timed out waiting for WS message'));
        }, timeoutMs);
        waiters.push({
          resolve: (msg) => {
            clearTimeout(timer);
            res(msg);
          },
        });
      });
    };

    ws.once('open', () => resolve(ws));
    ws.once('error', reject);
  });
}

describe('MotoLink Talk Signaling Server', () => {
  const servers = [];

  afterEach(async () => {
    while (servers.length > 0) {
      const srv = servers.pop();
      await srv.close();
    }
  });

  it('serves /health and /ice-config endpoints', async () => {
    const srv = createSignalingServer({
      port: 0,
      env: {
        STUN_URLS: 'stun:stun.l.google.com:19302',
        TURN_URLS: 'turn:turn.example.com:3478',
        TURN_USERNAME: 'u1',
        TURN_CREDENTIAL: 'p1',
      },
    });
    servers.push(srv);
    const port = await srv.start();

    const healthRes = await fetch(`http://127.0.0.1:${port}/health`);
    assert.equal(healthRes.status, 200);
    const health = await healthRes.json();
    assert.equal(health.ok, true);
    assert.equal(health.rooms, 0);

    const iceRes = await fetch(`http://127.0.0.1:${port}/ice-config`);
    assert.equal(iceRes.status, 200);
    const ice = await iceRes.json();
    assert.equal(ice.iceServers.length, 2);
    assert.equal(ice.iceServers[1].username, 'u1');

    const joinHtmlRes = await fetch(`http://127.0.0.1:${port}/join`);
    assert.equal(joinHtmlRes.status, 200);
    const joinHtml = await joinHtmlRes.text();
    assert.match(joinHtml, /MotoLink Talk/);

    const joinJsRes = await fetch(`http://127.0.0.1:${port}/join.js`);
    assert.equal(joinJsRes.status, 200);
    const joinJs = await joinJsRes.text();
    assert.match(joinJs, /RTCPeerConnection/);
    assert.match(joinJs, /addIceCandidate\(/);
    assert.doesNotMatch(joinJs, /\.addCandidate\(/);

    const qrRes = await fetch(`http://127.0.0.1:${port}/qr.svg?data=${encodeURIComponent('https://example.com/join?room=HAKONE1')}`);
    assert.equal(qrRes.status, 200);
    assert.match(qrRes.headers.get('content-type') || '', /image\/svg\+xml/);
    const qrSvg = await qrRes.text();
    assert.match(qrSvg, /<svg/);

    const qrBadRes = await fetch(`http://127.0.0.1:${port}/qr.svg`);
    assert.equal(qrBadRes.status, 400);

    const guideRes = await fetch(`http://127.0.0.1:${port}/guide`);
    assert.equal(guideRes.status, 200);
    const guideHtml = await guideRes.text();
    assert.match(guideHtml, /MotoLink Talk かんたん導入・使い方ガイド/);

    const guideImgRes = await fetch(`http://127.0.0.1:${port}/guide-images/step1_iloader.jpg`);
    assert.equal(guideImgRes.status, 200);
    assert.match(guideImgRes.headers.get('content-type') || '', /image\/jpeg/);
  });

  it('joins room, relays offer/answer/ice, and handles seamless dead-zone reconnect without ghost duplicates', async () => {
    const srv = createSignalingServer({ port: 0 });
    servers.push(srv);
    const port = await srv.start();
    const wsUrl = `ws://127.0.0.1:${port}`;

    const riderA = await connectClient(wsUrl);
    riderA.send(JSON.stringify({
      type: 'join',
      roomCode: 'mt-01',
      peerId: 'peer-a',
      displayName: 'Taro',
    }));
    const joinedA = await riderA.nextMessage();
    assert.equal(joinedA.type, 'joined');
    assert.equal(joinedA.roomCode, 'MT-01');
    assert.equal(joinedA.peers.length, 0);

    const riderB = await connectClient(wsUrl);
    riderB.send(JSON.stringify({
      type: 'join',
      roomCode: 'MT-01',
      peerId: 'peer-b',
      displayName: 'Kenji',
    }));

    const joinedB = await riderB.nextMessage();
    assert.equal(joinedB.type, 'joined');
    assert.equal(joinedB.peers.length, 1);
    assert.equal(joinedB.peers[0].peerId, 'peer-a');

    const peerJoinedForA = await riderA.nextMessage();
    assert.equal(peerJoinedForA.type, 'peer-joined');
    assert.equal(peerJoinedForA.reconnected, false);
    assert.equal(peerJoinedForA.peer.peerId, 'peer-b');

    // Relay offer A -> B
    riderA.send(JSON.stringify({
      type: 'offer',
      targetPeerId: 'peer-b',
      sdp: 'v=0-offer',
      sdpType: 'offer',
    }));
    const relayedOffer = await riderB.nextMessage();
    assert.equal(relayedOffer.type, 'offer');
    assert.equal(relayedOffer.fromPeerId, 'peer-a');
    assert.equal(relayedOffer.sdp, 'v=0-offer');

    // Simulate Rider B exiting a tunnel and reconnecting BEFORE old socket closes:
    const riderBReconnected = await connectClient(wsUrl);
    riderBReconnected.send(JSON.stringify({
      type: 'join',
      roomCode: 'MT-01',
      peerId: 'peer-b',
      displayName: 'Kenji',
      reconnect: true,
    }));

    const reJoinedB = await riderBReconnected.nextMessage();
    assert.equal(reJoinedB.type, 'joined');
    assert.equal(reJoinedB.peers.length, 1);
    assert.equal(reJoinedB.peers[0].peerId, 'peer-a');

    // Rider A should receive peer-joined with reconnected=true, NOT a peer-left followed by duplicate peer!
    const reconnectedForA = await riderA.nextMessage();
    assert.equal(reconnectedForA.type, 'peer-joined');
    assert.equal(reconnectedForA.reconnected, true);
    assert.equal(reconnectedForA.peer.peerId, 'peer-b');

    // Verify room still only has 2 peers
    assert.equal(srv.roomManager.getStats().peers, 2);

    // Verify ping/pong
    riderA.send(JSON.stringify({ type: 'ping', ts: 12345 }));
    const pong = await riderA.nextMessage();
    assert.equal(pong.type, 'pong');
    assert.equal(pong.ts, 12345);

    riderA.close();
    riderBReconnected.close();
  });
});
