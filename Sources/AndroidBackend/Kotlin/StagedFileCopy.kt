package dev.swiftcrossui.androidbackend

import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.security.DigestInputStream
import java.security.MessageDigest

// The staged-save copy used by both explicit saves and FileObserver notifications.
// No Android dependencies: the same implementation is exercised by JVM regression tests.
// 明確存檔與 FileObserver 共用的代用檔複製；不依賴 Android，可直接以 JVM 測試。
internal class StagedFileCopy(
    private val file: File,
    private val openOutput: () -> OutputStream?,
) {
    private var copied: ByteArray? = null

    @Synchronized
    fun copy(force: Boolean = false) {
        if (!force) {
            val current = sha256()
            if (copied?.contentEquals(current) == true) return
        }
        val output = openOutput() ?: throw IOException("could not open document for writing")
        val digest = MessageDigest.getInstance("SHA-256")
        output.use { sink ->
            DigestInputStream(file.inputStream(), digest).use { input ->
                input.copyTo(sink, CHUNK_BYTES)
            }
        }
        // Publish the mark only after both streams close successfully.
        // 兩個串流都成功關閉後，才記為已複製。
        copied = digest.digest()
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
