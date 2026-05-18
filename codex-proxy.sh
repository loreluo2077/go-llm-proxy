#!/usr/bin/env bash
# Start Codex against the local go-llm-proxy instance for this project only.

set -euo pipefail

codex \
  -c 'model="my-model"' \
  -c 'model_provider="go-llm-proxy"' \
  -c 'model_reasoning_effort="high"' \
  -c 'model_providers.go-llm-proxy.name="Go-LLM-Proxy"' \
  -c 'model_providers.go-llm-proxy.base_url="http://127.0.0.1:8081/v1"' \
  -c 'model_providers.go-llm-proxy.wire_api="responses"' \
  -c 'model_providers.go-llm-proxy.experimental_bearer_token="sk-change-me"' \
  "$@"
