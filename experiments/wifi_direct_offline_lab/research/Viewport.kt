package lab.convoy.aware

import android.content.Context
import android.graphics.*
import android.view.View
import kotlin.math.*

class Viewport(context: Context): View(context) {
    var tracks = emptyList<Pair<String,Track>>()
    var now = 0L
    var history = false
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG)
    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(0xff102f35.toInt())
        val unit = resources.displayMetrics.density
        pen.textSize = 14*unit
        pen.color = Color.WHITE
        canvas.drawText(if (history) "N ↑   Storico • campioni" else "N ↑   Live ≤ 5 s",12*unit,22*unit,pen)
        val series = tracks.map { (_,track) ->
            if (history) track.history.toList() else listOfNotNull(track.live?.takeIf { it.fresh(now) })
        }
        val points = series.flatten()
        val origin = points.firstOrNull() ?: return
        fun x(p: Fix) = Math.IEEEremainder(p.lon-origin.lon,360.0)*111195*cos(Math.toRadians(origin.lat))
        fun y(p: Fix) = (origin.lat-p.lat)*111195
        val scale = min(width,height)*0.32 / points.maxOf { max(15.0,max(abs(x(it)),abs(y(it)))) }
        series.forEachIndexed { i, list ->
            pen.color = intArrayOf(0xffffce64.toInt(),0xff65e6ca.toInt(),0xffff9a99.toInt())[i]
            for (p in list) {
                val cx = (width/2+x(p)*scale).toFloat()
                val cy = (height/2+y(p)*scale).toFloat()
                canvas.drawCircle(cx,cy,unit*(if(history) 2 else 6),pen)
                if (!history) {
                    val label = tracks[i].first
                    canvas.drawText(label,min(cx,width-pen.measureText(label)),cy+unit*(i-1)*19-8*unit,pen)
                }
            }
        }
        pen.color = Color.WHITE
        canvas.drawText("Larghezza ≈ ${(width/scale).roundToInt()} m",12*unit,height-9*unit,pen)
    }
}
