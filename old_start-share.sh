#!/usr/bin/env bash

set -euo pipefail

PORT="${PORT:-8000}"
HOST="127.0.0.1"
DIR="${1:-$(pwd)}"

PYTHON_PID=""
CLOUDFLARED_PID=""
LOG_FILE="$(mktemp -t cloudflared-tunnel.XXXXXX.log)"

cleanup() {
  echo
  echo "正在关闭服务..."

  if [[ -n "${CLOUDFLARED_PID}" ]] && kill -0 "${CLOUDFLARED_PID}" 2>/dev/null; then
    kill "${CLOUDFLARED_PID}" 2>/dev/null || true
  fi

  if [[ -n "${PYTHON_PID}" ]] && kill -0 "${PYTHON_PID}" 2>/dev/null; then
    kill "${PYTHON_PID}" 2>/dev/null || true
  fi

  rm -f "${LOG_FILE}"

  echo "已退出。"
}

trap cleanup EXIT INT TERM

command -v python3 >/dev/null 2>&1 || {
  echo "错误：未找到 python3"
  exit 1
}

command -v cloudflared >/dev/null 2>&1 || {
  echo "错误：未找到 cloudflared"
  echo "可以先执行：brew install cloudflared"
  exit 1
}

if [[ ! -d "${DIR}" ]]; then
  echo "错误：目录不存在：${DIR}"
  exit 1
fi

cd "${DIR}"

echo "共享目录：$(pwd)"
echo "本地服务：http://${HOST}:${PORT}"
echo

python3 -m http.server "${PORT}" --bind "${HOST}" >/dev/null 2>&1 &
PYTHON_PID="$!"

sleep 1

if ! kill -0 "${PYTHON_PID}" 2>/dev/null; then
  echo "错误：Python HTTP 服务启动失败，端口可能被占用：${PORT}"
  exit 1
fi

echo "Python HTTP 服务已启动，PID=${PYTHON_PID}"
echo "正在启动 Cloudflare Tunnel..."
echo

cloudflared tunnel --url "http://localhost:${PORT}" 2>&1 | tee "${LOG_FILE}" &
CLOUDFLARED_PID="$!"

URL=""

for i in {1..30}; do
  URL="$(grep -Eo 'https://[-a-zA-Z0-9.]+\.trycloudflare\.com' "${LOG_FILE}" | head -n 1 || true)"

  if [[ -n "${URL}" ]]; then
    echo
    echo "========================================"
    echo "公网访问 URL："
    echo
    echo "${URL}"
    echo
    echo "已复制到剪贴板。Ctrl + C 可同时关闭服务。"
    echo "========================================"
    echo

    if command -v pbcopy >/dev/null 2>&1; then
      printf "%s" "${URL}" | pbcopy
    fi

    break
  fi

  sleep 1
done

if [[ -z "${URL}" ]]; then
  echo
  echo "未能在 30 秒内解析到 trycloudflare URL。"
  echo "cloudflared 日志如下："
  echo
  cat "${LOG_FILE}"
  exit 1
fi

wait
