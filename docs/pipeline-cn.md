# Processing Pipeline

go-llm-proxy 内置了一条内容处理 pipeline，用于为不原生支持这些能力的后端，透明地补齐图片、PDF 和网页搜索功能。只要配置好了，它就会自动运行——客户端无需做任何改动。

## 配置

```yaml
processors:
  vision: Qwen3-VL-8B           # 用于图片描述的视觉模型
  ocr: paddleOCR                # 专用 OCR 模型（可选）
  web_search_key: tvly-...      # Tavily 网页搜索 API key（可选）
```

`vision` 模型是图片处理所必需的。`ocr` 模型是可选的——如果不配置，系统会回退到 vision 模型完成 OCR。更详细的按模型覆盖和其他选项，请见 [config-reference.md](config-reference.md)。

### 系统依赖

为了更好地处理扫描版 PDF，宿主机（或 Docker 容器）最好安装以下之一：

- **`poppler-utils`**（推荐）—— 提供 `pdftoppm`，专门用于 PDF 渲染，速度快
- **`ghostscript`** —— 提供 `gs`，适配更广的替代方案

```bash
# Ubuntu/Debian
sudo apt install poppler-utils

# Alpine（Docker）
apk add --no-cache poppler-utils
```

代理会用这些工具先把扫描版 PDF 栅格化为 PNG 页面，再交给专门的 OCR 模型（例如 paddleOCR-VL）处理。如果没有可用的栅格化工具，扫描版 PDF 会直接回退到 vision 模型，用原始 PDF 字节处理——依然可用，但速度更慢，而且依赖 vision 模型本身支持 PDF 输入。找不到 rasterizer 时，代理会记录日志：`"PDF rasterization unavailable or failed, skipping OCR stage"`。

## 图片处理

当客户端把图片发给纯文本后端时，代理会先拦截图片，把它发给视觉模型生成描述，再用这段文本描述替换图片内容，然后才转发给目标后端。

### 按角色区分的图片处理方式

| 图片来源 | 处理方式 | 处理链 | 提示词 |
|---|---|---|---|
| **用户上传图片**（user message） | 视觉描述 | 只走 `vision` 模型，不做级联 | 准确、客观地描述图片 |
| **工具输出图片**（tool message，例如 Codex `view_image`、截图） | OCR → vision 级联 | 先走 `ocr` 模型，失败后再走 `vision` | 先用 `OCR:` 提取文字，失败后使用更详细的兜底提取提示词 |

用户上传的自然图片只会走 vision 描述——专门的 OCR 模型对自然照片通常效果不稳定。照片中可见的文字，也会由 vision 描述一并提取。

工具输出的图片（例如 PDF 页面渲染、截图、Codex 的 `view_image` 结果）会优先发送给 OCR 模型。如果 OCR 返回空结果、报错，或者 `ocr` 模型不可用，代理会自动回退到 `vision` 模型。如果运维只配置了一个处理器，pipeline 会检测到这种重叠，避免对同一个后端重复发请求。

### 输出格式

注入到对话里的内容会被包在类似 XML 的标签中，这样目标模型可以明确区分“这是 pipeline 生成的内容”，而不是用户原始输入：

- `<image_description>...</image_description>` —— 用户图片的视觉描述
- `<page_text>...</page_text>` —— 工具图片经 OCR / vision 提取出的文本
- `<pdf_content filename="..." source="text|ocr|vision">...</pdf_content>` —— PDF 提取结果（见下文）

### 处理细节

- 图片会**并发处理**（最多 5 张并行）
- 成功结果会按内容 hash **缓存**——后续轮次遇到同一张图片时几乎即时返回
- 失败结果会缓存 **5 分钟**，防止临时上游异常永久阻塞图片处理，同时也避免有问题的客户端每轮都触发整条级联链路
- 每次请求最多处理 **10 张图片**——超出的图片会被替换成占位内容
- 缓存 key 会包含模式后缀（`:v` 表示 vision，`:o` 表示 OCR，`:fail` 表示短 TTL 的失败标记），因此不同处理结果彼此独立
- 对 vision 模型调用时会关闭 reasoning / thinking，以提升输出质量

## PDF 处理

PDF 的处理方式取决于客户端以及 PDF 内容类型。

### Claude Code（Anthropic Messages API）

Claude Code 会把 PDF 作为 base64 `document` block 发送。代理会按三阶段级联处理：

| 阶段 | 条件 | 动作 |
|---|---|---|
| **阶段 1：文本提取** | 总是先尝试 | 使用 `ledongthuc/pdf` 做纯 Go 文本提取。对于原生文本 PDF，这一步速度快且效果好。如果提取到的纯文本达到 ≥ 50 个字符，就不会继续后续阶段。 |
| **阶段 2：OCR 模型** | 阶段 1 文本太少（通常是扫描版 / 图片型 PDF） | 将 PDF 发给配置好的 `ocr` 模型。如果 HTTP 报错或返回为空，则继续进入阶段 3。 |
| **阶段 3：vision 回退** | 阶段 2 失败，或唯一配置的处理器就是 `vision` | 把 PDF 发送给 `vision` 模型，并使用更详细的提取提示词。这个阶段可以覆盖一些专门 OCR 后端拒绝处理的扫描版 PDF（例如 paddleOCR 不接受 `data:application/pdf` 输入）。 |

注入的文本块格式为 `<pdf_content filename="..." source="text|ocr|vision">...</pdf_content>`。其中 `source` 属性标记了最终内容来自哪个阶段，这样下游日志或调试时能看出 pipeline 决策，而不必重放整次请求。

