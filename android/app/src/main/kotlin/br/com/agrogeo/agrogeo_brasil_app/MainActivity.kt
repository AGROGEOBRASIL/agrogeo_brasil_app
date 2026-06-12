package br.com.agrogeo.agrogeo_brasil_app

import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * MainActivity ativa (casa com namespace/applicationId e o `.MainActivity` do
 * Manifest). Recebe arquivos abertos pelo "Abrir com" do sistema (PDF/KML) via
 * ACTION_VIEW / ACTION_SEND, copia o stream content:// para o cache do app e
 * entrega o caminho ao Flutter pelo canal `agrogeo_brasil_app/incoming_files`.
 *
 * NÃO mexer no MainActivity morto (com.example...) — dívida técnica separada.
 */
class MainActivity : FlutterActivity() {
    private val channelName = "agrogeo_brasil_app/incoming_files"
    private var channel: MethodChannel? = null
    private var pendingFilePath: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        channel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialFile" -> {
                    result.success(pendingFilePath)
                    pendingFilePath = null
                }
                else -> result.notImplemented()
            }
        }
        // Cold start: o intent que abriu a Activity. O Flutter chama
        // getInitialFile quando estiver pronto.
        pendingFilePath = extractFilePath(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val path = extractFilePath(intent) ?: return
        // App já aberto (warm): entrega direto; se o canal ainda não existe,
        // guarda para o getInitialFile.
        val ch = channel
        if (ch != null) {
            ch.invokeMethod("onFile", path)
        } else {
            pendingFilePath = path
        }
    }

    private fun extractFilePath(intent: Intent?): String? {
        if (intent == null) return null
        val uri: Uri? = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            else -> null
        }
        if (uri == null) return null
        return copyUriToCache(uri, intent.type)
    }

    /** Copia o conteúdo do URI para `cache/incoming/<nome>` e devolve o path. */
    private fun copyUriToCache(uri: Uri, mimeType: String?): String? {
        return try {
            val rawName = displayName(uri) ?: "import_${System.currentTimeMillis()}"
            // O WhatsApp entrega content:// opaco e às vezes nome SEM extensão.
            // Garante .pdf/.kml a partir do mimeType para o roteador classificar.
            val name = sanitize(ensureExtension(rawName, mimeType))
            val dir = File(cacheDir, "incoming").apply { mkdirs() }
            val dest = File(dir, name)
            val copied = contentResolver.openInputStream(uri)?.use { input ->
                dest.outputStream().use { output -> input.copyTo(output) }
                true
            } ?: false
            if (copied) dest.absolutePath else null
        } catch (e: Exception) {
            null
        }
    }

    private fun displayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        var name: String? = null
        try {
            contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0 && c.moveToFirst()) name = c.getString(idx)
            }
        } catch (e: Exception) {
            // Sem nome: usa fallback no chamador.
        }
        return name
    }

    /** Acrescenta .pdf/.kml derivado do mimeType se o nome não tiver extensão
     *  reconhecida. Para octet-stream (KML do WhatsApp) deixa como está — o
     *  sniffing de conteúdo no Dart cobre. */
    private fun ensureExtension(name: String, mimeType: String?): String {
        val lower = name.lowercase()
        if (lower.endsWith(".pdf") || lower.endsWith(".kml")) return name
        val ext = when (mimeType) {
            "application/pdf" -> ".pdf"
            "application/vnd.google-earth.kml+xml" -> ".kml"
            else -> ""
        }
        return if (ext.isEmpty()) name else "$name$ext"
    }

    private fun sanitize(name: String): String =
        name.replace(Regex("[^A-Za-z0-9._-]"), "_")
}
