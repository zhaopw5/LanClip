# LanClip 局域网剪贴板协议 v1

本文档是 Windows 桌面端和 Android 客户端之间的**唯一协议约定**。Windows 桌面端版本 `0.1.1`、Android 客户端版本 `0.1.1`，协议号均为 `1`。双方只强制校验 `protocol`，`version` 仅用于展示/排障；示例中的 `version` 以 Windows 端为准。

- 传输：局域网内明文 HTTP/1.1，默认端口 `8765`。
- 编码：请求与响应除图片下载外均为 `application/json; charset=utf-8`。
- 时间：`createdAt` 为 Unix 毫秒时间戳（UTC）。
- 鉴权：除 `/api/ping`、`/api/pair` 外，所有 `/api/*` 请求必须带
  `Authorization: Bearer <token>`。
- 网络限制：服务端只接受回环、RFC1918 私网、链路本地、CGNAT/Tailscale（`100.64.0.0/10`）、
  IPv6 ULA/link-local 来源；其他公网来源返回 `403 forbidden_network`。服务端不依赖云。
- 内容限制：文字最多 `100000` 个 UTF-16 字符；图片原文件最多 `10 MiB`，
  只接受 `image/png` 和 `image/jpeg`，文件字节需能正常解码。请求体上限 `16 MiB`。
- 日志不得记录配对令牌、配对码、剪贴板正文或图片数据。

## 1. 配对与二维码

桌面端显示 6 位十进制配对码，默认有效期 600 秒；配对成功后立刻换新码。
连续失败 5 次后该来源 IP 被限制 60 秒（`429 rate_limited`）。

桌面端二维码内容为自定义 URI（参数值需 URL 编码）：

```
lanclip://pair?host=192.168.137.1&port=8765&code=123456&name=MY-PC
```

- `host`：手机可访问的 IPv4 地址（不带端口）。
- `port`：1–65535。
- `code`：6 位数字。
- `name`：电脑名称，仅用于展示。

手机扫码后仍走下面的配对接口；二维码里没有令牌，不能绕过配对码。

### `GET /api/ping`（无需鉴权）

用于确认地址可达，返回 `200`：

```json
{"ok":true,"app":"LanClip","protocol":1,"version":"0.1.1","serverName":"MY-PC"}
```

### `POST /api/pair`

请求：

```json
{"code":"123456","deviceName":"Pixel 8","platform":"android"}
```

- `deviceName`：1–48 字符；客户端可传系统机型名。
- `platform`：固定 `"android"`。

成功 `200`：

```json
{
  "ok": true,
  "token": "<64 位十六进制随机令牌>",
  "deviceId": "d_<16 位十六进制>",
  "serverName": "MY-PC",
  "version": "0.1.1",
  "protocol": 1
}
```

错误（统一错误格式，见第 4 节）：

- `400 invalid_code` / `400 bad_request`
- `429 rate_limited`
- `403 forbidden_network`

客户端必须保存 `token`、`deviceId`、`serverName`、电脑地址和端口。令牌只在配对成功时返回一次。
重新连接时先用 `/api/info` 验证旧令牌；返回 `401` 时回到配对页。

## 2. 数据模型：Clip

```json
{
  "id": "c_3f9a1b2c4d5e6f70",
  "seq": 12,
  "kind": "text",
  "text": "你好，LanClip",
  "size": 17,
  "chars": 11,
  "createdAt": 1765860000123,
  "source": "pc",
  "sourceName": "MY-PC",
  "sha256": "…64 位十六进制…"
}
```

图片 Clip：

```json
{
  "id": "c_0123456789abcdef",
  "seq": 13,
  "kind": "image",
  "mime": "image/png",
  "size": 48213,
  "width": 1280,
  "height": 720,
  "createdAt": 1765860001234,
  "source": "phone",
  "sourceName": "Pixel 8",
  "sha256": "…64 位十六进制…"
}
```

- `seq`：全局单调递增，从 1 开始，是同步游标。
- `kind`：`"text"` 或 `"image"`。
- `text`：仅文字 Clip 有；按原文保存（不裁剪、不改换行）。
- `size`：文字为 UTF-8 字节数；图片为文件字节数。
- `chars`：仅文字 Clip 有，UTF-16 字符数（Java `String.length()`）。
- `source`：`"pc"` 或 `"phone"`。
- `sourceName`：产生该内容的设备名称。
- `sha256`：文字为 UTF-8 字节的 SHA-256；图片为图片文件字节的 SHA-256。
- 图片字节通过 `GET /api/media/{id}` 获取，不在列表 JSON 中内联。
- 可选字段（`POST /api/clips` 带 `clientId` 时由服务端持久化，供重试/重启后幂等识别）：
  `clientId`（客户端幂等键）与 `deviceId`（提交该 Clip 的已配对设备 ID）。客户端应忽略未知字段；
  这两个字段不是敏感信息，可能出现在返回的 Clip 对象中。

## 3. 接口

### `GET /api/info`（鉴权）

```json
{
  "ok": true,
  "serverName": "MY-PC",
  "version": "0.1.1",
  "protocol": 1,
  "latestSeq": 13,
  "deviceId": "d_…",
  "deviceName": "Pixel 8"
}
```

