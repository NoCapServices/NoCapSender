package com.nocapsender.nocapsender

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.bluetooth.le.BluetoothLeScanner
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.LocationManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiManager
import android.net.wifi.WifiNetworkSpecifier
import android.net.wifi.p2p.WifiP2pConfig
import android.net.wifi.p2p.WifiP2pManager
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.util.UUID
import java.util.concurrent.Executors

/**
 * Android native bridge for com.nocapsender/platform:
 * - Radio & Android 13+ permission guard + system panel prompts
 * - On-demand BLE manufacturer beacon advertiser & scanner
 * - 5 GHz-preferred LocalOnlyHotspot, WifiNetworkSpecifier client bind, and Wi-Fi Direct P2P
 */
class PlatformBridgeHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "com.nocapsender/platform"
        const val EVENT_CHANNEL = "com.nocapsender/platform_events"
        const val PERMISSION_REQUEST_CODE = 4829
        const val CAMERA_PERMISSION_REQUEST_CODE = 4830
        private const val BLE_MANUFACTURER_ID = 0x4E43 // 'NC' for NoCapSender
    }

    private val methodChannel = MethodChannel(messenger, METHOD_CHANNEL)
    private val eventChannel = EventChannel(messenger, EVENT_CHANNEL)
    private val mainHandler = Handler(Looper.getMainLooper())

    private val wifiManager =
        activity.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
    private val connectivityManager =
        activity.applicationContext.getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
    private val bluetoothManager =
        activity.applicationContext.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val bluetoothAdapter: BluetoothAdapter?
        get() = bluetoothManager?.adapter
    private val wifiP2pManager: WifiP2pManager? by lazy {
        activity.applicationContext.getSystemService(Context.WIFI_P2P_SERVICE) as? WifiP2pManager
    }

    private var eventSink: EventChannel.EventSink? = null
    private var pendingPermissionResult: MethodChannel.Result? = null
    private var cameraPermissionCallback: ((Boolean) -> Unit)? = null

    private var bleAdvertiser: BluetoothLeAdvertiser? = null
    private var advertiseCallback: AdvertiseCallback? = null
    private var bleScanner: BluetoothLeScanner? = null
    private var scanCallback: ScanCallback? = null

    private var hotspotReservation: WifiManager.LocalOnlyHotspotReservation? = null
    private var multicastLock: WifiManager.MulticastLock? = null
    private var boundNetworkCallback: ConnectivityManager.NetworkCallback? = null
    private var localWifiCallback: ConnectivityManager.NetworkCallback? = null
    private var hasProcessNetworkBinding = false
    private var p2pChannel: WifiP2pManager.Channel? = null

    private val shareExecutor = Executors.newSingleThreadExecutor()
    private var pendingInitialSharedPayload: Map<String, Any>? = null
    private var isExtractingInitialShare = false
    private var pendingInitialShareResult: MethodChannel.Result? = null

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
    }

    fun dispose() {
        stopBleAdvertising()
        stopBleScanning()
        stopLocalHotspot()
        setMulticastLock(false)
        unbindLocalWifiNetwork()
        disconnectWifiHotspot()
        stopWifiDirect()
        shareExecutor.shutdownNow()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getRadioStatus" -> result.success(buildRadioStatus())
            "requestPermissionsAndRadios" -> {
                val openPanels = call.argument<Boolean>("openSystemPanels") ?: true
                handleRequestPermissionsAndRadios(openPanels, result)
            }
            "startBleAdvertising" -> {
                val hash = call.argument<ByteArray>("truncatedPubKeyHash") ?: ByteArray(0)
                val supports5Ghz = call.argument<Boolean>("supports5Ghz") ?: false
                startBleAdvertising(hash, supports5Ghz)
                result.success(null)
            }
            "stopBleAdvertising" -> {
                stopBleAdvertising()
                result.success(null)
            }
            "startBleScanning" -> {
                startBleScanning()
                result.success(null)
            }
            "stopBleScanning" -> {
                stopBleScanning()
                result.success(null)
            }
            "startLocalHotspot" -> {
                val prefer5Ghz = call.argument<Boolean>("prefer5Ghz") ?: true
                startLocalHotspot(prefer5Ghz, result)
            }
            "stopLocalHotspot" -> {
                stopLocalHotspot()
                result.success(null)
            }
            "connectToWifiHotspot" -> {
                val ssid = call.argument<String>("ssid") ?: ""
                val passphrase = call.argument<String>("passphrase") ?: ""
                val bindLocalOnly = call.argument<Boolean>("bindLocalOnly") ?: true
                connectToWifiHotspot(ssid, passphrase, bindLocalOnly, result)
            }
            "disconnectWifiHotspot" -> {
                disconnectWifiHotspot()
                result.success(null)
            }
            "startWifiDirectGroup" -> {
                startWifiDirectGroup(result)
            }
            "connectWifiDirectPeer" -> {
                val peerAddress = call.argument<String>("peerAddress") ?: ""
                connectWifiDirectPeer(peerAddress, result)
            }
            "stopWifiDirect" -> {
                stopWifiDirect()
                result.success(null)
            }
            "ensureFirewallRule" -> result.success(true)
            "injectKeystrokes" -> result.success(null)
            "openPath" -> {
                val path = call.argument<String>("path") ?: ""
                result.success(openLocalPath(path))
            }
            "getInitialSharedPayload" -> {
                val ready = pendingInitialSharedPayload
                if (ready != null) {
                    pendingInitialSharedPayload = null
                    result.success(ready)
                } else if (isExtractingInitialShare) {
                    pendingInitialShareResult = result
                } else {
                    result.success(null)
                }
            }
            "isWindowsSendToInstalled" -> result.success(false)
            "setWindowsSendToEnabled" -> result.success(false)
            "setMulticastLock" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                setMulticastLock(enabled)
                result.success(null)
            }
            "openLocationSettings" -> result.success(openLocationSettings())
            "openMobileHotspotSettings" -> result.success(openMobileHotspotSettings())
            "bindToLocalWifiNetwork" -> {
                val enable = call.argument<Boolean>("enable") ?: false
                bindToLocalWifiNetwork(enable, result)
            }
            "saveFileToDownloads" -> {
                val tempPath = call.argument<String>("tempPath") ?: ""
                val fileName = call.argument<String>("fileName") ?: ""
                val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                shareExecutor.execute {
                    val savedUri = saveFileToDownloads(tempPath, fileName, mimeType)
                    mainHandler.post { result.success(savedUri) }
                }
            }
            else -> result.notImplemented()
        }
    }

    fun setCameraPermissionCallback(cb: ((Boolean) -> Unit)?) {
        cameraPermissionCallback = cb
    }

    fun emitQrScanned(code: String) {
        mainHandler.post {
            eventSink?.success(
                mapOf(
                    "type" to "qrScanned",
                    "code" to code,
                ),
            )
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ) {
        if (requestCode == CAMERA_PERMISSION_REQUEST_CODE) {
            val granted = grantResults.isNotEmpty() &&
                grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            cameraPermissionCallback?.invoke(granted)
            return
        }
        if (requestCode != PERMISSION_REQUEST_CODE) return
        val pending = pendingPermissionResult ?: return
        pendingPermissionResult = null
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        if (openPanelsPendingOnPermission) {
            openPanelsPendingOnPermission = false
            openDisabledRadioPanels()
        }
        pending.success(granted && hasAllRequiredPermissions())
    }

    private fun buildRadioStatus(): Map<String, Any> {
        val supports5Ghz = try {
            wifiManager.is5GHzBandSupported
        } catch (_: Throwable) {
            false
        }
        val locationEnabled = if (Build.VERSION.SDK_INT <= 32) {
            try {
                val lm = activity.applicationContext.getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                if (lm != null) LocationManagerCompat.isLocationEnabled(lm) else true
            } catch (_: Throwable) {
                true
            }
        } else {
            true
        }
        return mapOf(
            "wifiEnabled" to wifiManager.isWifiEnabled,
            "bluetoothEnabled" to (bluetoothAdapter?.isEnabled == true),
            "supports5Ghz" to supports5Ghz,
            "permissionsGranted" to hasAllRequiredPermissions(),
            "firewallReady" to true,
            "locationEnabled" to locationEnabled,
        )
    }

    private fun requiredPermissions(): Array<String> {
        val perms = mutableListOf(Manifest.permission.CAMERA)
        if (Build.VERSION.SDK_INT >= 36) {
            perms.add("android.permission.ACCESS_LOCAL_NETWORK")
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            perms.add(Manifest.permission.NEARBY_WIFI_DEVICES)
        } else {
            perms.add(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            perms.add(Manifest.permission.BLUETOOTH_SCAN)
            perms.add(Manifest.permission.BLUETOOTH_CONNECT)
            perms.add(Manifest.permission.BLUETOOTH_ADVERTISE)
        }
        return perms.toTypedArray()
    }

    private fun hasAllRequiredPermissions(): Boolean {
        return requiredPermissions().all { perm ->
            ContextCompat.checkSelfPermission(activity, perm) ==
                PackageManager.PERMISSION_GRANTED
        }
    }

    private var openPanelsPendingOnPermission = false

    private fun openDisabledRadioPanels() {
        if (!wifiManager.isWifiEnabled && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            activity.startActivity(Intent(Settings.Panel.ACTION_WIFI))
        }
        if (bluetoothAdapter != null && bluetoothAdapter?.isEnabled == false) {
            @SuppressLint("MissingPermission")
            val btIntent = Intent(BluetoothAdapter.ACTION_REQUEST_ENABLE)
            activity.startActivity(btIntent)
        }
    }

    private fun handleRequestPermissionsAndRadios(
        openSystemPanels: Boolean,
        result: MethodChannel.Result,
    ) {
        val missing = requiredPermissions().filter {
            ContextCompat.checkSelfPermission(activity, it) !=
                PackageManager.PERMISSION_GRANTED
        }
        if (missing.isNotEmpty()) {
            openPanelsPendingOnPermission = openSystemPanels
            pendingPermissionResult = result
            ActivityCompat.requestPermissions(
                activity,
                missing.toTypedArray(),
                PERMISSION_REQUEST_CODE,
            )
            return
        }

        if (openSystemPanels) {
            openDisabledRadioPanels()
        }
        result.success(wifiManager.isWifiEnabled)
    }

    @SuppressLint("MissingPermission")
    private fun startBleAdvertising(truncatedHash: ByteArray, supports5Ghz: Boolean) {
        val adapter = bluetoothAdapter ?: return
        if (!adapter.isEnabled) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.BLUETOOTH_ADVERTISE,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        stopBleAdvertising()
        val advertiser = adapter.bluetoothLeAdvertiser ?: return
        bleAdvertiser = advertiser

        // Manufacturer payload: [8 bytes truncated Ed25519 hash][1 byte flags (bit 0 = supports5Ghz)]
        val payload = ByteArray(9)
        val copyLen = minOf(truncatedHash.size, 8)
        System.arraycopy(truncatedHash, 0, payload, 0, copyLen)
        payload[8] = if (supports5Ghz) 1 else 0

        val settings = AdvertiseSettings.Builder()
            .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
            .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
            .setConnectable(false)
            .build()

        val data = AdvertiseData.Builder()
            .setIncludeDeviceName(true)
            .addManufacturerData(BLE_MANUFACTURER_ID, payload)
            .build()

        val cb = object : AdvertiseCallback() {}
        advertiseCallback = cb
        advertiser.startAdvertising(settings, data, cb)
    }

    @SuppressLint("MissingPermission")
    private fun stopBleAdvertising() {
        val cb = advertiseCallback ?: return
        try {
            bleAdvertiser?.stopAdvertising(cb)
        } catch (_: Throwable) {
        }
        advertiseCallback = null
    }

    @SuppressLint("MissingPermission")
    private fun startBleScanning() {
        val adapter = bluetoothAdapter ?: return
        if (!adapter.isEnabled) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            ContextCompat.checkSelfPermission(
                activity,
                Manifest.permission.BLUETOOTH_SCAN,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }

        stopBleScanning()
        val scanner = adapter.bluetoothLeScanner ?: return
        bleScanner = scanner

        val filter = ScanFilter.Builder()
            .setManufacturerData(BLE_MANUFACTURER_ID, ByteArray(0))
            .build()
        val settings = ScanSettings.Builder()
            .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
            .build()

        val cb = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, result: ScanResult) {
                val record = result.scanRecord ?: return
                val mfgData = record.getManufacturerSpecificData(BLE_MANUFACTURER_ID)
                if (mfgData == null || mfgData.size < 9) return

                val hashBytes = mfgData.copyOfRange(0, 8)
                val supports5Ghz = (mfgData[8].toInt() and 0x01) != 0
                val payload = mapOf(
                    "type" to "blePeerFound",
                    "address" to result.device.address,
                    "deviceName" to (record.deviceName ?: result.device.name ?: "Android Peer"),
                    "truncatedPubKeyHash" to hashBytes,
                    "supports5Ghz" to supports5Ghz,
                    "rssi" to result.rssi,
                )
                mainHandler.post { eventSink?.success(payload) }
            }
        }
        scanCallback = cb
        scanner.startScan(listOf(filter), settings, cb)
    }

    @SuppressLint("MissingPermission")
    private fun stopBleScanning() {
        val cb = scanCallback ?: return
        try {
            bleScanner?.stopScan(cb)
        } catch (_: Throwable) {
        }
        scanCallback = null
    }

    @SuppressLint("MissingPermission")
    private fun startLocalHotspot(prefer5Ghz: Boolean, result: MethodChannel.Result) {
        // Preserve active system Mobile Hotspot / Internet Sharing without tearing it down or conflicting.
        if (isSystemWifiApEnabled()) {
            val activeIp = findLocalApIpv4Address()
            if (activeIp != null) {
                val band = if (wifiManager.is5GHzBandSupported) "5GHz" else "2.4GHz"
                result.success(
                    mapOf(
                        "ssid" to "",
                        "passphrase" to "",
                        "hostIp" to activeIp,
                        "band" to band,
                    ),
                )
            } else {
                result.success(null)
            }
            return
        }

        stopLocalHotspot()
        val want5Ghz = prefer5Ghz && wifiManager.is5GHzBandSupported
        val callback = object : WifiManager.LocalOnlyHotspotCallback() {
            override fun onStarted(reservation: WifiManager.LocalOnlyHotspotReservation) {
                hotspotReservation = reservation
                val softAp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    reservation.softApConfiguration
                } else {
                    null
                }
                val ssid = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    softAp?.wifiSsid?.toString()?.trim('"') ?: ""
                } else {
                    @Suppress("DEPRECATION")
                    softAp?.ssid ?: reservation.wifiConfiguration?.SSID ?: ""
                }
                val pass = softAp?.passphrase
                    ?: @Suppress("DEPRECATION") (reservation.wifiConfiguration?.preSharedKey ?: "")
                val band = if (want5Ghz) "5GHz" else "2.4GHz"
                val hostIp = findLocalApIpv4Address() ?: "192.168.43.1"

                mainHandler.post {
                    result.success(
                        mapOf(
                            "ssid" to ssid,
                            "passphrase" to pass,
                            "hostIp" to hostIp,
                            "band" to band,
                        ),
                    )
                }
            }

            override fun onFailed(reason: Int) {
                mainHandler.post {
                    result.success(null)
                }
            }
        }

        try {
            wifiManager.startLocalOnlyHotspot(callback, mainHandler)
        } catch (_: Throwable) {
            result.success(null)
        }
    }

    private fun isSystemWifiApEnabled(): Boolean {
        return try {
            val method = wifiManager.javaClass.getMethod("isWifiApEnabled")
            (method.invoke(wifiManager) as? Boolean) == true
        } catch (_: Throwable) {
            false
        }
    }

    private fun findLocalApIpv4Address(): String? {
        return try {
            val interfaces = java.net.NetworkInterface.getNetworkInterfaces() ?: return null
            var fallbackWlanIp: String? = null
            while (interfaces.hasMoreElements()) {
                val iface = interfaces.nextElement()
                if (!iface.isUp || iface.isLoopback) continue
                val name = iface.name.lowercase()
                if (name.contains("rmnet") || name.contains("ccmni") || name.contains("pdp")) {
                    continue
                }
                val addrs = iface.inetAddresses
                while (addrs.hasMoreElements()) {
                    val addr = addrs.nextElement()
                    if (addr is java.net.Inet4Address && !addr.isLoopbackAddress) {
                        val host = addr.hostAddress ?: continue
                        if (name.contains("ap") || name.contains("swlan") || name.contains("softap")) {
                            return host
                        }
                        if (name.contains("wlan")) {
                            if (host.endsWith(".1")) return host
                            fallbackWlanIp = fallbackWlanIp ?: host
                        }
                    }
                }
            }
            fallbackWlanIp
        } catch (_: Throwable) {
            null
        }
    }

    private fun stopLocalHotspot() {
        try {
            hotspotReservation?.close()
        } catch (_: Throwable) {
        }
        hotspotReservation = null
    }

    private fun connectToWifiHotspot(
        ssid: String,
        passphrase: String,
        bindLocalOnly: Boolean,
        result: MethodChannel.Result,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            result.success(false)
            return
        }
        disconnectWifiHotspot()

        val specifier = WifiNetworkSpecifier.Builder()
            .setSsid(ssid)
            .setWpa2Passphrase(passphrase)
            .build()

        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .setNetworkSpecifier(specifier)
            .build()

        var settled = false
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                if (bindLocalOnly) {
                    connectivityManager.bindProcessToNetwork(network)
                    hasProcessNetworkBinding = true
                }
                if (!settled) {
                    settled = true
                    mainHandler.post { result.success(true) }
                }
            }

            override fun onUnavailable() {
                if (!settled) {
                    settled = true
                    mainHandler.post { result.success(false) }
                }
            }
        }
        boundNetworkCallback = callback
        connectivityManager.requestNetwork(request, callback, 15_000)
    }

    private fun disconnectWifiHotspot() {
        if (hasProcessNetworkBinding) {
            connectivityManager.bindProcessToNetwork(null)
            hasProcessNetworkBinding = false
        }
        val cb = boundNetworkCallback ?: return
        try {
            connectivityManager.unregisterNetworkCallback(cb)
        } catch (_: Throwable) {
        }
        boundNetworkCallback = null
    }

    @SuppressLint("MissingPermission")
    private fun startWifiDirectGroup(result: MethodChannel.Result) {
        val manager = wifiP2pManager
        if (manager == null) {
            result.success(false)
            return
        }
        val channel = p2pChannel ?: manager.initialize(
            activity.applicationContext,
            Looper.getMainLooper(),
            null,
        ).also { p2pChannel = it }

        manager.createGroup(
            channel,
            object : WifiP2pManager.ActionListener {
                override fun onSuccess() = mainHandler.post { result.success(true) }.let {}
                override fun onFailure(reason: Int) =
                    mainHandler.post { result.success(false) }.let {}
            },
        )
    }

    @SuppressLint("MissingPermission")
    private fun connectWifiDirectPeer(peerAddress: String, result: MethodChannel.Result) {
        val manager = wifiP2pManager
        val channel = p2pChannel ?: manager?.initialize(
            activity.applicationContext,
            Looper.getMainLooper(),
            null,
        ).also { p2pChannel = it }

        if (manager == null || channel == null || peerAddress.isBlank()) {
            result.success(false)
            return
        }

        val config = WifiP2pConfig().apply { deviceAddress = peerAddress }
        manager.connect(
            channel,
            config,
            object : WifiP2pManager.ActionListener {
                override fun onSuccess() = mainHandler.post { result.success(true) }.let {}
                override fun onFailure(reason: Int) =
                    mainHandler.post { result.success(false) }.let {}
            },
        )
    }

    private fun stopWifiDirect() {
        val manager = wifiP2pManager ?: return
        val channel = p2pChannel ?: return
        try {
            manager.removeGroup(channel, null)
        } catch (_: Throwable) {
        }
    }

    private fun openLocationSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun openMobileHotspotSettings(): Boolean {
        return try {
            val intent = Intent(Settings.ACTION_WIRELESS_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            activity.startActivity(intent)
            true
        } catch (_: Throwable) {
            false
        }
    }

    private fun bindToLocalWifiNetwork(enable: Boolean, result: MethodChannel.Result) {
        if (!enable) {
            unbindLocalWifiNetwork()
            result.success(true)
            return
        }
        if (isSystemWifiApEnabled() || hotspotReservation != null) {
            result.success(false)
            return
        }
        unbindLocalWifiNetwork()

        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .build()

        var settled = false
        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                connectivityManager.bindProcessToNetwork(network)
                hasProcessNetworkBinding = true
                if (!settled) {
                    settled = true
                    mainHandler.post { result.success(true) }
                }
            }

            override fun onUnavailable() {
                if (!settled) {
                    settled = true
                    mainHandler.post { result.success(false) }
                }
            }
        }
        localWifiCallback = callback
        try {
            connectivityManager.requestNetwork(request, callback, 1200)
        } catch (_: Throwable) {
            localWifiCallback = null
            if (!settled) {
                settled = true
                result.success(false)
            }
        }
    }

    private fun unbindLocalWifiNetwork() {
        val cb = localWifiCallback
        if (cb != null) {
            try {
                connectivityManager.unregisterNetworkCallback(cb)
            } catch (_: Throwable) {
            }
            localWifiCallback = null
        }
        if (hasProcessNetworkBinding && boundNetworkCallback == null) {
            connectivityManager.bindProcessToNetwork(null)
            hasProcessNetworkBinding = false
        }
    }

    private fun saveFileToDownloads(
        tempPath: String,
        fileName: String,
        mimeType: String,
    ): String? {
        if (tempPath.isBlank() || fileName.isBlank()) return null
        val src = File(tempPath)
        if (!src.exists() || !src.isFile) return null
        val safeName = sanitizeSharedFilename(fileName)

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val values = ContentValues().apply {
                    put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                    put(
                        MediaStore.Downloads.MIME_TYPE,
                        mimeType.ifBlank { "application/octet-stream" },
                    )
                    put(
                        MediaStore.Downloads.RELATIVE_PATH,
                        "${Environment.DIRECTORY_DOWNLOADS}/NoCapSender",
                    )
                    put(MediaStore.Downloads.IS_PENDING, 1)
                }
                val resolver = activity.contentResolver
                val uri = resolver.insert(
                    MediaStore.Downloads.EXTERNAL_CONTENT_URI,
                    values,
                ) ?: return null
                resolver.openOutputStream(uri)?.use { out ->
                    FileInputStream(src).use { input ->
                        input.copyTo(out, 64 * 1024)
                    }
                } ?: return null
                values.clear()
                values.put(MediaStore.Downloads.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                uri.toString()
            } else {
                @Suppress("DEPRECATION")
                val downloadsDir = File(
                    Environment.getExternalStoragePublicDirectory(
                        Environment.DIRECTORY_DOWNLOADS,
                    ),
                    "NoCapSender",
                )
                downloadsDir.mkdirs()
                val dst = File(downloadsDir, safeName)
                if (src.absolutePath != dst.absolutePath) {
                    FileInputStream(src).use { input ->
                        FileOutputStream(dst).use { out ->
                            input.copyTo(out, 64 * 1024)
                        }
                    }
                }
                dst.absolutePath
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun setMulticastLock(enabled: Boolean) {
        try {
            if (enabled) {
                val lock = multicastLock ?: wifiManager.createMulticastLock("NoCapSenderMulticast").apply {
                    setReferenceCounted(false)
                }.also { multicastLock = it }
                if (!lock.isHeld) {
                    lock.acquire()
                }
            } else {
                multicastLock?.let {
                    if (it.isHeld) it.release()
                }
            }
        } catch (_: Throwable) {
        }
    }

    private fun openLocalPath(path: String): Boolean {
        if (path.isBlank()) return false
        return try {
            val file = File(path)
            val uri = Uri.fromFile(file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, if (file.isDirectory) "resource/folder" else "*/*")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(Intent.createChooser(intent, "Open received item"))
            true
        } catch (_: Throwable) {
            false
        }
    }

    @Suppress("DEPRECATION")
    fun handleIncomingIntent(intent: Intent?, isInitial: Boolean) {
        if (intent == null) return
        val action = intent.action ?: return
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) return

        val uris = mutableListOf<Uri>()
        if (action == Intent.ACTION_SEND) {
            val singleUri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            if (singleUri != null) {
                uris.add(singleUri)
            }
        } else {
            val multiUris = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            }
            if (multiUris != null) {
                uris.addAll(multiUris)
            }
        }

        if (uris.isEmpty() && intent.clipData != null) {
            val clipData = intent.clipData!!
            for (i in 0 until clipData.itemCount) {
                clipData.getItemAt(i).uri?.let { uris.add(it) }
            }
        }

        val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)
            ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()

        if (uris.isEmpty() && sharedText.isNullOrBlank()) return

        if (isInitial) {
            isExtractingInitialShare = true
        }

        shareExecutor.execute {
            val resolvedPaths = uris.mapNotNull { resolveUriToCacheFile(it) }
            val payload = hashMapOf<String, Any>(
                "paths" to resolvedPaths,
                "text" to (sharedText ?: ""),
            )
            mainHandler.post {
                if (isInitial) {
                    isExtractingInitialShare = false
                    val awaitingResult = pendingInitialShareResult
                    if (awaitingResult != null) {
                        pendingInitialShareResult = null
                        awaitingResult.success(payload)
                    } else if (eventSink != null) {
                        val event = HashMap(payload)
                        event["type"] = "shareIntent"
                        eventSink?.success(event)
                    } else {
                        pendingInitialSharedPayload = payload
                    }
                } else {
                    val sink = eventSink
                    if (sink != null) {
                        val event = HashMap(payload)
                        event["type"] = "shareIntent"
                        sink.success(event)
                    } else {
                        pendingInitialSharedPayload = payload
                    }
                }
            }
        }
    }

    private fun resolveUriToCacheFile(uri: Uri): String? {
        return try {
            if (uri.scheme == "file" && !uri.path.isNullOrBlank()) {
                val direct = File(uri.path!!)
                if (direct.exists() && direct.isFile) {
                    return direct.absolutePath
                }
            }

            val rawName = queryDisplayName(uri) ?: "shared_file_${System.currentTimeMillis()}"
            val safeName = sanitizeSharedFilename(rawName)
            val batchDir = File(File(activity.cacheDir, "shared_incoming"), UUID.randomUUID().toString())
            batchDir.mkdirs()
            val outFile = File(batchDir, safeName)

            activity.contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        output.write(buffer, 0, read)
                    }
                    output.flush()
                }
            } ?: return null

            if (outFile.exists()) outFile.absolutePath else null
        } catch (_: Throwable) {
            null
        }
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            activity.contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (idx >= 0) cursor.getString(idx) else null
                } else {
                    null
                }
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun sanitizeSharedFilename(raw: String): String {
        val base = raw.replace('\\', '/').substringAfterLast('/')
        val cleaned = base.replace(Regex("[^a-zA-Z0-9._ -]"), "_").trim()
        return if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") {
            "shared_file_${System.currentTimeMillis()}"
        } else {
            cleaned
        }
    }
}
