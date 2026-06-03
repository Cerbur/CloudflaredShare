# CloudflaredShare

一个很轻的本地目录临时分享脚本：用 Python 启动本地静态文件服务，再通过 Cloudflare Tunnel 生成公网访问链接。

适合临时分享静态页面、构建产物、截图包、PDF、demo 文件夹等内容。不需要部署服务器，也不需要把文件上传到网盘。

## 功能

- 一条命令把本地目录暴露成临时公网 URL
- 自动复制最新 URL 到剪贴板
- 把最新 URL 写入共享目录下的 `.cloudflared-url`
- 监听 Cloudflare Tunnel URL 变化
- 如果本机配置了 `hermes`，会尝试通过微信渠道发送链接通知
- 退出时自动关闭本地 HTTP 服务和 tunnel 进程

## 依赖

必需：

- `bash`
- `python3`
- `cloudflared`

macOS 可以用 Homebrew 安装 `cloudflared`：

```bash
brew install cloudflared
```

可选：

- `pbcopy`、`wl-copy` 或 `xclip`：用于复制链接到剪贴板
- `hermes`：用于把链接发送到已配置的微信渠道

## 使用

分享当前目录：

```bash
./start-share.sh
```

分享指定目录：

```bash
./start-share.sh ./dist
```

指定端口或监听地址：

```bash
PORT=9000 ./start-share.sh ./dist
HOST=0.0.0.0 PORT=9000 ./start-share.sh ./dist
```

启动成功后，脚本会打印公网访问 URL，并进入交互模式。

## 交互命令

```text
copy / c     复制最新公网 URL
url          打印最新公网 URL
file         打印 URL 文件路径
logs         查看 cloudflared 日志
q / quit     关闭服务
```

也可以直接按 `Ctrl + C` 退出。

## 安全提醒

这个工具会把指定目录通过公网临时链接暴露出去。分享前请确认目录里没有敏感内容，例如：

- `.env`
- 私钥、证书、token
- 未公开代码或内部文档
- 浏览器导出的数据、聊天记录、个人照片
- `.git` 目录或包含历史记录的项目目录

更推荐分享构建后的静态产物目录，例如 `dist`、`build`、`public`，而不是整个源码仓库。

## 工作原理

脚本会执行两件事：

1. 使用 `python3 -m http.server` 在本机启动静态文件服务。
2. 使用 `cloudflared tunnel --url` 为本地服务创建一个临时公网 URL。

Cloudflare Tunnel 生成的 URL 通常形如：

```text
https://example.trycloudflare.com
```

脚本会从 `cloudflared` 日志中提取最新 URL，并写入 `.cloudflared-url`。

## License

MIT
