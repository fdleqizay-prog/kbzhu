package ru.kbzhu.kbzhu

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread

/** Живой виджет: суммы КБЖУ за сегодня. Обновляется сам каждые 30 минут,
 *  при каждом изменении в приложении и по нажатию на ↻. */
class KbzhuWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        refresh(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) refresh(context)
    }

    companion object {
        const val ACTION_REFRESH = "ru.kbzhu.kbzhu.WIDGET_REFRESH"
        private const val PREFS = "HomeWidgetPreferences"

        private fun today(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

        private fun f1(x: Double): String {
            val r = Math.round(x * 10) / 10.0
            val s = if (r == Math.floor(r)) r.toLong().toString() else r.toString()
            return s.replace('.', ',')
        }

        fun refresh(context: Context) {
            val app = context.applicationContext
            draw(app)
            val prefs = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val url = prefs.getString("url", null)
            val anon = prefs.getString("anon", null)
            val key = prefs.getString("wkey", null)
            if (url.isNullOrEmpty() || anon.isNullOrEmpty() || key.isNullOrEmpty()) return
            thread {
                try {
                    val d = today()
                    val c = URL("$url/rest/v1/rpc/widget_totals").openConnection() as HttpURLConnection
                    c.requestMethod = "POST"
                    c.connectTimeout = 10000
                    c.readTimeout = 10000
                    c.doOutput = true
                    c.setRequestProperty("apikey", anon)
                    c.setRequestProperty("Authorization", "Bearer $anon")
                    c.setRequestProperty("Content-Type", "application/json")
                    c.outputStream.use { it.write(JSONObject().put("k", key).put("d", d).toString().toByteArray()) }
                    if (c.responseCode == 200) {
                        val j = JSONObject(c.inputStream.bufferedReader().use { it.readText() })
                        prefs.edit()
                            .putString("p", f1(j.optDouble("p", 0.0)))
                            .putString("f", f1(j.optDouble("f", 0.0)))
                            .putString("c", f1(j.optDouble("c", 0.0)))
                            .putString("k", Math.round(j.optDouble("kcal", 0.0)).toString())
                            .putString("date", d)
                            .apply()
                        draw(app)
                    }
                    c.disconnect()
                } catch (e: Exception) {
                    // нет связи — остаются последние известные цифры
                }
            }
        }

        fun draw(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, KbzhuWidget::class.java))
            if (ids.isEmpty()) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val fresh = prefs.getString("date", "") == today()
            val signedIn = !prefs.getString("wkey", null).isNullOrEmpty()
            fun v(k: String): String = if (fresh) (prefs.getString(k, "0") ?: "0") else "0"

            val views = RemoteViews(context.packageName, R.layout.kbzhu_widget)
            val bgColor = prefs.getString("bg_color", null)?.toLongOrNull()?.toInt() ?: 0xFF222B3E.toInt()
            val bgAlpha = (prefs.getString("bg_alpha", null)?.toIntOrNull() ?: 230).coerceIn(0, 255)
            views.setInt(R.id.bg, "setColorFilter", bgColor or 0xFF000000.toInt())
            views.setInt(R.id.bg, "setImageAlpha", bgAlpha)
            views.setInt(R.id.sheen, "setImageAlpha", (bgAlpha * 0.8 + 50).toInt().coerceIn(0, 255))
            views.setTextViewText(R.id.title, if (signedIn) "Сегодня" else "Войдите в приложение")
            views.setTextViewText(R.id.v_k, v("k") + " ккал")
            views.setTextViewText(R.id.v_p, v("p") + " г")
            views.setTextViewText(R.id.v_f, v("f") + " г")
            views.setTextViewText(R.id.v_c, v("c") + " г")

            val open = Intent(context, MainActivity::class.java)
            views.setOnClickPendingIntent(R.id.root, PendingIntent.getActivity(
                context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            val again = Intent(context, KbzhuWidget::class.java).setAction(ACTION_REFRESH)
            views.setOnClickPendingIntent(R.id.refresh, PendingIntent.getBroadcast(
                context, 1, again, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            mgr.updateAppWidget(ids, views)
        }
    }
}
