# go-llm-proxy Easy Deploy

Generated files:

- config: /Users/a1/Documents/ai/go-llm-proxy/deploy/out/config.yaml
- systemd: /Users/a1/Documents/ai/go-llm-proxy/deploy/out/go-llm-proxy.service
- nginx: /Users/a1/Documents/ai/go-llm-proxy/deploy/out/nginx.conf

Suggested server steps:

1. Copy the binary to:
   `/usr/local/bin/go-llm-proxy`
2. Copy the config to:
   `/etc/go-llm-proxy/config.yaml`
3. Create the usage DB directory:
   `sudo mkdir -p /var/lib/go-llm-proxy`
4. Install the systemd unit:
   `sudo cp /Users/a1/Documents/ai/go-llm-proxy/deploy/out/go-llm-proxy.service /etc/systemd/system/go-llm-proxy.service`
5. Reload and start:
   `sudo systemctl daemon-reload && sudo systemctl enable --now go-llm-proxy`
6. Add the nginx server block from:
   `/Users/a1/Documents/ai/go-llm-proxy/deploy/out/nginx.conf`
7. Enable TLS with Certbot:
   `sudo certbot --nginx -d llm.example.com`

Client connection info:

- Proxy base URL: https://llm.example.com
- Proxy API key: 20db83be8916dba894a4a8f396cc649045f454a706751c67
- Admin login URL: https://llm.example.com/admin/login
- Admin password: eee33fb22170ae5c292f4086354bd4da4b6146d5357fd8d7
