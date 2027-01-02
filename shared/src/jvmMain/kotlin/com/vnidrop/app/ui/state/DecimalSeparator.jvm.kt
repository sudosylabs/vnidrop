package com.vnidrop.app.ui.state

import java.text.DecimalFormatSymbols

internal actual fun platformDecimalSeparator(): Char = DecimalFormatSymbols.getInstance().decimalSeparator
