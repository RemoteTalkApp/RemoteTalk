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
    if (/^[a-z0-9-]+\.local\.?$/i.test(host)) return true
    if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(host)) return false
    const ip = host.split(".").map(Number)
    return ip.every(n => n < 256) && (ip[0] === 10 || ip[0] === 192 && ip[1] === 168 ||
        ip[0] === 172 && ip[1] >= 16 && ip[1] <= 31)
  }

  function direct(sdp) {
    const lines = sdp.split(/\r?\n/).filter(l => !l.startsWith("a=candidate:") || local(l))
    if (!lines.some(local) || lines.filter(l => l.startsWith("m=")).length !== 1 ||
        !lines.some(l => l.startsWith("m=application "))) throw Error("no LAN candidate")
    return lines.join("\r\n")
  }

  async function connect(base, secret, mac, events) {
    const pair = await room(secret)
    const pc = new RTCPeerConnection({iceServers:[]})
    const socket = new WebSocket(base + "/pair/" + pair.id + (mac ? "/mac" : "/phone"))
    let channel, closed = false, exchanged = false, ping, last = Date.now()
    const deadline = setTimeout(close, 90000)
    function close() {
      if (closed) return
      closed = true
      clearTimeout(deadline)
      clearInterval(ping)
      socket.close()
      channel?.close()
      pc.close()
      events.close()
    }
    function wire(dc) {
      if (channel || dc.label !== "remote") return close()
      channel = dc
      dc.binaryType = "arraybuffer"
      dc.onopen = () => {
        clearTimeout(deadline)
        last = Date.now()
        ping = setInterval(() => {
          if (Date.now() - last > 12000 || dc.readyState !== "open") return close()
          dc.send("ping")
        }, 3000)
        events.open(dc)
      }
      dc.onmessage = e => {
        if (closed) return
        last = Date.now()
        if (e.data !== "ping") events.message(e.data)
      }
      dc.onerror = dc.onclose = close
    }
    if (mac) wire(pc.createDataChannel("remote"))
    else pc.ondatachannel = e => wire(e.channel)
    pc.onconnectionstatechange = () => {
      if (["failed", "closed", "disconnected"].includes(pc.connectionState)) close()
    }
    async function description(type) {
      const ready = new Promise(resolve => {
        pc.onicecandidate = e => { if (!e.candidate) resolve() }
        setTimeout(resolve, 3500)
      })
      await pc.setLocalDescription(type === "offer" ? await pc.createOffer() : await pc.createAnswer())
      await ready
      socket.send(await pair.seal(type, direct(pc.localDescription.sdp)))
    }
    socket.onopen = () => events.ready?.()
    socket.onmessage = async e => {
      try {
        if (mac && e.data === "joined") return await description("offer")
        const type = mac ? "answer" : "offer"
        const sdp = direct(await pair.open(type, e.data))
        await pc.setRemoteDescription({type, sdp})
        if (!mac) await description("answer")
        exchanged = true
      } catch { close() }
    }
    socket.onerror = close
    socket.onclose = e => { if (!exchanged && e.code !== 1000) close() }
    return {close}
  }
  return {local, room, connect}
})()
