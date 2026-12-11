# DeepSeek Glass 可视化升级方案
### HTML 项目预览 + AI 直接画图（思维导图 / 饼图 / 流程图）

> 状态：方案待确认　｜　目标产物：未签名 IPA（CI 构建）　｜　基线版本：`98e71fe`（1.0 build 1）

---

## 0. 一句话

把「聊天里只能看文字和表格」，变成「聊天里能跑网页、AI 能直接出图、图能全屏横屏细看」。

---

## 1. 目标（用户视角的三个场景）

| 场景 | 用户说 | 期望 |
|---|---|---|
| A. 跑网页 | 「帮我写个番茄钟网页」 | 消息里直接出现一张可点的预览卡，点开就**跑起来**，可以横屏，可以刷新 |
| B. 要图不要表 | 「对比一下这三种方案」 | 模型**自动**回一张思维导图 / 对比图，不再是干巴巴的表格 |
| C. 看大图 | 「展开点，我看不清」 | 点开全屏，**横过来**看，双指放大拖拽，右上角能导出/分享 |

---

## 2. 现状盘点（已在代码里核实）

**已经有**（不用从零做）：

- `Chat/HTMLPreviewView.swift`（133 行）：`WKWebView` + `loadHTMLString`，`fullScreenCover` 全屏，带刷新按钮与加载态
- `Markdown/Markdown.swift:339` `CodeBlockView`：识别 `html/htm/xhtml/svg` 代码块，右上角「运行」按钮 → 打开预览（`Markdown.swift:416`）
- `Chat/MessageRow.swift:117`：消息带 HTML 附件时也有「运行」入口
- 自带 Markdown 解析器（`MarkdownParser`，604 行），块类型可扩展
- 表格用 SwiftUI `Grid` 渲染（`Markdown.swift:424`）
- `ShareSheet.swift` 已有分享能力

**缺口**（这次要补的）：

1. 预览只能跑**单文件**、`baseURL: nil`（相对路径资源全废）
2. **没有横屏**（Info.plist 目前仅 `UIInterfaceOrientationPortrait`）
3. 没有 JS 错误/console 回传，出错只能看到系统错误
4. **完全没有图表能力**（无 mermaid / 无 chart）
5. 没有全屏缩放、导出图片
6. 提示词里没有「该出图就出图」的引导 —— 这是「表格 → 图」的关键

---

## 3. 渲染路线对比（核心技术决策）

| 维度 | A. WebView + JS 库（Mermaid/ECharts） | B. 纯原生 SwiftUI（Swift Charts + 自绘树） | C. 混合 |
|---|---|---|---|
| 图种覆盖 | 思维导图/流程/时序/饼/甘特/状态/类图，**一次全覆盖** | 每多一种要写一套布局，导图要自己算树布局 | 常用原生、复杂走 Web |
| 包体积 | +2.5~3 MB（`mermaid.min.js` 内联） | ≈ 0 | 折中 |
| 性能 | WKWebView 有 JIT，单图毫秒级；大图注意内存 | 最快、最省电 | 好 |
| 实现风险 | 低（渲染逻辑在 JS 侧，**可在 Linux 用 node 先验证**） | 高（Swift 布局代码，本地无法编译验证） | 中 |
| 样式一致性 | 需注入 CSS 对齐玻璃风格 | 天然一致 | 好 |
| 模型友好度 | 高（模型对 Mermaid 语料极熟） | 需要自定义 JSON schema，模型易写错 | 中 |

**结论：走 C，但第一期只用 A。**
理由：① 图种覆盖一次到位，不用为「用户下次想要流程图」重做；② 本机没有 Swift 工具链，JS 侧能先在 Linux 验证，把编译风险压到最低；③ 饼图/柱状图后续若嫌 WebView 重，P2 再用 Swift Charts 替换——**接口不变，只换渲染后端**。

---

## 4. 目标架构

```
用户提问
   │
   ▼
[系统提示词层 AppSettings.effectiveSystemPrompt]
   │  注入「结构化信息优先出图」规则 + few-shot
   ▼
模型回复（Markdown，含 ```mermaid / ```html / ```chart 代码块）
   │
   ▼
