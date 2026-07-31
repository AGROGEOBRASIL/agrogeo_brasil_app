package br.com.agrogeo.agrogeo_brasil_app

import android.content.ContentValues
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException

/**
 * MainActivity ativa (casa com namespace/applicationId e o `.MainActivity` do
 * Manifest). Dois canais:
 *
 * 1. `agrogeo_brasil_app/incoming_files` — arquivos abertos pelo "Abrir com"
 *    do sistema (PDF/KML) via ACTION_VIEW / ACTION_SEND: copia o stream
 *    content:// para o cache do app e entrega o caminho ao Flutter.
 *
 * 2. `agrogeo_brasil_app/downloads` — salvar/abrir PDFs em Downloads
 *    (MediaStore no Android 10+; escrita direta até o 9). A implementação
 *    morava no MainActivity NÃO carregado (com.example.agrogeo_brasil_app_main)
 *    e por isso o canal ficava morto em produção — movida para cá no Prompt 2.
 */
class MainActivity : FlutterActivity() {
    private val incomingChannelName = "agrogeo_brasil_app/incoming_files"
    private val downloadsChannelName = "agrogeo_brasil_app/downloads"

    private var incomingChannel: MethodChannel? = null
    private var pendingFilePath: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // ---------------- Canal 1: arquivos recebidos ("Abrir com") --------
        incomingChannel =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, incomingChannelName)
        incomingChannel!!.setMethodCallHandler { call, result ->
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

        // ---------------- Canal 2: downloads (MediaStore) -------------------
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, downloadsChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAndroidApiLevel" -> result.success(Build.VERSION.SDK_INT)
                    "saveToDownloads" -> {
                        val fileName = call.argument<String>("fileName")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (fileName != null && bytes != null) {
                            try {
                                val savedPath = saveToDownloads(fileName, bytes)
                                if (savedPath != null) {
                                    result.success(savedPath)
                                } else {
                                    result.error("SAVE_ERROR", "Erro ao salvar arquivo", null)
                                }
                            } catch (e: Exception) {
                                result.error("SAVE_ERROR", "Erro ao salvar arquivo: ${e.message}", null)
                            }
                        } else {
                            result.error("INVALID_ARGUMENTS", "Nome do arquivo ou bytes inválidos", null)
                        }
                    }
                    "saveAndOpenPdf" -> {
                        val fileName = call.argument<String>("fileName")
                        val bytes = call.argument<ByteArray>("bytes")
                        if (fileName != null && bytes != null) {
                            try {
                                val savedPath = saveToDownloads(fileName, bytes)
                                if (savedPath != null) {
                                    openPdf(savedPath)
                                    result.success("PDF salvo e aberto com sucesso")
                                } else {
                                    result.error("SAVE_ERROR", "Erro ao salvar PDF", null)
                                }
                            } catch (e: Exception) {
                                result.error("SAVE_ERROR", "Erro ao salvar e abrir PDF: ${e.message}", null)
                            }
                        } else {
                            result.error("INVALID_ARGUMENTS", "Nome do arquivo ou bytes inválidos", null)
                        }
                    }
                    "openPdf" -> {
                        val filePath = call.argument<String>("filePath")
                        if (filePath != null) {
                            try {
                                openPdf(filePath)
                                result.success("PDF aberto com sucesso")
                            } catch (e: Exception) {
                                result.error("OPEN_ERROR", "Erro ao abrir PDF: ${e.message}", null)
                            }
                        } else {
                            result.error("INVALID_ARGUMENTS", "Caminho do arquivo inválido", null)
                        }
                    }
                    "openPdfFromDownloads" -> {
                        val fileName = call.argument<String>("fileName")
                        if (fileName != null) {
                            try {
                                val downloadsDir =
                                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                                openPdf("${downloadsDir.absolutePath}/$fileName")
                                result.success("PDF aberto com sucesso")
                            } catch (e: Exception) {
                                result.error("OPEN_ERROR", "Erro ao abrir PDF: ${e.message}", null)
                            }
                        } else {
                            result.error("INVALID_ARGUMENTS", "Nome do arquivo inválido", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val path = extractFilePath(intent) ?: return
        // App já aberto (warm): entrega direto; se o canal ainda não existe,
        // guarda para o getInitialFile.
        val ch = incomingChannel
        if (ch != null) {
            ch.invokeMethod("onFile", path)
        } else {
            pendingFilePath = path
        }
    }

    // =====================================================================
    // Canal de downloads
    // =====================================================================

    /** MIME por extensão — MediaStore exige o tipo correto para indexar. */
    private fun mimeFor(fileName: String): String {
        return when (fileName.substringAfterLast('.', "").lowercase()) {
            "pdf" -> "application/pdf"
            "kml" -> "application/vnd.google-earth.kml+xml"
            "png" -> "image/png"
            "jpg", "jpeg" -> "image/jpeg"
            "txt" -> "text/plain"
            else -> "application/octet-stream"
        }
    }

    private fun saveToDownloads(fileName: String, bytes: ByteArray): String? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                // Android 10+ — MediaStore (sem permissão de storage).
                saveUsingMediaStore(fileName, bytes)
            } else {
                // Android 9 e anteriores — escrita direta em Downloads.
                saveDirectly(fileName, bytes)
            }
        } catch (e: Exception) {
            e.printStackTrace()
            null
        }
    }

    private fun saveUsingMediaStore(fileName: String, bytes: ByteArray): String? {
        val resolver = contentResolver
        val contentValues = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeFor(fileName))
            put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }

        val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, contentValues)
            ?: throw IOException("Não foi possível criar o arquivo em Downloads")

        try {
            resolver.openOutputStream(uri)?.use { output ->
                output.write(bytes)
            } ?: throw IOException("Não foi possível escrever o arquivo")

            contentValues.clear()
            contentValues.put(MediaStore.MediaColumns.IS_PENDING, 0)
            resolver.update(uri, contentValues, null, null)
        } catch (e: Exception) {
            // Escrita falhou no meio: remove a entrada pendente para não
            // deixar arquivo fantasma em Downloads.
            try {
                resolver.delete(uri, null, null)
            } catch (_: Exception) {
            }
            throw e
        }

        // Nome repetido: o MediaStore renomeia sozinho ("arquivo (1).pdf").
        // Consulta o nome REAL gravado para devolver o caminho certo ao Dart.
        val nomeReal = queryDisplayName(uri) ?: fileName
        val downloadsDir =
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        return "${downloadsDir.absolutePath}/$nomeReal"
    }

    private fun queryDisplayName(uri: Uri): String? {
        var name: String? = null
        try {
            contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0 && c.moveToFirst()) name = c.getString(idx)
            }
        } catch (_: Exception) {
        }
        return name
    }

    private fun saveDirectly(fileName: String, bytes: ByteArray): String? {
        val downloadsDir =
            Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        if (!downloadsDir.exists()) {
            downloadsDir.mkdirs()
        }

        // Nome repetido: gera "arquivo (1).pdf", "arquivo (2).pdf"...
        var dest = File(downloadsDir, fileName)
        if (dest.exists()) {
            val base = fileName.substringBeforeLast('.', fileName)
            val ext = fileName.substringAfterLast('.', "")
            var i = 1
            while (dest.exists()) {
                val candidato = if (ext.isEmpty()) "$base ($i)" else "$base ($i).$ext"
                dest = File(downloadsDir, candidato)
                i++
            }
        }

        dest.writeBytes(bytes)
        return if (dest.exists()) dest.absolutePath else null
    }

    private fun openPdf(filePath: String) {
        val file = File(filePath)
        if (!file.exists()) {
            throw IOException("Arquivo não encontrado: $filePath")
        }

        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            FileProvider.getUriForFile(
                this,
                "${applicationContext.packageName}.fileprovider",
                file
            )
        } else {
            Uri.fromFile(file)
        }

        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "application/pdf")
            flags = Intent.FLAG_ACTIVITY_NO_HISTORY or Intent.FLAG_GRANT_READ_URI_PERMISSION
        }

        if (intent.resolveActivity(packageManager) != null) {
            startActivity(intent)
        } else {
            startActivity(Intent.createChooser(intent, "Abrir PDF com..."))
        }
    }

    // =====================================================================
    // Canal de arquivos recebidos ("Abrir com")
    // =====================================================================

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
