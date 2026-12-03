package jp.motolink.motolink_talk

import android.content.Context
import android.content.Intent
import android.media.AudioDeviceInfo
import android.media.AudioManager
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "jp.motolink.motolink_talk/audio_service"
    }

    private var methodChannel: MethodChannel? = null

    private val audioManager: AudioManager
        get() = getSystemService(Context.AUDIO_SERVICE) as AudioManager

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel

        TouringCallService.onMuteToggleRequested = {
            channel.invokeMethod("onRemoteMuteToggle", null)
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "startCallService" -> {
                    val roomCode = call.argument<String>("roomCode") ?: ""
                    val statusText = call.argument<String>("statusText") ?: "通話中（自動再接続有効）"
                    val useSpeaker = call.argument<Boolean>("useSpeaker") ?: false

                    val intent = Intent(this, TouringCallService::class.java).apply {
                        action = TouringCallService.ACTION_START
                        putExtra(TouringCallService.EXTRA_ROOM_CODE, roomCode)
                        putExtra(TouringCallService.EXTRA_STATUS, statusText)
                    }
                    ContextCompat.startForegroundService(this, intent)
                    configureAudioRoute(useSpeaker)
                    result.success(true)
                }
                "updateCallStatus" -> {
                    val statusText = call.argument<String>("statusText") ?: ""
                    val roomCode = call.argument<String>("roomCode") ?: ""
                    val intent = Intent(this, TouringCallService::class.java).apply {
                        action = TouringCallService.ACTION_UPDATE
                        putExtra(TouringCallService.EXTRA_STATUS, statusText)
                        if (roomCode.isNotEmpty()) {
                            putExtra(TouringCallService.EXTRA_ROOM_CODE, roomCode)
                        }
                    }
                    try {
                        startService(intent)
                    } catch (_: Exception) {
                        // Ignore if service was already stopped while app is backgrounded
                    }
                    result.success(true)
                }
                "stopCallService" -> {
                    val intent = Intent(this, TouringCallService::class.java).apply {
                        action = TouringCallService.ACTION_STOP
                    }
                    try {
                        startService(intent)
                    } catch (_: Exception) {
                        stopService(Intent(this, TouringCallService::class.java))
                    }
                    resetAudioRoute()
                    result.success(true)
                }
                "setAudioRoute" -> {
                    val useSpeaker = call.argument<Boolean>("useSpeaker") ?: false
                    configureAudioRoute(useSpeaker)
                    result.success(true)
                }
                "isBluetoothIntercomConnected" -> {
                    result.success(isBluetoothAudioConnected())
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        TouringCallService.onMuteToggleRequested = null
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun isBluetoothAudioConnected(): Boolean {
        return try {
            val devices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
            devices.any { device ->
                device.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                    device.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        device.type == AudioDeviceInfo.TYPE_BLE_HEADSET)
            }
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun configureAudioRoute(useSpeaker: Boolean) {
        try {
            val am = audioManager
            am.mode = AudioManager.MODE_IN_COMMUNICATION

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                if (useSpeaker) {
                    val speaker = am.availableCommunicationDevices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                    }
                    if (speaker != null) {
                        am.setCommunicationDevice(speaker)
                    } else {
                        am.clearCommunicationDevice()
                    }
                    am.isSpeakerphoneOn = true
                } else {
                    val btDevice = am.availableCommunicationDevices.firstOrNull {
                        it.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO ||
                            it.type == AudioDeviceInfo.TYPE_BLE_HEADSET ||
                            it.type == AudioDeviceInfo.TYPE_WIRED_HEADSET
                    }
                    if (btDevice != null) {
                        am.setCommunicationDevice(btDevice)
                        am.isSpeakerphoneOn = false
                    } else {
                        am.clearCommunicationDevice()
                        am.isSpeakerphoneOn = false
                    }
                }
            } else {
                if (useSpeaker) {
                    am.stopBluetoothSco()
                    am.isBluetoothScoOn = false
                    am.isSpeakerphoneOn = true
                } else {
                    am.isSpeakerphoneOn = false
                    if (isBluetoothAudioConnected()) {
                        am.startBluetoothSco()
                        am.isBluetoothScoOn = true
                    }
                }
            }
        } catch (_: Exception) {
            // Audio routing best-effort
        }
    }

    @Suppress("DEPRECATION")
    private fun resetAudioRoute() {
        try {
            val am = audioManager
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                am.clearCommunicationDevice()
            } else {
                am.stopBluetoothSco()
                am.isBluetoothScoOn = false
            }
            am.isSpeakerphoneOn = false
            am.mode = AudioManager.MODE_NORMAL
        } catch (_: Exception) {
        }
    }
}
