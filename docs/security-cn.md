# 安全性

go-llm-proxy 在设计上可以安全地暴露到公网，但前提是它部署在反向代理（nginx、Caddy 等）之后。本文档介绍它的安全模型、推荐做法和已知注意事项。

## 内置防护

| 防护项 | 说明 |
|---|---|
| 路径白名单 | 只有代理允许的端点能访问，任意后端路径都会被拦截 |
| 请求体大小限制 | 请求最大 50 MB，响应最大 100 MB |
| 常量时间 key 比较 | API key 使用 SHA-256 + `subtle.ConstantTimeCompare` 进行比较 |
| 禁止跟随重定向 | HTTP client 会拒绝重定向，防止后端响应触发 SSRF |
| 后端 URL 校验 | 配置会拒绝非 HTTP 协议、缺失 host、以及带嵌入式凭据的 URL |
| 响应头过滤 | 只会转发白名单中的后端响应头 |
| Panic 恢复 | 内部错误只返回通用 500，堆栈仅记录在服务端日志中 |
| 错误脱敏 | 后端错误正文永远不会转发给客户端。客户端只会看到 `"backend returned HTTP {status}"`，完整错误体只记录在服务端日志里。 |
| Pipeline 安全 | vision processor 每次请求最多处理 10 张图片；Tavily 错误会做脱敏（不反射响应体）；搜索词虽然受用户影响，但 Tavily 被视为运维侧配置的可信基础设施。 |
| 安全响应头 | 所有响应都会附带 `X-Content-Type-Options: nosniff`、`X-Frame-Options: DENY`、`Cache-Control: no-store` |

## 认证

API key 在 `config.yaml` 的 `keys` 段中配置。支持两种请求头：`Authorization: Bearer` 和 `x-api-key`。

每个 key 都可以限制只能访问特定模型。如果你把整个 `keys` 段删除，就相当于关闭鉴权（不建议在公网部署中这样做）。

Usage 日志里不会保存真实 key，只会保存 SHA-256 的前 16 个十六进制字符。

## 限流

限流只针对 **认证失败请求**。有效 API key 永远不会被限流。

| 失败次数 | 动作 |
|---|---|
| 1-2 次 | 正常响应 |
| 3-4 次 | 节流（逐渐增加延迟） |
| 5 次及以上 | 直接返回 `429 Too Many Requests` |

失败记录会在空闲时每分钟衰减 1 次。一个因为 5 次失败而被拒绝的 IP，大约 5 分钟后就会恢复。系统最多追踪 100K 个 IP，并且每 5 分钟清理一次过期记录。

对于生产部署，建议在 nginx/CDN 层再做一层限流，这样能更好地防御分布式攻击。

## 配置生成器页面

配置生成器页面（`GET /`）**默认关闭**。如果启用，它会暴露：

- 模型名称和协议类型
- 模型是否是自托管或第三方（基于 IP 范围判断）
- 上下文窗口大小

它 **不会** 暴露后端 URL、后端 API key 或代理 API key。用户在页面里输入的 API key 只存在于客户端，不会发送到服务器。

对于公网部署，建议把配置生成器放在 nginx basic auth 后面，或者在初始化完成后直接关闭。

## Usage dashboard

Dashboard（`/usage`）要求你在 `usage_dashboard_password` 中配置密码。认证机制包括：

- 基于 HMAC 的 cookie（HttpOnly、SameSite=Strict，HTTPS 下带 Secure）
- 登录限流（和主 API 使用同样的按 IP 节流逻辑）
- 30 天 cookie 过期时间

## 部署建议

### 生产检查清单

1. 部署在带 TLS 的 nginx 后面（见 [deployment.md](deployment.md)）
2. `trusted_proxies` 只配置你的 nginx IP
3. 使用强且唯一的 API key（32+ 字符）
4. 将 `listen: "127.0.0.1:8080"` 绑定到本地回环地址
5. 配置生成器在初始化完成后关闭，或放到 nginx 鉴权后面
6. 开启 usage logging（`log_metrics: true`）用于监控
7. 为每个模型设置合理的 `timeout`

### nginx

nginx 提供 TLS 终止、连接限制和额外的一层安全防护。完整配置请看 [deployment.md](deployment.md)。

出于安全考虑，nginx 里最关键的配置包括：

```nginx
client_max_body_size 50m;        # 与代理的请求大小限制一致
limit_conn llm_conn 20;         # 每个 IP 的并发连接上限
proxy_buffering off;             # SSE 流式输出必须关闭 buffering
```

### Trusted proxies

请正确配置 `trusted_proxies`，这样代理会使用真实客户端 IP（来自 `X-Real-IP`）做限流，而不是把 nginx 的 IP 当成客户端：

```yaml
trusted_proxies:
  - "127.0.0.1"
  - "10.0.0.0/8"     # 如果 nginx 在另一台内网主机上
```

如果不配置，所有请求都会看起来来自 nginx 的 IP，这样一个攻击者就可能触发全局限流，影响所有用户。

## Processing pipeline 的安全性

内容处理 pipeline（vision、web search）会引入额外攻击面：

| 风险点 | 缓解方式 |
|---|---|
| 图片数量放大攻击 | 每次请求最多处理 10 张图片，超过部分会被替换成占位内容 |
| Tavily API key 出现在错误响应里 | Tavily 错误会做脱敏，只返回 HTTP 状态，不回传响应体 |
| 搜索 query 导致数据外泄 | 这是网页搜索本身固有的风险。如果你处理敏感数据，就不要配置 `web_search_key`，或按模型设置 `processors: {web_search_key: none}` 关闭搜索。 |
| vision 模型通过图片 URL 触发 SSRF | 某些 vision 后端可能会主动抓取 `http://` 图片 URL。Coding assistant 默认发送的是 `data:` base64。对于敏感网络环境，请单独验证你所用 vision 模型对远程 URL 的处理行为。 |

## 已知注意事项

- **没有内置 TLS 终止**：代理本身只提供明文 HTTP，请使用 nginx/Caddy 处理 TLS。
- **后端信任问题**：后端 URL 来自管理员配置。代理默认信任这些主机，并会用它们来做上下文窗口探测和 pipeline 处理。
- **配置生成器暴露信息**：启用后，模型名称和能力标记（vision、search）是公开可见的。这是为了易用性设计的，但在某些环境里可能不适合。
- **日志数据**：Usage 日志会包含模型名、key hash、token 计数和耗时。请妥善保护 SQLite 数据库文件。后端错误体会记录在服务端日志中，其中可能包含敏感基础设施信息；如果你把日志转发到第三方聚合平台，请考虑做日志脱敏。
