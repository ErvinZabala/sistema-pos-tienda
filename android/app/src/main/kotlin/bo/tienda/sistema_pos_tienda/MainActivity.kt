package bo.tienda.sistema_pos_tienda

import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * Recibe el archivo de productos cuando se abre con la app desde WhatsApp u
 * otra. Android solo presta el archivo un momento, así que se copia.
 */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var shape: ShapeModel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shape = ShapeModel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "mi_tienda/archivo")
            .also {
                it.setMethodCallHandler { call, result ->
                    if (call.method == "take") take(result) else result.notImplemented()
                }
            }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        shape?.close()
        shape = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (fileOf(intent) != null) channel?.invokeMethod("arrived", null)
    }

    private fun fileOf(intent: Intent?): Uri? {
        if (intent == null) return null
        // Volver desde "recientes" no es abrir el archivo otra vez.
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val uri = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND ->
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM)
                }
            else -> null
        }
        return uri?.takeIf { it.scheme == ContentResolver.SCHEME_CONTENT }
    }

    /** Copia el archivo pendiente y devuelve su ruta; null si no hay. */
    private fun take(result: MethodChannel.Result) {
        val uri = fileOf(intent) ?: return result.success(null)
        setIntent(Intent()) // una sola vez
        thread {
            val path = try {
                val dir = File(cacheDir, "recibidos").apply { mkdirs() }
                val now = System.currentTimeMillis()
                dir.listFiles()?.filter { now - it.lastModified() > DAY }?.forEach { it.delete() }
                val target = File(dir, "$now.zip")
                contentResolver.openInputStream(uri)!!.use { input ->
                    target.outputStream().use { input.copyTo(it) }
                }
                target.path
            } catch (e: Exception) {
                null
            }
            Handler(Looper.getMainLooper()).post {
                if (path != null) result.success(path)
                else result.error("copy", "No se pudo abrir el archivo", null)
            }
        }
    }

    private companion object {
        const val DAY = 24 * 60 * 60 * 1000L
    }
}
