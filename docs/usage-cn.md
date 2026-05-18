# Usage 日志与 Dashboard

go-llm-proxy 可以把每次请求的指标记录到本地 SQLite 数据库中，并提供一个交互式 dashboard，用来观察不同用户、模型和时间范围内的使用情况。

![Usage dashboard 总览](img/usage-dashboard.svg)

## 启用 usage logging

Usage logging 默认关闭。你可以通过 CLI 参数或配置项启用：

**CLI 参数**（优先级更高）：
```bash
./go-llm-proxy -config config.yaml -log-metrics
```

**配置文件**：
```yaml
log_metrics: true
usage_db: /var/lib/go-llm/usage.db   # 可选，默认是当前工作目录下的 usage.db
```

数据库会在首次运行时自动创建。不需要额外迁移或外部依赖——它使用内嵌 SQLite 引擎，并启用了 WAL 模式，便于并发安全访问。

### 数据库路径

数据库路径按如下优先级决定：
1. `--usage-db` CLI 参数（最高优先级）
2. `usage_db` 配置项
3. 当前工作目录下的 `usage.db`（默认）

## 会收集哪些数据

每一个被代理的请求都会写入一行记录，字段包括：

| 字段 | 说明 |
|---|---|
| `timestamp` | 请求开始时间（UTC，RFC 3339） |
| `key_hash` | API key 的 SHA-256 前 16 个十六进制字符（用于识别用户，但不存储原始 key） |
| `key_name` | 配置中的友好名称（例如 `admin`、`guest`） |
| `model` | 请求中的模型名 |
| `endpoint` | 请求路径（例如 `/v1/chat/completions`、`/v1/responses`、`/v1/messages`） |
| `status_code` | 返回给客户端的 HTTP 状态码 |
| `request_bytes` | 转发到上游的请求体大小 |
| `response_bytes` | 从上游收到的总响应字节数 |
| `input_tokens` | 输入 token 数（从上游响应中提取） |
| `output_tokens` | 输出 token 数 |
| `total_tokens` | 输入 + 输出 token 总和 |
| `duration_ms` | 请求总耗时（毫秒） |

### Token 提取方式

Token 数会自动从上游响应中提取：

- **OpenAI 后端**：从 `usage` 对象中读取（`prompt_tokens`、`completion_tokens`、`total_tokens`）
- **Anthropic 后端**：从 SSE 事件中的 `message_start` / `message_delta` 的 `usage` 里提取（`cache_creation_input_tokens` 和 `cache_read_input_tokens` 也算进输入 token）
- **流式响应**：从 SSE data 行中扫描提取
- **Responses API（翻译模式）**：在 Chat Completions → Responses 的翻译过程中提取
- **Responses API（原生透传）**：拿不到 token 数（否则必须完整缓冲整个响应）；但仍会记录字节数

### 隐私

API key 永远不会被存储。数据库里只保存 SHA-256 hash 的前 16 个十六进制字符，足以区分不同用户，但无法逆推出原始 key。

## Usage dashboard

Dashboard 是一个带密码保护的 Web UI，路径是 `/usage`，用于可视化 usage 数据。

### 启用 dashboard

必须先启用 usage logging，然后再打开 dashboard。配置如下：

```yaml
log_metrics: true
usage_dashboard: true
usage_dashboard_password: "a-strong-password"
```

或者用 CLI 参数：

```bash
./go-llm-proxy -config config.yaml -log-metrics -serve-dashboard
```

**注意**：即使用了 CLI 参数，`usage_dashboard_password` 也必须在配置文件里存在；如果没有密码，代理会拒绝启动 dashboard。

### Dashboard 端点

| 端点 | 方法 | 鉴权方式 | 说明 |
|---|---|---|---|
| `/usage` | GET | Cookie | Dashboard 页面（未登录时显示登录表单） |
| `/usage` | POST | Password | 登录表单提交 |
| `/usage/data` | GET | Cookie | Dashboard 使用的 JSON 数据接口 |

### 认证方式

Dashboard 使用简单的密码登录：

1. 打开 `/usage`
2. 输入配置好的密码
3. 服务端设置一个安全的 HttpOnly cookie（30 天过期，SameSite=Strict，HTTPS 下带 Secure）

登录失败也会按 IP 限流，使用的节流逻辑与主 API 相同，但两者会分别统计。

### Dashboard 数据内容

