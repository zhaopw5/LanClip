# LanClip · Phase 06-R 图标候选素材（A–F）

> **复审修订稿（Phase 06-R），设计评审用，不是生产资源。**
> **本轮推荐：F「双屏一线 / Screen Link」** 作为应用主图标（最终方案待用户确认；定稿前不动生产图标）。
> **A–C 初轮三套原样保留**；新增 **D 搭档 / Screen Pair**（极简电脑 + 手机）、**E 切流 / Cutflow**（负空间双向箭头）、**F 双屏一线 / Screen Link**（改良 A）。
> 完整中文论证、新旧推荐取舍、产品名说明与评审问题见 [`docs/roadmap/06-icon-candidates.md`](../../../roadmap/06-icon-candidates.md)。
> 本次只新增 / 更新本目录与那份评审文档；**没有**改动生产图标 / 资源、应用名、包名、签名、配对 URI、安装或数据路径、`dist/` 或任何源码；没有 commit / push。

## 先看这些

| 想看什么 | 打开 |
|---|---|
| **新主评审图（A–F 六套，1800×2180）** | [`icon-candidates-comparison-6.png`](icon-candidates-comparison-6.png) · 可查看源 [`icon-candidates-comparison-6.html`](icon-candidates-comparison-6.html) |
| **界面语境图（A–F 放进 Windows + Android，1800×840）** | [`icon-in-context.png`](icon-in-context.png) · 可查看源 [`icon-in-context.html`](icon-in-context.html) |
| **F 的最终 SVG（UI 设计稿请用这个）** | [`icon-f-screenlink.svg`](icon-f-screenlink.svg)（默认墨底纸标）· [`icon-f-screenlink-light.svg`](icon-f-screenlink-light.svg)（纸底反白） |
| 初轮 A–C 评审图（**保留未改**） | [`icon-candidates-comparison.png`](icon-candidates-comparison.png)（1800×1440）· [`icon-candidates-comparison.html`](icon-candidates-comparison.html) |
| 附加像素放大检查图（**仅初轮 A–C**，非实际尺寸） | [`icon-pixel-proof.png`](icon-pixel-proof.png)（1540×860；直接裁自初轮 A–C 图；六套的 1:1 校验见 `build/verify.py`） |

> 命名：新主图是 `icon-candidates-comparison-6.png`；旧 `icon-candidates-comparison.png` 只是 **A–C 初轮图**，两者都保留。`icon-pixel-proof.png` 也只是 **初轮 A–C** 的放大检查图，不是六套的 1:1 依据（六套 16/24/32 实像素由 `build/verify.py` 在 `icon-candidates-comparison-6.png` 上逐枚模板匹配验证，36/36 通过）。

## 六套候选与命名

| 编号 | 中文 / 英文 | 文件名 key | 方向 | 本轮定位 |
|---|---|---|---|---|
| A | 双屏牵桥 / Linked Screens | `a-linked` | 双设备互联（初轮） | 初轮推荐，保留原稿对照；拱形仍可能像耳机 / 挂锁 |
| B | 对流结 / Counterflow | `b-flow` | 双向流动（初轮） | 保留；文件传输 / 双向交换的功能图标语汇 |
| C | 三叶集 / Trio Hub | `c-modules` | 模块组合（初轮） | 保留；「更多工具 / 模块中心」入口与模块分类色 |
| D | 搭档 / Screen Pair | `d-pair` | 极简双端（新增） | 最直白的「显示器 + 手机」，无连接线；备选 |
| E | 切流 / Cutflow | `e-cutflow` | 负空间对流（新增） | 两枚胶囊 + 负空间反向箭头；文件传输 / 双向流备选 |
| F | **双屏一线 / Screen Link** | `f-screenlink` | 改良 A（新增） | **本轮推荐**：保留「双设备 + 连接」，去拱桥、强化屏幕特征，朱砂横线连接 |

每个候选的命名规则一致（以 `f-screenlink` 为例）：

