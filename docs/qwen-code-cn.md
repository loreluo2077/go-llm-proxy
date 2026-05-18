# Qwen Code

将 [Qwen Code](https://github.com/QwenLM/qwen-code) 连接到 go-llm-proxy，即可使用你的自托管或第三方模型作为后端。

## 快速开始

使用内置配置生成器（`--serve-config-generator`）。在下拉框中选择 **Qwen Code**，选一个默认模型以及若干附加模型，然后生成 `settings.json` 配置文件。

## 工作原理

Qwen Code 支持多个模型提供方，并且同时支持 OpenAI 和 Anthropic 两种协议。代理会作为一个 provider 被配置进去，每个模型对应一项 provider 配置。Qwen Code 提供 `/model` 命令，允许用户在运行时切换可用模型。

## 配置文件

保存为 `~/.qwen/settings.json`：

```json
{
  "$version": 3,
  "model": { "name": "MiniMax-M2.5" },
  "security": { "auth": { "selectedType": "openai" } },
  "modelProviders": {
    "openai": [
      {
        "id": "MiniMax-M2.5",
        "name": "MiniMax M2.5",
        "envKey": "PROXY_API_KEY",
        "baseUrl": "https://your-proxy.example.com/v1",
        "generationConfig": { "timeout": 300000, "maxRetries": 1 }
      },
      {
        "id": "qwen-3.5",
        "name": "Qwen 3.5",
        "envKey": "PROXY_API_KEY",
        "baseUrl": "https://your-proxy.example.com/v1",
        "generationConfig": { "timeout": 300000, "maxRetries": 1 }
      }
    ],
    "anthropic": [
      {
        "id": "claude-sonnet-4-20250514",
        "name": "Claude Sonnet 4",
        "envKey": "PROXY_API_KEY",
        "baseUrl": "https://your-proxy.example.com/anthropic",
        "generationConfig": { "timeout": 300000, "maxRetries": 1 }
      }
    ]
  },
  "env": {
    "PROXY_API_KEY": "your-proxy-api-key"
  }
}
```

## 关键配置项

| 字段 | 作用 |
|---|---|
| `model.name` | 启动时使用的默认模型 |
| `security.auth.selectedType` | 默认模型使用的认证协议（`"openai"` 或 `"anthropic"`） |
| `modelProviders.openai[]` | 使用 OpenAI 协议的模型（`baseUrl` 以 `/v1` 结尾） |
| `modelProviders.anthropic[]` | 使用 Anthropic 协议的模型（`baseUrl` 以 `/anthropic` 结尾） |
| `env.PROXY_API_KEY` | 你的代理 API key（每个模型通过 `envKey` 引用） |

## 双协议支持

模型会按协议分组：

- **OpenAI 模型** 放在 `modelProviders.openai` 中，`baseUrl` 指向 `/v1`
- **Anthropic 模型** 放在 `modelProviders.anthropic` 中，`baseUrl` 指向 `/anthropic`

配置生成器会根据每个模型的协议自动完成这件事。

## 切换模型

启动 Qwen Code 后，可以使用 `/model` 命令在运行时切换配置好的模型。所有列在 `modelProviders` 中的模型都会出现在可选列表里。

## 网页搜索

配置生成器可以选择性地加上 [Tavily](https://tavily.com/) 网页搜索配置：

```json
{
  "webSearch": {
    "provider": [{ "type": "tavily", "apiKey": "tvly-your-key" }],
    "default": "tavily"
  }
}
```

## 安装

### macOS / Linux

```bash
mkdir -p ~/.qwen
# 把生成的 settings.json 保存到 ~/.qwen/settings.json
```

### Windows

```text
mkdir %USERPROFILE%\.qwen
REM 把生成的 settings.json 保存到 %USERPROFILE%\.qwen\settings.json
```
