package com.vnidrop.app.feature.transfers

import com.vnidrop.app.core.ShareAccessPolicy
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.icons.AppIcon
import kotlin.test.Test
import kotlin.test.assertEquals

class TransferGlyphTest {
	@Test
	fun rowGlyphFollowsTheFileTypeAndFoldersWinForManyFiles() {
		assertEquals(AppIcon.FilePdf, transferGlyph(transfer(1UL), "Invoice 0423.PDF"))
		assertEquals(AppIcon.FileZip, transferGlyph(transfer(1UL), "Brand assets.zip"))
		assertEquals(AppIcon.Image, transferGlyph(transfer(1UL), "Holiday.jpeg"))
		assertEquals(AppIcon.FileFilled, transferGlyph(transfer(1UL), "notes"))
		assertEquals(AppIcon.FolderFilled, transferGlyph(transfer(3UL), "Invoice.pdf"))
	}

	private fun transfer(fileCount: ULong) = Transfer(
		localId = "local",
		transferId = 1UL,
		direction = TransferDirection.Send,
		status = TransferStatus.Sharing,
		peerId = null,
		transferName = "Transfer",
		contentHash = null,
		fileCount = fileCount,
		totalSize = 10UL,
		ticket = null,
		accessPolicy = ShareAccessPolicy.RequireApproval,
		createdAt = 1L,
		updatedAt = 1L,
	)
}
