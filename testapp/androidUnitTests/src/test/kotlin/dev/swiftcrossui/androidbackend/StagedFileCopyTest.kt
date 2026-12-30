package dev.swiftcrossui.androidbackend

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.OutputStream
import java.nio.file.Files
import org.junit.Assert.*
import org.junit.Test

class StagedFileCopyTest {
    private fun withStagedFile(test: (java.io.File) -> Unit) {
        val file = Files.createTempFile("scui-staged-save", ".txt").toFile()
        try {
            test(file)
        } finally {
            file.delete()
        }
    }

    @Test fun equalLengthAndIdenticalModificationTimeStillCopiesNewBytes() = withStagedFile { file ->
        var document = byteArrayOf()
        var writes = 0
        val copy = StagedFileCopy(file) {
            writes++
            object : ByteArrayOutputStream() {
                override fun close() {
                    document = toByteArray()
                    super.close()
                }
            }
        }
        val timestamp = 1_700_000_000_000L
        for (text in listOf("first", "other", "third")) {
            file.writeText(text)
            assertTrue(file.setLastModified(timestamp))
            assertEquals(timestamp, file.lastModified())
            copy.copy()
            assertEquals(text, document.toString(Charsets.UTF_8))
        }
        assertEquals(3, writes)
        copy.copy()
        assertEquals("Unchanged observer notifications should not copy again", 3, writes)
    }

    @Test fun explicitSaveRestoresAChangedDocumentEvenWithUnchangedSource() = withStagedFile { file ->
        var document = byteArrayOf()
        var writes = 0
        val copy = StagedFileCopy(file) {
            writes++
            object : ByteArrayOutputStream() {
                override fun close() {
                    document = toByteArray()
                    super.close()
                }
            }
        }
        file.writeText("draft")
        copy.copy(force = true)
        document = "external edit".toByteArray()
        copy.copy(force = true)
        assertEquals("draft", document.toString(Charsets.UTF_8))
        assertEquals(2, writes)
        copy.copy()
        assertEquals(2, writes)
    }

    @Test fun failedCopyIsRetriedInsteadOfBeingMarkedCopied() = withStagedFile { file ->
        var fail = true
        val saved = ByteArrayOutputStream()
        val copy = StagedFileCopy(file) {
            if (fail) object : OutputStream() {
                override fun write(value: Int) { throw IOException("disk full") }
            } else saved
        }
        file.writeText("retry this")
        assertThrows(IOException::class.java) { copy.copy() }
        fail = false
        copy.copy()
        assertEquals("retry this", saved.toString("UTF-8"))
    }

    @Test fun aMissingOutputStreamIsAFailureAndCanBeRetried() = withStagedFile { file ->
        var available = false
        val saved = ByteArrayOutputStream()
        val copy = StagedFileCopy(file) { if (available) saved else null }
        file.writeText("retry open")
        assertThrows(IOException::class.java) { copy.copy() }
        available = true
        copy.copy()
        assertEquals("retry open", saved.toString("UTF-8"))
    }

    @Test fun aWriteThatFailsHalfWayPutsTheOldContentsBack() = withStagedFile { file ->
        var document = "the old contents".toByteArray()
        var room = 5
        val copy = StagedFileCopy(
            file,
            openCurrent = { document.inputStream() },
            openOutput = {
                // As "wt" does: opening empties the document. 與 "wt" 相同：開啟就會清空文件。
                document = byteArrayOf()
                object : OutputStream() {
                    override fun write(value: Int) {
                        if (room-- == 0) throw IOException("disk full")
                        document += value.toByte()
                    }
                }
            },
        )
        file.writeText("the new contents")
        assertThrows(IOException::class.java) { copy.copy(force = true) }
        assertEquals("the old contents", document.toString(Charsets.UTF_8))
        val left = file.parentFile!!.listFiles { _, name -> name.startsWith(".before-") }!!
        assertEquals("No copy is left behind", 0, left.size)
        room = 1000
        copy.copy(force = true)
        assertEquals("the new contents", document.toString(Charsets.UTF_8))
    }

    @Test fun copiesLargeFilesInBoundedChunks() = withStagedFile { file ->
        val bytes = ByteArray(3 * 65_536 + 17) { (it % 251).toByte() }
        file.writeBytes(bytes)
        val saved = ByteArrayOutputStream()
        val copy = StagedFileCopy(file) {
            object : OutputStream() {
                override fun write(value: Int) { saved.write(value) }
                override fun write(buffer: ByteArray, offset: Int, length: Int) {
                    assertTrue("A copy must not buffer the entire file", length <= 65_536)
                    saved.write(buffer, offset, length)
                }
            }
        }
        copy.copy()
        assertArrayEquals(bytes, saved.toByteArray())
    }
}