[MarkdownParser]  新增 3 个块类型：.diagram / .project / .chart
   │
   ├── .code(html)      → CodeBlockView（保留原文 + 运行按钮）
   ├── .diagram(mermaid)→ DiagramBlockView   ← 新增
   ├── .chart(json)     → ChartBlockView     ← 新增（P2 可换 Swift Charts）
   └── .project         → ProjectBlockView   ← 新增（多文件）
         │
         ▼  点击「展开」
   [VisualViewer]（全屏容器，统一横屏/缩放/导出/刷新）
         │
         ├── WebCanvas：WKWebView + 离线 HTML 模板（内联 mermaid.min.js）
         ├── 手势：双指缩放 / 双击复位 / 拖拽
         └── 工具条：刷新 · 横屏 · 导出图片 · 分享 · 关闭
```

**新增目录 `DeepSeekGlass/Visual/`：**

| 文件 | 职责 |
|---|---|
| `DiagramKind.swift` | 从 fence 语言名 + 内容嗅探判断类型（mermaid/html/chart/未知） |
| `DiagramBlockView.swift` | 聊天内嵌卡片：骨架、高度上限、懒加载、展开按钮 |
| `VisualViewer.swift` | 全屏容器：横屏、缩放、刷新、导出、分享（HTML 和图表共用） |
| `WebCanvas.swift` | 升级版 `WKWebView` 封装：多文件、错误桥、console、缩放配置 |
| `PreviewBundle.swift` | 多文件项目落盘到 `Application Support/Previews/<msgID>/`，返回入口 URL |
| `MermaidTemplate.swift` | 离线 HTML 模板字符串（内联 mermaid.min.js + 主题 CSS） |
| `OrientationLock.swift` | 视图级横屏开关（旋转跟随全屏容器） |

**改动（不动大结构）：**

- `Markdown.swift`：`MDBlock.Kind` 加 `.diagram` / `.chart`；解析分支 + 两个 `View`
- `Markdown.swift:339` `CodeBlockView`：改调 `VisualViewer`
- `Chat/HTMLPreviewView.swift`：合并进 `WebCanvas`，保留兼容入口
- `App/App.swift`：注册 `OrientationLock`
- `Info.plist`：iPhone 追加 `LandscapeLeft/Right`，运行时再锁竖屏
- `Settings/AppSettings.swift`：提示词规则 + 一个「图表风格」开关（可选）

---

## 5. 关键实现点

### 5.1 识别：怎么知道该画图
- 首选 **fence 语言名**：` ```mermaid `、` ```pie `、` ```chart `、` ```mindmap `
- 兜底 **内容嗅探**：以 `graph ` / `flowchart ` / `mindmap` / `pie` / `sequenceDiagram` 开头即判定
- 识别失败不要报错，**降级成普通代码块**（可复制）

### 5.2 渲染：Mermaid 怎么跑
- 把 `mermaid.min.js`（v11，约 2.8 MB）**内联进本地 HTML 模板**，不依赖网络
- 页面：`mermaid.initialize({ startOnLoad:false, theme:'base', themeVariables:{...} })`，主题色从 `Theme` 注入，深浅色跟随系统
- 渲染失败（语法错）→ 页面回调 `window.webkit.messageHandlers.result.postMessage({ok:false, err})`，App 显示「图语法有点问题」+ 原文，**不让用户看到白屏**
- 大图：`mermaid` 渲染后按容器宽度自适应；超宽图自动允许水平滚动

### 5.3 全屏 / 横屏 / 缩放
- 全屏统一用 `fullScreenCover` + 黑底容器
- **横屏**：`Info.plist` 放开横屏 + `OrientationLock` 用 `UIWindowScene.requestGeometryUpdate(.iOS(interfaceOrientations:))`（iOS 16+ 正确姿势，不用私有 API）
- **缩放**：`WKWebView.scrollView` 设 `minimumZoomScale = 0.3`、`maximumZoomScale = 4`，`bouncesZoom = true`；页面加 `viewport-fit=cover`
- **双击**：在 `WKWebView` 上手势识别器里切换 `zoomScale`（0.3 ↔ 1）

### 5.4 HTML 项目：单文件优先，多文件只做兼容
默认让模型输出**单文件自包含**的 HTML（`<style>`、`<script>` 全部内联）。这才符合「一个 html 就能跑」的常识，也是手机端最不容易跑崩的形态。提示词里直接写死这一条。

多文件只在两种情况出现，属于兜底，不是主路径：用户从别处拷来一个现成项目；模型自己坚持拆文件。

处理方式：一条消息里出现 ≥2 个带文件名的代码块时才当项目，落盘到 `Application Support/Previews/<消息ID>/`，用 `loadFileURL(entry, allowingReadAccessTo: dir)` 加载；入口按 `index.html` → `main.html` → 首个 `.html` 顺序找。单文件仍走 `loadHTMLString`，不落盘。

**优先级：降为按需**，不占主线工期，真遇到再补。

### 5.5 错误桥 / console
- 注入 user script 包装 `window.onerror`、`unhandledrejection`、`console.error`
- 顶部出现「⚠ 1 个错误」胶囊，点开看堆栈，可一键复制
- 这样模型写错 JS 时，用户能直接把错误贴回去

### 5.6 导出：PDF 优先，JPG 补充
全屏预览右上角统一一个「导出」入口，三种形态：

| 形态 | 实现 | 适用 |
|---|---|---|
| **PDF** | `WKWebView.createPDF(configuration:)`（iOS 14+），自动按 A4 分页 | 长网页、大思维导图，**首选**，矢量、放大不糊、能打印 |
| **JPG 长图** | `takeSnapshot` 分段截图后纵向拼接；`UIView.drawHierarchy` 兜底 | 发微信、丢相册、贴到别的 App |
| **分享** | `UIActivityViewController`（复用 `ShareSheet`） | 交给系统决定去向 |

细节：
- 导出前可选**白底/深色**（长图打印、发给别人时白底更稳）
- 超长内容（高度 > 12 屏）先提示「文件较大，正在生成」，后台生成 + 进度
- 图表额外给「复制 Mermaid 源码」，方便用户拿去别处改
- PDF 用 `WKPDFConfiguration` 限制内容宽度，避免超宽图被切边

### 5.7 提示词引导（这一条决定「表格→图」）
在 `effectiveSystemPrompt` 末尾追加（对 native / companion / custom 三种都生效，custom 可在设置里关）：

```
输出格式约定：
- 当内容是「层级关系 / 分类 / 流程 / 对比 / 时间线」时，优先用 mermaid 图，
  **代替**表格或长列表，而不是在图后面再附一遍表格。
