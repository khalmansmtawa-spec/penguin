package com.penguin.transfer

import android.annotation.SuppressLint
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.pm.ServiceInfo
import android.os.IBinder
import android.os.PowerManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.wifi.SupplicantState
import android.net.wifi.WifiConfiguration
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Environment
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream

class MainActivity : FlutterActivity() {
    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var p2pManager: WifiP2pManager? = null
    private var p2pChannel: WifiP2pManager.Channel? = null
    private var joinCallback: ConnectivityManager.NetworkCallback? = null
    private var legacyNetId: Int = -1
    private var legacyApActive = false
    private var askedWriteSettings = false

    @SuppressLint("WifiManagerLeak")
    private fun acquireMulticastLock() {
        try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            multicastLock = wm.createMulticastLock("penguin-discovery").apply {
                setReferenceCounted(false)
                acquire()
            }
        } catch (ignored: Exception) {
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
    }

    /// Maandishi ya ACTION_SEND, yanasomwa mara moja tu.
    private fun takeSharedText(): String? {
        val i = intent ?: return null
        if (i.action != Intent.ACTION_SEND || i.type != "text/plain") return null
        val text = i.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        i.removeExtra(Intent.EXTRA_TEXT)
        return text
    }

    override fun onDestroy() {
        stopService(Intent(this, PenguinConnectionService::class.java))
        stopLegacyHotspot()
        leaveOtpNetwork()
        stopOtpGroup()
        try {
            multicastLock?.release()
        } catch (ignored: Exception) {
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        acquireMulticastLock()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "penguin/connection")
            .setMethodCallHandler { call, result ->
                val service = Intent(this, PenguinConnectionService::class.java)
                try {
                    when (call.method) {
                        "start" -> {
                            service.putExtra("text", call.argument<String>("text") ?: "PENGUIN")
                            ContextCompat.startForegroundService(this, service)
                            result.success(null)
                        }
                        "stop" -> {
                            stopService(service)
                            result.success(null)
                        }
                        "moveToBack" -> {
                            moveTaskToBack(true)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("service_failed", e.message, null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "penguin/hotspot")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startHotspot(result)
                    "sdkInt" -> result.success(Build.VERSION.SDK_INT)
                    "legacyActive" -> {
                        // Hotspot yetu inaweza kuzimwa na mtumiaji: thibitisha hali halisi.
                        if (legacyApActive && apState() != 13 && apState() != 12) legacyApActive = false
                        result.success(legacyApActive)
                    }
                    "apActive" -> result.success(apEnabled())
                    "currentAp" -> result.success(currentApInfo())
                    "openTetherSettings" -> result.success(openTetherSettings())
                    "scanSsids" -> result.success(scanSsids())
                    "wifiEnabled" -> {
                        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                        result.success(wm.isWifiEnabled)
                    }
                    "enableWifi" -> result.success(enableWifi())
                    "locationEnabled" -> result.success(isLocationOn())
                    "openLocationSettings" -> {
                        try {
                            startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "startOtp" -> startOtpGroup(
                        call.argument<String>("ssid"), call.argument<String>("pass"), result
                    )
                    "stopOtp" -> {
                        stopOtpGroup()
                        result.success(null)
                    }
                    "joinOtp" -> joinOtpNetwork(
                        call.argument<String>("ssid"), call.argument<String>("pass"), result
                    )
                    "bindWifi" -> {
                        bindToWifi()
                        result.success(null)
                    }
                    "leaveOtp" -> {
                        leaveOtpNetwork()
                        result.success(null)
                    }
                    "stop" -> {
                        stopLegacyHotspot()
                        try {
                            hotspotReservation?.close()
                        } catch (ignored: Exception) {
                        }
                        hotspotReservation = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "penguin/update")
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    val path = call.argument<String>("path")
                    if (path == null) {
                        result.error("bad_args", "missing path", null)
                        return@setMethodCallHandler
                    }
                    try {
                        result.success(installApk(File(path)))
                    } catch (e: Exception) {
                        result.error("install_failed", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "penguin/files")
            .setMethodCallHandler { call, result ->
                if (call.method == "canPickFiles") {
                    // Android 11+ inaficha apps nyingine kwenye ukaguzi huu, na kichagua faili
                    // cha mfumo huwa kipo; kwa hiyo tunakagua matoleo ya zamani tu.
                    val can = Build.VERSION.SDK_INT >= 30 ||
                        Intent(Intent.ACTION_GET_CONTENT)
                            .setType("*/*")
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .resolveActivity(packageManager) != null
                    result.success(can)
                } else if (call.method == "saveToDownloads") {
                    val path = call.argument<String>("path")
                    val name = call.argument<String>("name")
                    val subdir = call.argument<String>("subdir") ?: ""
                    if (path == null || name == null) {
                        result.error("bad_args", "missing arguments", null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        try {
                            val saved = saveToDownloads(File(path), name, subdir)
                            runOnUiThread { result.success(saved) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("save_failed", e.message, null) }
                        }
                    }.start()
                } else if (call.method == "videoThumb") {
                    val path = call.argument<String>("path")
                    val px = call.argument<Int>("size") ?: 192
                    if (path == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    Thread {
                        val bytes = videoThumb(path, px)
                        runOnUiThread { result.success(bytes) }
                    }.start()
                } else if (call.method == "takeSharedText") {
                    result.success(takeSharedText())
                } else if (call.method == "readContacts") {
                    Thread {
                        try {
                            val contacts = readContacts()
                            runOnUiThread { result.success(contacts) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("contacts_failed", e.message, null) }
                        }
                    }.start()
                } else if (call.method == "videoDuration") {
                    val path = call.argument<String>("path")
                    Thread {
                        val ms = videoDuration(path)
                        runOnUiThread { result.success(ms) }
                    }.start()
                } else {
                    result.notImplemented()
                }
            }
    }

    /// Majina na namba zote; namba za mtu mmoja zinakaa pamoja.
    private fun readContacts(): List<Map<String, Any>> {
        val names = LinkedHashMap<Long, String>()
        val phones = HashMap<Long, LinkedHashSet<String>>()
        val p = android.provider.ContactsContract.CommonDataKinds.Phone.CONTENT_URI
        val cols = arrayOf("contact_id", "display_name", "data1")
        contentResolver.query(p, cols, null, null, "display_name COLLATE NOCASE ASC")?.use { c ->
            while (c.moveToNext()) {
                val id = c.getLong(0)
                val number = c.getString(2)?.trim() ?: continue
                if (number.isEmpty()) continue
                names[id] = c.getString(1) ?: number
                phones.getOrPut(id) { LinkedHashSet() }.add(number)
            }
        }
        return names.map { mapOf<String, Any>("name" to it.value, "phones" to phones[it.key]!!.toList()) }
    }

    /// Muda wa video kwa milisekunde (0 ikishindikana).
    private fun videoDuration(path: String?): Int {
        val r = android.media.MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toIntOrNull() ?: 0
        } catch (e: Exception) {
            0
        } finally {
            try {
                r.release()
            } catch (ignored: Exception) {
            }
        }
    }

    /// Picha ndogo (JPEG) ya video: frame ya sekunde ya 1 (au ya kwanza kwa video fupi).
    private fun videoThumb(path: String, px: Int): ByteArray? {
        val r = android.media.MediaMetadataRetriever()
        return try {
            r.setDataSource(path)
            val durMs = r.extractMetadata(android.media.MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            val atUs = if (durMs > 3000) 1000000L else 0L
            val frame = r.getFrameAtTime(atUs, android.media.MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            if (frame == null) {
                null
            } else {
                val w = frame.width
                val h = frame.height
                val scale = px.toFloat() / maxOf(w, h).toFloat()
                val bmp = if (scale < 1f) {
                    android.graphics.Bitmap.createScaledBitmap(
                        frame, maxOf(1, (w * scale).toInt()), maxOf(1, (h * scale).toInt()), true
                    )
                } else {
                    frame
                }
                val out = java.io.ByteArrayOutputStream()
                bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, out)
                out.toByteArray()
            }
        } catch (e: Exception) {
            null
        } finally {
            try {
                r.release()
            } catch (ignored: Exception) {
            }
        }
    }



    // ---------------------------------------------------------------
    // Kuwasha Wi-Fi / Location kwa lazima (kadri Android inavyoruhusu)
    // ---------------------------------------------------------------

    /// Inajaribu kuwasha Wi-Fi moja kwa moja. Android 10+ hairuhusu app kuiwasha kimya kimya,
    /// kwa hiyo inafungua kisanduku cha mfumo cha Wi-Fi (mtumiaji anagusa swichi mara moja).
    /// Inarudisha: "on" (ilikuwa imewashwa), "enabled" (imewashwa na app), "panel" au "settings".
    @SuppressLint("NewApi", "MissingPermission")
    @Suppress("DEPRECATION")
    private fun enableWifi(): String {
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (wm.isWifiEnabled) return "on"
        try {
            if (wm.setWifiEnabled(true)) return "enabled"
        } catch (ignored: Exception) {
        }
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startActivity(Intent(Settings.Panel.ACTION_WIFI))
                "panel"
            } else {
                startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
                "settings"
            }
        } catch (e: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_WIFI_SETTINGS))
            } catch (ignored: Exception) {
            }
            "settings"
        }
    }

    /// Location (GPS) ya mfumo inahitajika kwenye Android 12 na chini tu.
    @Suppress("DEPRECATION")
    @SuppressLint("MissingPermission")
    private fun scanSsids(): List<String> {
        return try {
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
            try {
                wm.startScan()
            } catch (ignored: Exception) {
            }
            (wm.scanResults ?: emptyList())
                .mapNotNull { it.SSID }
                .filter { it.isNotEmpty() }
                .distinct()
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun isLocationOn(): Boolean {
        // Android 13+: Wi-Fi inatumia ruhusa ya "Nearby devices" (neverForLocation), Location haihitajiki.
        if (Build.VERSION.SDK_INT >= 33) return true
        val lm = applicationContext.getSystemService(Context.LOCATION_SERVICE) as LocationManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            lm.isLocationEnabled
        } else {
            try {
                lm.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                    lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
            } catch (e: Exception) {
                false
            }
        }
    }

    // ---------------------------------------------------------------
    // Hotspot ya OTP (Wi-Fi Direct yenye jina na password zinazojulikana)
    // ---------------------------------------------------------------

    private fun p2p(): Pair<WifiP2pManager, WifiP2pManager.Channel>? {
        val mgr = p2pManager ?: (applicationContext.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager)
            ?: return null
        p2pManager = mgr
        val ch = p2pChannel ?: mgr.initialize(this, Looper.getMainLooper(), null) ?: return null
        p2pChannel = ch
        return Pair(mgr, ch)
    }

    /// POKEA: washa kikundi cha Wi-Fi Direct chenye SSID na password tulizopewa.
    /// Kifaa cha TUMA kinaiona kama Wi-Fi ya kawaida (hata Windows).
    @SuppressLint("NewApi", "MissingPermission")
    private fun startOtpGroup(ssid: String?, pass: String?, result: MethodChannel.Result) {
        if (ssid == null || pass == null) {
            result.error("bad_args", "missing ssid/pass", null)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            // Android 5-7: hotspot ya kawaida lakini yenye jina na password za OTP,
            // ili kifaa cha TUMA kijiunganishe chenyewe.
            startLegacyHotspot(result, ssid, pass)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.error("unsupported", "Android 10+ required", null)
            return
        }
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (!wm.isWifiEnabled) {
            result.error("wifi_off", "Wi-Fi is off", null)
            return
        }
        val (mgr, ch) = p2p() ?: run {
            result.error("unsupported", "Wi-Fi Direct not available", null)
            return
        }
        try {
            val config = WifiP2pConfig.Builder()
                .setNetworkName(ssid)
                .setPassphrase(pass)
                .enablePersistentMode(false)
                .setGroupOperatingBand(WifiP2pConfig.GROUP_OWNER_BAND_2GHZ)
                .build()
            // Futa kikundi cha zamani (kama kipo) kisha tengeneza kipya chenye password mpya.
            val create = {
                try {
                    mgr.createGroup(ch, config, object : WifiP2pManager.ActionListener {
                        override fun onSuccess() {
                            result.success(null)
                        }

                        override fun onFailure(reason: Int) {
                            result.error("hotspot_failed", "p2p_reason=$reason", null)
                        }
                    })
                } catch (e: SecurityException) {
                    result.error("permission", e.message, null)
                } catch (e: Exception) {
                    result.error("hotspot_failed", e.message, null)
                }
            }
            mgr.removeGroup(ch, object : WifiP2pManager.ActionListener {
                override fun onSuccess() {
                    Handler(Looper.getMainLooper()).postDelayed({ create() }, 700)
                }

                override fun onFailure(reason: Int) {
                    create()
                }
            })
        } catch (e: SecurityException) {
            result.error("permission", e.message, null)
        } catch (e: Exception) {
            result.error("hotspot_failed", e.message, null)
        }
    }

    @SuppressLint("MissingPermission")
    private fun stopOtpGroup() {
        stopLegacyHotspot()
        try {
            val (mgr, ch) = p2p() ?: return
            mgr.removeGroup(ch, null)
        } catch (ignored: Exception) {
        }
    }

    /// TUMA: unganisha Wi-Fi ya kifaa cha POKEA kwa SSID na password zinazotokana na OTP.
    /// Android inaonyesha kisanduku kimoja cha kuruhusu; hilo haliepukiki kwa app ya kawaida.
    @SuppressLint("NewApi")
    private fun joinOtpNetwork(ssid: String?, pass: String?, result: MethodChannel.Result) {
        if (ssid == null || pass == null) {
            result.error("bad_args", "missing ssid/pass", null)
            return
        }
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (!wm.isWifiEnabled) {
            result.error("wifi_off", "Wi-Fi is off", null)
            return
        }
        leaveOtpNetwork()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            // Android 5 hadi 9: app inaruhusiwa kuongeza na kuunganisha Wi-Fi moja kwa moja,
            // bila kisanduku chochote. Hii inasaidia simu za zamani zenye kamera mbovu.
            joinLegacy(ssid, pass, result)
            return
        }
        val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        val spec = WifiNetworkSpecifier.Builder()
            .setSsid(ssid)
            .setWpa2Passphrase(pass)
            .build()
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .setNetworkSpecifier(spec)
            .build()
        var replied = false
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                // Sockets zote za app (Dart) zipitie mtandao huu.
                cm.bindProcessToNetwork(network)
                if (!replied) {
                    replied = true
                    result.success(null)
                }
            }

            override fun onUnavailable() {
                if (!replied) {
                    replied = true
                    result.error("join_failed", "unavailable", null)
                }
            }

            override fun onLost(network: Network) {
                try {
                    cm.bindProcessToNetwork(null)
                } catch (ignored: Exception) {
                }
            }
        }
        joinCallback = cb
        try {
            cm.requestNetwork(request, cb, Handler(Looper.getMainLooper()), 25000)
        } catch (e: SecurityException) {
            joinCallback = null
            result.error("permission", e.message, null)
        } catch (e: Exception) {
            joinCallback = null
            result.error("join_failed", e.message, null)
        }
    }


    /// Android 5-9: unganisha Wi-Fi kwa WifiConfiguration (njia ya zamani, bado inafanya kazi).
    @Suppress("DEPRECATION")
    @SuppressLint("MissingPermission")
    private fun joinLegacy(ssid: String, pass: String, result: MethodChannel.Result) {
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        Thread {
            var error: String? = null
            try {
                val quoted = "\"" + ssid + "\""
                try {
                    wm.configuredNetworks?.filter { it.SSID == quoted }?.forEach { wm.removeNetwork(it.networkId) }
                } catch (ignored: Exception) {
                }
                val cfg = WifiConfiguration().apply {
                    SSID = quoted
                    preSharedKey = "\"" + pass + "\""
                    allowedKeyManagement.set(WifiConfiguration.KeyMgmt.WPA_PSK)
                    status = WifiConfiguration.Status.ENABLED
                }
                val id = wm.addNetwork(cfg)
                if (id < 0) {
                    error = "add_failed"
                } else {
                    legacyNetId = id
                    wm.disconnect()
                    wm.enableNetwork(id, true)
                    wm.reconnect()
                    try {
                        wm.startScan()
                    } catch (ignored: Exception) {
                    }
                    val end = System.currentTimeMillis() + 30000
                    var connected = false
                    while (System.currentTimeMillis() < end) {
                        val info = wm.connectionInfo
                        if (info != null && info.networkId == id &&
                            info.supplicantState == SupplicantState.COMPLETED && info.ipAddress != 0
                        ) {
                            connected = true
                            break
                        }
                        Thread.sleep(500)
                    }
                    if (!connected) {
                        error = "timeout"
                    } else {
                        // Wi-Fi hii haina internet: lazimisha trafiki ya app ipitie Wi-Fi, si data ya simu.
                        val wifi = cm.allNetworks.firstOrNull {
                            cm.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                        }
                        if (wifi != null) {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                                cm.bindProcessToNetwork(wifi)
                            } else {
                                ConnectivityManager.setProcessDefaultNetwork(wifi)
                            }
                        }
                    }
                }
            } catch (e: Exception) {
                error = e.message ?: "exception"
            }
            runOnUiThread {
                if (error == null) result.success(null) else result.error("join_failed", error, null)
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    /// Wi-Fi isiyo na internet: bila hii Android hupeleka data kwenye data ya simu.
    private fun bindToWifi() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val wifi = cm.allNetworks.firstOrNull {
                cm.getNetworkCapabilities(it)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            }
            if (wifi != null) cm.bindProcessToNetwork(wifi)
        } catch (ignored: Exception) {
        }
    }

    private fun leaveOtpNetwork() {
        try {
            val cm = applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            cm.bindProcessToNetwork(null)
            joinCallback?.let { cm.unregisterNetworkCallback(it) }
        } catch (ignored: Exception) {
        }
        joinCallback = null
        if (legacyNetId >= 0) {
            try {
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                wm.removeNetwork(legacyNetId)
                wm.reconnect()
            } catch (ignored: Exception) {
            }
            legacyNetId = -1
        }
    }

    /// Fungua kisakinishi cha Android kwa APK iliyopakuliwa.
    /// Inarudisha "need_permission" kama mtumiaji hajaruhusu PENGUIN kusakinisha programu.
    private fun installApk(file: File): String {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !packageManager.canRequestPackageInstalls()
        ) {
            val settings = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:$packageName")
            )
            startActivity(settings)
            return "need_permission"
        }
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
        return "started"
    }

