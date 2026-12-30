package dev.swiftcrossui.androidbackend

import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.security.DigestInputStream
import java.security.MessageDigest

// The staged-save copy used by both explicit saves and FileObserver notifications.
// No Android dependencies: the same implementation is exercised by JVM regression tests.
//
// A document provider offers no "replace in one step": opening the document for writing empties it.
// So what the document holds is copied aside first (`openCurrent`), and put back when the write
// fails. If it cannot be put back either, the copy is kept and the error says where.
//
// 明確存檔與 FileObserver 共用的代用檔複製；不依賴 Android，可直接以 JVM 測試。
// 文件 provider 沒有「一步取代」:為寫入而開啟文件就會清空它。因此先把文件的內容另外複製一份(`openCurrent`),寫入失敗時放回去。
// 若連放回去都失敗，就保留那份複製，並在錯誤中說明位置。
internal class StagedFileCopy(
    private val file: File,
    private val openCurrent: () -> InputStream? = { null },
    private val openOutput: () -> OutputStream?,
) {
    private var copied: ByteArray? = null

    @Synchronized
    fun copy(force: Boolean = false) {
        if (!force) {
            val current = sha256()
            if (copied?.contentEquals(current) == true) return
        }
        val backup = File(file.parentFile, ".before-${System.nanoTime()}")
        // Without a copy of the old contents nothing is written. 沒有舊內容的複製就不寫入。
        val hasBackup =
            openCurrent()?.use { input ->
                backup.outputStream().use { input.copyTo(it, CHUNK_BYTES) }
                true
            } ?: false
        var isOpen = false
        val digest = MessageDigest.getInstance("SHA-256")
        try {
            val output = openOutput() ?: throw IOException("could not open document for writing")
            isOpen = true
            output.use { sink ->
                DigestInputStream(file.inputStream(), digest).use { input ->
                    input.copyTo(sink, CHUNK_BYTES)
                }
            }
        } catch (error: Exception) {
            if (hasBackup && isOpen) putBack(backup, error)
            backup.delete()
            throw error
        }
        backup.delete()
        // Publish the mark only after both streams close successfully.
        // 兩個串流都成功關閉後，才記為已複製。
        copied = digest.digest()
    }

    private fun putBack(backup: File, reason: Exception) {
        try {
            val output = openOutput() ?: throw IOException("could not open document for writing")
            output.use { sink -> backup.inputStream().use { it.copyTo(sink, CHUNK_BYTES) } }
        } catch (second: Exception) {
            throw IOException("$reason; what the document held is kept at $backup ($second)", reason)
        }
    }

    private fun sha256(): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(CHUNK_BYTES)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                digest.update(buffer, 0, count)
            }
        }
        return digest.digest()
    }

    private companion object {
        const val CHUNK_BYTES = 1 shl 16
    }
}
