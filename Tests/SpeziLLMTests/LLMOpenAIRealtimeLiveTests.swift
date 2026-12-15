//
// This source file is part of the Stanford Spezi open source project
//
// SPDX-FileCopyrightText: 2026 Stanford University and the project authors (see CONTRIBUTORS.md)
//
// SPDX-License-Identifier: MIT
//

import Foundation
import GeneratedOpenAIClient
@testable import SpeziLLMOpenAI
@testable import SpeziLLMOpenAIRealtime
import Testing


/// The API token from the environment, or `nil` when there is none to run against.
private let liveToken: String? = {
    let token = ProcessInfo.processInfo.environment["OPENAI_API_TOKEN"]
    return token?.isEmpty == false ? token : nil
}()


private struct RealtimeTestFunction: LLMFunction {
    static let name = "perform_test"
    static let description = "Performs a test and returns the value that proves the function was called"

    func execute() async throws -> String? {
        "The value to return is \"abcdefghijklmnopqrstuvwxyz\""
    }
}


/// Exercises ``LLMOpenAIRealtimeConnection`` against the OpenAI Realtime API itself.
///
/// ``LLMRealtimeClientEventTests`` pins the JSON the target sends; this suite checks that the API accepts it and
/// that the server events the target listens for still arrive under the names it expects. Set `OPENAI_API_TOKEN` to
/// run it; without the token the suite is skipped.
@Suite(
    "OpenAI Realtime (Live)",
    .disabled(if: liveToken == nil, "Set OPENAI_API_TOKEN to run the live Realtime tests"),
    .timeLimit(.minutes(1))
)
struct LLMOpenAIRealtimeLiveTests {
    private typealias ResponseCreate = Components.Schemas.RealtimeClientEventResponseCreate
    private typealias InputAudioBufferAppend = Components.Schemas.RealtimeClientEventInputAudioBufferAppend

    /// What a response produced, collected from the connection's events.
    private struct Response {
        var audioBytes = 0
        var transcriptDeltas = ""
        var transcript: String?
        var userTranscript: String?
        var functionCall: LLMOpenAIStreamResult.FunctionCall?
    }

    static let model = LLMOpenAIRealtimeParameters.ModelType.gptRealtime2_1Mini


    private static func open(_ parameters: LLMOpenAIRealtimeParameters, functions: Bool = false) async throws -> LLMOpenAIRealtimeConnection {
        let schema = if functions {
            LLMOpenAIRealtimeSchema(parameters: parameters) { RealtimeTestFunction() }
        } else {
            LLMOpenAIRealtimeSchema(parameters: parameters)
        }
        let connection = LLMOpenAIRealtimeConnection()
        // Returns once the API has answered the session update with `session.updated`, and throws on an `error` event.
        try await connection.open(token: try #require(liveToken), schema: schema)
        return connection
    }

    /// Collects events until the assistant's transcript is done, or, with `untilFunctionCall`, until a function call is requested.
    ///
    /// Current models often speak a short preamble ("let me check that") before calling a function in the same response.
    private static func collect(
        from events: AsyncThrowingStream<LLMRealtimeAudioEvent, any Error>,
        untilFunctionCall: Bool = false
    ) async throws -> Response {
        var response = Response()
        for try await event in events {
            switch event {
            case let .audioDelta(data):
                response.audioBytes += data.count
            case let .assistantTranscriptDelta(delta):
                response.transcriptDeltas += delta
            case let .assistantTranscriptDone(transcript):
                response.transcript = transcript
                if !untilFunctionCall {
                    return response
                }
            case let .userTranscriptDone(done):
                response.userTranscript = done.transcript
            case let .functionCallRequested(call):
                response.functionCall = call
                return response
            default:
                break
            }
        }
        return response
    }

    private static func sendUserText(_ text: String, on connection: LLMOpenAIRealtimeConnection) async throws {
        try await connection.sendMessage(LLMRealtimeConversationItemCreateEvent(item: .userMessage(text: text)))
        try await connection.sendMessage(ResponseCreate(_type: .response_period_create))
    }


    #if os(macOS)
    /// Speaks `text` with the system voice into 24 kHz, 16-bit, mono little-endian PCM, the format the target sends.
    private static func speech(_ text: String) throws -> Data {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let aiff = directory.appending(path: "speech.aiff")
        let pcm = directory.appending(path: "speech.wav")

        try run("/usr/bin/say", "-o", aiff.path, text)
        try run("/usr/bin/afconvert", "-f", "WAVE", "-d", "LEI16@24000", "-c", "1", aiff.path, pcm.path)
        // The samples follow the "data" chunk's 4-byte size; `afconvert` can write other chunks before it.
        let wave = try Data(contentsOf: pcm)
        let marker = Data("data".utf8)
        let range = try #require(wave.range(of: marker))
        return wave[(range.upperBound + 4)...]
    }

    private static func run(_ executable: String, _ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(filePath: executable)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0, "\(executable) failed")
    }
    #endif