```
icon-f-screenlink.svg                 512 母稿 · 墨底纸标（默认）
icon-f-screenlink-light.svg           512 母稿 · 纸底墨标（反白）
small/f-screenlink-{16,24,32}.svg     16 / 24 / 32 px 光学校正稿（独立绘制，非缩放）
tray/f-screenlink-{16,24,32}.svg      单色托盘稿（currentColor，透明底）
android/f-screenlink-background.svg   Android 自适应背景层（108dp，墨 #13282D）
android/f-screenlink-foreground.svg   Android 自适应前景层（MEC 居中，32dp，33dp 安全区）
android/f-screenlink-monochrome.svg   Android 13+ 主题单色层（白色；启动器取色）
android/f-screenlink-adaptive-72.svg  72dp 评审预览（合成 108dp 层的中央 72dp 可见窗口）
png/f-screenlink-{16,24,32,48,64,256,512}.png    默认墨底 PNG（RGBA 透明圆角）
png/f-screenlink-light-{256,512}.png              纸底反白 PNG
png/tray-f-screenlink-{ink,paper}-{16,24,32}.png  单色托盘 PNG（墨 / 纸两色）
```

其余 D = `d-pair`、E = `e-cutflow` 以及 A–C 同理。

## 文件地图

```
docs/design/phase-06/icons/
├─ README.md                              本文件
├─ icon-candidates-comparison-6.png/.html 新主评审图 A–F（1800×2180）与源
├─ icon-in-context.png/.html              A–F 在 Windows + Android 界面语境（1800×840）与源
├─ icon-candidates-comparison.png/.html   初轮 A–C 评审图（1800×1440，保留未改）
├─ icon-pixel-proof.png                   初轮 A–C 的附加放大检查图（1540×860，非实际尺寸）
├─ icon-{a-linked,b-flow,c-modules,d-pair,e-cutflow,f-screenlink}.svg          6 张默认母稿
├─ icon-{...}-light.svg                                                        6 张反白母稿
├─ small/{key}-{16,24,32}.svg                                                  18 张小尺寸光学校正稿
├─ tray/{key}-{16,24,32}.svg                                                   18 张单色托盘稿
├─ android/{key}-{background,foreground,monochrome,adaptive-72}.svg            24 张 Android 层 / 预览
├─ png/                                                                        90 张导出 PNG
└─ build/
   ├─ render_exports.py     从 SVG 重出 90 张 PNG（Edge headless，1:1）
   ├─ render_sheet.py       重出 icon-candidates-comparison-6.png 与 icon-in-context.png（--with-old 可重出初轮图）
   ├─ make_pixel_proof.py   重出初轮 A–C 的 icon-pixel-proof.png（放大检查，非必需）
   └─ verify.py             只读自检 + Android 2× 渲染几何校验；0 = 全绿
```

**SVG 共 72 个**（6 默认母稿 + 6 反白母稿 + 18 小尺寸 + 18 托盘 + 24 Android 层/预览）、**PNG 共 90 张**（默认 42 + 反白 12 + 托盘 36）。全部为手写 SVG 几何（`rect` / `circle` / `path` + E 的负空间 `mask` 与 D 单色层的分离 `mask`），无嵌入位图、无渐变、无滤镜、无文字、无脚本、无外链。`#000000` / `#FFFFFF` 仅用于 mask 内部的遮罩 / 透出定义，不是图形色。

**PNG 明细（`png/`，90 张）**

| 命名 | 数量 | 说明 |
|---|---|---|
| `{key}-{16,24,32,48,64,256,512}.png` | 42 | 默认墨底纸标：16/24/32 来自 `small/` 光学校正稿；48/64/256/512 从 512 母稿直接按目标尺寸矢量渲染。RGBA，圆角外透明。 |
| `{key}-light-{256,512}.png` | 12 | 纸底墨标反白版（深色展示 / 浅色主题备选）。RGBA。 |
| `tray-{key}-{ink,paper}-{16,24,32}.png` | 36 | 单色托盘稿：`ink`（#13282D）给浅托盘，`paper`（#F7F2E9）给深托盘。透明底。 |

## 推荐 F 与给 UI 的用法

