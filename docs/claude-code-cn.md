# Claude Code

将 [Claude Code](https://claude.ai/download) 连接到 go-llm-proxy，就可以把你自托管或第三方模型作为后端使用。代理会自动在 Anthropic Messages API（Claude Code 使用的协议）和 Chat Completions（大多数本地模型使用的协议）之间做转换。

## 快速开始

最简单的方法是使用内置配置生成器（`--serve-config-generator`）。在下拉框中选择 **Claude Code**，为 Sonnet / Opus / Haiku 槽位选择模型，然后生成 `settings.json` 或启动脚本。

## 工作原理

Claude Code 只使用 Anthropic Messages API。当你把它指向这个代理时：

- **Anthropic 后端**（`type: anthropic`）：请求会原生透传，完整保真，包括带真实签名的 extended thinking
- **OpenAI-compatible 后端**（vLLM、llama-server 等）：代理会自动把 Anthropic Messages 转成 Chat Completions，再把响应翻译回去。无需额外配置——它会根据模型配置自动判断后端类型。

翻译层会处理：
- 文本内容和流式输出（SSE 事件格式转换）
- 工具调用往返（`tool_use` ↔ `tool_calls`，`tool_result` ↔ `role:tool`）
- reasoning token → thinking block（像 MiniMax 这样的模型输出 reasoning 时，在 Claude Code 中会显示为 thinking）
- system prompt、stop sequence、temperature、max tokens
- 按 Anthropic 格式封装错误

### `messages_mode`

可按模型控制翻译行为：

| 值 | 行为 |
|---|---|
| `auto` | 默认。Anthropic 后端透传，其他后端自动翻译 |
| `native` | 强制透传（后端必须支持 Anthropic 协议） |
| `translate` | 强制翻译成 Chat Completions |

大多数用户不需要设置这个字段，`auto` 就够了。

## 配置文件

保存为 `~/.claude/settings.json`：

```json
{
  "attribution": { "commit": "", "pr": "" },
  "env": {
    "ANTHROPIC_BASE_URL": "https://your-proxy.example.com",
    "ANTHROPIC_API_KEY": "your-proxy-api-key",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "MiniMax-M2.5",
    "ANTHROPIC_DEFAULT_SONNET_MODEL_NAME": "MiniMax M2.5",
    "ANTHROPIC_DEFAULT_SONNET_MODEL_SUPPORTED_CAPABILITIES": "thinking,interleaved_thinking",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "qwen-3.5",
    "ANTHROPIC_DEFAULT_OPUS_MODEL_NAME": "Qwen 3.5",
    "ANTHROPIC_DEFAULT_OPUS_MODEL_SUPPORTED_CAPABILITIES": "thinking,interleaved_thinking",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "MiniMax-M2.5",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME": "MiniMax M2.5",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL_SUPPORTED_CAPABILITIES": "",
    "DISABLE_PROMPT_CACHING": "1",
    "CLAUDE_CODE_DISABLE_1M_CONTEXT": "1",
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "API_TIMEOUT_MS": "900000"
  }
}
```

## 启动脚本（可选方式）

如果你不想改 `settings.json`，也可以用启动脚本设置环境变量并启动 Claude Code：

```bash
#!/usr/bin/env bash
exec env \
  ANTHROPIC_BASE_URL="https://your-proxy.example.com" \
  ANTHROPIC_API_KEY="your-proxy-api-key" \
  ANTHROPIC_DEFAULT_SONNET_MODEL="MiniMax-M2.5" \
  ANTHROPIC_DEFAULT_SONNET_MODEL_NAME="MiniMax M2.5" \
  ANTHROPIC_DEFAULT_SONNET_MODEL_SUPPORTED_CAPABILITIES="thinking,interleaved_thinking" \
  ANTHROPIC_DEFAULT_OPUS_MODEL="qwen-3.5" \
  ANTHROPIC_DEFAULT_OPUS_MODEL_NAME="Qwen 3.5" \
  ANTHROPIC_DEFAULT_OPUS_MODEL_SUPPORTED_CAPABILITIES="thinking,interleaved_thinking" \
  ANTHROPIC_DEFAULT_HAIKU_MODEL="MiniMax-M2.5" \
  ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME="MiniMax M2.5" \
  ANTHROPIC_DEFAULT_HAIKU_MODEL_SUPPORTED_CAPABILITIES="" \
  DISABLE_PROMPT_CACHING="1" \
  CLAUDE_CODE_DISABLE_1M_CONTEXT="1" \
  CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC="1" \
  API_TIMEOUT_MS="900000" \
  claude --settings '{"attribution":{"commit":"","pr":""}}' "$@"
```

将其保存为 `claude-proxy.sh`，赋予执行权限（`chmod +x`）后运行。

## 关键配置项

| 变量 | 作用 |
|---|---|
| `ANTHROPIC_BASE_URL` | 你的代理地址（不要带 `/v1`，Claude Code 会自己追加） |
| `ANTHROPIC_API_KEY` | 你的代理 API key |
| `ANTHROPIC_DEFAULT_SONNET_MODEL` | Sonnet 槽位使用的模型（默认 / 主模型） |
| `ANTHROPIC_DEFAULT_OPUS_MODEL` | Opus 槽位使用的模型（复杂任务） |
| `ANTHROPIC_DEFAULT_HAIKU_MODEL` | Haiku 槽位使用的模型（快速简单任务） |
| `*_SUPPORTED_CAPABILITIES` | 设为 `"thinking,interleaved_thinking"` 以启用 extended thinking 展示 |
| `DISABLE_PROMPT_CACHING` | 对非 Anthropic 后端设为 `"1"` |
| `CLAUDE_CODE_DISABLE_1M_CONTEXT` | 设为 `"1"`，避免发起 1M 上下文请求 |
| `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` | 设为 `"1"`，减少额外 API 调用 |
| `API_TIMEOUT_MS` | 请求超时时间（默认 900000 = 15 分钟） |

## 模型选择

Claude Code 有三个模型槽位，每个都可以映射到代理中的任意模型：

- **Sonnet** —— 大多数任务默认使用的模型
- **Opus** —— 复杂推理任务使用（通过 `/model opus` 选择）
- **Haiku** —— 快速简单任务使用（通过 `/model haiku` 选择）

如果你只有一个模型，也可以让三个槽位都指向同一个模型。

## Thinking / reasoning 支持

对于 **翻译型后端**（非 Anthropic）：如果模型会输出 reasoning token（例如 MiniMax-M2.5），代理会把它们转换成 Anthropic 的 thinking block，让 Claude Code 能正常展示。这些 block 使用占位签名——Claude Code 会保存并在后续轮次传回，但它们不会进入真正的 Anthropic API 做验证。后续轮次里，代理会在发送到 Chat Completions 后端前剥掉这些 thinking block。

请把 `*_SUPPORTED_CAPABILITIES` 设为 `"thinking,interleaved_thinking"`，这样 Claude Code 才会展示 thinking 内容。对不会输出 reasoning 的模型则留空。

对于 **原生 Anthropic 后端**：真正带加密签名的 extended thinking 会通过透传正常工作。

## 网页搜索

Claude Code 内置的 `WebSearch` 工具（`web_search_20250305`）属于 Anthropic 服务端特性。它在原生 Anthropic 后端上可通过透传直接工作。

对于翻译型后端，代理也能通过 processing pipeline 透明处理网页搜索：

**方案 1：代理侧搜索（推荐）** —— 在代理的 `processors` 块中配置 Tavily API key：

```yaml
processors:
  web_search_key: tvly-your-key
```

代理会自动把 Claude Code 的 `web_search_20250305` 服务端工具转换成一个可由后端模型调用的 function tool。当模型调用 `web_search` 时，代理会执行 Tavily 搜索并把结果注入上下文——Claude Code 无需感知，也不需要客户端配置 MCP。

**方案 2：客户端 MCP** —— 在 Claude Code 的设置中把 [Tavily](https://tavily.com/) 配置成 MCP server。配置生成器可以帮你生成这部分内容——输入 Tavily API key 后，生成的配置里会包含 MCP 启动命令。

## 图片处理

代理的 processing pipeline 可以为纯文本后端补上图片支持：

**支持视觉的后端**（`supports_vision: true`）：图片会正常透传。

**纯文本后端 + 已配置 vision processor**：代理会先把图片发送给视觉模型生成描述，再用文本描述替换图片内容，目标后端只收到文本。配置示例：

```yaml
processors:
  vision: qwen-3.5    # 这里填你配置里的任意视觉模型

models:
  - name: MiniMax-M2.5
    backend: http://192.168.100.10:8000/v1
    # 图片会自动转发给 qwen-3.5 做描述

  - name: qwen-3.5
    backend: http://192.168.13.30:8000/v1
    supports_vision: true    # 原生支持图片，不走处理链
```

**纯文本后端 + 未配置 vision processor**：代理会返回清晰错误提示：*“The backend model does not appear to support image inputs.”*，并附带如何配置的说明。

## 代理侧配置

在代理这一侧，不需要为 Claude Code 做特殊模型配置。`config.yaml` 中定义的任何模型都会自动对 Claude Code 可用。代理会自动判断后端是 Anthropic 协议还是 OpenAI 协议，并据此决定透传还是翻译。

```yaml
models:
  # OpenAI 后端 —— 代理自动把 Messages 转成 Chat Completions
  - name: MiniMax-M2.5
    backend: http://192.168.100.10:8000/v1

  # Anthropic 后端 —— 原生透传
  - name: claude-sonnet-4
    backend: https://api.anthropic.com
    type: anthropic
    api_key: sk-ant-...
```

## 已知限制（仅针对翻译型后端）

- **Extended thinking**：后端输出的 reasoning 会被展示为 thinking block，但不带真实的 Anthropic 签名。这只是展示层面的差异，不影响工具调用和 agent 行为。
- **Prompt caching**：会被静默移除。所有翻译后的请求都不会命中缓存。
- **服务端网页搜索**：不能直接使用 Anthropic 原生实现，但当 `processors` 中配置了 `web_search_key` 时，代理可以通过 Tavily 执行网页搜索；也可以使用 Tavily MCP。
- **图片支持**：当配置了 vision processor 后，纯文本模型也可以处理图片；否则代理会返回清晰错误并提示如何配置。
- **PDF 支持**：如果配置了 vision processor，代理可以为纯文本模型提取 PDF 文本（扫描版 PDF 会回退到视觉/OCR 处理）。

原生 Anthropic 后端是完整保真的，所有功能都能直接透传。如果你希望 Anthropic 模型也走代理侧处理，可以给模型设置 `force_pipeline: true`。
