package com.litedl.app

import java.io.File
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ApkChecksumTest {
    @get:Rule
    val tempFolder = TemporaryFolder()

    companion object {
        // printf 'litedl' | sha256sum
        private const val DIGEST_OF_LITEDL =
            "a047e65e34c641c55303062b9332b6e79d0e4d55d43fda7f94a9198f55a40ddc"
    }

    @Test
    fun matchesSha256IgnoringCaseAndSurroundingWhitespace() {
        val file = tempFolder.newFile("LiteDL.apk")
        file.writeText("litedl")

        assertTrue(ApkChecksum.matches(file, DIGEST_OF_LITEDL))
        assertTrue(ApkChecksum.matches(file, DIGEST_OF_LITEDL.uppercase()))
        assertTrue(ApkChecksum.matches(file, "  $DIGEST_OF_LITEDL \n"))
    }

    @Test
    fun rejectsMismatchedOrBlankDigest() {
        val file = tempFolder.newFile("LiteDL.apk")
        file.writeText("litedl")

        assertFalse(ApkChecksum.matches(file, "deadbeef"))
        assertFalse(ApkChecksum.matches(file, ""))
        assertFalse(ApkChecksum.matches(file, "   "))
    }

    @Test
    fun rejectsMissingFile() {
        val missing = File(tempFolder.root, "missing.apk")
        assertFalse(ApkChecksum.matches(missing, DIGEST_OF_LITEDL))
    }
}
