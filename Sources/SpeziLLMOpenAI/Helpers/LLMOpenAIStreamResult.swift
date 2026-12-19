//
// This source file is part of the Stanford LLM on FHIR project
//
// SPDX-FileCopyrightText: 2023 Stanford University
//
// SPDX-License-Identifier: MIT
//

import GeneratedOpenAIClient
import OpenAPIRuntime


/// Helper to process the returned stream by the LLM output generation call, especially in regards to the function call and a possible stop reason
package struct LLMOpenAIStreamResult {
    typealias Role = Components.Schemas.ChatCompletionStreamResponseDelta.rolePayload
    typealias FinishReason = Components.Schemas.CreateChatCompletionStreamResponse.choicesPayloadPayload
        .finish_reasonPayload


    package struct FunctionCall {
        var id: String?
        var name: String?
        var arguments: String?
        
        
        package init(name: String? = nil, id: String? = nil, arguments: String? = nil) {
            self.name = name
            self.id = id
            self.arguments = arguments
        }
    }
    
    
    var deltaContent: String?
    var role: Role?
    var finishReason: FinishReason?
    private var functionCallsByIndex: [Int: FunctionCall]

    var functionCall: [FunctionCall] {
        functionCallsByIndex.keys.sorted().compactMap { functionCallsByIndex[$0] }
    }
    
    
    init(deltaContent: String? = nil, role: Role? = nil, finishReason: FinishReason? = nil, functionCall: [FunctionCall] = []) {
        self.deltaContent = deltaContent
        self.role = role
        self.finishReason = finishReason
        self.functionCallsByIndex = Dictionary(uniqueKeysWithValues: functionCall.enumerated().map { ($0.offset, $0.element) })
    }

    mutating func append(choice: Components.Schemas.CreateChatCompletionStreamResponse.choicesPayloadPayload) -> Self {
        deltaContent = choice.delta.content

        if let role = choice.delta.role {
            self.role = role
        }

        if let finishReason = choice.finish_reason {
            self.finishReason = finishReason
        }

        guard let toolCalls = choice.delta.tool_calls else {
            return self
        }

        for toolCall in toolCalls {
            var updatedCall = functionCallsByIndex[toolCall.index] ?? FunctionCall()

            if let functionCallID = toolCall.id {
                updatedCall.id = (updatedCall.id ?? "") + functionCallID
            }

            if let deltaName = toolCall.function?.name {
                updatedCall.name = (updatedCall.name ?? "") + deltaName
            }

            if let deltaArguments = toolCall.function?.arguments {
                updatedCall.arguments = (updatedCall.arguments ?? "") + deltaArguments
            }

            if toolCall.id != nil || toolCall.function?.name != nil || toolCall.function?.arguments != nil {
                functionCallsByIndex[toolCall.index] = updatedCall
            }
        }
        
        return self
    }
}
