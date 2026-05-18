# 配置参考

go-llm-proxy 使用单个 YAML 文件进行配置（默认是 `config.yaml`）。完整且带注释的模板请参考 `config.yaml.example`。

## 顶层配置项

| 字段 | 默认值 | 说明 |
|---|---|---|
| `listen` | `":8080"` | 监听地址（例如 `"127.0.0.1:8080"` 表示仅监听本机） |
| `trusted_proxies` | `[]` | 允许设置 `X-Real-IP` / `X-Forwarded-For` 的 IP 或 CIDR |
| `serve_config_generator` | `false` | 在 `GET /` 启用配置生成器 UI |
| `log_metrics` | `false` | 启用按请求记录的 SQLite usage 日志 |
| `usage_db` | `"usage.db"` | SQLite usage 数据库路径 |
| `usage_dashboard` | `false` | 在 `/usage` 启用 usage dashboard |
| `usage_dashboard_password` | — | 启用 dashboard 时必填 |

## 模型字段

```yaml
models:
  - name: MiniMax-M2.5
    backend: http://192.168.100.10:8000/v1
    api_key: your-backend-key
    model: internal-model-name    # 可选
    timeout: 300                  # 可选
    type: openai                  # 可选
    responses_mode: auto          # 可选
    messages_mode: auto           # 可选
    context_window: 0             # 可选
```