`/usage/data` 返回的 JSON 包含这些部分：

| 区块 | 内容 |
|---|---|
| `totals` | 请求数、总 token、独立用户数、错误率 |
| `daily` | 每日维度：请求数、token 数、错误数 |
| `daily_models` | 每天每模型的请求数和 token 数 |
| `users` | 每个用户的汇总：请求数、token 数、活跃天数、最近活跃时间 |
| `models` | 每个模型的汇总：请求数、用户数、token 数、平均延迟 |

默认时间范围是 30 天。你可以通过 `/usage/data?days=N` 调整。

## CLI 报表

如果你想快速在终端里看报表，而不启动服务本身，可以使用报表模式：

![CLI usage report](img/usage-cli-report.svg)

### Usage report（按用户、按天统计）

```bash
./go-llm-proxy -usage-report -report-days 7
```

输出示例：
```text
DATE        USER     KEY       REQUESTS  OK  ERROR  INPUT TOK  OUTPUT TOK  TOTAL TOK  REQ BYTES  RESP BYTES  AVG MS
----        ----     ---       --------  --  -----  ---------  ----------  ---------  ---------  ----------  ------
2026-04-01  admin    a1b2c3d4  142       140 2      1,245,000  312,000     1,557,000  2.1 MB     45.3 MB     1842
2026-04-01  guest    e5f6g7h8  23        23  0      89,000     22,000      111,000    156.2 KB   3.2 MB      956

=== User Summary ===
USER     KEY       REQUESTS  INPUT TOK  OUTPUT TOK  TOTAL TOK  ACTIVE DAYS  FIRST SEEN  LAST SEEN
----     ---       --------  ---------  ----------  ---------  -----------  ----------  ---------
admin    a1b2c3d4  892       8,234,000  2,156,000   10,390,000 7            2026-03-25  2026-04-01
guest    e5f6g7h8  134       612,000    153,000     765,000    5            2026-03-27  2026-04-01
```

### Model report（按模型统计）

```bash
./go-llm-proxy -model-report -report-days 30
```

输出示例：
```text
=== Model Summary ===
MODEL             REQUESTS  USERS  INPUT TOK  OUTPUT TOK  TOTAL TOK  AVG MS
-----             --------  -----  ---------  ----------  ---------  ------
MiniMax-M2.5      645       3      5,234,000  1,456,000   6,690,000  1523
qwen-3.5          234       2      2,100,000  890,000     2,990,000  2341
nomic-embed        89       1      445,000    0           445,000    45
```

### 指定数据库路径

如果数据库不在默认位置：

```bash
./go-llm-proxy -usage-report -usage-db /var/lib/go-llm/usage.db -report-days 14
```

这些报表命令是只读的——它们会以只读模式打开数据库，不会影响正在运行的代理。

## 禁用 usage logging

如果想关闭 logging，从配置中移除 `log_metrics: true`（或不再传 `-log-metrics` 参数）并重启代理即可。数据库文件会保留，但不会再写入新数据。如果你不再需要这些历史数据，可以安全删除 `.db` 文件。

如果你只想关闭 dashboard，但继续保留 logging，请移除 `usage_dashboard: true`。

## 数据库结构

数据库中只有一张 `usage` 表：

```sql
CREATE TABLE usage (
    id             INTEGER PRIMARY KEY AUTOINCREMENT,
    timestamp      TEXT    NOT NULL,
    key_hash       TEXT    NOT NULL,
    key_name       TEXT    NOT NULL DEFAULT '',
    model          TEXT    NOT NULL,
    endpoint       TEXT    NOT NULL DEFAULT '',
    status_code    INTEGER NOT NULL DEFAULT 0,
    request_bytes  INTEGER NOT NULL DEFAULT 0,
    response_bytes INTEGER NOT NULL DEFAULT 0,
    input_tokens   INTEGER NOT NULL DEFAULT 0,
    output_tokens  INTEGER NOT NULL DEFAULT 0,
    total_tokens   INTEGER NOT NULL DEFAULT 0,
    duration_ms    INTEGER NOT NULL DEFAULT 0
);
```

表上会为 `timestamp`、`key_hash` 和 `model` 建索引，以提高报表查询效率。数据库使用 WAL journaling，并设置了 5 秒 busy timeout，以便代理写入端和报表 / dashboard 读取端安全并发访问。
