<p align="center">
  <img src="docs/images/icon.png" alt="" width="100">
</p>
<h1 align="center">LumenTex</h1>
<p align="center"><strong>为科研写作、审阅和投稿准备设计的 LaTeX 编辑器</strong></p>
<p align="center">
  <a href="https://github.com/Klawens/LumenTex/releases/download/v2.3.6/LumenTex-2.3.6-macOS-arm64.zip"><strong>下载 Apple 芯片版 ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/download/v2.3.6/LumenTex-2.3.6-Windows-x64.zip"><strong>Windows x64 试用版 ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/tag/v2.3.6">2.3.6 更新说明</a> &nbsp; · &nbsp;
  <a href="docs/guide.md">使用手册</a> &nbsp; · &nbsp;
  <a href="README.md">English</a>
</p>

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/workspace-light.png">
  <img src="docs/images/workspace-dark.png" width="100%" alt="LumenTex 在同一窗口展示项目文件、章节大纲、LaTeX 源码和编译后的光学论文">
</picture>
<p align="center"><a href="docs/images/workspace-dark.png">深色界面</a> &nbsp; / &nbsp; <a href="docs/images/workspace-light.png">浅色界面</a></p>

读 PDF 时发现一句话需要改？按住 **⌘ 点击那句话**，光标就会跳到对应源码。改完按 **⌘J**，再看它落在版面的什么位置。你还可以在右侧打开原图，悬停预览公式，或从引用跳到文献定义。

**2.3.6 更新**　点击 PDF 引用，高亮查看对应文献。点击旁边的蓝色返回箭头，回到之前的阅读位置和缩放比例。

**2.3.5 更新**　修复了 Mac 和 Windows 上引用预览一闪就消失的问题。鼠标在引用上轻移或移入预览框时，图片、表格和公式会保持显示。按 Esc 或滚动即可关闭。

**2.3.4 更新**　悬停在 `\ref` 上直接查看引用的图片、表格或公式。点击行号选中整行，用顶部「格式化」将选区或当前文件的正文按句号分行。[查看用法](docs/guide.md#version-234)

**2.3.3 更新**　可在编辑器内调整 Codex 推理强度，连续提问复用同一个连接。修复接受修改后整篇源码变黄的问题。Mac 版支持授权后的一键交接和免授权手动交接。[交接说明与平台差异](docs/guide.md#version-233)

**2.3.2 更新**　修复行内公式和多行宏预览。Codex 对话被占用时，保留输入内容，支持原对话重试或新建分支发送。未发送的请求不会留下重复气泡。

**2.3.1 修复**　修复 Mac 正式包在网络正常时仍无法显示在线人数的问题。断线后自动重连，也可以点击底部人数立即重试。

**2.3.0 更新**　点击左下角地球切换中、英、日、韩、德五种界面语言。点击分栏间的链条，让源码和 PDF 按阅读进度双向滚动。底栏显示各版本的活跃会话，点击可查看或关闭统计。应用启动及每小时检查更新，也可手动检查。关窗时询问是否保存，默认保留应用。

**平台说明**　下文截图和快捷键来自 macOS。Windows 为独立的 Qt 移植版，尚未在 Windows 运行验证。请完整解压后运行 LumenTex.exe，用项目副本试用。字体、快捷键、审阅粒度、PDF 检查和安装更新方式存在差异。[平台差异与隐私](docs/guide.md#version-230)

## 开始写第一篇论文

1. [下载 LumenTex](https://github.com/Klawens/LumenTex/releases/latest)，另行安装 TeX 发行版。安装包适用于 Apple 芯片和 macOS 14 及以上版本，采用临时签名，未经 Apple 公证。
2. 按 **⌘O** 打开项目文件夹，确认 **MAIN** 标记对应论文主文件，选择编译引擎，按 **⌘B** 编译。可在设置里开启保存和外部修改后自动编译。
3. 大修前选择 **Manuscript → Review → Start History**，把当前已保存的文件设为审阅基准。用 **Milestone** 给送审稿、返修稿等重要版本命名。

编辑、编译和本地历史可以独立使用。需要从源码构建或查询快捷键，请看[构建指南](docs/guide.md#build-and-test)和[快捷键表](docs/guide.md#keyboard-shortcuts)。

## 先看改稿效果，再决定是否接受

<table>
<tr>
<td width="53%" valign="top">
<h3>按 ⌘K 唤起 Codex</h3>
<p>选中一句话，或切换到段落、章节、当前文件、整篇论文。点击眼睛图标，核对即将发送的源码。</p>
<p>默认的 <strong>Continue</strong> 会接着原对话讨论。想尝试另一种写法，可以选择 <strong>Branch</strong>，在新对话中沿用已有上下文。</p>
<p>浮窗随回复展开。对照红绿标记查看改动，点击 <strong>Preview PDF</strong> 试排候选稿，逐处接受、拒绝，或继续追问。</p>
<p>接受的改动先进入编辑器，保存时才写入磁盘。</p>
</td>
<td width="47%" align="center">
<img src="docs/images/ask-codex.png" alt="Codex 浮窗显示原句、改写建议、候选 PDF 预览和接受或拒绝按钮">
<br><em>浮窗中的对话为演示内容。</em>
</td>
</tr>
</table>

此功能需要安装 Codex CLI 并登录。发送请求会将指令和所选源码提交给 Codex，并消耗账号额度。发送整篇论文前会再次确认。[会话设置与范围限制](docs/guide.md#ask-codex)

## 改了一张图，后面几页也动了吗？

将图片从正文宽度的 62% 放大到整行，下一节的标题随之下移。**PDF comparison** 并排展示两个已保存版本，标出发生变化的页面，点 **Next change** 就能逐页检查。

![同一篇论文的两个版本，右侧图片放大后，下一节标题相应下移](docs/images/compare.png)

## 找出合作者改了哪些文字和数字

打开 **Review**，把多份已保存的源码与审阅基准逐处比较。开启 **Numbers only**，集中核对数值改动。想找回旧版中的一段文字，可以在 **History** 里单独恢复。

![审阅窗口高亮摘要首句改动，并列出正文和子文件中的其他变化](docs/images/review.png)

## 看一篇文献在正文中是怎么被引用的

**References** 把 BibTeX 定义和引用它的原句放在一起。点击行号返回正文，也可以批量重命名引用键、筛查重复和缺失条目，或通过 DOI 导入文献。**Inspector** 会把相同指标和样本数量的不同写法列在一起，方便结合实验设置核对。

![文献管理窗口同时展示一条 BibTeX 定义和两处引用原句](docs/images/references.png)

## 日常写作里的细节

| 场景 | LumenTex 能帮你做什么 |
| --- | --- |
| 管理多文件论文 | 自动补全命令、标签、引用键和图片路径。侧栏缩到最窄仍保留 MAIN、REF、FIG 快捷入口。 |
| 在 iCloud 云盘或 Google 云端硬盘中写作 | 在本地副本中编译，错误定位回原文件，只把成功生成的 PDF 写回项目。 |
| 切换编译工具 | 支持 pdfLaTeX、XeLaTeX、LuaLaTeX、latexmk 和 Tectonic，也支持 BibTeX 与 Biber。 |
| 投稿前检查 | 排查未解析引用、重复标签、排版溢出和疑似空白页，查看 PDF 字体资源与图片像素尺寸。 |

[使用手册](docs/guide.md) · [历史版本](https://github.com/Klawens/LumenTex/releases) · [反馈问题](https://github.com/Klawens/LumenTex/issues)