| 字段 | 必填 | 默认值 | 说明 |
|---|---|---|---|
| `name` | 是 | — | 客户端请求时使用的模型名 |
| `backend` | 是 | — | 上游 base URL（见下方 [后端 URL 路由](#后端-url-路由)） |
| `api_key` | 否 | — | 发往上游的 token（OpenAI 用 `Bearer`，Anthropic 用 `x-api-key`） |
| `model` | 否 | 与 `name` 相同 | 发送给后端的模型名（用于模型名重写） |
| `timeout` | 否 | `300` | 请求超时时间（秒） |
| `type` | 否 | `"openai"` | 后端协议：`"openai"`、`"anthropic"` 或 `"bedrock"`（见 [Bedrock 后端](#bedrock-后端)） |
| `responses_mode` | 否 | `"auto"` | Responses API 处理方式：`"auto"`、`"native"` 或 `"translate"`（见 [Responses mode](#responses-mode)） |
| `messages_mode` | 否 | `"auto"` | Messages API 处理方式：`"auto"`、`"native"` 或 `"translate"`（见 [Messages mode](#messages-mode)） |
| `context_window` | 否 | `0` | 最大上下文 token 数。`0` 表示启动时自动从后端探测 |
| `defaults` | 否 | — | 默认采样参数（见下文） |

### 按模型配置默认采样参数

`defaults` 块用于给那些“客户端本身没传采样参数”的请求注入默认值。像 Claude Code、Codex、Cursor 这类 coding assistant 一般都会自己传参数，因此不受影响。

```yaml
models:
  - name: gemma4-31b
    backend: http://192.168.13.30:8003/v1
    defaults:
      temperature: 0.7
      top_p: 1.0
      top_k: 40
      max_new_tokens: 4096
      frequency_penalty: 0.3
      presence_penalty: 0.0
      reasoning_effort: medium
```

| 字段 | 类型 | 说明 |
|---|---|---|
| `temperature` | float | 控制随机性（0.0 = 更确定） |
| `top_p` | float | nucleus sampling 阈值 |
| `top_k` | int | 只从概率最高的前 K 个 token 中采样 |
| `max_new_tokens` | int | 最大生成 token 数（映射到 `max_tokens`） |
| `frequency_penalty` | float | 按出现频率惩罚重复 token（0.0–2.0） |
| `presence_penalty` | float | 只要出现过就惩罚（0.0–2.0） |
| `reasoning_effort` | string | thinking 预算：`low`、`medium` 或 `high` |
| `stop` | list | 触发停止生成的字符串列表 |

## Processors（pipeline）

`processors` 块用来配置代理的内容处理 pipeline。它可以为本身不支持这些能力的后端，透明补上图片描述、PDF 提取和网页搜索。

```yaml
processors:
  vision: Qwen3-VL-8B           # 用于 vision 处理的模型名（必须在 models 列表中）
  ocr: PaddleOCR-VL-1.5         # 用于 PDF/文档文字提取的快速模型（会在 vision 之前优先使用）
  web_search_key: tvly-...      # Tavily 网页搜索 API key
```

| 字段 | 默认值 | 说明 |
|---|---|---|
| `vision` | — | 给纯文本后端做图片描述时使用的模型名。必须是在 `models` 中定义的视觉模型。 |
| `ocr` | — | 用于从 PDF 页面图片中做 OCR / 文本提取的模型。建议使用轻量快速视觉模型。如果不设置，会回退到 `vision`。 |
| `web_search_key` | — | 搜索 API key。支持 [Tavily](https://tavily.com/)（`tvly-...`）和 [Brave Search](https://brave.com/search/api/)（`BSA...`），会根据 key 前缀自动识别。设置后，代理会透明地代替客户端执行网页搜索（如 Claude Code、Codex）。 |

### 按模型覆盖 processor

每个模型都可以覆盖或禁用全局 processor：

```yaml
models:
  - name: MiniMax-M2.5
    backend: http://192.168.13.32:8000/v1
    # 没有 vision 能力 → 图片会自动转交给 qwen-3.5

  - name: qwen-3.5
    backend: http://192.168.13.30:8000/v1
    supports_vision: true         # 模型原生支持图片
    processors:
      vision: none                # 对这个模型禁用 vision 处理

  - name: glm-5.1
    backend: https://api.z.ai/api/coding/paas/v4
    processors:
      vision: MiniMax-M2.5        # 指定该后端图片处理用哪个模型
```

### 与 pipeline 相关的额外模型字段

| 字段 | 默认值 | 说明 |
|---|---|---|
| `supports_vision` | `false` | 如果模型本身原生支持图片，把它设为 `true`。这样会跳过 vision 处理。 |
| `force_pipeline` | `false` | 即使是原生 Anthropic 后端，也强制走 pipeline。可用于强制使用 Tavily 搜索，或测试 pipeline。 |
| `processors` | — | 按模型覆盖 processor。比如设 `vision: none` 表示禁用 vision；设 `vision: other-model` 表示改用指定处理器。`ocr` 同理。 |

### 工作原理

**Vision 处理**：当客户端把图片发给纯文本模型时，代理会把图片发送到配置好的 vision 模型，让它输出一段描述文本，再用这段文本替换图片内容，最终后端模型只收到文本。图片会并发处理（最多 5 张）并按内容 hash 缓存，因此后续轮次速度会很快。

**OCR 处理**：工具结果消息中的图片（PDF 页面渲染、Codex `view_image`、截图等）会被路由到 `ocr` 模型，并使用“提取文字”的提示词，而不是普通视觉描述提示词。这样既覆盖代理侧 PDF pipeline，也覆盖客户端侧图片提取场景。如果没配置 `ocr` 模型，则回退到 `vision` 模型。

**网页搜索**：当客户端（例如 Claude Code、Codex）包含网页搜索工具时，代理会把它转成一个 function tool，交给后端模型调用。如果后端模型调用 `web_search`，代理就会执行 Tavily 搜索，把搜索结果注入上下文，再重新发送给后端。客户端只会看到带搜索上下文的最终结果。

**PDF 处理**：代理会先尝试把 PDF 提取成纯文本；如果提取失败（通常是扫描版 PDF），则会回退到 OCR / vision 处理器。

原生 Anthropic 后端默认会跳过 pipeline（图片、搜索和 PDF 都直接交给 Anthropic 基础设施处理）。如果你想覆盖这个行为，请设置 `force_pipeline: true`。

### 服务端特性

某些 coding agent（如 Claude Code、Codex）期望 API 端提供一些服务端特性。代理会模拟或透传这些能力：

| 特性 | 状态 | 说明 |
|---|---|---|
| Token usage tracking | 支持 | 会把后端返回的 `input_tokens` / `output_tokens` 转发给客户端，可用于 `/context` 展示和 auto-compact 触发。 |
| Context compaction | 支持 | `/compact` 和自动压缩都可以通过正常 API 调用工作。压缩阈值由后端 token 计数驱动。 |
| Web search results | 模拟支持 | 会为 Claude Code UI 生成 `server_tool_use` + `web_search_tool_result` block |
| Extended thinking | 支持 | 会把 reasoning token 翻译成 thinking block |
| Prompt caching | 透传 | 对支持该功能的后端会透传 `cache_control` 字段；不支持时会剥离 |
| Token counting endpoint | 不支持 | Chat Completions 后端没有对应接口；Claude Code 会退回本地估算 |
| Advisor tool | 不支持 | 这是 Anthropic 服务端 reviewer 模型能力 |
| Tool search / deferral | 不支持 | `tool_reference` block 需要 Anthropic API |
| Files API | 不支持 | 文件上传 / 下载属于 Anthropic 服务端能力 |
| Code execution | 不支持 | 沙盒执行属于 Anthropic 服务端能力 |

## API key 配置

```yaml
keys:
  - key: sk-your-api-key
    name: admin
    models: []

  - key: sk-restricted
    name: guest
    models: [MiniMax-M2.5, nomic-embed]
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `key` | 是 | 客户端通过 `Authorization: Bearer` 或 `x-api-key` 发送的 API key |
| `name` | 是 | 用于日志记录的友好名称 |
| `models` | 否 | 允许访问的模型名列表。空数组或省略表示可访问所有模型 |

如果把整个 `keys` 段删除，就相当于关闭鉴权（不建议在公网环境这样做）。

## 后端 URL 路由

代理会把客户端请求路径追加到 `backend` URL 后面，但具体如何拼接，取决于后端类型：

**OpenAI 后端**（`type: openai` 或默认值）：代理会从客户端路径中剥掉 `/v1`。例如，客户端发 `POST /v1/chat/completions`，而 backend 是 `http://host:8000/v1`，那么实际发送到后端的是 `http://host:8000/v1/chat/completions`。

**Anthropic 后端**（`type: anthropic`）：代理会保留路径中的 `/v1`。例如，客户端发 `POST /v1/messages`，而 backend 是 `https://api.anthropic.com`，那么最终后端请求是 `https://api.anthropic.com/v1/messages`。

### 示例

```yaml
models:
  # 标准 OpenAI-compatible 后端（vLLM、llama-server）
  - name: MiniMax-M2.5
    backend: http://192.168.100.10:8000/v1

  # 非标准路径（Zhipu GLM）
  - name: glm-5.1
    backend: https://api.z.ai/api/coding/paas/v4
    api_key: your-key

  # Anthropic —— base URL 不带 /v1
  - name: claude-sonnet-4-20250514
    backend: https://api.anthropic.com
    api_key: sk-ant-your-key
    type: anthropic

  # 第三方 Anthropic-compatible
  - name: MiniMax-M2.7
    backend: https://api.minimax.io/anthropic
    api_key: your-key
    type: anthropic
```

## Bedrock 后端

当 `type: bedrock` 时，代理会把请求路由到 AWS Bedrock 的 [Converse API](https://docs.aws.amazon.com/bedrock/latest/APIReference/API_runtime_Converse.html)。无论客户端使用的是 Anthropic 风格（`/v1/messages`）还是 OpenAI 风格（`/v1/chat/completions`），代理都会先翻译成 Converse，再签名请求，并把响应翻译回客户端能理解的格式。流式响应和工具调用在双向都能工作。

Bedrock **不支持** Responses API（`/v1/responses`）；如果客户端调用这些端点，会收到 400，并提示改用 `/v1/chat/completions` 或 `/v1/messages`。

### 认证方式

Bedrock 支持两种认证方式，按你的部署选择一种即可。

**Bedrock API key（最简单）**：把 `api_key` 设成 Bedrock 签发的 key（2025 年引入，可在 Bedrock 控制台生成）。代理会把它作为 bearer token 发送，无需 SigV4 签名。

```yaml
- name: claude-sonnet-4-bedrock
  type: bedrock
  region: us-east-1
  model: us.anthropic.claude-sonnet-4-20250514-v1:0
  api_key: bdrk-...
```

**IAM 静态凭据（SigV4）**：设置 `aws_access_key` + `aws_secret_key`，或者不填，让代理从环境变量 `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_SESSION_TOKEN` 中读取。每个请求都会做 SigV4 签名。

```yaml
- name: claude-sonnet-4-bedrock
  type: bedrock
  region: us-east-1
  model: us.anthropic.claude-sonnet-4-20250514-v1:0
  aws_access_key: AKIA...
  aws_secret_key: ...
  # aws_session_token: ...   # 可选，用于 STS 临时凭据
```

| 字段 | 必填 | 默认值 | 说明 |
|---|---|---|---|
| `region` | 是 | — | AWS 区域，例如 `us-east-1` |
| `model` | 是 | — | Bedrock 模型 ID 或 inference profile（例如 `us.anthropic.claude-sonnet-4-20250514-v1:0`） |
| `backend` | 否 | `https://bedrock-runtime.<region>.amazonaws.com` | 仅在使用 VPC endpoint 时需要覆盖 |
| `api_key` | 二选一 | — | Bedrock API key（bearer auth，不用 SigV4） |
| `aws_access_key` | 二选一 | 环境变量 `AWS_ACCESS_KEY_ID` | SigV4 使用的 IAM access key |
| `aws_secret_key` | 二选一 | 环境变量 `AWS_SECRET_ACCESS_KEY` | SigV4 使用的 IAM secret |
| `aws_session_token` | 否 | 环境变量 `AWS_SESSION_TOKEN` | 使用临时凭据时的 STS session token |

你必须提供 `api_key`，或者同时提供（`aws_access_key` + `aws_secret_key`）。`messages_mode` 和 `responses_mode` 对 Bedrock 后端无效——底层 wire protocol 始终是 Converse。

### 说明

- **Inference profile**（例如跨区路由 ID `us.anthropic.claude-sonnet-4-20250514-v1:0`）可以直接作为 `model` 使用；代理会为 SigV4 正确做 URL 转义。
- **Vision** 对 Bedrock 上的 Anthropic 模型是原生支持的——Anthropic 风格的 image content block 和 OpenAI 风格的 `image_url` data URL 都会被翻译成 Converse 的 `image` block。远程 `https://` 图片 URL 会被丢弃（Bedrock 不会主动抓远程图片）。
- **Tools** 会双向翻译，包括流式 tool-call delta。
- **Reasoning**（`reasoningContent`）会被保留：对 Anthropic 客户端展示为 `thinking` block，对 OpenAI 客户端展示为非标准的 `reasoning` 字段。

## Responses mode

按模型控制代理如何处理 Responses API 请求（`POST /v1/responses`、`POST /v1/responses/compact`）：

| 值 | 行为 |
|---|---|
| `auto` | 默认。首次请求探测后端，缓存结果；404 时回退到翻译模式 |
| `native` | 始终透传，不做翻译。后端必须支持 Responses API |
| `translate` | 始终翻译成 Chat Completions，完全跳过探测 |

```yaml
- name: MiniMax-M2.5
  backend: http://192.168.100.10:8000/v1
  responses_mode: translate   # vLLM：为了可靠支持 Codex，推荐翻译模式
```

完整说明请看 [codex.md](codex.md)。

## Messages mode

按模型控制代理如何处理 Anthropic Messages API 请求（`POST /v1/messages`）：

| 值 | 行为 |
|---|---|
| `auto` | 默认。Anthropic 后端（`type: anthropic`）原生透传；其他后端自动翻译成 Chat Completions |
| `native` | 强制透传。后端必须支持 Anthropic Messages API |
| `translate` | 强制翻译成 Chat Completions，不做自动判断 |

在 `auto` 模式下，代理会根据模型的 `type` 字段决定行为——不需要做探测，因为标准 OpenAI 后端本来就不支持 `/v1/messages`。

```yaml
# Auto（默认）：OpenAI 后端 → 自动翻译
- name: MiniMax-M2.5
  backend: http://192.168.100.10:8000/v1

# Auto：Anthropic 后端 → 原生透传
- name: claude-sonnet-4
  backend: https://api.anthropic.com
  type: anthropic
```

翻译层支持文本、工具调用、reasoning token（以 thinking block 形式输出）以及流式响应。详细说明请见 [claude-code.md](claude-code.md)。

## 上下文窗口探测

代理启动时会查询各个后端的 context window 大小：

- **llama.cpp / llama-server**：通过 `/props` 读取 `default_generation_settings.n_ctx`（即实际运行时上下文大小，能反映 `--ctx-size`）
- **vLLM**：通过 `/v1/models` 读取 `max_model_len`
- **Anthropic**：通过 `GET /v1/models/{model_id}` 读取 `max_input_tokens`

探测是异步的，不会阻塞启动。结果会通过代理的 `/v1/models` 接口暴露，并被配置生成器使用。

对于不会报告 context window 的后端，请显式配置：

```yaml
- name: MiniMax-M2.7
  backend: https://api.minimax.io/anthropic
  type: anthropic
  context_window: 1048576   # 1M tokens
```

## Services

在 `services` 键下配置外部服务代理。目前支持 Qdrant 向量数据库。

```yaml
services:
  qdrant:
    backend: http://192.168.5.143:6333
    api_key: your-qdrant-api-key
    app_keys:
      - name: webapp
        key: qd-webapp-abc123
      - name: crawler
        key: qd-crawler-def456
```

| 字段 | 必填 | 说明 |
|---|---|---|
| `qdrant.backend` | 是 | Qdrant 服务地址 |
| `qdrant.api_key` | 否 | 发送给 Qdrant 后端的 API key |
| `qdrant.app_keys` | 是 | 代理鉴权使用的应用 key 列表 |
| `qdrant.app_keys[].name` | 是 | 友好名称（用于隔离和日志） |
| `qdrant.app_keys[].key` | 是 | 客户端通过 `Authorization: Bearer` 发送的 API key |

Qdrant 的 app key 与模型 API key 是分开的。每个 app 的数据会自动隔离——写入时代理会在 point payload 中注入 app 名，搜索时自动按 app 过滤。完整细节见 [docs/qdrant.md](qdrant.md)。

## 配置重载

代理会在配置文件变化时自动重载。你也可以手动发送 `SIGHUP`：

```bash
kill -HUP $(pidof go-llm-proxy)
```

如果校验失败，旧配置会继续保持生效，并记录错误日志。

## CLI 参数

| 参数 | 说明 |
|---|---|
| `-config PATH` | 配置文件路径（默认 `config.yaml`） |
| `-serve-config-generator` | 在 `GET /` 启用配置生成器 UI |
| `-serve-dashboard` | 在 `/usage` 启用 usage dashboard |
| `-log-metrics` | 启用 SQLite usage logging |
| `-usage-db PATH` | 覆盖 usage 数据库路径 |
| `-usage-report` | 打印 usage 汇总后退出 |
| `-model-report` | 打印按模型汇总后退出 |
| `-report-days N` | 报表统计天数（默认 30） |
| `-adduser` | 交互式创建 API key |

## 推荐配置

下面是针对不同 coding agent 的实测配置配方，并带完整 pipeline 支持。

### Claude Code

```yaml
models:
  # Opus 槽位 —— 强推理模型
  - name: glm-5.1
    backend: https://api.z.ai/api/coding/paas/v4
    api_key: your-zhipu-key

  # Sonnet + Haiku 槽位 —— 兼顾速度和能力
  - name: MiniMax-M2.5
    backend: http://192.168.13.32:8000/v1
    responses_mode: translate
    timeout: 600

  # Vision processor —— 通用图片描述
  - name: Qwen3-VL-8B
    backend: http://192.168.13.30:8000/v1
    supports_vision: true

  # OCR processor —— 快速文档文本提取
  - name: PaddleOCR-VL-1.5
    backend: http://192.168.13.30:8000/v1
    supports_vision: true

processors:
  vision: Qwen3-VL-8B
  ocr: PaddleOCR-VL-1.5
  web_search_key: tvly-your-tavily-key
```

Claude Code 的模型槽位映射为：Opus → `glm-5.1`，Sonnet → `MiniMax-M2.5`，Haiku → `MiniMax-M2.5`。

### Codex CLI

```yaml
models:
  - name: MiniMax-M2.5
    backend: http://192.168.13.32:8000/v1
    responses_mode: translate    # vLLM 后端必需
    timeout: 600

  - name: Qwen3-VL-8B
    backend: http://192.168.13.30:8000/v1
    supports_vision: true

  - name: PaddleOCR-VL-1.5
    backend: http://192.168.13.30:8000/v1
    supports_vision: true

processors:
  vision: Qwen3-VL-8B
  ocr: PaddleOCR-VL-1.5
  web_search_key: tvly-your-tavily-key
```

Codex 只使用一个模型。对任何 vLLM 后端，都建议设 `responses_mode: translate` —— vLLM 原生 `/v1/responses` 会绕过代理 pipeline，导致网页搜索、图片和 PDF 处理失效。

### Processor 模型推荐

| 角色 | 推荐模型 | 规模 | 说明 |
|---|---|---|---|
| **Vision** | [Qwen3-VL-8B](https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct) | 8B | 图片描述速度和质量平衡最好，擅长图表、截图、示意图。 |
| **OCR** | [PaddleOCR-VL-1.5](https://huggingface.co/PaddlePaddle/PaddleOCR-VL-1.5) | 0.9B | 专门做文档解析。94.5% 准确率，支持 109 种语言，显存占用低。 |
| **OCR（替代）** | [DeepSeek-OCR 2](https://huggingface.co/deepseek-ai/DeepSeek-OCR) | 3B | 准确率更高（97%），支持版面分析和表格提取。A100 上约 2,500 tok/s。 |
| **Vision（替代）** | [Qwen3-VL-2B](https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct) | 2B | 显存较紧时的轻量替代方案，OCR 表现也不错（支持 32 种语言）。 |
