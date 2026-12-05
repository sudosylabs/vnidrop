package com.vnidrop.app.feature.transfers

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3ExpressiveApi
import androidx.compose.material3.LinearWavyProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.vnidrop.app.core.Transfer
import com.vnidrop.app.core.TransferDirection
import com.vnidrop.app.core.TransferStatus
import com.vnidrop.app.ui.components.PillTone
import com.vnidrop.app.ui.components.StatusChip
import com.vnidrop.app.ui.components.tonalColors
import com.vnidrop.app.ui.icons.AppIcon
import com.vnidrop.app.ui.icons.PlatformIcon
import com.vnidrop.app.ui.state.TransferProgress
import com.vnidrop.app.ui.state.displayNameForStatus
import com.vnidrop.app.ui.state.formatBytes
import org.jetbrains.compose.resources.pluralStringResource
import org.jetbrains.compose.resources.stringResource
import vnidrop.shared.generated.resources.Res
import vnidrop.shared.generated.resources.format_percent
import vnidrop.shared.generated.resources.transfer_file_count

/**
 * Android list row for both directions. Live transfers show a direction avatar and progress;
 * finished ones show a status avatar and chip.
 */
@OptIn(ExperimentalMaterial3ExpressiveApi::class)
@Composable
internal fun AndroidTransferRow(
	transfer: Transfer,
	name: String,
	progress: TransferProgress?,
	onClick: (() -> Unit)?,
	trailing: (@Composable () -> Unit)? = null,
) {
	val live = transfer.status.isLiveStatus()
	val (tone, icon) = if (live) {
		PillTone.Brand to if (transfer.direction == TransferDirection.Send) AppIcon.Send else AppIcon.Download
	} else {
		transfer.status.rowTone()
	}
	val (avatarBg, avatarFg) = tone.tonalColors()
	val count = transfer.fileCount.toInt()
	val summary = "${pluralStringResource(Res.plurals.transfer_file_count, count, count)} · ${formatBytes(transfer.totalSize)}"
	val meta = if (live && progress != null) {
		listOfNotNull(
			stringResource(progress.label),
			progress.detail,
			progress.progress?.let { stringResource(Res.string.format_percent, (it * 100).toInt()) },
		).joinToString(" · ")
	} else if (live) {
		"$summary · ${displayNameForStatus(transfer.status)}"
	} else {
		summary
	}
	Row(
		Modifier.fillMaxWidth()
			.then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier)
			.heightIn(min = if (live) 72.dp else 64.dp)
			.padding(start = 16.dp, end = if (trailing != null) 4.dp else 16.dp, top = 12.dp, bottom = 12.dp),
		verticalAlignment = Alignment.CenterVertically,
		horizontalArrangement = Arrangement.spacedBy(16.dp),
	) {
		Box(Modifier.size(40.dp).background(avatarBg, CircleShape), contentAlignment = Alignment.Center) {
			PlatformIcon(icon, contentDescription = null, tint = avatarFg, modifier = Modifier.size(20.dp))
		}
		Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
			Text(name, style = MaterialTheme.typography.titleMedium, maxLines = 1, overflow = TextOverflow.MiddleEllipsis)
			Text(meta, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
			if (live && progress != null) {
				val fraction = progress.progress
				if (fraction == null) LinearWavyProgressIndicator(Modifier.fillMaxWidth().padding(top = 4.dp))
				else LinearWavyProgressIndicator(progress = { fraction }, modifier = Modifier.fillMaxWidth().padding(top = 4.dp))
			}
		}
		if (!live) StatusChip(displayNameForStatus(transfer.status), tone = tone)
		trailing?.invoke()
	}
}

internal fun TransferStatus.isLiveStatus(): Boolean = when (this) {
	TransferStatus.Importing, TransferStatus.Sharing, TransferStatus.Receiving -> true
	TransferStatus.Done, TransferStatus.Failed, TransferStatus.Cancelled, TransferStatus.Stopped -> false
}

private fun TransferStatus.rowTone(): Pair<PillTone, AppIcon> = when (this) {
	TransferStatus.Done -> PillTone.Success to AppIcon.Check
	TransferStatus.Failed -> PillTone.Destructive to AppIcon.Close
	TransferStatus.Cancelled, TransferStatus.Stopped -> PillTone.Neutral to AppIcon.StopCircle
	TransferStatus.Importing, TransferStatus.Sharing, TransferStatus.Receiving -> PillTone.Brand to AppIcon.Transfers
}
