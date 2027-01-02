package com.vnidrop.app

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class PreferredDeviceNameTest {
	@Test
	fun usesTheNameTheUserSetInSystemSettings() {
		assertEquals("Ana’s Pixel", preferredDeviceName(userSet = " Ana’s Pixel ", manufacturer = "Google", model = "Pixel 9"))
	}

	@Test
	fun fallsBackToBrandAndModelInsteadOfTheHardwareCodeName() {
		assertEquals("Google Pixel 9", preferredDeviceName(userSet = null, manufacturer = "google", model = "Pixel 9"))
	}

	@Test
	fun doesNotRepeatABrandTheModelAlreadyNames() {
		assertEquals("Samsung Galaxy S25", preferredDeviceName(userSet = "", manufacturer = "samsung", model = "Samsung Galaxy S25"))
	}

	@Test
	fun returnsNothingWithoutAModel() {
		assertNull(preferredDeviceName(userSet = null, manufacturer = "Google", model = " "))
	}
}
