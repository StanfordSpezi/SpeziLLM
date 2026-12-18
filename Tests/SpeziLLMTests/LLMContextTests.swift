//
// This source file is part of the Stanford Spezi open source project
//
// SPDX-FileCopyrightText: 2026 Stanford University and the project authors (see CONTRIBUTORS.md)
//
// SPDX-License-Identifier: MIT
//

import SpeziLLM
import Testing


@Suite("LLM context")
@MainActor
struct LLMContextTests {
    @Test("System messages preserve insertion order and support explicit placement at the end")
    func systemMessageOrder() {
        var context: LLMContext = []
        context.append(userInput: "Question")
        context.append(systemMessage: "First")
        context.append(systemMessage: "Second")
        context.append(systemMessage: "Last", insertAtStart: false)

        #expect(context.map(\.role) == [.system, .system, .user, .system])
        #expect(context.map(\.content) == ["First", "Second", "Question", "Last"])
    }

    @Test("Streaming preserves the identity and timestamp of the assistant message")
    func assistantStreaming() throws {
        var context: LLMContext = []
        context.append(userInput: "Question")
        context.append(assistantOutput: "Hello")
        let first = try #require(context.last)
        #expect(!first.complete)

        context.append(assistantOutput: " world")
        #expect(context.last?.content == "Hello world")
        context.completeAssistantStreaming()

        #expect(context.count == 2)
        #expect(context.last == LLMContextEntity(role: .assistant(), content: "Hello world", id: first.id, date: first.date))
    }

    @Test("Overwrite replaces only the current assistant text")
    func overwriteAssistant() {
        var context: LLMContext = []
        context.append(userInput: "Question")
        context.append(assistantOutput: "Draft")
        context.append(assistantOutput: "Final", complete: true, overwrite: true)

        #expect(context.map(\.content) == ["Question", "Final"])
        #expect(context.last?.complete == true)
    }

    @Test("Tool calls and results stay separate from streamed assistant text")
    func toolMessages() {
        var context: LLMContext = []
        let call = LLMContextEntity.ToolCall(id: "call-1", name: "lookup", arguments: "{}")
        context.append(functionCalls: [call])
        let original = context
        context.completeAssistantStreaming()
        #expect(context == original)
        context.append(assistantOutput: "Checking", complete: true)
        #expect(context.first == original.first)

        context.append(forFunction: call.name, withID: call.id, response: "Found")
        context.append(assistantOutput: "Done")
        context.completeAssistantStreaming()

        let roles: [LLMContextEntity.Role] = [
            .assistant(toolCalls: [call]), .assistant(), .tool(id: call.id, name: call.name), .assistant()
        ]
        #expect(context.map(\.role) == roles)
        #expect(context.map(\.content) == ["", "Checking", "Found", "Done"])
    }
}
