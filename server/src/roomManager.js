/**
 * Manages touring voice rooms, peer membership, stale-socket replacement on
 * tunnel/dead-zone reconnection, and WebRTC signaling message relay.
 */
export class RoomManager {
  constructor({ maxPeersPerRoom = 12 } = {}) {
    this.maxPeersPerRoom = maxPeersPerRoom;
    /** @type {Map<string, Map<string, { peerId: string, displayName: string, isMuted: boolean, joinedAt: number, socket: any }>>} */
    this.rooms = new Map();
    /** @type {WeakMap<any, { roomCode: string, peerId: string }>} */
    this.socketIndex = new WeakMap();
  }

  static normalizeRoomCode(raw) {
    if (typeof raw !== 'string') return '';
    return raw.trim().toUpperCase().replace(/[^A-Z0-9_-]/g, '').slice(0, 24);
  }

  static sanitizeDisplayName(raw) {
    if (typeof raw !== 'string') return 'Rider';
    const trimmed = raw.trim().slice(0, 24);
    return trimmed.length > 0 ? trimmed : 'Rider';
  }

  /**
   * Sends JSON payload if the socket is open.
   */
  send(socket, payload) {
    if (!socket || socket.readyState !== 1) return false;
    try {
      socket.send(JSON.stringify(payload));
      return true;
    } catch {
      return false;
    }
  }

  handleMessage(socket, rawData) {
    let msg;
    try {
      msg = JSON.parse(typeof rawData === 'string' ? rawData : rawData.toString('utf8'));
    } catch {
      this.send(socket, { type: 'error', code: 'INVALID_JSON', message: 'Invalid JSON payload' });
      return;
    }

    if (!msg || typeof msg.type !== 'string') {
      this.send(socket, { type: 'error', code: 'INVALID_MESSAGE', message: 'Missing message type' });
      return;
    }

    switch (msg.type) {
      case 'ping':
        this.send(socket, { type: 'pong', ts: msg.ts ?? null, serverTime: Date.now() });
        break;
      case 'join':
        this.handleJoin(socket, msg);
        break;
      case 'leave':
        this.handleDisconnect(socket, 'left');
        break;
      case 'offer':
      case 'answer':
      case 'ice-candidate':
        this.handleRelay(socket, msg);
        break;
      case 'peer-state':
        this.handlePeerState(socket, msg);
        break;
      default:
        this.send(socket, { type: 'error', code: 'UNKNOWN_TYPE', message: `Unknown type: ${msg.type}` });
    }
  }

