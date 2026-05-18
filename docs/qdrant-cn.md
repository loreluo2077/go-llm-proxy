# Qdrant 向量数据库代理

该代理可以作为 [Qdrant](https://qdrant.tech/) 向量数据库的前置网关，增加认证能力以及自动多租户隔离。

## 配置

```yaml
services:
  qdrant:
    backend: http://192.168.5.143:6333
    api_key: your-qdrant-backend-key    # 可选，转发给 Qdrant
    app_keys:
      - name: webapp
        key: qd-webapp-abc123
      - name: crawler
        key: qd-crawler-def456
```

- **`backend`** —— Qdrant 服务地址
- **`api_key`** —— 发送给 Qdrant 后端的 API key（可选）
- **`app_keys`** —— 代理层认证使用的应用 key 列表

`app_keys` 与模型 API key 是分离的。这样你可以只授予 Qdrant 访问权限，而不暴露 LLM 模型，反之亦然。

## 使用方式

通过 `/qdrant/*` 路径并携带 app key 访问 Qdrant：

```bash
# 列出 collection
curl https://your-proxy/qdrant/collections \
  -H "Authorization: Bearer qd-webapp-abc123"

# 插入 points
curl -X PUT https://your-proxy/qdrant/collections/docs/points \
  -H "Authorization: Bearer qd-webapp-abc123" \
  -H "Content-Type: application/json" \
  -d '{
    "points": [
      {"id": 1, "vector": [0.1, 0.2, ...], "payload": {"text": "..."}}
    ]
  }'

# 搜索
curl -X POST https://your-proxy/qdrant/collections/docs/points/search \
  -H "Authorization: Bearer qd-webapp-abc123" \
  -H "Content-Type: application/json" \
  -d '{"vector": [0.1, 0.2, ...], "limit": 5}'
```

## 应用隔离

代理会自动隔离每个应用的数据：

1. **写入时**（`PUT /collections/*/points`）—— 代理会向每个 point 的 payload 注入 `"app": "<app_name>"`
2. **搜索时**（`POST /collections/*/points/search|scroll|query`）—— 代理会自动添加过滤条件，仅返回调用方所属应用的数据
3. **删除时**（`POST /collections/*/points/delete`）—— 过滤条件会保证应用只能删除自己的 points

对客户端来说这一切都是透明的。应用本身不需要了解隔离实现——它们只会看到自己的数据。

### 示例

当 `webapp` 插入一个 point 时：

```json
{"points": [{"id": 1, "vector": [...], "payload": {"text": "..."}}]}
```

代理会把它改写成：

```json
{"points": [{"id": 1, "vector": [...], "payload": {"text": "...", "app": "webapp"}}]}
```

当 `webapp` 发起搜索时：

```json
{"vector": [...], "limit": 5}
```

代理会把它改写成：

```json
{"vector": [...], "limit": 5, "filter": {"must": [{"key": "app", "match": {"value": "webapp"}}]}}
```

因此 `crawler` 看不到 `webapp` 的向量数据，反过来也一样。

## 支持的端点

所有 Qdrant REST API 端点都支持。代理会在应用认证和隔离转换之后，把请求透传给后端。

常见端点包括：
- `GET /collections` —— 列出 collections
- `PUT /collections/{name}` —— 创建 collection
- `GET /collections/{name}` —— 查看 collection 信息
- `PUT /collections/{name}/points` —— upsert points
- `POST /collections/{name}/points/search` —— 向量搜索
- `POST /collections/{name}/points/scroll` —— 滚动读取 points
- `POST /collections/{name}/points/query` —— 查询 points
- `POST /collections/{name}/points/delete` —— 删除 points

## 日志

如果启用了 usage 数据库，Qdrant 请求也会记录进去，特征如下：
- `model` 字段固定为 `qdrant`
- `endpoint` 记录完整路径（例如 `/qdrant/collections/docs/points/search`）
- 会记录请求/响应字节数
- 会记录耗时
