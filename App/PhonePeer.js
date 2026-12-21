// Shared by the bundled Mac peer and the mobile page. Only encrypted SDP enters signaling.
globalThis.PhonePeer = (() => {
  const encoder = new TextEncoder()
  const bytes = s => Uint8Array.from(atob(s), c => c.charCodeAt(0))
  const base64 = a => btoa(String.fromCharCode(...a))

  async function room(secret) {
    if (!/^[0-9a-f]{64}$/.test(secret)) throw Error("invalid pairing link")
    const keyBytes = Uint8Array.from(secret.match(/../g), v => parseInt(v, 16))
    const key = await crypto.subtle.importKey("raw", keyBytes, "AES-GCM", false, ["encrypt", "decrypt"])
    const hash = await crypto.subtle.digest("SHA-256", keyBytes)
    const id = Array.from(new Uint8Array(hash), b => b.toString(16).padStart(2, "0")).join("")
    return {
      id,
      async seal(role, sdp) {
        const iv = crypto.getRandomValues(new Uint8Array(12))
        const ciphertext = await crypto.subtle.encrypt(
          {name:"AES-GCM", iv, additionalData:encoder.encode(role)}, key, encoder.encode(sdp))
        return base64(iv) + base64(new Uint8Array(ciphertext))
      },
      async open(role, payload) {
        const data = bytes(payload)
        const plain = await crypto.subtle.decrypt(
          {name:"AES-GCM", iv:data.slice(0,12), additionalData:encoder.encode(role)}, key, data.slice(12))
        return new TextDecoder().decode(plain)
      }
    }
  }

  function local(line) {
    const fields = line.trim().split(/\s+/)
    const host = fields[4]
    if (!/^a=candidate:/.test(line) || fields[2]?.toLowerCase() !== "udp" ||
        fields[6] !== "typ" || fields[7] !== "host") return false
    return /^[a-z0-9-]+\.local\.?$/i.test(host) || privateIPv4(host)
  }

  function privateIPv4(host) {
    if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(host)) return false
    const ip = host.split(".").map(Number)
    return ip.every(n => n < 256) && (ip[0] === 10 || ip[0] === 192 && ip[1] === 168 ||
        ip[0] === 172 && ip[1] >= 16 && ip[1] <= 31)
  }

  function withLAN(sdp, addresses = []) {
    const lines = sdp.split("\r\n")
    const seen = new Set(lines)
    return lines.flatMap(line => {
      if (!local(line)) return [line]
      const fields = line.trim().split(/\s+/)
      if (privateIPv4(fields[4])) return [line]
      const result = [line]
      for (const address of addresses.filter(privateIPv4)) {
        fields[4] = address
        const alias = fields.join(" ")
        if (!seen.has(alias)) result.push(alias)
        seen.add(alias)
      }
      return result
    }).join("\r\n")
  }

  function direct(sdp, allowEmpty = false) {
    const lines = sdp.split(/\r?\n/).filter(l => !l.startsWith("a=candidate:") || local(l))
    if (lines.filter(l => l.startsWith("m=")).length !== 1 ||
        !lines.some(l => l.startsWith("m=application "))) throw Error("no LAN candidate")
    if (lines.some(local)) return lines.join("\r\n")
    if (!allowEmpty) throw Error("no LAN candidate")
    // A phone with hidden addresses can still initiate ICE checks to the Mac.
    // Leave discovery open and never forward the VPN's default address or port.
    return lines.filter(l => l !== "a=end-of-candidates")
      .map(l => l.startsWith("c=") ? "c=IN IP4 0.0.0.0" : l.replace(/^m=application \d+ /, "m=application 9 "))
      .join("\r\n")
  }

  // WebKit may publish mDNS candidates after the final ICE event, especially
  // while a local-network permission dialog is open. Re-read the live SDP.
  async function gather(pc, timeout = 15000, candidates = new Set()) {
    const start = performance.now()
    while (pc.signalingState !== "closed") {
      const elapsed = performance.now() - start
      let sdp = pc.localDescription?.sdp || ""
      // Some engines surface a host candidate in the event before reflecting
      // it in the SDP. This peer has a single data-channel media section.
      if (sdp && candidates.size && !sdp.split(/\r?\n/).some(local)) {
        const lines = sdp.trimEnd().split(/\r?\n/)
        const end = lines.indexOf("a=end-of-candidates")
        lines.splice(end < 0 ? lines.length : end, 0, ...candidates)
        sdp = lines.join("\r\n") + "\r\n"
      }
      const complete = pc.iceGatheringState === "complete"
      const answer = pc.localDescription?.type === "answer"
      if (elapsed >= timeout || (answer && elapsed >= 3500) ||
          ((complete || elapsed >= 3500) && sdp.split(/\r?\n/).some(local))) {
        return direct(sdp, answer)
      }
      await new Promise(resolve => setTimeout(resolve, Math.min(100, timeout - elapsed)))
    }
    throw Error("connection closed")
  }

  const failureStages = ["read", "remote", "description", "address", "send"]

  // Only a previously approved channel can convey a one-use key for this background trip.
  // The original QR secret never authorizes a replacement connection.
  async function connect(base, secret, mac, events) {
    let active, pending, closed = false
    function clearPending() {
      const old = pending
      pending = null
      if (!old) return
      old.key = null
      clearTimeout(old.expiry)
      clearTimeout(old.probe)
      if (old !== active) old.link?.close()
    }
    function close(stage) {
      if (closed) return
      closed = true
      clearPending()
      active?.link.close()
      events.close(stage)
    }
    function arm(key) {
      pending = {key, until:Date.now()+60000, expiry:setTimeout(() => close("connected"),60000)}
      if (mac) replace(pending)
    }
    function resumed() {
      if (!pending) return
      if (Date.now() >= pending.until) return close("connected")
      clearPending()
      events.resumed?.()
    }
    async function replace(attempt) {
      if (pending !== attempt || attempt.started) return
      attempt.started = true
      try {
        const next = await dial(base, attempt.key, mac, callbacks(attempt))
        if (attempt !== pending) return next.close()
        attempt.link = next
      } catch {
        if (pending === attempt && (!mac || !active)) close("connected")
      }
    }
    function callbacks(attempt) {
      return {
        ...events,
        ready() { if (attempt === active) events.ready?.() },
        ended() { if (attempt === active) close("connected") },
        paused(key) { if (mac && !pending && events.canResume?.()) arm(key) },
        resumed,
        open(dc) {
          if (attempt === active) return events.open(dc)
          if (attempt !== pending || Date.now() >= attempt.until) return dc.close()
          const previous = active
          active = attempt
          previous?.link.close()
          events.open(dc)
          resumed()
        },
        close(stage) {
          if (closed) return
          if (attempt === pending && (!mac || !active)) return close(stage)
          if (attempt !== active) return
          active = null
          if (!pending) return close(stage)
          if (!mac && pending.returning) replace(pending)
        }
      }
    }
    active = {}
    active.link = await dial(base, secret, mac, callbacks(active))
    return {
      close,
      background(hidden) {
        if (closed) return
        if (!events.canResume?.()) return active?.link.background(hidden)
        if (hidden) {
          if (pending) return
          arm(Array.from(crypto.getRandomValues(new Uint8Array(32)), b => b.toString(16).padStart(2,"0")).join(""))
          events.suspended?.({key:pending.key, until:pending.until})
          active.link.background(true, pending.key)
        } else if (pending && !pending.returning) {
          if (Date.now() >= pending.until) return close("connected")
          const attempt = pending
          attempt.returning = true
          if (!active) return replace(attempt)
          attempt.probe = setTimeout(() => replace(attempt), 1500)
          active.link.background(false)
        } else if (!pending) events.resumed?.()
      }
    }
  }

  async function dial(base, secret, mac, events) {
    const pair = await room(secret)
    const pc = new RTCPeerConnection({iceServers:[]})
    const socket = new WebSocket(base + "/pair/" + pair.id + (mac ? "/mac" : "/phone"))
    let channel, closed = false, received = false, ping, last = Date.now()
    let pausedUntil = 0, acknowledge = false
    function background(hidden, key) {
      if (mac || closed || channel?.readyState !== "open") return close()
      if (pausedUntil && Date.now() >= pausedUntil) return close()
      if (hidden === !!pausedUntil) return
      last = Date.now()
      pausedUntil = hidden ? last + 60000 : 0
      try { channel.send(hidden ? (key ? "pause:" + key : "pause") : "resume") }
      catch { close() }
    }
    let stage = "signal"
    const deadline = setTimeout(close, 90000)
    function close() {
      if (closed) return
      closed = true
      clearTimeout(deadline)
      clearInterval(ping)
      socket.close()
      channel?.close()
      pc.close()
      events.close(stage)
    }
    function wire(dc) {
      if (channel || dc.label !== "remote") return close()
      channel = dc
      dc.binaryType = "arraybuffer"
      dc.onopen = () => {
        if (closed) return dc.close()
        stage = "connected"
        clearTimeout(deadline)
        last = Date.now()
        ping = setInterval(() => {
          if (dc.readyState !== "open") return close()
          if (pausedUntil) {
            if (Date.now() >= pausedUntil) close()
            return
          }
          if (Date.now() - last > 12000) return close()
          dc.send("ping")
        }, 3000)
        events.open(dc)
      }
      dc.onmessage = e => {
        if (closed) return
        if (pausedUntil && Date.now() >= pausedUntil) return close()
        last = Date.now()
        if (mac && e.data === "bye") return events.ended()
        if (mac && (e.data === "pause" || (typeof e.data === "string" && /^pause:[a-f0-9]{64}$/.test(e.data)))) {
          if (!pausedUntil) {
            pausedUntil = last + 60000
            acknowledge = e.data !== "pause"
            if (acknowledge) events.paused(e.data.slice(6))
          }
          return
        }
        if (mac && e.data === "resume") {
          pausedUntil = 0
          events.resumed()
          dc.send(acknowledge ? "resumed" : "ping")
          return
        }
        if (!mac && e.data === "resumed") return events.resumed()
        if (mac && pausedUntil) return
        if (e.data !== "ping") events.message(e.data)
      }
      dc.onerror = dc.onclose = close
    }
    if (mac) wire(pc.createDataChannel("remote"))
    else pc.ondatachannel = e => wire(e.channel)
    pc.onconnectionstatechange = () => {
      // A suspended phone may briefly lose ICE connectivity. The watchdog still bounds it.
      if (pc.connectionState === "disconnected" && pausedUntil) return
      if (["failed", "closed", "disconnected"].includes(pc.connectionState)) close()
    }
    async function description(type) {
      stage = "description"
      const candidates = new Set()
      pc.onicecandidate = ({candidate}) => {
        const line = "a=" + candidate?.candidate
        if (!/[\r\n]/.test(line) && local(line)) candidates.add(line)
      }
      await pc.setLocalDescription(type === "offer" ? await pc.createOffer() : await pc.createAnswer())
      stage = "address"
      const sdp = await gather(pc, undefined, candidates)
      pc.onicecandidate = null
      events.gathered?.()
      stage = "send"
      socket.send(await pair.seal(type, mac ? withLAN(sdp, events.lanAddresses) : sdp))
      stage = mac ? "answer" : /^a=candidate:/m.test(sdp) ? "direct" : "lan"
    }
    socket.onopen = () => {
      stage = mac ? "join" : "offer"
      events.ready?.()
    }
    socket.onmessage = async e => {
      try {
        if (mac && e.data === "joined") return await description("offer")
        const type = mac ? "answer" : "offer"
        // A successful exchange closes the socket before decryption may finish.
        received = true
        stage = "read"
        const body = await pair.open(type, e.data)
        if (mac && failureStages.some(key => body === "pairing-failure:" + key)) {
          stage = "phone-" + body.split(":")[1]
          return close()
        }
        const hidden = mac && !/^a=candidate:/m.test(body)
        const sdp = direct(body, hidden)
        stage = "remote"
        await pc.setRemoteDescription({type, sdp})
        if (!mac) await description("answer")
        if (mac) stage = hidden ? "lan" : "direct"
      } catch {
        // Reuse the encrypted answer slot. Never send an exception, address or device ID.
        if (!mac && !closed && socket.readyState === 1 && failureStages.includes(stage)) {
          try {
            socket.send(await pair.seal("answer", "pairing-failure:" + stage))
          } finally { close() }
        } else close()
      }
    }
    socket.onerror = close
    socket.onclose = () => { if (!received) close() }
    return {close, background}
  }
  return {local, withLAN, room, gather, connect}
})()
