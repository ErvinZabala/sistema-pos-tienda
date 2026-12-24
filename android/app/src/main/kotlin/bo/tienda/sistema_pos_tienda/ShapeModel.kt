package bo.tienda.sistema_pos_tienda

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import org.tensorflow.lite.Interpreter

/**
 * Convierte una foto en una lista de números que resume su aspecto (forma y
 * dibujo). Usa MobileNetV3 de Google (Apache 2.0), dentro del celular.
 */
class ShapeModel(private val context: Context, messenger: BinaryMessenger) {
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var model: Interpreter? = null

    init {
        MethodChannel(messenger, "mi_tienda/forma").setMethodCallHandler { call, result ->
            if (call.method == "embed") embed(call, result) else result.notImplemented()
        }
    }

    /** Recibe 224 x 224 píxeles RGBA; devuelve 1024 números. */
    private fun embed(call: MethodCall, result: MethodChannel.Result) {
        val rgba = call.arguments as? ByteArray
        if (rgba == null || rgba.size != SIDE * SIDE * 4) {
            return result.error("size", "Imagen inválida", null)
        }
        worker.execute {
            try {
                val input = ByteBuffer.allocateDirect(SIDE * SIDE * 3 * 4).order(ByteOrder.nativeOrder())
                for (i in rgba.indices) {
                    if (i % 4 != 3) input.putFloat((rgba[i].toInt() and 0xFF) / 255f)
                }
                input.rewind()
                val output = Array(1) { FloatArray(SIZE) }
                (model ?: load().also { model = it }).run(input, output)
                main.post { result.success(output[0]) }
            } catch (e: Throwable) {
                // Incluye un celular donde la librería no carga: la app sigue
                // reconociendo por las letras y el color.
                main.post { result.error("model", e.message, null) }
            }
        }
    }

    private fun load(): Interpreter {
        val bytes = context.assets.open("forma.tflite").use { it.readBytes() }
        val buffer = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buffer.put(bytes).rewind()
        return Interpreter(buffer, Interpreter.Options().setNumThreads(2))
    }

    fun close() {
        worker.execute { model?.close() }
        worker.shutdown()
    }

    private companion object {
        const val SIDE = 224
        const val SIZE = 1024
    }
}
