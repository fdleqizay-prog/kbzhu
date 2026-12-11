package ru.kbzhu.kbzhu

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.os.Bundle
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

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        super.onAppWidgetOptionsChanged(context, manager, id, options)
        drawOne(context.applicationContext, manager, id)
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

        private fun cols(prefs: android.content.SharedPreferences, key: String, def: IntArray): IntArray {
            val l = prefs.getString(key, null)?.split(",")?.mapNotNull { it.trim().toLongOrNull()?.toInt() } ?: emptyList()
            return when {
                l.isEmpty() -> def
                l.size == 1 -> intArrayOf(l[0], l[0])
                else -> l.toIntArray()
            }
        }

        private fun amount(num: String, unit: String): CharSequence {
            val sp = SpannableString("$num $unit")
            sp.setSpan(RelativeSizeSpan(0.6f), num.length, sp.length, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            return sp
        }

        /** Размер виджета на экране в пикселях (по настройкам лаунчера). */
        private fun sizePx(context: Context, mgr: AppWidgetManager, id: Int): Pair<Int, Int> {
            val o = mgr.getAppWidgetOptions(id)
            var w = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            var h = o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            if (w <= 0) w = 250
            if (h <= 0) h = 220
            val d = context.resources.displayMetrics.density
            return Pair((w * d).toInt(), (h * d).toInt())
        }

        /** Фон виджета как в приложении: градиент стиля, карточка поверх, кромка и неподвижные снежинки/листья/лепестки. */
        private fun background(context: Context, prefs: android.content.SharedPreferences, wPx: Int, hPx: Int): Bitmap {
            val k = minOf(1f, 900f / maxOf(wPx, hPx))
            val w = maxOf(40, (wPx * k).toInt())
            val h = maxOf(40, (hPx * k).toInt())
            val d = context.resources.displayMetrics.density * k
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val rect = RectF(0f, 0f, w.toFloat(), h.toFloat())
            val r = 26 * d
            val path = Path().apply { addRoundRect(rect, r, r, Path.Direction.CW) }
            c.clipPath(path)
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            val grad = cols(prefs, "bg_grad", intArrayOf(0xFF4A5B80.toInt(), 0xFF242E44.toInt(), 0xFF1B2232.toInt(), 0xFF34446A.toInt()))
            p.shader = LinearGradient(w.toFloat(), 0f, 0f, h.toFloat(), grad, null, Shader.TileMode.CLAMP)
            c.drawRect(rect, p)
            p.shader = null
            p.color = col(prefs, "card", 0x14FFFFFF)
            c.drawRect(rect, p)
            // неподвижные частицы выбранного эффекта
            val fall = prefs.getString("fall", "0")?.toIntOrNull() ?: 0
            if (fall != 0) {
                val rnd = java.util.Random(7)
                val snow = col(prefs, "snow", 0xFFFFFFFF)
                val leaves = intArrayOf(0xFFE8833A.toInt(), 0xFFD9532B.toInt(), 0xFFF2B33D.toInt(), 0xFFB5462A.toInt())
                val petals = intArrayOf(0xFFFFC1D9.toInt(), 0xFFFFB0CC.toInt(), 0xFFFFD6E6.toInt(), 0xFFF7A8C4.toInt())
                repeat(16) {
                    val x = rnd.nextFloat() * w
                    val y = rnd.nextFloat() * h
                    if (fall == 1) {
                        p.color = (snow and 0x00FFFFFF) or ((110 + rnd.nextInt(120)) shl 24)
                        c.drawCircle(x, y, (1.5f + rnd.nextFloat() * 2.5f) * d, p)
                    } else {
                        val sz = (5f + rnd.nextFloat() * 5f) * d
                        p.color = (if (fall == 2) leaves else petals)[rnd.nextInt(4)]
                        p.alpha = 200
                        c.save()
                        c.translate(x, y)
                        c.rotate(rnd.nextFloat() * 360f)
                        val leaf = Path()
                        if (fall == 2) {
                            leaf.moveTo(0f, -sz)
                            leaf.quadTo(sz * .9f, 0f, 0f, sz)
                            leaf.quadTo(-sz * .9f, 0f, 0f, -sz)
                        } else {
                            leaf.moveTo(0f, sz)
                            leaf.quadTo(sz * .9f, sz * .1f, sz * .35f, -sz * .8f)
                            leaf.lineTo(0f, -sz * .5f)
                            leaf.lineTo(-sz * .35f, -sz * .8f)
                            leaf.quadTo(-sz * .9f, sz * .1f, 0f, sz)
                        }
                        c.drawPath(leaf, p)
                        c.restore()
                    }
                }
            }
            val edge = prefs.getString("card_edge", null)?.toLongOrNull()?.toInt()
            if (edge != null) {
                val e = Paint(Paint.ANTI_ALIAS_FLAG)
                e.style = Paint.Style.STROKE
                e.strokeWidth = maxOf(1f, d)
                e.color = edge
                val half = e.strokeWidth / 2
                c.drawRoundRect(RectF(half, half, w - half, h - half), r, r, e)
            }
            return bmp
        }

        /** Кнопка «Добавить»: заливка или градиент, как в приложении. */
        private fun button(context: Context, prefs: android.content.SharedPreferences, wPx: Int): Bitmap {
            val d = context.resources.displayMetrics.density
            val k = minOf(1f, 900f / wPx)
            val w = maxOf(40, (wPx * k).toInt())
            val h = maxOf(10, (40 * d * k).toInt())
            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
            val c = Canvas(bmp)
            val rect = RectF(0f, 0f, w.toFloat(), h.toFloat())
            val r = (prefs.getString("btn_r", null)?.toFloatOrNull() ?: 20f) * d * k
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            val g = cols(prefs, "btn_grad", intArrayOf(0x29FFFFFF, 0x4DA98BFF))
            p.shader = LinearGradient(0f, 0f, w.toFloat(), 0f, g, null, Shader.TileMode.CLAMP)
            c.drawRoundRect(rect, r, r, p)
            val edge = prefs.getString("btn_edge", null)?.toLongOrNull()?.toInt()
            if (edge != null) {
                val e = Paint(Paint.ANTI_ALIAS_FLAG)
                e.style = Paint.Style.STROKE
                e.strokeWidth = maxOf(1f, d * k)
                e.color = edge
                val half = e.strokeWidth / 2
                c.drawRoundRect(RectF(half, half, w - half, h - half), r, r, e)
            }
            return bmp
        }

        fun draw(context: Context) {
            val mgr = AppWidgetManager.getInstance(context)
            val ids = mgr.getAppWidgetIds(ComponentName(context, KbzhuWidget::class.java))
            for (id in ids) drawOne(context, mgr, id)
        }

        fun drawOne(context: Context, mgr: AppWidgetManager, id: Int) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val fresh = prefs.getString("date", "") == today()
            val signedIn = !prefs.getString("wkey", null).isNullOrEmpty()
            fun v(k: String): String = if (fresh) (prefs.getString(k, "0") ?: "0") else "0"

            val bgAlpha = (prefs.getString("bg_alpha", null)?.toIntOrNull() ?: 255).coerceIn(0, 255)
            val tileAlpha = (prefs.getString("tile_alpha", null)?.toIntOrNull() ?: 40).coerceIn(0, 255)
            val ink = col(prefs, "ink", 0xFFF3F5FA)
            val mute = col(prefs, "mute", 0xB3E8EEFA)
            val btnText = col(prefs, "btn_text", 0xFFF3F5FA)

            val (wPx, hPx) = sizePx(context, mgr, id)
            val views = RemoteViews(context.packageName, R.layout.kbzhu_widget)
            views.setImageViewBitmap(R.id.bg, background(context, prefs, wPx, hPx))
            views.setInt(R.id.bg, "setImageAlpha", bgAlpha)
            views.setImageViewBitmap(R.id.add_bg, button(context, prefs, wPx))
            views.setTextColor(R.id.title, mute)
            views.setTextViewText(R.id.title, "Войдите в приложение")
            views.setViewVisibility(R.id.title, if (signedIn) android.view.View.INVISIBLE else android.view.View.VISIBLE)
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
            views.setTextColor(R.id.add_tx, btnText)

            val open = Intent(context, MainActivity::class.java)
            val openPi = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.root, openPi)
            views.setOnClickPendingIntent(R.id.add, openPi)
            val again = Intent(context, KbzhuWidget::class.java).setAction(ACTION_REFRESH)
            views.setOnClickPendingIntent(R.id.refresh, PendingIntent.getBroadcast(
                context, 1, again, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            mgr.updateAppWidget(id, views)
        }
    }
}
