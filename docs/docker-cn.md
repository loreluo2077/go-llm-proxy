# Docker 部署

一个配置文件，一条命令。

## 快速开始

```bash
cp config.yaml.example config.yaml
# 编辑 config.yaml —— 加入你的模型和密钥
docker compose -f docker/docker-compose.yml up -d
```

就这么简单。仓库自带的 `docker/docker-compose.yml` 会挂载你的配置文件以及一个持久化数据卷。

## 独立运行

如果你不想用 compose：

```bash
docker run --rm \
  -p 127.0.0.1:8080:8080 \
  -v $(pwd)/config.yaml:/config/config.yaml:ro \
  ghcr.io/yatesdr/go-llm-proxy:latest
```

## 启用功能

所有功能都通过 `config.yaml` 控制，不需要 CLI 参数：

```yaml
listen: "0.0.0.0:8080"           # Docker 网络下必须这样绑定

serve_config_generator: true      # 在 GET / 提供配置生成器页面
log_metrics: true                 # 把 usage 写入 SQLite
usage_db: /data/usage.db          # 保存在挂载卷中
usage_dashboard: true             # 在 /usage 提供 Web dashboard
usage_dashboard_password: "pick-a-password"
```

如果你启用了 usage 数据库，请挂载 `/data` 卷，以便在容器重启后保留数据：

```yaml
volumes:
  - ./config.yaml:/config/config.yaml:ro
  - proxy-data:/data
```

## Docker 网络

Docker 容器有自己的网络命名空间，需要特别注意两点：

**容器内的 `listen` 必须是 `"0.0.0.0:8080"`**（不能是 `127.0.0.1`），否则端口映射不会生效。

**`trusted_proxies`** 必须与 nginx 的来源地址匹配：
- 宿主机上的 nginx → Docker bridge gateway（通常是 `172.17.0.1`）
- 同一 Docker 网络内的容器化 nginx → 对应网络的子网地址

```yaml
trusted_proxies:
  - "172.17.0.1"
```

## 已发布镜像

GHCR 上提供多架构镜像：

```bash
docker pull ghcr.io/yatesdr/go-llm-proxy:latest
```

支持平台：`linux/amd64`、`linux/arm64`。

## 本地构建

```bash
docker build -t go-llm-proxy -f docker/Dockerfile .
docker run --rm \
  -p 127.0.0.1:8080:8080 \
  -v $(pwd)/config.yaml:/config/config.yaml:ro \
  go-llm-proxy
```

## 卷挂载

| 挂载点 | 作用 | 是否必需 |
|---|---|---|
| `/config/config.yaml` | 代理配置文件 | 是 |
| `/data` | usage 数据库持久化 | 仅在启用 `log_metrics` 时需要 |

配置文件建议以只读方式挂载（`:ro`）。`/data` 目录对容器内运行的 `app` 用户（UID 1000）是可写的。
