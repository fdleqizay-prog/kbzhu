package ru.kbzhu.kbzhu

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File

/** Главный экран + шагомер: встроенный датчик шагов телефона (TYPE_STEP_COUNTER). */
class MainActivity : FlutterActivity() {
    private var permResult: MethodChannel.Result? = null
    private var listener: SensorEventListener? = null

    private fun sm() = getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private fun sensor(): Sensor? = sm().getDefaultSensor(Sensor.TYPE_STEP_COUNTER)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "kbzhu/steps").setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(sensor() != null)
                "permission" -> {
                    if (Build.VERSION.SDK_INT < 29 ||
                        checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) == PackageManager.PERMISSION_GRANTED) {
                        result.success(true)
                    } else {
                        permResult = result
                        requestPermissions(arrayOf(Manifest.permission.ACTIVITY_RECOGNITION), 7)
                    }
                }
                "cacheDir" -> result.success(cacheDir.absolutePath)
                "installApk" -> {
                    try {
                        val f = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
                        val i = Intent(Intent.ACTION_VIEW)
                            .setDataAndType(uri, "application/vnd.android.package-archive")
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                        startActivity(i)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("install", e.message, null)
                    }
                }
                "shareFile" -> {
                    try {
                        val f = File(call.argument<String>("path")!!)
                        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
                        val send = Intent(Intent.ACTION_SEND)
                            .setType(call.argument<String>("mime") ?: "*/*")
                            .putExtra(Intent.EXTRA_STREAM, uri)
                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        startActivity(Intent.createChooser(send, f.name).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("share", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        EventChannel(messenger, "kbzhu/steps/stream").setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                val s = sensor()
                if (s == null) {
                    events.error("no_sensor", "Нет датчика шагов", null)
                    return
                }
                val l = object : SensorEventListener {
                    override fun onSensorChanged(e: SensorEvent) {
                        events.success(e.values[0].toLong())
                    }
                    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}
                }
                listener = l
                sm().registerListener(l, s, SensorManager.SENSOR_DELAY_UI)
            }

            override fun onCancel(arguments: Any?) {
                listener?.let { sm().unregisterListener(it) }
                listener = null
            }
        })
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 7) {
            permResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            permResult = null
        }
    }
}
