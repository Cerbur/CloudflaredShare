#!/usr/bin/env bash

set -euo pipefail

PORT="${PORT:-8000}"
HOST="${HOST:-127.0.0.1}"
DIR="${1:-$(pwd)}"

PYTHON_PID=""
CLOUDFLARED_PID=""
WATCHER_PID=""
LOG_FILE="$(mktemp -t cloudflared-tunnel.XXXXXX.log)"

URL=""
URL_FILE=""

write_url_file() {
  local url="$1"
  local tmp_file

  if [[ -z "${URL_FILE}" ]]; then
    return 0
  fi

  tmp_file="${URL_FILE}.$$"

  printf "%s\n" "${url}" > "${tmp_file}"
  mv "${tmp_file}" "${URL_FILE}"
}

extract_latest_url() {
  local latest_url

  latest_url="$(
    grep -Eo 'https://[-a-zA-Z0-9.]+\.trycloudflare\.com' "${LOG_FILE}" \
      | tail -n 1 || true
  )"

  printf "%s" "${latest_url}"
}

read_current_url() {
  if [[ -z "${URL_FILE}" || ! -f "${URL_FILE}" ]]; then
    return 0
  fi

  head -n 1 "${URL_FILE}"
}

notify_weixin_async() {
  local url="$1"
  local message
  local prompt

  message="$(
    printf "共享目录：%s\n链接发现变更：%s\n" "${SHARE_DIR}" "${url}"
  )"

  prompt="$(
    printf "请通过已配置的 Weixin 渠道发送以下原文消息给默认/home 用户，不要改写内容：\n\n%s" "${message}"
  )"

  (
    if ! command -v hermes >/dev/null 2>&1; then
      echo "Hermes 微信通知失败：未找到 hermes 命令" >&2
      exit 0
    fi

    hermes chat -Q --source tool --max-turns 8 -q "${prompt}" >/dev/null || {
      status=$?
      echo "Hermes 微信通知失败：${status}" >&2
    }
  ) &
}

watch_url_changes() {
  local latest_url
  local current_url=""

  while [[ -n "${CLOUDFLARED_PID}" ]] && kill -0 "${CLOUDFLARED_PID}" 2>/dev/null; do
    latest_url="$(extract_latest_url)"

    if [[ -n "${latest_url}" && "${latest_url}" != "${current_url}" ]]; then
      current_url="${latest_url}"
      write_url_file "${current_url}"
      notify_weixin_async "${current_url}"
    fi

    sleep 2
  done
}

copy_url() {
  local url

  url="$(read_current_url)"

  if [[ -z "${url}" ]]; then
    echo "当前还没有可复制的 URL"
    return 1
  fi

  if command -v pbcopy >/dev/null 2>&1; then
    printf "%s" "${url}" | pbcopy
    echo "已复制最新 URL 到剪贴板：${url}"
  elif command -v wl-copy >/dev/null 2>&1; then
    printf "%s" "${url}" | wl-copy
    echo "已复制最新 URL 到剪贴板：${url}"
  elif command -v xclip >/dev/null 2>&1; then
    printf "%s" "${url}" | xclip -selection clipboard
    echo "已复制最新 URL 到剪贴板：${url}"
  else
    echo "未找到剪贴板工具，最新 URL："
    echo "${url}"
  fi
}

print_url() {
  local url

  url="$(read_current_url)"

  if [[ -n "${url}" ]]; then
    echo "${url}"
  else
    echo "当前还没有 URL"
  fi
}

cleanup() {
  echo
  echo "正在关闭服务..."

  if [[ -n "${WATCHER_PID}" ]] && kill -0 "${WATCHER_PID}" 2>/dev/null; then
    kill "${WATCHER_PID}" 2>/dev/null || true
    wait "${WATCHER_PID}" 2>/dev/null || true
  fi

  if [[ -n "${CLOUDFLARED_PID}" ]] && kill -0 "${CLOUDFLARED_PID}" 2>/dev/null; then
    kill "${CLOUDFLARED_PID}" 2>/dev/null || true
    wait "${CLOUDFLARED_PID}" 2>/dev/null || true
  fi

  if [[ -n "${PYTHON_PID}" ]] && kill -0 "${PYTHON_PID}" 2>/dev/null; then
    kill "${PYTHON_PID}" 2>/dev/null || true
    wait "${PYTHON_PID}" 2>/dev/null || true
  fi

  rm -f "${LOG_FILE}"

  if [[ -n "${URL_FILE}" ]]; then
    rm -f "${URL_FILE}"
  fi

  echo "已退出。"
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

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

SHARE_DIR="$(pwd)"
URL_FILE="${SHARE_DIR}/.cloudflared-url"
rm -f "${URL_FILE}"

echo "共享目录：${SHARE_DIR}"
echo "URL 文件：${URL_FILE}"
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

cloudflared tunnel --url "http://localhost:${PORT}" >"${LOG_FILE}" 2>&1 &
CLOUDFLARED_PID="$!"

watch_url_changes &
WATCHER_PID="$!"

for i in {1..30}; do
  URL="$(read_current_url)"

  if [[ -n "${URL}" ]]; then
    echo "========================================"
    echo "公网访问 URL："
    echo
    echo "${URL}"
    echo
    echo "已写入 URL 文件：${URL_FILE}"
    echo
    copy_url
    echo
    echo "可用命令："
    echo "  copy / c     复制最新公网 URL"
    echo "  url          打印最新公网 URL"
    echo "  file         打印 URL 文件路径"
    echo "  logs         查看 cloudflared 日志"
    echo "  q / quit     关闭服务"
    echo
    echo "Ctrl + C 也可以关闭服务。"
    echo "========================================"
    echo

    break
  fi

  sleep 1
done

if [[ -z "${URL}" ]]; then
  echo "未能在 30 秒内解析到 trycloudflare URL。"
  echo
  echo "cloudflared 日志如下："
  echo
  cat "${LOG_FILE}"
  exit 1
fi

while true; do
  printf "> "

  if ! read -r cmd; then
    break
  fi

  case "${cmd}" in
    copy|c)
      copy_url
      ;;
    url)
      print_url
      ;;
    file)
      echo "${URL_FILE}"
      ;;
    logs)
      echo
      cat "${LOG_FILE}"
      echo
      ;;
    q|quit|exit)
      exit 0
      ;;
    "")
      ;;
    *)
      echo "未知命令：${cmd}"
      echo "可用命令：copy / c / url / file / logs / q"
      ;;
  esac
done
