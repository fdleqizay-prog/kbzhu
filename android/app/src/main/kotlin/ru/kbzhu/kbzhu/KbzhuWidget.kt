package ru.kbzhu.kbzhu

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.text.SpannableString
import android.text.Spanned
import android.text.style.RelativeSizeSpan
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

        private fun col(prefs: android.content.SharedPreferences, key: String, def: Long): Int =
            (prefs.getString(key, null)?.toLongOrNull() ?: def).toInt()

        private fun amount(num: String, unit: String): CharSequence {
            val sp = SpannableString("$num $unit")
            sp.setSpan(RelativeSizeSpan(0.6f), num.length, sp.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            return sp
        }

        fun draw(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, KbzhuWidget::class.java))
            if (ids.isEmpty()) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val fresh = prefs.getString("date", "") == today()
            val signedIn = !prefs.getString("wkey", null).isNullOrEmpty()
            fun v(k: String): String = if (fresh) (prefs.getString(k, "0") ?: "0") else "0"

            // Цвета выбранного в приложении стиля.
            val bg = col(prefs, "bg_color", 0xFF222B3E)
            val bgAlpha = (prefs.getString("bg_alpha", null)?.toIntOrNull() ?: 230).coerceIn(0, 255)
            val tileAlpha = (prefs.getString("tile_alpha", null)?.toIntOrNull() ?: 40).coerceIn(0, 255)
            val ink = col(prefs, "ink", 0xFFF3F5FA)
            val mute = col(prefs, "mute", 0xB3E8EEFA)
            val btn = col(prefs, "btn_color", 0xFFA98BFF)
            val btnAlpha = (prefs.getString("btn_alpha", null)?.toIntOrNull() ?: 110).coerceIn(0, 255)
            val btnText = col(prefs, "btn_text", 0xFFF3F5FA)

            val views = RemoteViews(context.packageName, R.layout.kbzhu_widget)
            views.setInt(R.id.bg, "setColorFilter", bg or 0xFF000000.toInt())
            views.setInt(R.id.bg, "setImageAlpha", bgAlpha)
            views.setTextViewText(R.id.title, if (signedIn) "Сегодня" else "Войдите в приложение")
            views.setTextColor(R.id.title, mute)
            views.setTextColor(R.id.refresh, mute)

            val tiles = listOf(
                Triple(R.id.t_p, Triple(R.id.d_p, R.id.l_p, R.id.v_p), Pair("p", "г")),
                Triple(R.id.t_f, Triple(R.id.d_f, R.id.l_f, R.id.v_f), Pair("f", "г")),
                Triple(R.id.t_c, Triple(R.id.d_c, R.id.l_c, R.id.v_c), Pair("c", "г")),
                Triple(R.id.t_k, Triple(R.id.d_k, R.id.l_k, R.id.v_k), Pair("k", "ккал")),
            )
            val defDots = longArrayOf(0xFF7CC4FF, 0xFFFFA25C, 0xFF6FDC7A, 0xFFA98BFF)
            val colorValues = prefs.getString("color_values", "0") == "1"
            tiles.forEachIndexed { i, (tile, ids3, data) ->
                val dot = col(prefs, "dot$i", defDots[i])
                val tc = col(prefs, "tile$i", 0xFFFFFFFF)
                views.setInt(tile, "setColorFilter", tc or 0xFF000000.toInt())
                views.setInt(tile, "setImageAlpha", tileAlpha)
                views.setTextColor(ids3.first, dot)
                views.setTextColor(ids3.second, mute)
                views.setTextViewText(ids3.third, amount(v(data.first), data.second))
                views.setTextColor(ids3.third, if (colorValues) dot else ink)
            }

            views.setInt(R.id.add_bg, "setColorFilter", btn or 0xFF000000.toInt())
            views.setInt(R.id.add_bg, "setImageAlpha", btnAlpha)
            views.setTextColor(R.id.add_tx, btnText)

            val open = Intent(context, MainActivity::class.java)
            val openPi = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.root, openPi)
            views.setOnClickPendingIntent(R.id.add, openPi)
            val again = Intent(context, KbzhuWidget::class.java).setAction(ACTION_REFRESH)
            views.setOnClickPendingIntent(R.id.refresh, PendingIntent.getBroadcast(
                context, 1, again, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            mgr.updateAppWidget(ids, views)
        }
    }
}