  handleJoin(socket, msg) {
    const roomCode = RoomManager.normalizeRoomCode(msg.roomCode);
    const peerId = typeof msg.peerId === 'string' ? msg.peerId.trim().slice(0, 64) : '';
    const displayName = RoomManager.sanitizeDisplayName(msg.displayName);
    const isMuted = Boolean(msg.isMuted);

    if (!roomCode || roomCode.length < 2) {
      this.send(socket, {
        type: 'error',
        code: 'INVALID_ROOM_CODE',
        message: 'Room code must be at least 2 alphanumeric characters',
      });
      return;
    }

    if (!peerId) {
      this.send(socket, {
        type: 'error',
        code: 'INVALID_PEER_ID',
        message: 'peerId is required',
      });
      return;
    }

    // If this socket was previously in another room/peer slot, detach first.
    const prevMeta = this.socketIndex.get(socket);
    if (prevMeta && (prevMeta.roomCode !== roomCode || prevMeta.peerId !== peerId)) {
      this.handleDisconnect(socket, 'left');
    }

    let room = this.rooms.get(roomCode);
    if (!room) {
      room = new Map();
      this.rooms.set(roomCode, room);
    }

    const existingPeer = room.get(peerId);
    const reconnected = Boolean(existingPeer || msg.reconnect);

    if (!existingPeer && room.size >= this.maxPeersPerRoom) {
      this.send(socket, {
        type: 'error',
        code: 'ROOM_FULL',
        message: `Room ${roomCode} has reached maximum capacity (${this.maxPeersPerRoom})`,
      });
      return;
    }

    // Evict stale socket cleanly without emitting peer-left spam.
    if (existingPeer && existingPeer.socket !== socket) {
      this.socketIndex.delete(existingPeer.socket);
      try {
        existingPeer.socket.terminate?.() ?? existingPeer.socket.close?.(4001, 'Replaced by reconnected session');
      } catch {
        // Ignore close errors on dead sockets.
      }
    }

    const peerRecord = {
      peerId,
      displayName,
      isMuted,
      joinedAt: existingPeer?.joinedAt ?? Date.now(),
      socket,
    };

    room.set(peerId, peerRecord);
    this.socketIndex.set(socket, { roomCode, peerId });

    // Build peer snapshot excluding self.
    const peers = [];
    for (const [id, p] of room.entries()) {
      if (id !== peerId) {
        peers.push({
          peerId: p.peerId,
          displayName: p.displayName,
          isMuted: p.isMuted,
          joinedAt: p.joinedAt,
        });
      }
    }

    this.send(socket, {
      type: 'joined',
      roomCode,
      peerId,
      peers,
    });

    // Notify other riders in the room.
    for (const [id, p] of room.entries()) {
      if (id !== peerId) {
        this.send(p.socket, {
          type: 'peer-joined',
          reconnected,
          peer: {
            peerId: peerRecord.peerId,
            displayName: peerRecord.displayName,
            isMuted: peerRecord.isMuted,
            joinedAt: peerRecord.joinedAt,
          },
        });
      }
    }
  }

  handleRelay(socket, msg) {
    const meta = this.socketIndex.get(socket);
    if (!meta) {
      this.send(socket, { type: 'error', code: 'NOT_JOINED', message: 'Must join a room first' });
      return;
    }

    const room = this.rooms.get(meta.roomCode);
    if (!room) return;

    const target = room.get(msg.targetPeerId);
    if (!target) return;

    if (msg.type === 'offer' || msg.type === 'answer') {
      this.send(target.socket, {
        type: msg.type,
        fromPeerId: meta.peerId,
        sdp: msg.sdp,
        sdpType: msg.sdpType || msg.type,
      });
    } else if (msg.type === 'ice-candidate') {
      this.send(target.socket, {
        type: 'ice-candidate',
        fromPeerId: meta.peerId,
        candidate: msg.candidate,
        sdpMid: msg.sdpMid ?? null,
        sdpMLineIndex: msg.sdpMLineIndex ?? null,
      });
    }
  }

  handlePeerState(socket, msg) {
    const meta = this.socketIndex.get(socket);
    if (!meta) return;

    const room = this.rooms.get(meta.roomCode);
    if (!room) return;

    const peer = room.get(meta.peerId);
    if (!peer) return;

    peer.isMuted = Boolean(msg.isMuted);

    for (const [id, other] of room.entries()) {
      if (id !== meta.peerId) {
        this.send(other.socket, {
          type: 'peer-state',
          peerId: meta.peerId,
          isMuted: peer.isMuted,
        });
      }
    }
  }

  handleDisconnect(socket, reason = 'disconnected') {
    const meta = this.socketIndex.get(socket);
    if (!meta) return;

    this.socketIndex.delete(socket);
    const room = this.rooms.get(meta.roomCode);
    if (!room) return;

    const current = room.get(meta.peerId);
    // Only remove if the disconnecting socket is still the active socket for this peer.
    if (!current || current.socket !== socket) return;

    room.delete(meta.peerId);

    for (const [, other] of room.entries()) {
      this.send(other.socket, {
        type: 'peer-left',
        peerId: meta.peerId,
        displayName: current.displayName,
        reason,
      });
    }

    if (room.size === 0) {
      this.rooms.delete(meta.roomCode);
    }
  }

  getStats() {
    let totalPeers = 0;
    for (const room of this.rooms.values()) {
      totalPeers += room.size;
    }
    return {
      rooms: this.rooms.size,
      peers: totalPeers,
    };
  }
}
