//
// This source file is part of the Stanford Spezi open source project
//
// SPDX-FileCopyrightText: 2026 Stanford University and the project authors (see CONTRIBUTORS.md)
//
// SPDX-License-Identifier: MIT
//

import Foundation
@testable import GeneratedOpenAIClient
@testable import SpeziLLMOpenAI
import Testing


@Suite("OpenAI Tool Call Streaming & Null Parameter Tests")
struct LLMOpenAIToolCallRegressionTests {
    @Test("LLMOpenAIStreamResult accumulates multiple and interleaved tool calls by index")
    func streamResultMultiAndInterleavedToolCalls() {
        var result = LLMOpenAIStreamResult()

        let chunk1 = Components.Schemas.CreateChatCompletionStreamResponse.choicesPayloadPayload(
            delta: .init(
                tool_calls: [
                    .init(index: 0, id: "call_0", function: .init(name: "fn_a", arguments: "{\"a\":")),
                    .init(index: 1, id: "call_1", function: .init(name: "fn_b", arguments: "{\"b\":"))
                ],
                role: .assistant
            ),
            index: 0
        )
        _ = result.append(choice: chunk1)

        let chunk2 = Components.Schemas.CreateChatCompletionStreamResponse.choicesPayloadPayload(
            delta: .init(
                tool_calls: [
                    .init(index: 1, function: .init(arguments: "2}")),
                    .init(index: 0, function: .init(arguments: "1}"))
                ]
            ),
            index: 0
        )
        _ = result.append(choice: chunk2)

        #expect(result.functionCall.count == 2)
        #expect(result.functionCall[0].id == "call_0")
        #expect(result.functionCall[0].name == "fn_a")
        #expect(result.functionCall[0].arguments == "{\"a\":1}")
        #expect(result.functionCall[1].id == "call_1")
        #expect(result.functionCall[1].name == "fn_b")
        #expect(result.functionCall[1].arguments == "{\"b\":2}")
    }

    @Test("LLMFunctionParameterIntermediary encodes null as JSON null")
    func parameterIntermediaryEncodesNull() throws {
        let json = Data(#"{"location": "Stanford", "unit": null}"#.utf8)
        let intermediary = try JSONDecoder().decode(LLMFunctionParameterIntermediary.self, from: json)
        let topLayer = try intermediary.topLayerJSONRepresentation

        let unitData = try #require(topLayer["unit"])
        #expect(String(decoding: unitData, as: UTF8.self) == "null")
        #expect(try JSONDecoder().decode(String?.self, from: unitData) == nil)
    }
}