- **应用主图标推荐 F「双屏一线 / Screen Link」**（默认 `icon-f-screenlink.svg`，墨底纸标）。它保留 A 的「两台设备 + 一道连接」骨架：
  - 左：带底座 + 两条内容短线的**显示器**；右：带听筒槽 + 一条内容短线的**手机** → 两块明确读作屏幕 / 设备；
  - 连接：**一道横向朱砂圆头线**（从显示器空白屏幕区横跨到手机）→ 没有拱形，不再像耳机 / 挂锁；
  - 16 px：显示器 8×5.2、手机 3.3×9.1、红线 1.9 px、底座保留 → 在任务栏实像素里仍读作「两块 + 红线」。
- **UI 里怎么用**：浅色应用界面 / 浅色任务栏 → `icon-f-screenlink.svg`（或 `png/f-screenlink-{16,24,32,48,64,256,512}.png`）；深色应用界面（标题栏 / 侧栏 / 深色启动页）→ `icon-f-screenlink-light.svg`（纸底反白）；Android 启动图标 → `android/f-screenlink-adaptive-72.svg` 的层组合；单色托盘 → `tray/f-screenlink-*.svg` / `png/tray-f-screenlink-*`。`icon-in-context.png` 展示了同一套界面语境下 A–F 的并排效果（深色应用内用反白、深色任务栏仍用默认墨底，与评审图一致）。
- **A 保留为初轮原稿**（`icon-a-linked*.svg` 等全部不动），不再作为本轮推荐；**B → 文件传输 / 对流语汇**；**C → 更多工具 / 模块入口**；**D → 最直白的双端备选**；**E → 双向流 / 文件传输备选**。最终方案待用户确认。

## 调色板与对比度

| 名称 | 色值 | 用在哪里 | 对墨 #13282D | 对纸 #F7F2E9 |
|---|---|---|---|---|
| 墨 Ink（默认底） | `#13282D` | 母稿底、纸底标记、Android 背景 | — | 13.76 : 1 |
| 深墨 Deep ink | `#10272C` | 评审页文字 / 推荐条 / UI 深色 | — | 13.96 : 1 |
| 暖纸 Paper | `#F7F2E9` | 墨底标记；反白底（亦可用 `#F6F2EA`） | 13.76 : 1 | — |
| 朱砂 Vermilion | `#E4573B` | A 桥 / B 一流 / D 手机 / E 上胶囊 / F 连线；C 反白枢纽 | 4.18 : 1 | 3.29 : 1 |
| 青绿 Teal | `#1B7F78` | 纸底上的模块（C 反白）、E 反白的下胶囊 | 3.18 : 1 | 4.33 : 1 |
| 提亮青绿 Teal lift | `#2AA198` | **仅墨底**：C 默认模块、E 默认下胶囊 | 4.86 : 1 | 2.83 : 1 |
| 黄油 Butter | `#F0C36A` | **仅墨底**：C 默认模块；评审页小面积提示 | 9.29 : 1 | 1.48 : 1（不上纸底） |

对比度为 WCAG 相对亮度比（扁平填色）；图标不是正文。朱砂 / 青绿在两种底上都 ≥ 3:1；黄油在暖纸上只有 1.48:1，因此 C 反白版把黄油模块换成青绿 / 深墨，C 反白枢纽改朱砂。E 的默认版在墨底用提亮青绿、反白版在纸底用青绿原色。**默认 = 墨底纸标；反白 = 纸底墨标**。

## 新候选几何（512 单位；完整数字在 SVG 注释里）

