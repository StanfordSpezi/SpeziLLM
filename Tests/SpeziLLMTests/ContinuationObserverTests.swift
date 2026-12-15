//
// This source file is part of the Stanford Spezi open source project
//
// SPDX-FileCopyrightText: 2026 Stanford University and the project authors (see CONTRIBUTORS.md)
//
// SPDX-License-Identifier: MIT
//

@testable import SpeziLLM
import Testing


@Suite("Continuation Observer")
struct ContinuationObserverTests {
    private struct GenerationFailure: Error {}

    @Test("Cancelling a session's continuations marks them cancelled")
    func cancelAllMarksCancelled() {
        let (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        let observer = ContinuationObserver(track: continuation)
        let holder = LLMInferenceQueueContinuationHolder()
        _ = holder.add(continuation)

        withExtendedLifetime(stream) {
            #expect(!observer.isCancelled)
            holder.cancelAll()
            #expect(observer.isCancelled)
        }
    }

    @Test("Finishing normally or with another error is not a cancellation")
    func otherTerminationsAreNotCancellation() {
        let (finishedStream, finished) = AsyncThrowingStream<String, any Error>.makeStream()
        let finishedObserver = ContinuationObserver(track: finished)
        let (failedStream, failed) = AsyncThrowingStream<String, any Error>.makeStream()
        let failedObserver = ContinuationObserver(track: failed)

        withExtendedLifetime((finishedStream, failedStream)) {
            finished.finish()
            failed.finish(throwing: GenerationFailure())
            #expect(!finishedObserver.isCancelled)
            #expect(!failedObserver.isCancelled)
        }
    }
}