成功提取的结果会按 PDF 内容 hash **永久缓存**。完全失败的情况会缓存 5 分钟，避免上游故障导致某份文档永久不可用，也避免错误配置的客户端在每轮都重新触发整条级联。

### Chat Completions API（任意客户端）

OpenAI Chat Completions 本身没有标准 PDF 输入格式，但很多客户端会把 PDF 伪装成 `image_url`，内容是 `data:application/pdf;base64,...`。代理会把这种输入规范化成和 Anthropic 一样的 `pdf_data` block，因此 Chat Completions 客户端也能走与 Claude Code 完全相同的三阶段 PDF pipeline，无需客户端改动。

### Codex CLI（Responses API）

Codex 通常会在**客户端侧**处理 PDF：

1. 尝试用 `pdftotext` 提取文本
2. 如果失败（扫描版 PDF），用 `pdfimages` 提取页面图片
3. 对每页图片调用 `view_image`
4. 代理再把每个 `view_image` 结果送进**工具图片处理级联**（优先 OCR，失败回退到 vision）

因此，代理在 Codex 场景下主要负责第 4 步。如果某些第三方集成不是这样做，而是直接把 PDF 作为 `input_image` 且内容为 `data:application/pdf` 提交，那么 Responses API 翻译层会先把它转成 `pdf_data` block，于是完整的三阶段级联会在代理侧运行。

### OpenCode / Qwen Code

这些客户端通常完全在客户端侧处理 PDF。代理的 PDF pipeline 只会在直接的 Chat Completions 请求里检测到 PDF 特征时运行，但这两个客户端一般都有自己的文件处理工具链。

### 支持的 PDF 类型

| PDF 类型 | Claude Code / Chat Completions | Codex CLI |
|---|---|---|
| **原生文本 PDF** | 阶段 1：代理直接提取文本 | 客户端用 `pdftotext` 提取文本 |
| **扫描版 / 图片型 PDF** | 阶段 2 OCR → 阶段 3 vision 级联 | 客户端先提取图片 → 代理对每页执行 OCR → vision 级联 |
| **混合 PDF**（部分文本 + 部分扫描页） | 文本页走阶段 1，扫描页走阶段 2/3 | 客户端自行处理两种路径 |

## 网页搜索

当客户端包含网页搜索工具时，代理会拦截这个工具调用、执行搜索，并把搜索结果注入对话。目标后端模型最终只看到带有搜索上下文的请求和最终响应。

### 支持的搜索提供方

代理会根据 `web_search_key` 的前缀自动判断搜索服务商：

| 提供方 | key 前缀 | 免费额度 | 说明 |
|---|---|---|---|
| [Tavily](https://tavily.com/) | `tvly-` | 1000 次 / 月 | 带 AI 总结 |
| [Brave Search](https://brave.com/search/api/) | `BSA` | 每月 5 美元额度（约 1000 次） | 独立索引，偏隐私 |

### 不同客户端的行为

| 客户端 | 代理侧（Tavily 或 Brave） | 客户端侧回退 |
|---|---|---|
| **Claude Code** | 自动——代理拦截 `web_search_20250305` 服务端工具 | 仅 Tavily（通过 MCP） |
| **Codex CLI** | 自动——代理拦截 `web_search` 服务端工具 | 仅 Tavily（通过 MCP） |
| **OpenCode** | 自动——代理提供 `/mcp/sse` 端点 | 仅 Tavily（通过 MCP） |
| **Qwen Code** | 通过 MCP——代理提供 `/mcp/sse` 端点 | Tavily、Google 或 DashScope |

**注意：** Brave Search 只能通过代理使用（即在 `config.yaml` 中配置 `web_search_key`）。客户端侧搜索配置通常只支持 Tavily，因为 Brave 没有对应的 MCP 端点。如果你想使用 Brave Search，就在代理上配置它，这样所有客户端都能自动共享该能力。

## 推荐模型

| 角色 | 推荐模型 | 规模 | 说明 |
|---|---|---|---|
| **Vision** | [Qwen3-VL-8B](https://huggingface.co/Qwen/Qwen3-VL-8B-Instruct) | 8B | 质量和速度平衡最好，适合图片描述 |
| **OCR** | [PaddleOCR-VL-1.5](https://huggingface.co/PaddlePaddle/PaddleOCR-VL-1.5) | 0.9B | 专门做文档解析，94.5% 准确率，约 2 秒 / 页 |
| **OCR（替代）** | [DeepSeek-OCR 2](https://huggingface.co/deepseek-ai/DeepSeek-OCR) | 3B | 准确率更高（97%），支持版面分析和表格提取 |

## 缓存

所有 pipeline 结果都会按内容 hash 缓存在代理进程内，生命周期等同于代理进程本身：

- **图片描述**：按图片 URL hash + 模式（`:v` 或 `:o`）缓存
- **PDF 文本提取**：按 PDF 内容 hash 缓存
- **vision 模型 OCR 回退结果**：按 PDF 内容 hash 缓存

缓存完全在内存中，代理重启后会清空。当前没有缓存大小上限——在典型使用场景下（一个会话中处理几百张图片或 PDF），内存影响通常很小。

## Pipeline 流程

```text
客户端请求
  → 协议处理器解析请求
  → 如有需要，先翻译为 Chat Completions
  → Pipeline：图片描述（vision 模型）
  → Pipeline：工具输出图片 OCR（OCR 模型）
  → Pipeline：提取 PDF 文本 / 对扫描页做 OCR
  → Pipeline：注入网页搜索 function tool
  → 发送到目标后端
  → 如果后端调用网页搜索，则由 pipeline 执行搜索并带结果重发
  → 把响应翻译回客户端协议
  → 流式返回给客户端
```