- **D 搭档 / Screen Pair** — 圆角底 512×512 `rx=116`。显示器 `x=84 y=126 w=288 h=170 rx=40`，两条墨色内容线 `118,160,148×26` 与 `118,200,92×26`（rx 13）；底座立柱 `192,296,36×32`、底座 `148,328,124×26 rx=13`；朱砂手机 `x=322 y=168 w=108 h=222 rx=34` 叠在显示器右前方；听筒槽 `356,186,40×10 rx=5`（墨）；手机内容线 `342,226,68×24 rx=12`（纸）。反白：底纸、显示器 / 底座深墨、内容线纸色、手机仍朱砂（听筒仍墨）。
- **E 切流 / Cutflow** — 圆角底 512×512 `rx=116`；上胶囊 `x=84 y=118 w=344 h=134 rx=67` 朱砂；下胶囊 `y=260` 同尺寸，墨底用提亮青绿 `#2AA198`、纸底用青绿 `#1B7F78`。**箭头是真正的负空间**：用 `<mask>` 以白色为底、黑色形状为孔——上箭头：圆头箭杆 `146,162,176×46 rx=23` + 三角箭头 `(316,138) (396,185) (316,232)`（`stroke-width=12` 圆角接合）；下箭头镜像：箭杆 `190,304,176×46 rx=23` + `(196,280) (116,327) (196,374)`。孔透出底（墨底 → 墨孔；纸底 → 纸孔）。没有箭头贴片、没有第二层颜色。
- **F 双屏一线 / Screen Link** — 圆角底 `rx=116`。显示器 `x=88 y=148 w=244 h=164 rx=38`；内容线 `124,188,122×26 rx=13` 与 `124,228,74×26 rx=13`（墨）；底座立柱 `192,312,36×30`、底座 `152,336,116×26 rx=13`；手机 `x=358 y=108 w=98 h=274 rx=34`；听筒槽 `390,128,34×10 rx=5`（墨）；手机内容线 `376,180,62×24 rx=12`（墨）；**连线** `M 280 250 L 390 250`，朱砂 `#E4573B`，`stroke-width=42`，圆头。反白：底纸，显示器 / 底座 / 手机深墨，内容线与听筒槽纸色，连线仍朱砂。没有任何 `<mask>`，后续转 Android VectorDrawable / ICO 最省事。

**小尺寸光学校正稿（`small/`，每套 16 / 24 / 32 独立重排）**

- **D**：16 px 显示器 `9×5.4 rx=2.2`、内容线 2 条 `1px` 高、底座 `5×1.2`、朱砂手机 `3.8×8.2 rx=1.8`、手机内容线 `2.4×1.2`；24 / 32 单独对齐（显示器内容线 1.4 / 1.8 px，手机 5×10.2 / 6.8×13.8）。
- **E**：16 px 两枚胶囊 `12×5.4 rx=2.7`（间距 1.2 px）、箭杆 2 px、箭头以 0.7 px 圆角接合；24 px 胶囊 `16×7.2`（间距 2.4）、箭杆 2.2 px；32 px 胶囊 `22×10`（间距 4）、箭杆 3 px。所有尺寸的箭头都是 mask 负空间。
- **F**：16 px 显示器 `8×5.2 rx=1.8`、内容线两条 `1px`（3.6 / 2.2 宽）、底座立柱 `1.2×1.2` + 底 `4.4×1.2`、手机 `3.3×9.1 rx=1.6`、听筒 1.1×0.6、手机内容线 `2.2×1.1`、红线 `1.9 px`（`x=7.6→12.1, y=8.2`）；24 / 32 单独对齐（显示器 11.6×7.8 / 16×10，手机 4.7×13 / 6×17.2，红线 2.1 / 2.6 px）。

**托盘单色稿（`tray/`）** 去底、统一 `currentColor`：
- **D**：因手机叠在显示器上，用 `<mask>` 在显示器上切出一圈**透明光环**（16: `x=9.1–15.1`；24、32 按比例）再把手机并上去，单色里仍读作「显示器 + 手机」两块（Android 单色层同法）。
- **E**：两枚胶囊同为 currentColor，箭头孔用 mask 切出，透出托盘底色。
- **F**：显示器 + 底座 + 手机 + 连线同一色；连线是两块之间唯一的桥，上下留出透明空隙。

## Android 自适应（`android/`）

规范层 **108×108 dp**；背景纯墨 `#13282D` 全出血；前景按**最小外接圆（MEC）** 居中（不是 bbox 居中），缩放到 MEC 半径 **32 dp**（安全区 66 dp / 半径 33 dp；可见窗口 72 dp / 半径 36 dp）。`*-adaptive-72.svg` 为中央 72 dp 窗口合成预览；评审图再套 116 px 圆形 / 圆角方形（`border-radius:31px`）遮罩。`*-monochrome.svg` 是白色单色层（Android 13+ 主题图标取色；D 的光环切分同托盘）。

