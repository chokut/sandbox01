//
// vim: tabstop=8 expandtab shiftwidth=4 softtabstop=4 
//

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

export default function (pi: ExtensionAPI) {
    pi.registerProvider("my-api", {
        name: "My Endpoint",
        baseUrl: "http://localhost:8888/v1",
        apiKey: "dummy",
        api: "openai-completions",
        models: [
            {
                //id: "nvidia/nemotron-3.5-super-vl:free",
                //name: "nvidia/nemotron-3.5-super-vl:free",
                id: "baidu/ernie-5.5-flash-preview:free",
                name: "baidu/ernie-5.5-flash-preview:free",
                //id: "particle-ai/particle-1:free",
                //name: "particle-ai/particle-1:free",
                reasoning: true,
                input: ["text"],
                contextWindow: 500000,
                maxTokens: 8192,
                cost: {
                },
            },
        ],
    });
}

//export default async function (pi: any) {
//    const baseUrl = "http://localhost:8888/v1"; // 利用するAPIのベースURL
//    const apiKey = process.env.CUSTOM_API_KEY || "dummy";
//
//    const res = await fetch(`${baseUrl}/models`, {
//        headers: { Authorization: `Bearer ${apiKey}` },
//    });
//    const json = await res.json();
//
//    const models = (json.data ?? []).map((m: any) => ({
//        id: m.id,
//        input: ["text"],
//        reasoning: true,
//        contextWindow: m.context_length ?? 128000,
//        maxTokens: 16384,
//        cost: {
//        },
//    }));
//
//    pi.registerProvider("my-api", {
//        baseUrl,
//        api: "openai-completions",
//        apiKey,
//        models,
//        defaultModel: "nvidia/nemotron-3.5-super-vl:free",
//    });
//}

