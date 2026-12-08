package tech.miyukivigil.seaphone

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.VpnService
import android.os.Build
import android.os.ParcelFileDescriptor
import androidx.core.app.NotificationCompat
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * Lightweight on-device loopback DNS filter.
 * Routes ONLY virtual DNS 10.219.0.1/32 through the TUN interface so regular app traffic
 * stays untouched, while blocked domains receive NXDOMAIN whenever Sea Guard is locked.
 */
class GuardVpnService : VpnService() {

    companion object {
        const val ACTION_START = "tech.miyukivigil.seaphone.GUARD_VPN_START"
        const val ACTION_STOP = "tech.miyukivigil.seaphone.GUARD_VPN_STOP"
        private const val VPN_ADDR = "10.219.0.2"
        private const val VPN_DNS = "10.219.0.1"
        private val UPSTREAM_DNS_SERVERS = listOf("1.1.1.1", "8.8.8.8")
        private const val CHANNEL_ID = "sea_guard_dns_vpn"
        private const val NOTIF_ID = 4109

        // System push & Sea Phone packages that must bypass the DNS filter so
        // notifications (FCM/GMS) and Sea Link never stall.
        private val BYPASS_PACKAGES = listOf(
            "com.google.android.gms",
            "com.google.android.gsf",
            "com.android.vending",
        )

        @Volatile
        var running: Boolean = false
            private set
    }

