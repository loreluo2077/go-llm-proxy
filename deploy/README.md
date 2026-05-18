# Easy Server Setup

Use `easy-setup.sh` to generate a production-ready deployment bundle.

```bash
cd deploy
chmod +x easy-setup.sh
./easy-setup.sh
```

It will ask for:

- public domain
- upstream model URL
- upstream API key
- exposed model name
- proxy API key
- admin password

Then it generates:

- `out/config.yaml`
- `out/go-llm-proxy.service`
- `out/nginx.conf`
- `out/DEPLOY.md`

Recommended target layout on the server:

- binary: `/usr/local/bin/go-llm-proxy`
- config: `/etc/go-llm-proxy/config.yaml`
- usage DB: `/var/lib/go-llm-proxy/usage.db`

This path keeps the service easy to operate with `systemd` and `nginx`.
