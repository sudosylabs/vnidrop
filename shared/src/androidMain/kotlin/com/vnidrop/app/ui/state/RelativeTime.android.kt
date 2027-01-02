package com.vnidrop.app.ui.state

import android.text.format.DateUtils

internal actual fun relativeDayText(epochMillis: Long): String =
	DateUtils.getRelativeTimeSpanString(epochMillis, System.currentTimeMillis(), DateUtils.DAY_IN_MILLIS).toString()
