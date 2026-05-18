# Codex CLI / Responses API

go-llm-proxy 支持 OpenAI 的 [Codex CLI](https://github.com/openai/codex) 以及所有使用 Responses API（`POST /v1/responses`）的客户端。它既支持原生 Responses API 后端（如 OpenAI、Azure OpenAI），也支持只提供 Chat Completions 的后端（如 vLLM、llama-server 等）。

## 快速开始

最简单的方法是使用内置配置生成器（`--serve-config-generator`）。在 coding assistant 下拉框里选择 **Codex**，选好模型后，它会生成以下两种之一：

- **配置文件** —— 一个保存到 `~/.codex/config.toml` 的 `config.toml`
- **启动命令** —— 一个通过 `codex -c` 覆盖参数的 shell 脚本，无需改动配置文件

![Codex 配置生成器表单](img/config-generator-form.svg)

如果你想手动配置，请看下面的 [手动配置](#手动配置)。

## 工作原理

代理会自动探测每个后端是否原生支持 Responses API：

1. **第一次请求**：代理直接把 Responses API 请求转发给后端。
2. **后端返回 200**：响应透明透传，并把该后端缓存为 native。
3. **后端返回 404**：代理回退到 Chat Completions 翻译模式，并缓存这个判断。之后所有请求都会跳过探测。

这意味着：
- **OpenAI、Azure OpenAI** 以及其他原生后端可以获得完整保真——加密 compaction、内置工具、reasoning token 等都原样透传。
- **vLLM、llama-server、Ollama** 以及其他 Chat Completions 后端会自动进入翻译模式——代理把 Responses API 请求转换成 Chat Completions，再把流式响应翻译回来。

探测是按“后端 URL + endpoint path”维度进行的，因此像支持 `/responses` 但不支持 `/responses/compact` 的后端也能正确处理。探测结果会在代理进程生命周期内缓存。

### `responses_mode`

可以按模型控制代理如何处理 Responses API 请求：

| 值 | 行为 |
|---|---|
| `auto` | 默认。首次请求探测后端，缓存结果；若返回 404 则回退到翻译模式。 |
| `native` | 始终透传，不做翻译。适用于你明确知道支持 `/v1/responses` 的后端。 |
| `translate` | 始终翻译成 Chat Completions，完全跳过探测。 |

```yaml
models:
  # 自动探测（默认 —— 不写 responses_mode 或显式设为 auto）
  - name: qwen-3.5
    backend: http://192.168.13.30:8000/v1

  # 强制翻译（适用于你确定只支持 Chat Completions 的后端）
  - name: MiniMax-M2.5
    backend: http://192.168.100.10:8000/v1
    responses_mode: translate

  # 强制原生透传（适用于 OpenAI 或已知完整支持 Responses API 的后端）
  - name: gpt-4.1
    backend: https://api.openai.com/v1
    responses_mode: native
```

在 `auto` 模式下，第一次请求会多一次探测往返。对你已经确定只支持 Chat Completions 的后端，可设为 `translate`；对你已经确定原生支持 Responses API 的后端，可设为 `native`。

## 翻译细节

对于不支持原生 Responses API 的后端，代理会在两种 API 之间做映射：

### 请求翻译（Responses -> Chat Completions）

| Responses API | Chat Completions |
|---|---|
| `input`（字符串） | 单个 user message |
| `input`（item 数组） | messages 数组（见下） |
| `instructions` | system message（前置） |
| `tools`（function 类型） | 带 `function` 包装的 `tools` |
| `tool_choice` | 原样透传 |
| `max_output_tokens` | `max_completion_tokens` |
| `reasoning.effort` | `reasoning_effort` |
| `text.format` | `response_format` |
| `temperature`、`top_p`、`user` | 原样透传 |

输入 item 类型映射：

| Responses 输入项 | Chat Completions message |
|---|---|
| `{role: "user", content: "..."}` | `{role: "user", content: "..."}` |
| `{role: "developer", content: "..."}` | `{role: "system", content: "..."}` |
| `{type: "message", role: "assistant", content: [...]}` | `{role: "assistant", content: "..."}` |
| `{type: "function_call", call_id, name, arguments}` | 合并到 assistant message 的 `tool_calls` |
| `{type: "function_call_output", call_id, output}` | `{role: "tool", tool_call_id, content}` |
| `{type: "reasoning", ...}` | 丢弃（无对应物） |
| `{type: "compaction", ...}` | 丢弃（无对应物） |

非 function 类型工具定义（如 `web_search_preview`、`code_interpreter` 等）会被丢弃，因为 Chat Completions 后端无法直接执行这些工具。Codex 发送的 `local_shell_call` 和 `custom_tool_call` 属于 function 类型，因此可以正常翻译。

### 响应翻译（Chat Completions -> Responses）

流式响应会逐事件翻译：

| Chat Completions chunk | Responses API event |
|---|---|
| 首个带 `delta.role` 的 chunk | `response.created`、`output_item.added`、`content_part.added` |
| `delta.content` | `response.output_text.delta` |
| `delta.tool_calls[i]` 带 `id` | `response.output_item.added`（function_call） |
| `delta.tool_calls[i].function.arguments` | `response.function_call_arguments.delta` |
| `finish_reason: "stop"` | 各类 `*.done` 事件 + `response.completed` |
| `finish_reason: "tool_calls"` | 工具调用 `*.done` 事件 + `response.completed` |
| `finish_reason: "length"` | `response.incomplete` |
| usage chunk | 合并进 `response.completed` |

非流式响应会被翻译成一个完整 JSON 对象。

## Context compaction

长时间使用 Codex 时，可能会触发 context compaction，用来控制不断增长的会话历史。

**原生后端**：`/v1/responses/compact` 会被直接透传，从而保留 OpenAI 的加密 compaction 格式。

**翻译型后端**：代理会把会话发给后端并附加一个总结提示词，然后将结果返回为“保留的用户消息 + 一条总结 assistant message”。这在功能上类似于 Codex 对非 OpenAI 提供商使用的 inline compaction。

**注意**：如果你使用配置生成器里的自定义 provider 配置（`model_provider = "go-llm-proxy"`），Codex 会自动使用客户端侧 inline compaction，走普通的 `/v1/responses` 端点。代理上的 `/v1/responses/compact` 更像是补充和兜底实现。

## 网页搜索

Codex 内置的 `web_search_preview` 是 OpenAI 服务端工具，对原生 OpenAI 后端可直接使用，但本地模型本身并不支持。

代理可以透明地为本地模型补上网页搜索：

**方案 1：代理侧搜索（推荐）** —— 在代理的 `processors` 块中配置 Tavily API key：

```yaml
processors:
  web_search_key: tvly-your-key
```

代理会自动把 Codex 的 `web_search_preview` 工具转换成 function tool。当后端模型调用 `web_search` 时，代理执行 Tavily 搜索并把结果注入上下文。Codex 最终只看到合成后的响应，无需客户端额外配置；如果代理已经配置了搜索，配置生成器也不会再生成 MCP 设置。

**方案 2：客户端 MCP** —— 对本地 / 代理模型，配置生成器会关闭内置搜索（`web_search = "disabled"`），并可选地配置 [Tavily](https://tavily.com/) MCP server。输入 Tavily API key 后，会生成如下 TOML：

```toml
web_search = "disabled"

[mcp_servers.tavily]
url = "https://mcp.tavily.com/mcp"
bearer_token_env_var = "TAVILY_API_KEY"
```

运行 Codex 前设置环境变量：

```bash
export TAVILY_API_KEY=tvly-your-key
```

## 手动配置

如果你不想使用配置生成器，可手动创建 `~/.codex/config.toml`：

```toml
model = "your-model-name"
model_provider = "go-llm-proxy"
model_reasoning_effort = "medium"
web_search = "disabled"

[model_providers.go-llm-proxy]
name = "Go-LLM-Proxy"
base_url = "http://your-proxy-host:8080/v1"
env_key = "OPENAI_API_KEY"
wire_api = "responses"
```

然后设置你的代理 API key：

```bash
export OPENAI_API_KEY=your-proxy-api-key
```

### 关键字段

| 字段 | 作用 |
|---|---|
| `model_provider` | 必须与 `[model_providers.*]` 中的名称一致 |
| `base_url` | 你的代理地址，且要包含 `/v1` |
| `env_key` | 保存 API key 的环境变量名 |
| `wire_api = "responses"` | 告诉 Codex 使用 Responses API（必需） |
| `model_reasoning_effort` | `"low"`、`"medium"` 或 `"high"` |
| `web_search` | 对非 OpenAI 后端设为 `"disabled"` |

## 上下文窗口

Codex 会根据模型的 context window 大小管理对话历史，并决定何时触发 compaction。代理会在启动时自动从各后端探测这一数值：

- **vLLM 后端**：从 `GET /v1/models` 中读取 `max_model_len`
- **llama-server 后端**：从 `GET /v1/models` 中读取 `meta.n_ctx_train`
- **Anthropic 后端**：从 `GET /v1/models/{model_id}` 中读取 `max_input_tokens`
- **没有 models endpoint 的云 API**（如 MiniMax cloud、Zhipu）：探测失败时会优雅降级，只记录 warning

探测在启动时异步进行，不会阻塞服务。结果会被缓存，并通过代理的 `/v1/models` 接口以 `max_model_len` 字段暴露给客户端。

### 手动覆盖

对于不会报告 context window 的后端，可以在 `config.yaml` 里显式指定：

```yaml
- name: MiniMax-M2.7
  backend: https://api.minimax.io/anthropic
  type: anthropic
  context_window: 1048576   # 1M tokens
```

省略该字段或设为 `0` 表示自动探测；只要是正数，就会跳过后端查询，直接使用你配置的值。

### 配置生成器

Codex 配置生成器里有一个 **Context Window** 下拉框。当所选模型已成功探测出上下文窗口时，会显示类似“Detected: 192K tokens”的提示；如果没有探测到，则会用琥珀色高亮并提示 “Not detected — set manually for best results”，提醒你手动设置。生成的 Codex 配置中会包含 `model_context_window`。

## 已知限制

以下限制只适用于 **翻译型后端**（即 Chat Completions 后端）。对原生透传后端（如 OpenAI、Azure OpenAI，或任何原生支持 `/v1/responses` 的后端），代理是透明的，Responses API 的所有功能都按原样工作。

### 翻译范围

翻译层主要面向 **Codex CLI 和 coding-agent 工作流**：文本生成、函数调用、工具使用。它并不是一个完全覆盖规范的通用 Responses API 适配器。具体来说：

- **非 function 工具会被转换或丢弃。** 当 `processors` 中配置了 `web_search_key` 时，`web_search_preview` 会被转换成代理侧 function tool（代理透明执行 Tavily 搜索，并为 Codex 的原生搜索 UI 产出 `web_search_call` 输出项）。其他服务端工具（如 `code_interpreter`、`file_search`）会被丢弃，因为 Chat Completions 后端无法执行。
- **Reasoning 完整支持。** 后端的 reasoning token（`delta.reasoning`）会被翻译成 Responses API 的 `reasoning` 输出项，并通过 `reasoning_summary_text.delta` 流式事件展现，这样 Codex 仍能显示原生 thinking UI。
- **Compaction 完整支持。** 对 Chat Completions 后端，代理的 `/v1/responses/compact` 会使用总结式回退方案——它与 OpenAI 的加密 compaction 在协议层不完全一致，但在“维持上下文”的功能上是等价的。
- **所有工具调用输出类型都支持。** `function_call_output`、`local_shell_call_output`、`custom_tool_call_output`、`mcp_tool_call_output` 都会被翻译成 Chat Completions 的 `tool` message。
- **部分输入 item 类型会被丢弃。** `compaction`、`tool_search_call`、`tool_search_output`、`web_search_call`、`image_generation_call`、`mcp_list_tools` 等来自历史对话的 item 在翻译时会被跳过，因为它们没有 Chat Completions 对应物。这些通常只会出现在先前的原生 OpenAI 会话历史中，而代理本身不会产出它们，因此实践中影响不大。
- **Assistant content 会被简化。** assistant message 中的结构化 content 数组会被简化为 `output_text` 的拼接文本。其他内容类型（例如 `image_generation_call` 生成的图片）在翻译过程中不会被保留。

### 后端兼容性

翻译后的 Chat Completions 请求会使用标准字段（如 `messages`、`tools`、`stream`、`max_completion_tokens`、`reasoning_effort`、`response_format` 等）。是否兼容，取决于具体后端实现了哪些字段：

- **vLLM** 对 Chat Completions 支持较完整，包括 tool calling、`response_format`、`max_completion_tokens`。新版 vLLM 虽然已暴露 `/v1/responses`，但多轮输入校验未必完全兼容 Codex。**除非你已经做过端到端验证，否则推荐为 vLLM 设置 `responses_mode: translate`。**
- **llama-server**（llama.cpp）支持核心 Chat Completions（`/v1/chat/completions`），但具体功能覆盖取决于版本——旧版本可能没有 `response_format`、`parallel_tool_calls` 或 reasoning 相关字段。请按你的版本测试。
- **Ollama** 支持基础 Chat Completions，tool calling 的支持情况因版本而异。

代理只会在 Codex 客户端实际发送这些字段时才透传可选字段（例如 `response_format` 或 `reasoning_effort`），所以即使后端支持较弱，基础会话仍然能工作。

### 其他限制

- **原生透传时拿不到 token 计数。** Usage logging 对透传请求只能记录请求 / 响应字节数，无法记录 token 数（因为要拿 token 就必须完整缓冲并解析整个响应）。
- **不支持 WebSocket 传输。** Codex 会自动回退到 HTTP SSE，而代理完整支持 SSE。

## 代理侧配置

在代理端，通常不需要为 Codex 做特殊配置。`config.yaml` 中定义的任何 OpenAI 类型模型都会自动通过 Responses API 暴露给 Codex 使用。代理会透明地处理探测和翻译。

唯一和 Codex 直接相关的代理侧选项是模型上的 `responses_mode`，它控制代理对 Responses API 请求是探测、透传还是翻译。详情见上面的 [`responses_mode`](#responses_mode)。