| 候选 | MEC 圆心（512 坐标） | MEC 半径 | 缩放 | 前景 bbox（108 dp 层） |
|---|---|---|---|---|
| A 双屏牵桥 | (258.0, 248.95) | 189.26 | 0.16908 | 52.1 × 55.6 dp，x 28.0–80.0，y 22.2–77.8 |
| B 对流结 | (256.0, 256.0) | 195.73 | 0.16349 | 50.8 × 44.5 dp，x 28.5–79.3，y 31.8–76.2 |
| C 三叶集 | (256.0, 284.23) | 201.76 | 0.15860 | 56.3 × 51.7 dp，x 25.8–82.1，y 22.2–73.9 |
| D 搭档 | (256.5, 260.5) | 203.09 | 0.15757 | x 26.8–81.3，y 32.8–74.4 |
| E 切流 | (256.0, 256.0) | 194.04 | 0.16491 | x 25.6–82.4，y 31.2–76.8 |
| F 双屏一线 | (283.6, 245.0) | 206.62 | 0.15487 | x 23.7–80.7，y 32.8–75.2 |

- A–C 的层与初轮相同；D/E/F 为新增。`verify.py` 在 2× 渲染下实测：六套前景的 MEC 圆心偏移 ≤ 0.35 dp、半径 31.66–31.91 dp（安全区 33 dp）；六套 72 dp 预览的图形内容圆心偏移 ≤ 0.83 dp、半径 32.02–32.20 dp（遮罩半径 36 dp）→ 圆形 / 圆角方形均不切内容。
- 这些层仍是**评审用源**，未接入 `android/` 工程；正式 mipmap / adaptive XML / 单色 / legacy 在阶段 11 完成并真机验证。
- **落地提示**：F、D（除 D 的单色层）、A–C 都可用普通填充 + 描边直接转换；**E 的前景 / 反白 / 单色与 D 的单色层用了 SVG `<mask>`**——Android VectorDrawable 不直接支持 mask，阶段 11 若选 E（或 D 单色）需把箭头孔 / 光环转成 even-odd 复合路径或分层。**F 没有这个成本**（推荐因素之一）。

## 重新生成与自检

环境：Windows、Python 3（Pillow + numpy）、Microsoft Edge 默认路径 `C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe`。Edge 用 `%TEMP%` 下的一次性 profile，**不碰用户浏览器配置、不结束任何浏览器进程**；除本目录外不写文件（仅 `%TEMP%` 临时）。全部渲染 `--force-device-scale-factor=1`。

```powershell
cd C:\Users\zpw\Desktop\myApps\lanclip
python docs\design\phase-06\icons\build\render_exports.py   # 90 张 PNG（A–F）
python docs\design\phase-06\icons\build\render_sheet.py     # 六套评审图 + in-context 图（1800×2180 / 1800×840）
python docs\design\phase-06\icons\build\verify.py           # 只读自检 + Android 2× 几何校验；0 = 全绿
# 可选：python docs\design\phase-06\icons\build\render_sheet.py --with-old   # 重出初轮 A–C 图（默认保留原图）
# 可选：python docs\design\phase-06\icons\build\make_pixel_proof.py          # 初轮 A–C 的 icon-pixel-proof.png
```

**最近一次 `build/verify.py`（退出码 0）证据：**

- **SVG**：72 个文件全部通过 XML 解析；403 个矢量形状；`<mask>` 只出现在 E 的负空间与 D 单色 / 托盘的光环；无 `image` / `text` / 滤镜 / 渐变 / `script` / 外链；所有 `url(#id)` 均在文件内解析；`fill` / `stroke` 仅色板色（`#000000`/`#FFFFFF` 仅 mask 内）或 `currentColor`；各目录 viewBox 合规（16 / 24 / 32 / 72 / 108 / 512）。
- **PNG 导出**：**90 张**齐全；尺寸与文件名数字精确一致；RGBA；alpha 0..255（16 px 极角最小 1–2/255 属预期）；未经过 Pillow 缩放。
- **评审图 / 语境图**：初轮 A–C 图 1800×1440（40 个本地引用）、`icon-candidates-comparison-6.png` 1800×2180（79 个本地引用）、`icon-in-context.png` 1800×840（24 个本地引用）全部存在、尺寸正确、引用可解析；每套的 `adaptive-72.svg` 在评审图里用于圆形 + 圆角方形（≥2 次），`monochrome.svg` ≥1 次；in-context 图六套都出现圆形 + 圆角方形。
- **实像素 1:1 证明（模板匹配）**：
  - 初轮 A–C 图：**18 / 18**（3 候选 × 16/24/32 × 浅/深），最大单通道平均误差 0.043；
  - 六套新图：**36 / 36**（6 候选 × 16/24/32 × 浅/深），最大单通道平均误差 0.043（容差 1.0；差异来自 1 LSB 合成取整）。
  → 新主图里的 16 / 24 / 32 px 就是导出 PNG 的原始像素，不是缩放效果；A–C 初轮图也仍然通过。
