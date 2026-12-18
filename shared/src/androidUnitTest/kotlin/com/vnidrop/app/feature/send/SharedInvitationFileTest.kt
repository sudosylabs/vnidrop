package com.vnidrop.app.feature.send

import java.io.File
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals

class SharedInvitationFileTest {
	@Test
	fun sameNamedTransfersKeepSeparateInvitationFiles() {
		val root = Files.createTempDirectory("invitations").toFile()
		val first = writeSharedInvitation(root, "Site notes", "first-ticket")
		val second = writeSharedInvitation(root, "Site notes", "second-ticket")

		assertEquals("Site notes.vnd", first.name)
		assertEquals(first.name, second.name, "the recipient still sees the transfer's name")
		assertNotEquals(first.canonicalPath, second.canonicalPath)
		assertEquals("first-ticket", first.readText(), "the second share must not rewrite the first")
		assertEquals("second-ticket", second.readText())
		root.deleteRecursively()
	}

	@Test
	fun invitationsFromEarlierDaysAreRemoved() {
		val root = Files.createTempDirectory("invitations").toFile()
		val now = System.currentTimeMillis()
		val old = writeSharedInvitation(root, "Market day", "old-ticket", now)
		old.parentFile.setLastModified(now - 2L * 24 * 60 * 60 * 1000)
		val legacy = File(root, "Invoice sample.vnd").apply {
			writeText("legacy-ticket")
			setLastModified(now - 2L * 24 * 60 * 60 * 1000)
		}

		val fresh = writeSharedInvitation(root, "Market day", "new-ticket", now)

		assertFalse(old.exists())
		assertFalse(legacy.exists())
		assertEquals("new-ticket", fresh.readText())
		root.deleteRecursively()
	}
}
