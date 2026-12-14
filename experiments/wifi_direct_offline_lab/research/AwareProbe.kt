package lab.convoy.aware

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.net.*
import android.net.wifi.aware.*
import android.os.*
import android.view.WindowManager
import android.widget.*
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetSocketAddress
import java.net.SocketTimeoutException
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/** Source-only lab Activity. API 31+, compile/target 35. Never use app credentials. */
class AwareProbe : Activity() {
    private val ui = Handler(Looper.getMainLooper())
    private val cm by lazy { getSystemService(ConnectivityManager::class.java)!! }
    private lateinit var screen: TextView
    private var current: Trial? = null

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val secret = EditText(this).apply {
            hint = "32 cifre esadecimali casuali monouso"
            inputType = android.text.InputType.TYPE_CLASS_TEXT or android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD
            isSaveEnabled = false
            importantForAutofill = android.view.View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        }
        screen = TextView(this)
        val layout = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        layout.addView(secret)
        for (role in 0..2) layout.addView(Button(this).apply {
            text = "Avvia " + "ABC"[role]
            setOnClickListener {
                if (current != null) return@setOnClickListener
                val key = secret.text.toString()
                if (!Regex("[a-f0-9]{32}").matches(key)) {
                    screen.text = "Usare 32 caratteri 0-9 e a-f"
                    return@setOnClickListener
                }
                val needed = if (Build.VERSION.SDK_INT >= 33)
                    arrayOf(Manifest.permission.NEARBY_WIFI_DEVICES)
                else arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION)
                if (needed.any { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }) {
                    screen.text = "Dopo il permesso ripetere Avvia"
                    requestPermissions(needed, 1)
                    return@setOnClickListener
                }
                val manager = getSystemService(WifiAwareManager::class.java)
                if (manager == null || !manager.isAvailable) {
                    screen.text = "Aware assente o indisponibile"
                    return@setOnClickListener
                }
                secret.text.clear()
                val trial = Trial(manager, role)
                current = trial
                trial.safe { trial.start(key) }
            }
        })
        layout.addView(Button(this).apply {
            text = "Stop"
            setOnClickListener { current?.end("Stop") }
        })
        layout.addView(screen)
        setContentView(layout)
    }

    override fun onStop() {
        current?.end("Background")
        super.onStop()
    }

    private inner class Trial(val manager: WifiAwareManager, val role: Int) {
        private val start = SystemClock.elapsedRealtime()
        private val registrations = mutableListOf<ConnectivityManager.NetworkCallback>()
        private val sockets = mutableListOf<DatagramSocket>()
        private var session: WifiAwareSession? = null
        private val last = LongArray(2) { -10000 }
        private val ok = IntArray(2)
        private val first = LongArray(2) { -1 }
        private var overlap = 0
        private val phase = arrayOf("—", "—")
        private val tick = object : Runnable {
            override fun run() {
                if (current !== this@Trial) return
                val elapsed = SystemClock.elapsedRealtime() - start
                if (elapsed >= 120000) return end("Fine")
                if (last.all { elapsed - it < 2000 }) overlap++
                render("In corso")
                ui.postDelayed(this, 1000)
            }
        }
        private var resources = "?"
        private fun render(state: String) {
            screen.text = "$state · NDP iniziali $resources\n" +
                "AB ${phase[0]} · BC ${phase[1]}\n" +
                "Echo ${ok[0]} / ${ok[1]} · primo ms ${first[0]} / ${first[1]}\n" +
                "Campioni con entrambi attivi $overlap"
        }
        fun safe(block: () -> Unit) {
            if (current === this) try { block() } catch (_: Exception) { end("API rifiutata") }
        }
        fun end(reason: String) {
            if (current !== this) return
            current = null
            ui.removeCallbacks(tick)
            sockets.forEach { it.close() }
            registrations.forEach { runCatching { cm.unregisterNetworkCallback(it) } }
            session?.close()
            render(reason)
        }
        fun start(key: String) {
            resources = manager.availableAwareResources?.availableDataPathsCount?.toString() ?: "?"
            tick.run()
            manager.attach(object : AttachCallback() {
                override fun onAttachFailed() = end("Attach fallito")
                override fun onAttached(s: WifiAwareSession) {
                    if (current !== this@Trial) return s.close()
                    session = s
                    safe {
                        if (role < 2) discover(s, role, true, key)
                        if (role > 0) discover(s, role-1, false, key)
                    }
                }
            }, ui)
        }
        private fun discover(s: WifiAwareSession, edge: Int, publish: Boolean, key: String) {
            fun derive(label: String) = Mac.getInstance("HmacSHA256").apply {
                init(SecretKeySpec(key.toByteArray(), "HmacSHA256"))
            }.doFinal("$edge-$label".toByteArray()).joinToString("") { "%02x".format(it) }
            val name = "cm-" + derive("service").take(24)
            val pass = derive("psk").take(48)
            phase[edge] = "scoperta"
            val cb = object : DiscoverySessionCallback() {
                lateinit var discovery: DiscoverySession
                var requested = false
                var selected: PeerHandle? = null
                override fun onPublishStarted(p: PublishDiscoverySession) { discovery = p }
                override fun onSubscribeStarted(p: SubscribeDiscoverySession) { discovery = p }
                override fun onSessionConfigFailed() { phase[edge] = "configurazione fallita" }
                override fun onMessageSendFailed(id: Int) { phase[edge] = "messaggio perso" }
                override fun onServiceDiscovered(peer: PeerHandle, info: ByteArray?, filter: List<ByteArray>?) = safe {
                    if (!publish && selected == null) {
                        selected = peer
                        discovery.sendMessage(peer, 1, byteArrayOf(1))
                    }
                }
                override fun onMessageReceived(peer: PeerHandle, data: ByteArray) = safe {
                    if (requested || !data.contentEquals(byteArrayOf(if (publish) 1 else 2))) return@safe
                    if (!publish && peer != selected) return@safe
                    requested = true
                    val spec = WifiAwareNetworkSpecifier.Builder(discovery, peer).setPskPassphrase(pass).build()
                    val req = NetworkRequest.Builder().addTransportType(NetworkCapabilities.TRANSPORT_WIFI_AWARE)
                        .setNetworkSpecifier(spec).build()
                    val net = object : ConnectivityManager.NetworkCallback() {
                        var launched = false
                        var socket: DatagramSocket? = null
                        override fun onUnavailable() { phase[edge] = "NDP assente" }
                        override fun onLost(network: Network) {
                            phase[edge] = "perso"
                            socket?.close()
                        }
                        override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = safe capsBlock@{
                            val addr = (caps.transportInfo as? WifiAwareNetworkInfo)?.peerIpv6Addr ?: return@capsBlock
                            if (!launched) {
                                launched = true
                                phase[edge] = "NDP"
                                val udp = DatagramSocket(null)
                                socket = udp
                                sockets.add(udp)
                                network.bindSocket(udp)
                                val port = 41810 + edge
                                udp.bind(InetSocketAddress(port))
                                udp.connect(addr, port)
                                Thread { echo(udp, edge) }.start()
                            }
                        }
                    }
                    phase[edge] = "richiesta"
                    cm.requestNetwork(req, net, ui, 30000)
                    registrations.add(net)
                    if (publish) discovery.sendMessage(peer, 2, byteArrayOf(2))
                }
            }
            if (publish) s.publish(PublishConfig.Builder().setServiceName(name).build(), cb, ui)
            else s.subscribe(SubscribeConfig.Builder().setServiceName(name).build(), cb, ui)
        }
        // Connected UDP sockets on the requested Network only. A 128-bit
        // ephemeral challenge, no location, identifiers, logs or default route.
        private fun echo(sock: DatagramSocket, edge: Int) {
            val rng = SecureRandom()
            var next = 0L
            val nonce = ByteArray(17)
            var pending = false
            try {
                sock.soTimeout = 200
                while (!sock.isClosed) {
                    val now = SystemClock.elapsedRealtime()
                    if (now >= next) {
                        rng.nextBytes(nonce)
                        nonce[0] = 1
                        sock.send(DatagramPacket(nonce, nonce.size))
                        next = now + 1000
                        pending = true
                    }
                    val buf = ByteArray(18)
                    val packet = DatagramPacket(buf, buf.size)
                    try { sock.receive(packet) } catch (_: SocketTimeoutException) { continue }
                    catch (_: java.net.PortUnreachableException) { continue }
                    if (packet.length != 17) continue
                    if (buf[0].toInt() == 1) {
                        buf[0] = 2
                        sock.send(DatagramPacket(buf, 17))
                    } else if (pending && buf[0].toInt() == 2 && buf.copyOfRange(1,17).contentEquals(nonce.copyOfRange(1,17))) {
                        pending = false
                        val at = SystemClock.elapsedRealtime() - start
                        ui.post { safe {
                            if (!sock.isClosed) {
                                last[edge] = at
                                if (first[edge] < 0) first[edge] = at
                                ok[edge]++
                            }
                        } }
                    }
                }
            } catch (_: Exception) {
                if (!sock.isClosed) ui.post { safe { phase[edge] = "errore UDP" } }
            } finally { sock.close() }
        }
    }
}
