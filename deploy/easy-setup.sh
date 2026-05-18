#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_DIR="$ROOT_DIR/out"

mkdir -p "$OUT_DIR"

prompt() {
  local var_name="$1"
  local label="$2"
  local default_value="${3:-}"
  local secret="${4:-false}"
  local value=""

  if [[ -n "$default_value" ]]; then
    if [[ "$secret" == "true" ]]; then
      read -r -s -p "$label [$default_value]: " value
      echo
    else
      read -r -p "$label [$default_value]: " value
    fi
    value="${value:-$default_value}"
  else
    if [[ "$secret" == "true" ]]; then
      read -r -s -p "$label: " value
      echo
    else
      read -r -p "$label: " value
    fi
  fi

  printf -v "$var_name" '%s' "$value"
}

random_key() {
  openssl rand -hex 24
}

prompt DOMAIN "Public domain for nginx" "llm.example.com"
prompt UPSTREAM_BASE_URL "Upstream model base URL" "https://apicodex.xyz/v1"
prompt UPSTREAM_API_KEY "Upstream API key" "" true
prompt MODEL_NAME "Model name exposed by the proxy" "gpt-5.4"
prompt PROXY_API_KEY "Proxy API key for your clients" "$(random_key)"
prompt ADMIN_PASSWORD "Admin dashboard password" "$(random_key)"
prompt LISTEN_ADDR "Internal listen address" "127.0.0.1:8080"
prompt TRUSTED_PROXY "Trusted proxy IP/CIDR" "127.0.0.1"
prompt USAGE_DB_PATH "Usage database path" "/var/lib/go-llm-proxy/usage.db"
prompt INSTALL_DIR "Install directory on server" "/etc/go-llm-proxy"
prompt BIN_PATH "Binary path on server" "/usr/local/bin/go-llm-proxy"

cat > "$OUT_DIR/config.yaml" <<EOF
listen: "$LISTEN_ADDR"
serve_config_generator: false

log_metrics: true
usage_db: $USAGE_DB_PATH
usage_dashboard: true
usage_dashboard_password: "$ADMIN_PASSWORD"

trusted_proxies:
  - "$TRUSTED_PROXY"

models:
  - name: $MODEL_NAME
    backend: $UPSTREAM_BASE_URL
    api_key: $UPSTREAM_API_KEY
    responses_mode: native
    timeout: 300

keys:
  - key: $PROXY_API_KEY
    name: admin
EOF

cat > "$OUT_DIR/go-llm-proxy.service" <<EOF
[Unit]
Description=go-llm-proxy
After=network.target

[Service]
Type=simple
ExecStart=$BIN_PATH -config $INSTALL_DIR/config.yaml
ExecReload=/bin/kill -HUP \$MAINPID
Restart=on-failure
RestartSec=5
LimitNOFILE=65536

NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
ReadOnlyPaths=$INSTALL_DIR
PrivateTmp=true

[Install]
WantedBy=multi-user.target
EOF

cat > "$OUT_DIR/nginx.conf" <<EOF
limit_conn_zone \$binary_remote_addr zone=llm_conn:10m;

server {
    server_name $DOMAIN;

    location / {
        proxy_pass http://$LISTEN_ADDR;

        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
        proxy_set_header Host \$host;

        proxy_buffering off;
        proxy_cache off;
        chunked_transfer_encoding on;

        proxy_read_timeout 600s;
        proxy_send_timeout 600s;
        proxy_connect_timeout 10s;

        client_max_body_size 50m;
        limit_conn llm_conn 20;
    }
}
EOF

cat > "$OUT_DIR/DEPLOY.md" <<EOF
# go-llm-proxy Easy Deploy

Generated files:

- config: $OUT_DIR/config.yaml
- systemd: $OUT_DIR/go-llm-proxy.service
- nginx: $OUT_DIR/nginx.conf

Suggested server steps:

1. Copy the binary to:
   \`$BIN_PATH\`
2. Copy the config to:
   \`$INSTALL_DIR/config.yaml\`
3. Create the usage DB directory:
   \`sudo mkdir -p $(dirname "$USAGE_DB_PATH")\`
4. Install the systemd unit:
   \`sudo cp $OUT_DIR/go-llm-proxy.service /etc/systemd/system/go-llm-proxy.service\`
5. Reload and start:
   \`sudo systemctl daemon-reload && sudo systemctl enable --now go-llm-proxy\`
6. Add the nginx server block from:
   \`$OUT_DIR/nginx.conf\`
7. Enable TLS with Certbot:
   \`sudo certbot --nginx -d $DOMAIN\`

Client connection info:

- Proxy base URL: https://$DOMAIN
- Proxy API key: $PROXY_API_KEY
- Admin login URL: https://$DOMAIN/admin/login
- Admin password: $ADMIN_PASSWORD
EOF

cat <<EOF

Generated deployment bundle:

- $OUT_DIR/config.yaml
- $OUT_DIR/go-llm-proxy.service
- $OUT_DIR/nginx.conf
- $OUT_DIR/DEPLOY.md

Client proxy API key:
$PROXY_API_KEY

Admin password:
$ADMIN_PASSWORD

Next:
1. Copy these files to your server.
2. Build or upload the go-llm-proxy binary.
3. Follow $OUT_DIR/DEPLOY.md.

EOF
