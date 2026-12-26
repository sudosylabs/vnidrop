package com.vnidrop.app.ui.state

/** “today”, “yesterday”, “3 days ago” in the device language, for “Last seen …”. */
internal expect fun relativeDayText(epochMillis: Long): String