    @Test("A text turn is answered with audio and a transcript")
    func textTurn() async throws {
        let connection = try await Self.open(.init(modelType: Self.model, turnDetectionSettings: nil, voice: .marin))
        defer { Task { await connection.cancel() } }

        let events = await connection.events()
        try await Self.sendUserText("Reply with exactly the word: ok", on: connection)
        let response = try await Self.collect(from: events)

        #expect(response.audioBytes > 0)
        let transcript = try #require(response.transcript)
        #expect(transcript.lowercased().contains("ok"))
        #expect(response.transcriptDeltas == transcript)
    }

    @Test("A function call round trip reaches the model")
    func functionCall() async throws {
        let connection = try await Self.open(.init(modelType: Self.model, turnDetectionSettings: nil), functions: true)
        defer { Task { await connection.cancel() } }

        let events = await connection.events()
        try await Self.sendUserText("Call the perform_test function and tell me the value it returns.", on: connection)
        let request = try await Self.collect(from: events, untilFunctionCall: true)
        let call = try #require(request.functionCall)
        #expect(call.name == RealtimeTestFunction.name)

        let output = try #require(try await RealtimeTestFunction().execute())
        try await connection.sendMessage(LLMRealtimeConversationItemCreateEvent(
            item: .functionCallOutput(callId: try #require(call.id), output: output)
        ))
        try await connection.sendMessage(ResponseCreate(_type: .response_period_create))
        let response = try await Self.collect(from: events)
        #expect(try #require(response.transcript).contains("abcdefghijklmnopqrstuvwxyz"))
    }

    #if os(macOS)
    @Test("Spoken input is detected, transcribed, and answered")
    func spokenTurn() async throws {
        let audio = try Self.speech("What is two plus two?")
        let connection = try await Self.open(.init(modelType: Self.model, transcriptionSettings: .default))
        defer { Task { await connection.cancel() } }

        let events = await connection.events()
        // A second of silence after the question lets server voice activity detection end the turn.
        let silence = Data(count: 24_000 * 2)
        for chunk in (audio + silence).chunks(ofCount: 24_000) {
            try await connection.sendMessage(InputAudioBufferAppend(
                _type: .input_audio_buffer_period_append,
                audio: Data(chunk).base64EncodedString()
            ))
        }

        let response = try await Self.collect(from: events)
        #expect(response.audioBytes > 0)
        #expect(try #require(response.transcript).contains(/4|four/.ignoresCase()))
        // The input transcription can arrive after the answer has started; only check it when it has.
        if let userTranscript = response.userTranscript {
            #expect(userTranscript.contains(/2|two/.ignoresCase()), "Transcribed as: \(userTranscript)")
        }
    }
    #endif
}


extension Data {
    fileprivate func chunks(ofCount count: Int) -> [Data] {
        stride(from: startIndex, to: endIndex, by: count).map { self[$0..<Swift.min($0 + count, endIndex)] }
    }
}
