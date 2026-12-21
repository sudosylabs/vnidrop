package com.vnidrop.app.feature.transfers

import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.semantics.text
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.feature.send.FileArtwork
import com.vnidrop.app.ui.components.progressTrackColor
import com.vnidrop.app.ui.components.segmentContainerColor
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon

/** A long-press action on a transfer row. */
internal data class TransferRowAction(val label: String, val destructive: Boolean = false, val onClick: () -> Unit)

/**
 * Android list row for both directions: a 40 dp thumbnail or file glyph, the name, one status line
 * and, while bytes move, a flat progress bar (indeterminate when [progress] is null). Actions that do not fit a row live on its page and in the
 * long-press menu.
 */
@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3ExpressiveApi::class, ExperimentalSharedTransitionApi::class)
@Composable
internal fun AndroidTransferRow(
	transfer: Transfer,
	name: String,
	status: String,
	thumbnailBytes: ByteArray?,
	shape: Shape,
	onClick: (() -> Unit)?,
	modifier: Modifier = Modifier,
	showProgress: Boolean = false,
	progress: Float? = null,
	percent: String? = null,
	actions: List<TransferRowAction> = emptyList(),
	leading: (@Composable () -> Unit)? = null,
) {
	val live = transfer.status.isLiveStatus()
	val failed = transfer.status == TransferStatus.Failed
	// Shows the check only when this row watched the transfer finish, not for old history.
	var sawLive by remember(transfer.localId) { mutableStateOf(live) }
	if (live) sawLive = true
	var menuOpen by remember { mutableStateOf(false) }
	Surface(
		modifier = modifier.fillMaxWidth().transferContainer(transfer.transferId),
		shape = shape,
		color = segmentContainerColor,
	) {
		Box {
			Row(
				Modifier.fillMaxWidth()
					.combinedClickable(
						enabled = onClick != null || actions.isNotEmpty(),
						onClick = { (onClick ?: { menuOpen = true })() },
						onLongClick = if (actions.isNotEmpty()) ({ menuOpen = true }) else null,
					)
					.heightIn(min = 72.dp)
					.padding(start = 16.dp, end = 24.dp, top = 8.dp, bottom = 8.dp),
				verticalAlignment = Alignment.CenterVertically,
				horizontalArrangement = Arrangement.spacedBy(16.dp),
			) {
				leading?.invoke()
				TransferThumbnail(transfer, name, thumbnailBytes)
				Column(Modifier.weight(1f)) {
					Text(
						name,
						style = MaterialTheme.typography.bodyLarge,
						color = MaterialTheme.colorScheme.onSurface,
						maxLines = 1,
						overflow = TextOverflow.MiddleEllipsis,
					)
					Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
						val color = if (failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant
						if (failed) PlatformIcon(AppIcon.Error, contentDescription = null, tint = color, modifier = Modifier.size(16.dp))
						Text(
							status,
							modifier = Modifier.weight(1f, fill = false),
							style = MaterialTheme.typography.bodyMedium,
							color = color,
							maxLines = 1,
							overflow = TextOverflow.Ellipsis,
						)
						if (percent != null) AnimatedDigits(percent, MaterialTheme.typography.bodyMedium, color)
					}
					if (showProgress && live) RowProgress(progress)
				}
				AnimatedVisibility(
					visible = sawLive && transfer.status == TransferStatus.Done,
					enter = scaleIn(MaterialTheme.motionScheme.fastSpatialSpec(), initialScale = 0.4f) +
						fadeIn(MaterialTheme.motionScheme.fastEffectsSpec()),
				) {
					PlatformIcon(AppIcon.CheckCircle, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
				}
			}
			DropdownMenu(menuOpen, onDismissRequest = { menuOpen = false }) {
				actions.forEach { action ->
					DropdownMenuItem(
						text = {
							Text(action.label, color = if (action.destructive) MaterialTheme.colorScheme.error else Color.Unspecified)
						},
						onClick = {
							menuOpen = false
							action.onClick()
						},
					)
				}
			}
		}
	}
}

@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
private fun RowProgress(progress: Float?) {
	val modifier = Modifier.fillMaxWidth().padding(top = 8.dp).testTag("transfer-row-progress")
	if (progress == null) {
		LinearProgressIndicator(modifier, color = MaterialTheme.colorScheme.primary, trackColor = progressTrackColor)
	} else {
		val animated by animateFloatAsState(progress, MaterialTheme.motionScheme.defaultSpatialSpec(), label = "row-progress")
		LinearProgressIndicator(
			progress = { animated },
			modifier = modifier,
			color = MaterialTheme.colorScheme.primary,
			trackColor = progressTrackColor,
		)
	}
}

@Composable
private fun TransferThumbnail(transfer: Transfer, name: String, thumbnailBytes: ByteArray?) {
	// Without a preview the glyph sits on a tonal tile, so every row's artwork has the same footprint.
	val tile = if (thumbnailBytes == null) MaterialTheme.colorScheme.secondaryContainer else Color.Transparent
	Box(Modifier.size(40.dp).clip(RoundedCornerShape(8.dp)).background(tile), contentAlignment = Alignment.Center) {
		if (thumbnailBytes != null) {
			FileArtwork(thumbnailBytes, Modifier.fillMaxSize())
		} else {
			val glyph = transferGlyph(transfer, name)
			PlatformIcon(
				glyph,
				contentDescription = null,
				tint = if (glyph == AppIcon.FilePdf) PdfGlyphColor else MaterialTheme.colorScheme.onSecondaryContainer,
				modifier = Modifier.size(24.dp),
			)
		}
	}
}

private val PdfGlyphColor = Color(0xFFC5221F)

internal fun transferGlyph(transfer: Transfer, name: String): AppIcon {
	if (transfer.fileCount > 1UL) return AppIcon.FolderFilled
	return when (name.substringAfterLast('.', "").lowercase()) {
		"pdf" -> AppIcon.FilePdf
		"zip", "7z", "rar", "tar", "gz", "tgz", "xz" -> AppIcon.FileZip
		"png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "bmp" -> AppIcon.Image
		else -> AppIcon.FileFilled
	}
}

/** Only the digits that change move, each sliding up into place. */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun AnimatedDigits(text: String, style: TextStyle, color: Color, modifier: Modifier = Modifier) {
	val spatial = MaterialTheme.motionScheme.defaultSpatialSpec<androidx.compose.ui.unit.IntOffset>()
	val effects = MaterialTheme.motionScheme.defaultEffectsSpec<Float>()
	// Each digit animates on its own, but the value is read once, as a whole.
	Row(modifier.clearAndSetSemantics { this.text = AnnotatedString(text) }) {
		text.forEachIndexed { index, char ->
			AnimatedContent(
				targetState = char,
				transitionSpec = {
					(slideInVertically(spatial) { it * 6 / 10 } + fadeIn(effects)) togetherWith fadeOut(effects)
				},
				label = "digit-$index",
			) { Text(it.toString(), style = style, color = color) }
		}
	}
}

internal fun TransferStatus.isLiveStatus(): Boolean = when (this) {
	TransferStatus.Importing, TransferStatus.Sharing, TransferStatus.Receiving -> true
	TransferStatus.Done, TransferStatus.Failed, TransferStatus.Cancelled, TransferStatus.Stopped -> false
}
