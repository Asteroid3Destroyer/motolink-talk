(() => {
  const $ = (id) => document.getElementById(id);
  const setupView = $('setupView');
  const callView = $('callView');
  const riderNameInput = $('riderName');
  const roomCodeInput = $('roomCode');
  const joinBtn = $('joinBtn');
  const statusBanner = $('statusBanner');
  const statusTitle = $('statusTitle');
  const statusMeta = $('statusMeta');
  const riderList = $('riderList');
  const modeAlwaysBtn = $('modeAlwaysBtn');
  const modePttBtn = $('modePttBtn');
  const talkBtn = $('talkBtn');
  const qrInviteBtn = $('qrInviteBtn');
  const ttsBtn = $('ttsBtn');
  const leaveBtn = $('leaveBtn');
  const qrModal = $('qrModal');
  const qrImage = $('qrImage');
  const qrRoomLabel = $('qrRoomLabel');
  const qrCloseBtn = $('qrCloseBtn');
  const audioBin = $('audioBin');

  const peerId = (() => {
    const key = 'motolink_web_peer_id';
    let v = localStorage.getItem(key);
    if (!v) {
      v = (crypto.randomUUID ? crypto.randomUUID() : `web-${Date.now()}-${Math.random().toString(16).slice(2)}`);
      localStorage.setItem(key, v);
    }
    return v;
  })();

  riderNameInput.value = localStorage.getItem('motolink_web_name') || '';
  roomCodeInput.value = new URLSearchParams(location.search).get('room') ||
    localStorage.getItem('motolink_web_room') || '';

  const state = {
    active: false,
    roomCode: '',
    displayName: 'Rider',
    talkMode: 'always',
    muted: false,
    pttPressed: false,
    ttsEnabled: true,
    reconnectAttempts: 0,
    reconnectCount: 0,
    hasJoinedOnce: false,
    ws: null,
    pingTimer: null,
    watchdogTimer: null,
    joinAckTimer: null,
    reconnectTimer: null,
    connectEpoch: 0,
    isConnecting: false,
    lastWsActivity: 0,
    localStream: null,
    wakeLock: null,
    iceServers: [{ urls: ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'] }],
    peers: new Map(),
    peerVolumes: (() => {
      try {
        return JSON.parse(localStorage.getItem('motolink_web_peer_volumes') || '{}') || {};
      } catch (_) {
        return {};
      }
    })(),
    lastSpoken: new Map(),
  };

  function getPeerVolume(id) {
    const v = Number(state.peerVolumes[id]);
    return Number.isFinite(v) ? Math.min(1, Math.max(0, v)) : 1.0;
  }

  function setPeerVolume(id, vol) {
    const clamped = Math.min(1, Math.max(0, Number(vol)));
    state.peerVolumes[id] = clamped;
    try {
      localStorage.setItem('motolink_web_peer_volumes', JSON.stringify(state.peerVolumes));
    } catch (_) {}
    const session = state.peers.get(id);
    if (session?.audioEl) {
      session.audioEl.volume = clamped;
      session.audioEl.muted = clamped === 0;
    }
  }

  function isTransmitting() {
    return state.talkMode === 'always' ? !state.muted : state.pttPressed;
  }

  function speak(text, key, cooldownMs = 6000) {
    if (!state.ttsEnabled || !('speechSynthesis' in window)) return;
    if (key) {
      const prev = state.lastSpoken.get(key) || 0;
      if (Date.now() - prev < cooldownMs) return;
      state.lastSpoken.set(key, Date.now());
    }
    try {
      window.speechSynthesis.cancel();
      const u = new SpeechSynthesisUtterance(text);
      u.lang = 'ja-JP';
      u.rate = 1.05;
      u.volume = 0.5;
      window.speechSynthesis.speak(u);
    } catch (_) {}
  }

  async function acquireWakeLock() {
    if (!('wakeLock' in navigator)) return;
    try {
      state.wakeLock = await navigator.wakeLock.request('screen');
    } catch (_) {}
  }

  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'visible' && state.active) {
      acquireWakeLock();
      if (!state.ws || state.ws.readyState !== WebSocket.OPEN) {
        scheduleReconnect(0);
      }
    }
  });

  function optimizeOpusSdp(sdp) {
    const lines = sdp.split('\r\n');
    const rtpmap = lines.find((l) => /^a=rtpmap:\d+\s+opus\/48000\/2/i.test(l));
    if (!rtpmap) return sdp;
    const pt = rtpmap.split(':')[1].split(' ')[0];
    let updated = false;
    const out = lines.map((line) => {
      if (line.startsWith(`a=fmtp:${pt} `)) {
        updated = true;
        let next = line;
        if (!next.includes('useinbandfec=')) next += ';useinbandfec=1';
        if (!next.includes('usedtx=')) next += ';usedtx=1';
        if (!next.includes('maxaveragebitrate=')) next += ';maxaveragebitrate=32000';
        return next;
      }
      return line;
    });
    if (!updated) {
      const idx = out.indexOf(rtpmap);
      out.splice(idx + 1, 0, `a=fmtp:${pt} minptime=10;useinbandfec=1;usedtx=1;maxaveragebitrate=32000`);
    }
    return out.join('\r\n');
  }

  function applyMicState() {
    const tx = isTransmitting();
    if (state.localStream) {
      for (const track of state.localStream.getAudioTracks()) {
        track.enabled = tx;
      }
    }
    if (state.ws && state.ws.readyState === WebSocket.OPEN) {
      state.ws.send(JSON.stringify({ type: 'peer-state', isMuted: !tx }));
    }
    renderControls();
    renderPeers();
  }

  function setStatus(kind, title) {
    statusBanner.className = `banner ${kind === 'ok' ? 'ok' : (kind === 'off' ? 'off' : '')}`;
    statusTitle.textContent = title;
    const total = state.peers.size + 1;
    statusMeta.textContent = `ROOM ${state.roomCode} / ${total}人参加中` +
      (state.reconnectCount > 0 ? ` / 自動復帰 ${state.reconnectCount}回` : '');
  }

  function renderControls() {
    modeAlwaysBtn.className = `mode ${state.talkMode === 'always' ? 'active' : ''}`;
    modePttBtn.className = `mode ${state.talkMode === 'ptt' ? 'active' : ''}`;

    if (state.talkMode === 'always') {
      talkBtn.className = `talk-btn ${state.muted ? 'muted' : ''}`;
      talkBtn.textContent = state.muted
        ? 'ミュート中（タップで通話ON）'
        : 'マイク ON（タップでミュート）';
    } else {
      talkBtn.className = `talk-btn ${state.pttPressed ? '' : 'ptt'}`;
      talkBtn.textContent = state.pttPressed
        ? '送信中！離すとミュート'
        : '押している間だけ話す (PTT)';
    }

    ttsBtn.textContent = state.ttsEnabled ? '音声通知 ON' : '音声通知 OFF';
  }

  function renderPeers() {
    const activeEl = document.activeElement;
    if (activeEl && activeEl.dataset && activeEl.dataset.volPeer && riderList.contains(activeEl)) {
      return;
    }

    const items = [];
    const selfTx = isTransmitting();
    items.push(`
      <div class="rider">
        <div class="rider-top">
          <div><strong>${escapeHtml(state.displayName)}（自分）</strong></div>
          <span class="pill ${selfTx ? '' : 'muted'}">${selfTx ? 'マイクON' : 'ミュート'}</span>
        </div>
      </div>
    `);

    if (state.peers.size === 0) {
      items.push(`
        <div class="rider">
          <span style="color:#9ea7b3">他のライダー待機中（ルーム: ${escapeHtml(state.roomCode)}）</span>
        </div>
      `);
    } else {
      for (const p of state.peers.values()) {
        const vol = getPeerVolume(p.peerId);
        const pct = Math.round(vol * 100);
        items.push(`
          <div class="rider">
            <div class="rider-top">
              <div>
                <strong>${escapeHtml(p.displayName)}</strong>
                <div style="font-size:0.78rem;color:#9ea7b3">${escapeHtml(p.iceLabel)}</div>
              </div>
              <span class="pill ${p.isMuted ? 'muted' : ''}">${p.isMuted ? 'ミュート' : '通話可'}</span>
            </div>
            <div class="rider-vol">
              <button type="button" class="vol-btn" data-vol-toggle="${escapeHtml(p.peerId)}" title="消音切替">${pct === 0 ? '🔇' : '🔊'}</button>
              <input type="range" min="0" max="100" step="5" value="${pct}" data-vol-peer="${escapeHtml(p.peerId)}">
              <span class="vol-pct" data-vol-label="${escapeHtml(p.peerId)}">${pct === 0 ? '消音' : `${pct}%`}</span>
            </div>
          </div>
        `);
      }
    }
    riderList.innerHTML = items.join('');
    setStatus(
      navigator.onLine ? (state.ws && state.ws.readyState === WebSocket.OPEN ? 'ok' : 'warn') : 'off',
      navigator.onLine
        ? (state.ws && state.ws.readyState === WebSocket.OPEN ? '接続中・通話可能' : '自動再接続中...')
        : '圏外待機中（自動復帰ON）'
    );
  }

  riderList.addEventListener('input', (e) => {
    const peerAttr = e.target?.dataset?.volPeer;
    if (!peerAttr) return;
    const pct = Number(e.target.value);
    setPeerVolume(peerAttr, pct / 100);
    const lbl = riderList.querySelector(`[data-vol-label="${CSS.escape(peerAttr)}"]`);
    if (lbl) lbl.textContent = pct === 0 ? '消音' : `${pct}%`;
    const btn = riderList.querySelector(`[data-vol-toggle="${CSS.escape(peerAttr)}"]`);
    if (btn) btn.textContent = pct === 0 ? '🔇' : '🔊';
  });

  riderList.addEventListener('change', (e) => {
    if (e.target?.dataset?.volPeer) {
      e.target.blur();
      renderPeers();
    }
  });

  riderList.addEventListener('click', (e) => {
    const toggleId = e.target?.dataset?.volToggle;
    if (!toggleId) return;
    const cur = getPeerVolume(toggleId);
    setPeerVolume(toggleId, cur === 0 ? 1.0 : 0.0);
    renderPeers();
  });

  function escapeHtml(str) {
    return String(str).replace(/[&<>"']/g, (c) => ({
      '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
    }[c]));
  }

  async function fetchIceConfig() {
    try {
      const res = await fetch('/ice-config');
      if (res.ok) {
        const data = await res.json();
        if (Array.isArray(data.iceServers) && data.iceServers.length > 0) {
          state.iceServers = data.iceServers;
        }
      }
    } catch (_) {}
  }

  function setSessionAudioActive(session, active) {
    if (!session || !session.audioEl) return;
    const stream = session.audioEl.srcObject;
    if (stream && typeof stream.getAudioTracks === 'function') {
      for (const t of stream.getAudioTracks()) {
        t.enabled = active;
      }
    }
    if (!active) {
      session.audioEl.muted = true;
      session.audioEl.volume = 0;
    } else {
      const vol = getPeerVolume(session.peerId);
      session.audioEl.volume = vol;
      session.audioEl.muted = vol === 0;
    }
  }

  function disposePeer(remoteId) {
    const p = state.peers.get(remoteId);
    if (!p) return;
    state.peers.delete(remoteId);
    clearTimeout(p.iceTimer);
    if (p.audioEl) {
      setSessionAudioActive(p, false);
      try { p.audioEl.pause(); } catch (_) {}
      const stream = p.audioEl.srcObject;
      if (stream && typeof stream.getTracks === 'function') {
        for (const t of stream.getTracks()) {
          try { t.stop(); } catch (_) {}
        }
      }
      p.audioEl.srcObject = null;
      p.audioEl.remove();
    }
    try { p.pc?.close(); } catch (_) {}
  }

  function disposeAllPeers() {
    for (const id of [...state.peers.keys()]) {
      disposePeer(id);
    }
  }

  async function createPeerSession(info, shouldOffer) {
    disposePeer(info.peerId);
    const polite = peerId < info.peerId;
    const pc = new RTCPeerConnection({ iceServers: state.iceServers });
    const session = {
      peerId: info.peerId,
      displayName: info.displayName || 'Rider',
      isMuted: Boolean(info.isMuted),
      iceLabel: '接続準備中',
      pc,
      polite,
      makingOffer: false,
      ignoreOffer: false,
      pendingCandidates: [],
      audioEl: null,
      iceTimer: null,
    };
    state.peers.set(info.peerId, session);

    if (state.localStream) {
      for (const track of state.localStream.getAudioTracks()) {
        pc.addTrack(track, state.localStream);
      }
    }

    pc.onicecandidate = (e) => {
      if (!e.candidate || !e.candidate.candidate || !state.ws || state.ws.readyState !== WebSocket.OPEN) return;
      state.ws.send(JSON.stringify({
        type: 'ice-candidate',
        targetPeerId: info.peerId,
        candidate: e.candidate.candidate,
        sdpMid: e.candidate.sdpMid,
        sdpMLineIndex: e.candidate.sdpMLineIndex,
      }));
    };

    pc.ontrack = (e) => {
      if (!session.audioEl) {
        const audio = document.createElement('audio');
        audio.autoplay = true;
        audio.playsInline = true;
        audioBin.appendChild(audio);
        session.audioEl = audio;
      }
      session.audioEl.srcObject = e.streams[0] || new MediaStream([e.track]);
      const connected = pc.iceConnectionState === 'connected' || pc.iceConnectionState === 'completed';
      setSessionAudioActive(session, connected);
      session.audioEl.play().catch(() => {
        const unlock = () => {
          session.audioEl?.play().catch(() => {});
          document.removeEventListener('pointerdown', unlock);
          document.removeEventListener('click', unlock);
        };
        document.addEventListener('pointerdown', unlock, { once: true });
        document.addEventListener('click', unlock, { once: true });
      });
    };

    pc.oniceconnectionstatechange = () => {
      clearTimeout(session.iceTimer);
      const st = pc.iceConnectionState;
      if (st === 'connected' || st === 'completed') {
        session.iceLabel = '通話中';
        setSessionAudioActive(session, true);
      } else if (st === 'disconnected' || st === 'failed' || st === 'closed') {
        session.iceLabel = st === 'closed' ? '切断' : '再接続中';
        setSessionAudioActive(session, false);
        if (st !== 'closed' && state.active && state.ws && state.ws.readyState === WebSocket.OPEN) {
          session.iceTimer = setTimeout(() => sendOffer(session, true), 2000);
        }
      } else {
        session.iceLabel = '接続中...';
        setSessionAudioActive(session, false);
      }
      renderPeers();
    };

    if (!polite && shouldOffer) {
      await sendOffer(session, false);
    }
    return session;
  }

  async function setLocalDescriptionSafely(pc, rawDesc) {
    const tuned = { type: rawDesc.type, sdp: optimizeOpusSdp(rawDesc.sdp || '') };
    try {
      await pc.setLocalDescription(tuned);
    } catch (_) {
      await pc.setLocalDescription(rawDesc);
    }
  }

  async function sendOffer(session, iceRestart) {
    if (!session.pc || session.makingOffer) return;
    try {
      session.makingOffer = true;
      const offer = await session.pc.createOffer({ iceRestart });
      await setLocalDescriptionSafely(session.pc, offer);
      if (state.ws && state.ws.readyState === WebSocket.OPEN) {
        state.ws.send(JSON.stringify({
          type: 'offer',
          targetPeerId: session.peerId,
          sdp: session.pc.localDescription.sdp,
          sdpType: session.pc.localDescription.type,
        }));
      }
    } catch (_) {
    } finally {
      session.makingOffer = false;
    }
  }

  async function handleWsMessage(msg) {
    switch (msg.type) {
      case 'joined': {
        clearTimeout(state.joinAckTimer);
        state.joinAckTimer = null;
        const wasReconnect = state.hasJoinedOnce;
        state.hasJoinedOnce = true;
        state.reconnectAttempts = 0;
        if (wasReconnect) state.reconnectCount += 1;

        const activeIds = new Set();
        for (const p of (msg.peers || [])) {
          activeIds.add(p.peerId);
          await createPeerSession(p, true);
        }
        for (const id of [...state.peers.keys()]) {
          if (!activeIds.has(id)) disposePeer(id);
        }
        renderPeers();
        speak(
          wasReconnect ? '回線が復帰し、再接続しました' : `ルーム ${state.roomCode} に参加しました`,
          wasReconnect ? 'reconnected' : 'joined'
        );
        break;
      }
      case 'peer-joined': {
        const p = msg.peer;
        if (!p) break;
        await createPeerSession(p, true);
        renderPeers();
        speak(
          msg.reconnected ? `${p.displayName}さんが再接続しました` : `${p.displayName}さんが参加しました`,
          `peer_${p.peerId}`
        );
        break;
      }
      case 'peer-left': {
        const name = state.peers.get(msg.peerId)?.displayName || msg.displayName || 'メンバー';
        disposePeer(msg.peerId);
        renderPeers();
        speak(`${name}さんの接続が切れました`, `left_${msg.peerId}`);
        break;
      }
      case 'offer': {
        let session = state.peers.get(msg.fromPeerId);
        if (!session) {
          session = await createPeerSession({ peerId: msg.fromPeerId, displayName: 'Rider' }, false);
        }
        const collision = session.makingOffer || session.pc.signalingState !== 'stable';
        session.ignoreOffer = !session.polite && collision;
        if (session.ignoreOffer) return;
        await session.pc.setRemoteDescription({ type: 'offer', sdp: msg.sdp });
        for (const c of session.pendingCandidates.splice(0)) {
          await session.pc.addIceCandidate(c).catch(() => {});
        }
        const ans = await session.pc.createAnswer();
        await setLocalDescriptionSafely(session.pc, ans);
        state.ws?.send(JSON.stringify({
          type: 'answer',
          targetPeerId: msg.fromPeerId,
          sdp: session.pc.localDescription.sdp,
          sdpType: session.pc.localDescription.type,
        }));
        break;
      }
      case 'answer': {
        const session = state.peers.get(msg.fromPeerId);
        if (!session) return;
        session.ignoreOffer = false;
        await session.pc.setRemoteDescription({ type: 'answer', sdp: msg.sdp });
        for (const c of session.pendingCandidates.splice(0)) {
          await session.pc.addIceCandidate(c).catch(() => {});
        }
        break;
      }
      case 'ice-candidate': {
        const session = state.peers.get(msg.fromPeerId);
        if (!session || session.ignoreOffer) return;
        const cand = new RTCIceCandidate({
          candidate: msg.candidate,
          sdpMid: msg.sdpMid,
          sdpMLineIndex: msg.sdpMLineIndex,
        });
        if (!session.pc.remoteDescription) {
          session.pendingCandidates.push(cand);
        } else {
          await session.pc.addIceCandidate(cand).catch(() => {});
        }
        break;
      }
      case 'peer-state': {
        const session = state.peers.get(msg.peerId);
        if (session) {
          session.isMuted = Boolean(msg.isMuted);
          renderPeers();
        }
        break;
      }
    }
  }

  function closeSignalingSocket() {
    clearInterval(state.pingTimer);
    state.pingTimer = null;
    clearInterval(state.watchdogTimer);
    state.watchdogTimer = null;
    clearTimeout(state.joinAckTimer);
    state.joinAckTimer = null;
    const prev = state.ws;
    state.ws = null;
    if (prev) {
      prev.onopen = null;
      prev.onmessage = null;
      prev.onclose = null;
      prev.onerror = null;
      try { prev.close(); } catch (_) {}
    }
  }

  function scheduleReconnect(forcedDelayMs) {
    if (!state.active) return;
    clearTimeout(state.reconnectTimer);
    if (!navigator.onLine) {
      setStatus('off', '圏外待機中（自動復帰ON）');
      return;
    }
    const delay = typeof forcedDelayMs === 'number'
      ? forcedDelayMs
      : Math.min(12000, 1000 * (2 ** Math.min(state.reconnectAttempts++, 5)));
    setStatus('warn', '自動再接続中...');
    state.reconnectTimer = setTimeout(connectSignaling, delay);
  }

  async function connectSignaling() {
    if (!state.active || !navigator.onLine) {
      scheduleReconnect();
      return;
    }
    if (state.isConnecting) return;
    state.isConnecting = true;
    const epoch = ++state.connectEpoch;
    closeSignalingSocket();

    try {
      await fetchIceConfig();
      if (!state.active || !navigator.onLine || epoch !== state.connectEpoch) {
        if (state.active && navigator.onLine && epoch === state.connectEpoch) {
          scheduleReconnect();
        }
        return;
      }

      const proto = location.protocol === 'https:' ? 'wss:' : 'ws:';
      const ws = new WebSocket(`${proto}//${location.host}`);
      state.ws = ws;
      state.lastWsActivity = Date.now();
      let wsQueue = Promise.resolve();

      ws.onopen = () => {
        if (epoch !== state.connectEpoch || state.ws !== ws) {
          try { ws.close(); } catch (_) {}
          return;
        }
        state.lastWsActivity = Date.now();
        clearInterval(state.pingTimer);
        state.pingTimer = setInterval(() => {
          if (ws.readyState === WebSocket.OPEN) {
            ws.send(JSON.stringify({ type: 'ping', ts: Date.now() }));
          }
        }, 5000);
        clearInterval(state.watchdogTimer);
        state.watchdogTimer = setInterval(() => {
          if (!state.active || state.ws !== ws) return;
          if (Date.now() - state.lastWsActivity > 13000) {
            closeSignalingSocket();
            scheduleReconnect(0);
          }
        }, 3000);
        clearTimeout(state.joinAckTimer);
        state.joinAckTimer = setTimeout(() => {
          if (state.active && state.ws === ws) {
            closeSignalingSocket();
            scheduleReconnect(0);
          }
        }, 5000);
        ws.send(JSON.stringify({
          type: 'join',
          roomCode: state.roomCode,
          peerId,
          displayName: state.displayName,
          isMuted: !isTransmitting(),
          reconnect: state.hasJoinedOnce,
        }));
      };

      ws.onmessage = (ev) => {
        if (epoch !== state.connectEpoch || state.ws !== ws) return;
        state.lastWsActivity = Date.now();
        try {
          const parsed = JSON.parse(ev.data);
          wsQueue = wsQueue.then(() => handleWsMessage(parsed)).catch(() => {});
        } catch (_) {}
      };

      ws.onclose = () => {
        if (state.ws !== ws) return;
        closeSignalingSocket();
        if (state.active) {
          if (state.hasJoinedOnce) speak('通信が切れました。自動で再接続します', 'lost', 15000);
          scheduleReconnect();
        }
      };

      ws.onerror = () => {
        try { ws.close(); } catch (_) {}
      };
    } catch (_) {
      if (state.active && epoch === state.connectEpoch) {
        scheduleReconnect();
      }
    } finally {
      state.isConnecting = false;
    }
  }

  window.addEventListener('online', () => {
    if (!state.active) return;
    state.reconnectAttempts = 0;
    if (!state.ws || state.ws.readyState !== WebSocket.OPEN) {
      scheduleReconnect(0);
    } else {
      // Force quick probe: if zombie socket fails to answer within 2.5s, reconnect immediately
      const probedAt = Date.now();
      try {
        state.ws.send(JSON.stringify({ type: 'ping', ts: probedAt }));
        setTimeout(() => {
          if (state.active && navigator.onLine && state.lastWsActivity < probedAt) {
            closeSignalingSocket();
            scheduleReconnect(0);
          }
        }, 2500);
      } catch (_) {
        closeSignalingSocket();
        scheduleReconnect(0);
      }
    }
  });

  window.addEventListener('offline', () => {
    if (state.active) {
      state.connectEpoch += 1;
      clearTimeout(state.reconnectTimer);
      closeSignalingSocket();
      for (const p of state.peers.values()) {
        p.iceLabel = '再接続中';
        setSessionAudioActive(p, false);
      }
      renderPeers();
      setStatus('off', '圏外待機中（自動復帰ON）');
      speak('圏外になりました。電波が戻り次第再接続します', 'offline', 15000);
    }
  });

  joinBtn.addEventListener('click', async () => {
    const code = roomCodeInput.value.trim().toUpperCase().replace(/[^A-Z0-9_-]/g, '');
    if (code.length < 2) {
      alert('2文字以上のルームコードを入力してください');
      return;
    }
    const name = riderNameInput.value.trim() || 'Rider';
    localStorage.setItem('motolink_web_name', name);
    localStorage.setItem('motolink_web_room', code);

    try {
      state.localStream = await navigator.mediaDevices.getUserMedia({
        audio: { echoCancellation: true, noiseSuppression: true, autoGainControl: true },
        video: false,
      });
    } catch (_) {
      alert('マイクの使用を許可してください');
      return;
    }

    state.active = true;
    state.roomCode = code;
    state.displayName = name;
    state.muted = false;
    state.pttPressed = false;
    state.hasJoinedOnce = false;
    state.reconnectAttempts = 0;
    state.reconnectCount = 0;

    setupView.classList.add('hidden');
    callView.classList.remove('hidden');
    renderControls();
    renderPeers();
    acquireWakeLock();
    speak('ブラウザ通話モードを開始します', 'start', 1000);
    connectSignaling();
  });

  modeAlwaysBtn.addEventListener('click', () => {
    state.talkMode = 'always';
    state.pttPressed = false;
    applyMicState();
  });

  modePttBtn.addEventListener('click', () => {
    state.talkMode = 'ptt';
    state.pttPressed = false;
    applyMicState();
  });

  talkBtn.addEventListener('click', () => {
    if (state.talkMode !== 'always') return;
    state.muted = !state.muted;
    applyMicState();
  });

  talkBtn.addEventListener('pointerdown', (e) => {
    if (state.talkMode !== 'ptt') return;
    e.preventDefault();
    state.pttPressed = true;
    applyMicState();
  });

  const releasePtt = () => {
    if (state.talkMode === 'ptt' && state.pttPressed) {
      state.pttPressed = false;
      applyMicState();
    }
  };
  talkBtn.addEventListener('pointerup', releasePtt);
  talkBtn.addEventListener('pointercancel', releasePtt);
  talkBtn.addEventListener('pointerleave', releasePtt);

  qrInviteBtn.addEventListener('click', () => {
    const inviteUrl = `${location.origin}/join?room=${encodeURIComponent(state.roomCode)}`;
    qrImage.src = `/qr.svg?data=${encodeURIComponent(inviteUrl)}`;
    qrRoomLabel.textContent = `ROOM: ${state.roomCode}`;
    qrModal.classList.remove('hidden');
  });

  qrCloseBtn.addEventListener('click', () => {
    qrModal.classList.add('hidden');
  });

  qrModal.addEventListener('click', (e) => {
    if (e.target === qrModal) qrModal.classList.add('hidden');
  });

  ttsBtn.addEventListener('click', () => {
    state.ttsEnabled = !state.ttsEnabled;
    renderControls();
  });

  leaveBtn.addEventListener('click', () => {
    if (!confirm('通話を終了しますか？')) return;
    qrModal.classList.add('hidden');
    state.active = false;
    state.connectEpoch += 1;
    state.isConnecting = false;
    clearTimeout(state.reconnectTimer);
    if (state.ws && state.ws.readyState === WebSocket.OPEN) {
      state.ws.send(JSON.stringify({ type: 'leave' }));
    }
    closeSignalingSocket();
    disposeAllPeers();
    if (state.localStream) {
      for (const t of state.localStream.getTracks()) t.stop();
      state.localStream = null;
    }
    try { state.wakeLock?.release(); } catch (_) {}
    state.wakeLock = null;
    callView.classList.add('hidden');
    setupView.classList.remove('hidden');
  });
})();