### `GET /api/clips`（鉴权）

查询参数：

- `after`：可选，`long`，返回 `seq > after` 的 Clip。省略时返回**最新的** `limit` 条。
- `limit`：1–100，默认 50。
- `wait`：0–25 秒，默认 0。仅当带 `after` 且当前没有新内容时挂起等待，有新 Clip 立即返回。
  客户端长轮询建议 `wait=20`，HTTP 读超时 35 秒。

响应 `200`：

```json
{
  "ok": true,
  "clips": [],
  "cursor": 13,
  "latestSeq": 13
}
```

- 返回的 `clips` 永远按 `seq` 升序。
- 首次无 `after`：返回最新 `limit` 条（升序）；`cursor` 为最后一条的 `seq`，无内容为 `0`。
- 带 `after`：返回最小的至多 `limit` 条 `seq > after`；`cursor` 为最后返回的 `seq`，
  若本次没有新内容则等于请求的 `after`。
- 客户端下次请求把 `cursor` 作为 `after`。若一次返回满 `limit` 条，应立刻继续拉取。
- `latestSeq` 是服务端当前最大 `seq`（可能大于本次 `cursor`）。

### `POST /api/clips`（鉴权）

手机把内容送到电脑；服务端保存历史并立即写入电脑剪贴板。

文字：

```json
{"kind":"text","text":"原文","clientId":"可选，幂等键，≤64 字符"}
```

图片：

```json
{"kind":"image","mime":"image/jpeg","dataBase64":"<Base64>","clientId":"可选，幂等键，≤64 字符"}
```

- 成功 `201`：
  ```json
  {"ok":true,"clip":{…}}
  ```
- 相同设备在 10 分钟内重复提交同一个 `clientId` 时，返回 `200` 与原来的 Clip，不重复写入历史/剪贴板。
  幂等窗口会随 Clip 元数据持久化，服务端重启后仍能识别 10 分钟内的重试。
- 空文字、空白图片、非法 Base64、无法解码/截断的图片（PNG 校验分块/CRC/zlib 数据完整性，JPEG 校验 EOI 并强制完整解码）：`400 bad_request`。服务端不会把截断图片写入历史或剪贴板。
- 不支持的 MIME：`400 unsupported_media`。
- 超出大小：`413 too_large`。
- Android 发送前把图片统一转成 JPEG（质量约 88，最长边 ≤2560）或带透明通道的 PNG，
  避免 HEIC/WebP 等格式在电脑端无法解码。

### `GET /api/media/{id}`（鉴权）

- 成功 `200`：原始图片字节，`Content-Type` 为 `image/png` 或 `image/jpeg`，
  `ETag` 为 `"<sha256>"`，`Cache-Control: private, max-age=31536000, immutable`。
- 非图片或不存在：`404 not_found`。
- 客户端可带 `If-None-Match`，命中返回 `304`（可选优化）。

## 4. 错误格式与错误码

所有 JSON 错误：

```json
{"ok":false,"error":"invalid_code"}
```

可追加 `message`（仅供日志/调试，客户端显示自己的本地化文案，不直接展示该字段）。

| HTTP | error | 含义 / 客户端处理 |
|---|---|---|
| 400 | `bad_request` | 参数不合法 |
| 400 | `invalid_code` | 配对码错误或过期，提示看电脑端新码 |
| 400 | `unsupported_media` | 图片格式不支持 |
| 401 | `unauthorized` | 令牌无效，清掉配对信息并回到配对页 |
| 403 | `forbidden_network` | 非局域网来源 |
| 404 | `not_found` | Clip 或图片不存在 |
| 405 | `method_not_allowed` | 方法不对 |
| 413 | `too_large` | 内容超过限制（含请求体超限） |
| 429 | `rate_limited` | 配对尝试过多，等一分钟 |
| 500 | `internal` | 服务端异常；看电脑端 `server.log` |

## 5. 剪贴板同步语义

- 电脑端监听 Windows 剪贴板（`WM_CLIPBOARDUPDATE`），用户新复制的文字或图片自动生成
  `source="pc"` 的 Clip 并广播给手机。
- 手机通过 `POST /api/clips` 送来的内容生成 `source="phone"` 的 Clip，服务端**自动写入电脑剪贴板**。
- 桌面端从历史重新复制时不再生成新 Clip；写剪贴板引起的系统回调不得回环成第二条 Clip。
- 电脑端启动时不会自动上传启动前已有的剪贴板；用户复制新内容、点「同步当前剪贴板」，
  或手机发来内容后才进入历史。
- Android 10+ 限制后台读取剪贴板。手机端第一版在应用前台由用户点「发送手机剪贴板」，
  或通过系统分享面板把文字/图片分享给 LanClip；不声称后台自动监听。
- 手机端拿到电脑内容后点「复制」，再切到目标应用粘贴。

## 6. 兼容性

- 客户端在 `/api/pair` 成功响应和 `/api/info` 中检查 `protocol == 1`；不一致时提示升级。
- 新增字段必须向后兼容（客户端忽略未知字段）；破坏性变更提升 `protocol`。