    @SuppressLint("NewApi")
    private fun saveToDownloads(src: File, name: String, subdir: String): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            throw Exception("android_too_old")
        }
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/NEW RECEIVED" + (if (subdir.isEmpty()) "" else "/$subdir"))
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val resolver = contentResolver
        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: throw Exception("insert_failed")
        try {
            resolver.openOutputStream(uri)!!.use { out ->
                FileInputStream(src).use { input -> input.copyTo(out) }
            }
            val done = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
            resolver.update(uri, done, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        var finalName = name
        resolver.query(uri, arrayOf(MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) finalName = c.getString(0)
        }
        return finalName
    }

    @SuppressLint("NewApi", "MissingPermission")
    private fun startHotspot(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            // Android 5, 6, 7: LocalOnlyHotspot haipo, tumia hotspot ya kawaida (reflection).
            startLegacyHotspot(result, null, null)
            return
        }
        try {
            hotspotReservation?.close()
        } catch (ignored: Exception) {
        }
        hotspotReservation = null
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        try {
            wm.startLocalOnlyHotspot(object : WifiManager.LocalOnlyHotspotCallback() {
                override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                    hotspotReservation = reservation
                    var ssid: String? = null
                    var pass: String? = null
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                        val cfg = reservation.softApConfiguration
                        ssid = cfg.ssid
                        pass = cfg.passphrase
                    } else {
                        val cfg = reservation.wifiConfiguration
                        ssid = cfg?.SSID?.removeSurrounding("\"")
                        pass = cfg?.preSharedKey?.removeSurrounding("\"")
                    }
                    result.success(mapOf("ssid" to ssid, "password" to pass))
                }

                override fun onStopped() {
                    hotspotReservation = null
                }

                override fun onFailed(reason: Int) {
                    result.error("hotspot_failed", "reason=$reason", null)
                }
            }, Handler(Looper.getMainLooper()))
        } catch (e: SecurityException) {
            result.error("permission", e.message, null)
        } catch (e: Exception) {
            result.error("hotspot_failed", e.message, null)
        }
    }

    // ---------------------------------------------------------------
    // Hotspot ya kawaida (reflection) - Android 5 hadi 7, na msaada kwa zote
    // ---------------------------------------------------------------

    private var savedApConfig: WifiConfiguration? = null

    private fun randomText(len: Int, chars: String): String {
        val r = java.security.SecureRandom()
        return (1..len).map { chars[r.nextInt(chars.length)] }.joinToString("")
    }

    private fun wifiMgr(): WifiManager =
        applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager

    /// 11 = imezimwa, 12 = inawaka, 13 = imewaka, 14 = imeshindwa, -1 = haijulikani.
    private fun apState(): Int {
        return try {
            val wm = wifiMgr()
            val st = wm.javaClass.getMethod("getWifiApState").invoke(wm) as Int
            if (st >= 10) st % 10 + 10 else st // baadhi ya simu zinarudisha 10-14 / 20-24
        } catch (e: Exception) {
            -1
        }
    }

    private fun apEnabled(): Boolean = apState() == 13

    @Suppress("DEPRECATION")
    private fun apConfig(): WifiConfiguration? {
        return try {
            val wm = wifiMgr()
            wm.javaClass.getMethod("getWifiApConfiguration").invoke(wm) as? WifiConfiguration
        } catch (e: Exception) {
            null
        }
    }

    @Suppress("DEPRECATION")
    private fun setApEnabled(cfg: WifiConfiguration?, on: Boolean): Boolean {
        val wm = wifiMgr()
        val m = wm.javaClass.getMethod(
            "setWifiApEnabled", WifiConfiguration::class.java, java.lang.Boolean.TYPE
        )
        return (m.invoke(wm, cfg, on) as? Boolean) ?: false
    }

    @Suppress("DEPRECATION")
    private fun setApConfig(cfg: WifiConfiguration): Boolean {
        return try {
            val wm = wifiMgr()
            val m = wm.javaClass.getMethod("setWifiApConfiguration", WifiConfiguration::class.java)
            (m.invoke(wm, cfg) as? Boolean) ?: false
        } catch (e: Exception) {
            false
        }
    }

    private fun waitApUp(ms: Long): Boolean {
        val end = System.currentTimeMillis() + ms
        while (System.currentTimeMillis() < end) {
            if (apState() == 13) return true
            Thread.sleep(400)
        }
        return false
    }

    private fun apPass(cfg: WifiConfiguration?): String? =
        cfg?.preSharedKey?.removeSurrounding("\"")?.takeIf { it.isNotEmpty() }

    /// Hotspot ya sasa ya simu (ikiwa imewashwa), kwa ajili ya QR / kuonyesha jina na password.
    @Suppress("DEPRECATION")
    private fun currentApInfo(): Map<String, String?>? {
        if (!apEnabled()) return null
        val cfg = apConfig() ?: return null
        val ssid = cfg.SSID?.removeSurrounding("\"") ?: return null
        return mapOf("ssid" to ssid, "password" to apPass(cfg))
    }

    /// Fungua ukurasa wa hotspot/tethering wa simu (jaribu njia kadhaa kulingana na mtengenezaji).
    private fun openTetherSettings(): Boolean {
        val intents = listOf(
            Intent().setClassName("com.android.settings", "com.android.settings.TetherSettings"),
            Intent().setClassName("com.android.settings", "com.android.settings.wifi.tether.WifiTetherSettings"),
            Intent().setClassName("com.android.settings", "com.android.settings.Settings\$TetherSettingsActivity"),
            Intent(Settings.ACTION_WIRELESS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS)
        )
        for (i in intents) {
            try {
                i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(i)
                return true
            } catch (ignored: Exception) {
            }
        }
        return false
    }

    /// Android 6-7: subiri mtumiaji aruhusu "Modify system settings" (hadi sekunde 60).
    private fun ensureWriteSettings(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (Settings.System.canWrite(this)) return true
        if (!askedWriteSettings) {
            askedWriteSettings = true
            try {
                startActivity(
                    Intent(Settings.ACTION_MANAGE_WRITE_SETTINGS, Uri.parse("package:$packageName"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } catch (ignored: Exception) {
            }
        }
        val end = System.currentTimeMillis() + 60000
        while (System.currentTimeMillis() < end) {
            if (Settings.System.canWrite(this)) {
                Thread.sleep(800)
                return true
            }
            Thread.sleep(500)
        }
        return false
    }

    /// Mikakati kadhaa mfululizo; ukishindwa mmoja unajaribu unaofuata.
    @Suppress("DEPRECATION")
    private fun startLegacyHotspot(result: MethodChannel.Result, fixedSsid: String?, fixedPass: String?) {
        Thread {
            var ssid: String? = null
            var pass: String? = null
            var error: String? = null
            var how = ""
            try {
                if (!ensureWriteSettings()) {
                    error = "write_settings"
                } else {
                    if (savedApConfig == null) savedApConfig = apConfig()
                    val newSsid = fixedSsid ?: ("PENGUIN-" + randomText(4, "0123456789"))
                    val newPass = fixedPass ?: randomText(10, "abcdefghjkmnpqrstuvwxyz23456789")

                    fun build(keyMgmt: Int): WifiConfiguration = WifiConfiguration().apply {
                        SSID = newSsid
                        preSharedKey = newPass
                        allowedKeyManagement.set(keyMgmt)
                        allowedAuthAlgorithms.set(WifiConfiguration.AuthAlgorithm.OPEN)
                    }

                    fun off() {
                        try {
                            if (apState() != 11) {
                                setApEnabled(null, false)
                                Thread.sleep(900)
                            }
                        } catch (ignored: Exception) {
                        }
                    }

                    // Kila mkakati: unarudisha (ssid, pass) ukifanikiwa, au null.
                    val strategies = listOf<Pair<String, () -> Pair<String?, String?>?>>(
                        "wpa_psk" to {
                            if (setApEnabled(build(WifiConfiguration.KeyMgmt.WPA_PSK), true) && waitApUp(12000))
                                Pair(newSsid, newPass) else null
                        },
                        "wpa2_psk" to {
                            if (setApEnabled(build(4), true) && waitApUp(12000))
                                Pair(newSsid, newPass) else null
                        },
                        "stored_config" to {
                            // Hifadhi config yetu, kisha washa hotspot kwa kutumia config iliyohifadhiwa.
                            if (setApConfig(build(WifiConfiguration.KeyMgmt.WPA_PSK)) &&
                                setApEnabled(null, true) && waitApUp(12000)
                            ) Pair(newSsid, newPass) else null
                        },
                        "existing_config" to {
                            // Mwisho: washa hotspot ya mtumiaji mwenyewe (kama ameshaiweka) na tumia password yake.
                            val old = savedApConfig
                            // Kwa hali ya OTP (jina/password vimepangwa) mkakati huu haufai.
                            if (fixedSsid == null && old != null && setApEnabled(old, true) && waitApUp(12000)) {
                                Pair(old.SSID?.removeSurrounding("\""), apPass(old))
                            } else null
                        }
                    )
                    for ((name, run) in strategies) {
                        off()
                        val r = try {
                            run()
                        } catch (e: Exception) {
                            null
                        }
                        if (r != null) {
                            ssid = r.first
                            pass = r.second
                            how = name
                            break
                        }
                    }
                    if (ssid == null) error = "all_strategies_failed"
                    else Thread.sleep(1000)
                }
            } catch (e: Exception) {
                error = e.cause?.message ?: e.message ?: "exception"
            }
            runOnUiThread {
                if (error == null) {
                    legacyApActive = true
                    result.success(mapOf("ssid" to ssid, "password" to pass, "strategy" to how))
                } else if (error == "write_settings") {
                    result.error("write_settings", "WRITE_SETTINGS not granted", null)
                } else {
                    result.error("hotspot_failed", error, null)
                }
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun stopLegacyHotspot() {
        if (!legacyApActive) return
        legacyApActive = false
        try {
            setApEnabled(null, false)
            // Rudisha mipangilio ya hotspot ya mtumiaji kama ilivyokuwa.
            savedApConfig?.let { setApConfig(it) }
            savedApConfig = null
            wifiMgr().isWifiEnabled = true
        } catch (ignored: Exception) {
        }
    }
}

/// Inaiweka PENGUIN hai ikiwa imeunganishwa na app iko nyuma.
class PenguinConnectionService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = "penguin_connection"
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(
                NotificationChannel(id, "PENGUIN", NotificationManager.IMPORTANCE_LOW)
            )
            Notification.Builder(this, id)
        } else {
            Notification.Builder(this)
        }
        val open = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val immutable = if (Build.VERSION.SDK_INT >= 23) PendingIntent.FLAG_IMMUTABLE else 0
        val note = builder
            .setContentTitle("PENGUIN")
            .setContentText(intent?.getStringExtra("text") ?: "PENGUIN")
            .setSmallIcon(applicationInfo.icon)
            .setContentIntent(PendingIntent.getActivity(this, 0, open, immutable))
            .setOngoing(true)
            .build()
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(48750, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(48750, note)
            }
            if (wakeLock == null) {
                val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "penguin:link")
                    .apply { setReferenceCounted(false); acquire() }
                val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
                wifiLock = wm.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "penguin:link")
                    .apply { setReferenceCounted(false); acquire() }
            }
        } catch (e: Exception) {
            stopSelf()
        }
        return START_NOT_STICKY
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        stopSelf()
    }

    override fun onDestroy() {
        try {
            wakeLock?.release()
            wifiLock?.release()
        } catch (ignored: Exception) {
        }
        wakeLock = null
        wifiLock = null
        super.onDestroy()
    }
}
