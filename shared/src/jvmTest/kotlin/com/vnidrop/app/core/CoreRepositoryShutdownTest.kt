package com.vnidrop.app.core

import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import uniffi.vnidrop.CoreEvent
import uniffi.vnidrop.NoPointer
import uniffi.vnidrop.RuntimeStatus
import uniffi.vnidrop.StoredTransfer
import uniffi.vnidrop.VnidropCore

class CoreRepositoryShutdownTest {
	@Test
	fun coreThatFinishesStartingAfterShutdownIsDisposedInsteadOfKept() =
		assertLateCoreDisposed(reset = false)

	@Test
	fun identityResetThatFinishesAfterShutdownIsDisposedInsteadOfKept() =
		assertLateCoreDisposed(reset = true)

	private fun assertLateCoreDisposed(reset: Boolean) = runBlocking {
		val factoryEntered = CountDownLatch(1)
		val releaseFactory = CountDownLatch(1)
		val startedLate = RecordingCore()
		val repository = CoreRepository(
			coreFactory = CoreFactory { _, _, _, resetRequested ->
				factoryEntered.countDown()
				check(releaseFactory.await(10, TimeUnit.SECONDS)) { "factory was never released" }
				assertEquals(reset, resetRequested)
				startedLate
			},
		)

		val initialization = async(Dispatchers.Default) {
			if (reset) repository.resetUnrecoverableIdentity("/unused", RelaySettings())
			else repository.initialize("/unused", RelaySettings())
		}
		assertTrue(factoryEntered.await(10, TimeUnit.SECONDS), "initialize never reached the core factory")
		repository.shutdown()
		releaseFactory.countDown()

		assertTrue(initialization.await().isFailure)
		assertEquals(listOf("shutdown", "close"), startedLate.lifecycle)
		assertFalse(repository.state.value.isInitialized)
	}

	private class RecordingCore : VnidropCore(NoPointer) {
		val lifecycle = mutableListOf<String>()

		override fun shutdown() {
			lifecycle += "shutdown"
		}

		override fun close() {
			lifecycle += "close"
		}

		override fun status() = RuntimeStatus("endpoint", "addr", 0UL, 0UL)

		override fun listTransfers(): List<StoredTransfer> = emptyList()

		override fun listEvents(transferId: ULong?): List<CoreEvent> = emptyList()
	}
}
