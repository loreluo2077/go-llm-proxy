# 部署

go-llm-proxy 的生产部署说明。

## 生产部署检查清单

1. 部署在带 TLS 的 nginx 后面（见下方 [nginx 配置](#nginx)）
2. 仅绑定本地回环地址：`listen: "127.0.0.1:8080"`
3. 将 `trusted_proxies` 配置为你的 nginx IP
4. 使用足够强的 API key（32+ 字符）—— 可通过 `./go-llm-proxy -adduser` 生成
5. 为每个模型设置合理的 `timeout`（默认 300 秒）
6. 启用 usage logging：`log_metrics: true`
7. 配置生成器在部署完成后关闭，或放到 nginx 鉴权之后
8. 配置 systemd 自动重启（见下文）

## 可选系统依赖

如果你要处理扫描版 PDF，并希望通过栅格化走 OCR（推荐用于 paddleOCR-VL 这类专门 OCR 模型）：

```bash
sudo apt install poppler-utils   # 提供 pdftoppm，用于 PDF → PNG
```

如果没有这个依赖，扫描版 PDF 会退回到视觉模型直接处理原始 PDF——虽然也能工作，但更慢。细节见 [pipeline.md](pipeline.md)。

## 二进制运行

```bash
./go-llm-proxy -config /path/to/config.yaml
```

## 热重载

代理会在磁盘上的 `config.yaml` 发生变化时自动重载（基于文件系统通知）。你只需要保存文件，不需要手动操作。

你也可以通过 `SIGHUP` 手动触发重载：

```bash
kill -HUP $(pidof go-llm-proxy)
```

如果新配置校验失败，旧配置会继续保持生效，同时记录错误日志。

## systemd

创建 `/etc/systemd/system/go-llm-proxy.service`：

```ini
[Unit]
Description=go-llm-proxy
After=network.target

[Service]
Type=simple
ExecStart=/usr/local/bin/go-llm-proxy -config /etc/go-llm-proxy/config.yaml
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=5
LimitNOFILE=65536

# 安全加固
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
ReadOnlyPaths=/etc/go-llm-proxy
PrivateTmp=true

[Install]
WantedBy=multi-user.target
```

启用并启动：

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now go-llm-proxy
```

重载配置：

```bash
sudo systemctl reload go-llm-proxy
```

## nginx

把下面内容加到你现有的 TLS server block 中，例如由 Certbot 管理的那个：

```nginx
# 按 IP 限制并发连接（放在 http 块里，或共享配置片段中）。
limit_conn_zone $binary_remote_addr zone=llm_conn:10m;

server {
    server_name llm.example.com;

    location / {
        proxy_pass http://127.0.0.1:8080;

        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_set_header Host $host;

        proxy_buffering off;
        proxy_cache off;
        chunked_transfer_encoding on;

        proxy_read_timeout 600s;
        proxy_send_timeout 600s;
        proxy_connect_timeout 10s;

        client_max_body_size 50m;

        # 限制每个 IP 的并发连接数，防止资源耗尽。
        limit_conn llm_conn 20;
    }
}
```

让 nginx 保持“纯透传代理”角色即可。`go-llm-proxy` 会把 `/v1/...` 和 `/anthropic/...` 请求映射到各自配置的后端 base URL，包括像 `https://api.z.ai/api/coding/paas/v4` 这样的特殊供应商路径。

如果代理和 nginx 不在同一台机器上，把 `proxy_pass` 改成代理所在主机的 IP 即可，例如 `http://192.168.5.144:8080`。

## TLS

**每个请求都会携带 API key。** 如果没有 TLS，这些 key 会暴露在网络上，因此一定要在 nginx 上做 TLS 终止。

### Certbot（Let's Encrypt）

如果是面向公网、并且有域名的服务器，最简单的路径是：

```bash
sudo apt install certbot python3-certbot-nginx   # Debian/Ubuntu
sudo certbot --nginx -d llm.example.com
```

Certbot 会自动修改你的 nginx 配置，加入 `listen 443 ssl` 以及证书路径，并设置自动续期。你不需要手动管理证书。

### 自签名证书

如果是内网 / 实验室环境，没有公网域名：

```bash
openssl req -x509 -nodes -days 365 -newkey rsa:2048 \
  -keyout /etc/ssl/private/llm-proxy.key \
  -out /etc/ssl/certs/llm-proxy.crt \
  -subj "/CN=llm.internal"
```

然后在 nginx server block 里加入：

```nginx
listen 443 ssl;
ssl_certificate /etc/ssl/certs/llm-proxy.crt;
ssl_certificate_key /etc/ssl/private/llm-proxy.key;
```

连接到自签名证书端点的客户端，需要关闭证书校验，或信任对应 CA。对 coding assistant 来说，这通常意味着设置环境变量（例如 `NODE_TLS_REJECT_UNAUTHORIZED=0`）或配置系统信任证书存储。