    private val active = AtomicBoolean(false)
    private val writeLock = Any()
    private var tunFd: ParcelFileDescriptor? = null
    private var worker: Thread? = null
    private var pool: ExecutorService? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            stopVpn()
            stopSelf()
            return START_NOT_STICKY
        }
        startForegroundCompat()
        startVpn()
        return START_STICKY
    }

    override fun onRevoke() {
        stopVpn()
        stopSelf()
        super.onRevoke()
    }

    override fun onDestroy() {
        stopVpn()
        super.onDestroy()
    }

    private fun startForegroundCompat() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val nm = getSystemService(NotificationManager::class.java)
                nm?.createNotificationChannel(
                    NotificationChannel(
                        CHANNEL_ID,
                        "Sea Guard DNS",
                        NotificationManager.IMPORTANCE_MIN,
                    ).apply {
                        setShowBadge(false)
                    }
                )
            }
            val notif: Notification = NotificationCompat.Builder(this, CHANNEL_ID)
                .setSmallIcon(android.R.drawable.ic_lock_lock)
                .setContentTitle("Sea Guard DNS active")
                .setContentText("Filtering blocked domains only")
                .setOngoing(true)
                .setSilent(true)
                .setPriority(NotificationCompat.PRIORITY_MIN)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(NOTIF_ID, notif, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(NOTIF_ID, notif)
            }
        } catch (_: Throwable) {
        }
    }

    private fun startVpn() {
        if (active.getAndSet(true)) return
        try {
            val builder = Builder()
                .setSession("Sea Guard DNS")
                .setBlocking(true)
                .addAddress(VPN_ADDR, 32)
                .addDnsServer(VPN_DNS)
                .addRoute(VPN_DNS, 32)
                .setMtu(1500)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                builder.setMetered(false)
            }
            // Never intercept Sea Link itself or Google Play Services / FCM push channels.
            try { builder.addDisallowedApplication(packageName) } catch (_: Throwable) {}
            for (pkg in BYPASS_PACKAGES) {
                try { builder.addDisallowedApplication(pkg) } catch (_: Throwable) {}
            }

            tunFd = builder.establish()
            if (tunFd == null) {
                active.set(false)
                running = false
                return
            }
            running = true
            PhoneLinkService.uiListener?.invoke()
            pool = Executors.newFixedThreadPool(8) { r ->
                Thread(r, "sea-guard-dns-fwd").apply { isDaemon = true }
            }
            worker = Thread({ runLoop() }, "sea-guard-dns-vpn").apply { start() }
        } catch (_: Throwable) {
            active.set(false)
            running = false
        }
    }

    private fun stopVpn() {
        active.set(false)
        running = false
        try {
            tunFd?.close()
        } catch (_: Throwable) {
        }
        tunFd = null
        worker?.interrupt()
        worker = null
        try {
            pool?.shutdownNow()
        } catch (_: Throwable) {
        }
        pool = null
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Throwable) {
        }
        PhoneLinkService.uiListener?.invoke()
    }

    private fun runLoop() {
        val fd = tunFd?.fileDescriptor ?: return
        val input = FileInputStream(fd)
        val output = FileOutputStream(fd)
        val buf = ByteArray(2048)
        val upstreams = UPSTREAM_DNS_SERVERS.mapNotNull {
            try { InetAddress.getByName(it) } catch (_: Throwable) { null }
        }

        while (active.get()) {
            val len = try {
                input.read(buf)
            } catch (_: Throwable) {
                break
            }
            if (len < 0) break
            if (len < 20) continue

            val version = (buf[0].toInt() ushr 4) and 0xF
            if (version != 4) continue
            val ihl = (buf[0].toInt() and 0xF) * 4
            if (ihl < 20 || len < ihl) continue
            val proto = buf[9].toInt() and 0xFF

            // Fail-fast TCP probes (e.g. Android Private DNS / DoT on port 853 or TCP DNS on 53)
            // with TCP RST so dnsresolver immediately falls back to UDP 53 instead of timing out.
            if (proto == 6) {
                val rst = buildIpv4TcpRst(buf, ihl, len)
                if (rst != null) {
                    writeTun(output, rst)
                }
                continue
            }

            // Only handle UDP (protocol 17) packets to port 53
            if (proto != 17 || len < ihl + 8) continue
            val dstPort = ((buf[ihl + 2].toInt() and 0xFF) shl 8) or (buf[ihl + 3].toInt() and 0xFF)
            if (dstPort != 53) continue

            val dnsOff = ihl + 8
            val dnsLen = len - dnsOff
            if (dnsLen < 12) continue

            val packetCopy = buf.copyOf(len)
            val exec = pool ?: break
            try {
                exec.execute {
                    handleDnsQuery(packetCopy, ihl, dnsOff, output, upstreams)
                }
            } catch (_: Throwable) {
                break
            }
        }
    }

    private fun handleDnsQuery(
        origPacket: ByteArray,
        ihl: Int,
        dnsOff: Int,
        output: FileOutputStream,
        upstreams: List<InetAddress>,
    ) {
        if (!active.get()) return
        val dnsQuery = origPacket.copyOfRange(dnsOff, origPacket.size)
        val qname = parseDnsQname(dnsQuery)

        val snap = GuardEngine.snapshot(this)
        val shouldBlock = snap.locked && qname != null && GuardEngine.isBlockedDomain(this, qname)

        val dnsResp = if (shouldBlock) {
            buildNxdomainResponse(dnsQuery)
        } else {
            forwardDns(dnsQuery, upstreams)
        } ?: return

        val ipPacket = buildIpv4UdpReply(
            orig = origPacket,
            ihl = ihl,
            payload = dnsResp,
        )
        writeTun(output, ipPacket)
    }

    private fun writeTun(output: FileOutputStream, packet: ByteArray) {
        synchronized(writeLock) {
            if (!active.get()) return
            try {
                output.write(packet)
            } catch (_: Throwable) {
            }
        }
    }

    private fun forwardDns(query: ByteArray, upstreams: List<InetAddress>): ByteArray? {
        for (upstream in upstreams) {
            if (!active.get()) return null
            try {
                DatagramSocket().use { sock ->
                    protect(sock)
                    sock.soTimeout = 1500
                    sock.send(DatagramPacket(query, query.size, upstream, 53))
                    val respBuf = ByteArray(1500)
                    val pkt = DatagramPacket(respBuf, respBuf.size)
                    sock.receive(pkt)
                    return respBuf.copyOf(pkt.length)
                }
            } catch (_: Throwable) {
                // Try next upstream DNS server
            }
        }
        return null
    }

    private fun parseDnsQname(dns: ByteArray): String? {
        if (dns.size < 13) return null
        val labels = mutableListOf<String>()
        var idx = 12
        while (idx < dns.size) {
            val labelLen = dns[idx].toInt() and 0xFF
            if (labelLen == 0) break
            if ((labelLen and 0xC0) != 0 || idx + 1 + labelLen > dns.size) return null
            labels.add(String(dns, idx + 1, labelLen, Charsets.US_ASCII))
            idx += 1 + labelLen
        }
        return if (labels.isEmpty()) null else labels.joinToString(".")
    }

    private fun buildNxdomainResponse(query: ByteArray): ByteArray {
        val resp = query.copyOf()
        // QR=1 (response), RD preserved, RA=1, RCODE=3 (NXDOMAIN)
        resp[2] = ((query[2].toInt() and 0x01) or 0x81).toByte()
        resp[3] = 0x83.toByte()
        // ANCOUNT=0, NSCOUNT=0, ARCOUNT=0
        resp[6] = 0; resp[7] = 0
        resp[8] = 0; resp[9] = 0
        resp[10] = 0; resp[11] = 0
        return resp
    }

    private fun buildIpv4TcpRst(orig: ByteArray, ihl: Int, origLen: Int): ByteArray? {
        if (origLen < ihl + 20) return null
        val origFlags = orig[ihl + 13].toInt() and 0xFF
        // Never send RST in response to an RST
        if ((origFlags and 0x04) != 0) return null

        val origTcpHdrLen = ((orig[ihl + 12].toInt() ushr 4) and 0xF) * 4
        if (origTcpHdrLen < 20 || origLen < ihl + origTcpHdrLen) return null
        val payloadLen = (origLen - ihl - origTcpHdrLen).coerceAtLeast(0)

        val origSeq = readU32(orig, ihl + 4)
        val origAck = readU32(orig, ihl + 8)
        val hasAck = (origFlags and 0x10) != 0
        val synOrFin = (if ((origFlags and 0x02) != 0) 1L else 0L) +
            (if ((origFlags and 0x01) != 0) 1L else 0L)

        val replyFlags: Int
        val replySeq: Long
        val replyAck: Long
        if (hasAck) {
            replyFlags = 0x04 // RST
            replySeq = origAck
            replyAck = 0L
        } else {
            replyFlags = 0x14 // RST | ACK
            replySeq = 0L
            replyAck = (origSeq + payloadLen + synOrFin) and 0xFFFFFFFFL
        }

        val totalLen = 40 // 20 IPv4 + 20 TCP
        val pkt = ByteArray(totalLen)
        // IPv4 header
        pkt[0] = 0x45
        pkt[1] = 0x00
        pkt[2] = 0x00
        pkt[3] = totalLen.toByte()
        pkt[4] = orig[4]; pkt[5] = orig[5]
        pkt[6] = 0x40; pkt[7] = 0x00 // DF
        pkt[8] = 64 // TTL
        pkt[9] = 6 // TCP
        System.arraycopy(orig, 16, pkt, 12, 4)
        System.arraycopy(orig, 12, pkt, 16, 4)
        val ipCsum = ipv4Checksum(pkt, 20)
        pkt[10] = ((ipCsum ushr 8) and 0xFF).toByte()
        pkt[11] = (ipCsum and 0xFF).toByte()

        // TCP header (offset 20)
        pkt[20] = orig[ihl + 2]; pkt[21] = orig[ihl + 3] // srcPort = orig dstPort
        pkt[22] = orig[ihl]; pkt[23] = orig[ihl + 1]     // dstPort = orig srcPort
        writeU32(pkt, 24, replySeq)
        writeU32(pkt, 28, replyAck)
        pkt[32] = 0x50 // data offset = 5 (20 bytes)
        pkt[33] = replyFlags.toByte()
        // window = 0, checksum = 0 (filled below), urgent = 0
        val tcpCsum = tcpChecksum(pkt, 20, 20)
        pkt[36] = ((tcpCsum ushr 8) and 0xFF).toByte()
        pkt[37] = (tcpCsum and 0xFF).toByte()
        return pkt
    }

    private fun readU32(buf: ByteArray, off: Int): Long {
        return (((buf[off].toLong() and 0xFF) shl 24) or
            ((buf[off + 1].toLong() and 0xFF) shl 16) or
            ((buf[off + 2].toLong() and 0xFF) shl 8) or
            (buf[off + 3].toLong() and 0xFF))
    }

    private fun writeU32(buf: ByteArray, off: Int, v: Long) {
        buf[off] = ((v ushr 24) and 0xFF).toByte()
        buf[off + 1] = ((v ushr 16) and 0xFF).toByte()
        buf[off + 2] = ((v ushr 8) and 0xFF).toByte()
        buf[off + 3] = (v and 0xFF).toByte()
    }

    private fun tcpChecksum(pkt: ByteArray, tcpOff: Int, tcpLen: Int): Int {
        var sum = 0L
        // IPv4 pseudo-header: srcIP (12..15), dstIP (16..19), proto (6), tcpLen
        for (i in 12 until 20 step 2) {
            sum += (((pkt[i].toInt() and 0xFF) shl 8) or (pkt[i + 1].toInt() and 0xFF)).toLong()
        }
        sum += 6L
        sum += tcpLen.toLong()
        var i = tcpOff
        val end = tcpOff + tcpLen
        while (i + 1 < end) {
            sum += (((pkt[i].toInt() and 0xFF) shl 8) or (pkt[i + 1].toInt() and 0xFF)).toLong()
            i += 2
        }
        if (i < end) {
            sum += ((pkt[i].toInt() and 0xFF) shl 8).toLong()
        }
        while ((sum ushr 16) != 0L) {
            sum = (sum and 0xFFFF) + (sum ushr 16)
        }
        return (sum.inv() and 0xFFFF).toInt()
    }

    private fun buildIpv4UdpReply(orig: ByteArray, ihl: Int, payload: ByteArray): ByteArray {
        val totalLen = 20 + 8 + payload.size
        val pkt = ByteArray(totalLen)
        // IPv4 header
        pkt[0] = 0x45
        pkt[1] = 0x00
        pkt[2] = ((totalLen ushr 8) and 0xFF).toByte()
        pkt[3] = (totalLen and 0xFF).toByte()
        pkt[4] = orig[4]; pkt[5] = orig[5]
        pkt[6] = 0x40; pkt[7] = 0x00 // DF
        pkt[8] = 64 // TTL
        pkt[9] = 17 // UDP
        // Swap src <-> dst IP
        System.arraycopy(orig, 16, pkt, 12, 4)
        System.arraycopy(orig, 12, pkt, 16, 4)
        val csum = ipv4Checksum(pkt, 20)
        pkt[10] = ((csum ushr 8) and 0xFF).toByte()
        pkt[11] = (csum and 0xFF).toByte()

        // UDP header (swap src <-> dst port)
        pkt[20] = orig[ihl + 2]; pkt[21] = orig[ihl + 3]
        pkt[22] = orig[ihl]; pkt[23] = orig[ihl + 1]
        val udpLen = 8 + payload.size
        pkt[24] = ((udpLen ushr 8) and 0xFF).toByte()
        pkt[25] = (udpLen and 0xFF).toByte()
        pkt[26] = 0; pkt[27] = 0 // UDP checksum optional in IPv4
        System.arraycopy(payload, 0, pkt, 28, payload.size)
        return pkt
    }

    private fun ipv4Checksum(buf: ByteArray, len: Int): Int {
        var sum = 0L
        var i = 0
        while (i < len) {
            if (i != 10) {
                sum += (((buf[i].toInt() and 0xFF) shl 8) or (buf[i + 1].toInt() and 0xFF)).toLong()
            }
            i += 2
        }
        while ((sum ushr 16) != 0L) {
            sum = (sum and 0xFFFF) + (sum ushr 16)
        }
        return (sum.inv() and 0xFFFF).toInt()
    }
}