- **Android**：六套前景 2× 渲染实测 MEC 偏移 ≤ 0.35 dp、半径 31.66–31.91 dp（≤ 33 dp 安全区）；六套 72 dp 预览墨底 + 内容 MEC 偏移 ≤ 0.83 dp、半径 32.02–32.20 dp（< 36 dp 遮罩）→ 圆形 / 圆角方形都不切。
- **目检**：`icon-candidates-comparison-6.png` 原尺寸查看；逐行 1:1 裁切；D/E/F 16 / 24 / 32 最近邻放大检查（D 读作显示器 + 红手机；E 读作红 / 青两枚带反向箭头的胶囊；F 读作显示器 + 手机 + 红线；均无耳机 / 挂锁感）。`icon-in-context.png` 原尺寸查看：F 在 18px 标题栏 / 32px 侧栏 / 24px 任务栏 / 25px Android 顶栏与 56px 启动图标圆形 / 圆角方形中都清楚；D/E 也成立。

## 范围、限制与阶段 11 交接

- **本次范围（Phase 06-R 复审修订）**：只更新 `docs/design/phase-06/icons/**` 与 `docs/roadmap/06-icon-candidates.md`；不改 UI 原型 / 架构 / README / HANDOFF / 06-design-review 文档；不改生产图标 / 资源、应用名、包名、签名、配对 URI、安装或数据路径、`dist/`、任何源码；**不 commit / push**（按本次任务要求）。
- **未验证 / 限制**：
  - 任务栏 / 标题栏 / 侧栏 / Android 顶栏都是评审页中的 **CSS 模拟**，不是真实 Windows Explorer / 真机截图；真实任务栏高度、浅深主题、125%–150% DPI 重采样未测；Android 圆形 / 圆角方形 / 单色未上真机 / 启动器。
  - 未生成 `.ico` / `.icns` / Android mipmap / adaptive XML / 单色资源（阶段 11 选定方案后产出）。
  - 评审页依赖本机字体 `Noto Serif SC` / `Noto Sans SC` / `Segoe UI`（有 fallback；PNG 已固化，以 PNG 为准）。
  - 读法（F 是否仍像别的物体、D 是否够直白、E 的箭头在 16px 是否清楚）是设计判断，未做用户测试；未做色盲模拟；对比度按 WCAG 相对亮度计算，不等于真实视感测试。
  - E 的 `mask` 负空间与 D 单色层的 halo 在阶段 11 转 Android VectorDrawable 时需要路径化 / 分层（见上）；F 无此成本。
  - 旧 `icon-pixel-proof.png` **仅对应初轮 A–C**，不覆盖六套；六套的实像素证明见 `verify.py` 的 36/36 模板匹配。
- **阶段 11 建议工作**（用户确认最终方案后）：把 F（若确认）的 512 母稿 + small 光学校正稿转为 Windows 多尺寸 `.ico` + 单色托盘 `.ico`；由 `android/f-screenlink-*` 生成前景 / 背景 / 单色 / 旧式图标与 adaptive XML；中英文说明 / 截图同步；在真实安装环境核对任务栏 / 开始菜单 / 托盘 / Android 主屏再替换旧资源。切换前保留旧 `docs/lanclip-logo.png` 与现有生产图标；回滚 = 恢复旧资源，不改包名 / 签名 / 配对 URI / 安装数据路径。