- 图放在 ```mermaid 代码块里，语法保持最简（节点文字 ≤ 12 字，避免特殊符号）。
- 数据对比（占比、趋势）用 ```chart + JSON：{"type":"pie","data":[...]}。
- 只有在「需要精确数值、逐行核对」时才用表格。
- 不要解释 mermaid 语法，直接给图。
- 以下情况不要出图：一两句话能说清、寒暄、追问澄清、答案本身就是代码。
```

再给 1~2 个 few-shot 示例（方案对比 → 思维导图；占比 → 饼图），显著提高一次命中率。
设置页「查看当前生效的提示词」已存在，用户能自己看到并改。

### 5.8 成本与体验控制（用户最关心的一条）

**先讲清楚一件事：DeepSeek 的 API 不产图，只产文字。** 所以「AI 画图」的真实含义是——模型写一段描述图的文字（Mermaid 源码），App 在本机把它渲染成图。**渲染不花任何服务器算力**，只花本地 CPU，几百毫秒。

**token 成本对比（估算）：**

| 内容 | 等效表格 | Mermaid 图 |
|---|---|---|
| 4 个方案对比 | 表头 + 4 行 × 3 列 ≈ 180~260 token | 10~14 行 ≈ 120~180 token |
| 三层结构说明 | 嵌套列表 ≈ 150 token | 树状图 ≈ 100~150 token |

结论：**图通常是「持平或更省」**，因为它省略了大量连接词和句式。真正的成本风险只有一个——**图和表同时出现**，那才是翻倍。

因此三条护栏：

1. 提示词里明确写「**代替**，不是叠加」；
2. 明确列出「不该出图」的场景（寒暄、一两句能说清、追问澄清）；
3. 设置页给一个**「自动出图」开关**，默认开；关掉后模型照常回文字，图和表都不主动出。

**体验负增长的真正来源不是 token，是「该简洁的时候给你画一张图」**。所以规则必须带条件，不能写成「每次都出图」。这条我会在 P0 里用真实对话验证：随便问一句「今天几号」，模型不应该甩你一张图。

---

## 6. 分期与验收

| 期 | 内容 | 验收标准 |
|---|---|---|
| **P0** | Mermaid 渲染 + 全屏 + 横屏 + 缩放 + 提示词规则 | 问「对比三种方案」能直接出导图，横屏可读；CI 出包能装 |
| **P1** | 导出 PDF / JPG 长图 + JS 错误桥 + 刷新 | 大图能导出成 PDF 存到文件/分享出去，长网页导出不切边 |
| **P2** | 原生 Swift Charts（饼/柱/折线）+ 图内点击交互 | 饼图切换为原生渲染，性能与观感提升 |
| **P3** | 多文件项目兼容、图存相册、历史里收藏/搜索 | 拷来的三文件项目能直接跑；图能存相册 |

**建议先只做 P0，一次 CI 跑通再往下加。** 每期一个 commit，出问题可以精确回滚。

---

## 7. 性能与内存

- 单图渲染：Mermaid 首帧约 50~200ms（A15 量级），可接受
- 列表里**懒加载**：`onAppear` 才渲染，滚出屏幕保留 `UIImage` 缩略图
- 常驻 1 个 `WKWebView` 池复用，避免每条消息建一个
- 大图（节点 > 200）限制高度 320pt + 「展开查看」
- 内存告警时清空缩略图缓存

---

## 8. 风险

| 风险 | 应对 |
|---|---|
| 模型输出 mermaid 语法错 | 渲染失败降级为代码块 + 友好提示 + 可一键「让 AI 修一下」 |
| iOS 26 横屏 API 行为变化 | 先用 `requestGeometryUpdate`，失败回退 `UIDevice.setValue` 方案（真机验证一次） |
| 包体积 +3 MB | 接受（现 6 MB）；若在意，P2 换成按需加载的分片 mermaid |
| WKWebView 内存 | 复用一个池 + 内存告警清理 |
| HTML 预览执行任意 JS | 预览目录隔离、默认允许网络但可关；不注入任何 App 数据 |
| **本机无法编译** | 见第 9 节 |

---

## 9. 开发环境现实（重要）

当前这台机器是 **Linux（iSH 式 Alpine 沙箱）**，实测：

- ❌ 无 `swift` / `swiftc` / `xcodebuild`，**编译不了 iOS**
- ✅ 有 node 22 / python3，**Mermaid 模板与 JS 逻辑可以在这里先验证**
- ✅ 网络通，CI（GitHub Actions）可以编译出未签名 IPA

所以工作回路是：

```
改 Swift 代码（这里）
   → push 到 GitHub
   → Actions 自动编译（macos-latest，约 3~6 分钟）
   → 下载 Artifact（IPA）
   → Sideloadly / AltStore 重签安装
   → 真机看效果
```

**代价**：每次编译错误的反馈要等一次 CI。**对策**：每个 feature 一个分支 + 一次小改动，出错改一处再推；纯逻辑（解析、模板、JSON schema）先在 node/python 里跑通再落进 Swift。

---

## 10. 待确认

1. 渲染路线：**Mermaid 优先**（覆盖广、+3MB）——同意吗？
2. 横屏范围：**只在全屏看图/预览时允许横屏**，其它页面锁竖屏——可以吗？
3. 要不要「导出图片 / 分享」？（建议要，成本很低）
4. 推送方式：直接推 `main`，还是开 `feat/visual` 分支 + PR？（建议后者，方便回滚）
5. HTML 预览是否允许联网（模型常写 CDN 资源）？默认允许、设置里可关？
