# OpenCode

将 [OpenCode](https://opencode.ai) 连接到 go-llm-proxy，即可使用你的自托管或第三方模型作为后端。

## 快速开始

使用内置配置生成器（`--serve-config-generator`）。在下拉框中选择 **OpenCode**，为 Build 和 Plan agent 选择模型，然后生成一个 `opencode.json` 配置文件。

## 工作原理

OpenCode 使用 provider 插件（`@ai-sdk/openai-compatible` 和 `@ai-sdk/anthropic`）。代理会被配置成一个自定义 provider，并设置合适的 base URL。OpenCode 支持同时使用多个 provider，因此基于 OpenAI 协议和 Anthropic 协议的模型可以共存。

## 配置文件

将其保存到项目根目录的 `opencode.json`，或全局位置 `~/.config/opencode/opencode.json`：

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "go-llm-proxy": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "go-llm-proxy (OpenAI)",
      "options": {
        "baseURL": "https://your-proxy.example.com/v1",
        "apiKey": "your-proxy-api-key"
      },
      "models": {
        "MiniMax-M2.5": { "name": "MiniMax M2.5" },
        "qwen-3.5": { "name": "Qwen 3.5" }
      }
    },
    "go-llm-proxy-ant": {
      "npm": "@ai-sdk/anthropic",
      "name": "go-llm-proxy (Anthropic)",
      "options": {
        "baseURL": "https://your-proxy.example.com/anthropic/v1",
        "apiKey": "your-proxy-api-key"
      },
      "models": {
        "claude-sonnet-4-20250514": { "name": "Claude Sonnet 4" }
      }
    }
  },
  "model": "go-llm-proxy/MiniMax-M2.5",
  "small_model": "go-llm-proxy/MiniMax-M2.5",
  "agent": {
    "build": {
      "model": "go-llm-proxy/MiniMax-M2.5",
      "description": "Coding agent"
    },
    "plan": {
      "model": "go-llm-proxy/qwen-3.5",
      "description": "Planning agent"
    }
  }
}
```

## 关键配置项

| 字段 | 作用 |
|---|---|
| `provider.*.options.baseURL` | 代理地址——OpenAI 模型使用 `/v1`，Anthropic 模型使用 `/anthropic/v1` |
| `provider.*.options.apiKey` | 你的代理 API key |
| `model` | 默认模型（需要带上 provider 前缀） |
| `agent.build.model` | coding agent 使用的模型 |
| `agent.plan.model` | planning agent 使用的模型 |

## 双协议支持

如果你的代理同时挂了 OpenAI 和 Anthropic 后端，配置生成器会自动创建两个 provider：

- **`go-llm-proxy`** —— 给 OpenAI-compatible 模型使用（基于 `@ai-sdk/openai-compatible`，base URL 为 `/v1`）
- **`go-llm-proxy-ant`** —— 给 Anthropic-compatible 模型使用（基于 `@ai-sdk/anthropic`，base URL 为 `/anthropic/v1`）

模型会根据协议自动分到对应的 provider 中。

## 网页搜索

配置生成器可以选择性地把 [Tavily](https://tavily.com/) 加成一个远程 MCP server：

```json
{
  "mcp": {
    "tavily": {
      "type": "remote",
      "url": "https://mcp.tavily.com/mcp",
      "headers": { "Authorization": "Bearer tvly-your-key" },
      "enabled": true
    }
  }
}
```

## Agent 选择

OpenCode 有两个 agent 槽位：

- **Build** —— coding agent，用于编写和修改代码
- **Plan** —— planning agent，用于分析架构和思路

两个槽位可以使用同一个模型，也可以给 Plan 分配更强的模型、给 Build 分配更快的模型。
