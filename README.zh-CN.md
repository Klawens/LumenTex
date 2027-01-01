<p align="center">
  <img src="docs/images/icon.png" alt="" width="100">
</p>
<h1 align="center">LumenTex</h1>
<p align="center"><strong>为科研写作、审阅和投稿准备设计的 LaTeX 编辑器</strong></p>
<p align="center">
  <a href="https://github.com/Klawens/LumenTex/releases/download/v3.0.3/LumenTex-3.0.3-macOS-arm64.zip"><strong>macOS · 3.0.3 ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/download/v3.0.2/LumenTex-3.0.2-Windows-x64.zip"><strong>Windows x64 · 3.0.2 ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/tag/v3.0.3">3.0.3 更新说明</a> &nbsp; · &nbsp;
  <a href="docs/guide.md">使用手册</a> &nbsp; · &nbsp;
  <a href="README.md">English</a>
</p>

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/workspace-light.png">
  <img src="docs/images/workspace-dark.png" width="100%" alt="LumenTex 在同一窗口展示项目文件、章节大纲、LaTeX 源码和编译后的光学论文">
</picture>
<p align="center"><a href="docs/images/workspace-dark.png">深色界面</a> &nbsp; / &nbsp; <a href="docs/images/workspace-light.png">浅色界面</a></p>

读 PDF 时发现一句话需要改？按住 **⌘ 点击那句话**，光标就会跳到对应源码。改完按 **⌘J**，再看它落在版面的什么位置。你还可以在右侧打开原图，悬停预览公式，或从引用跳到文献定义。

每个[正式发布页](https://github.com/Klawens/LumenTex/releases/latest)都提供 Mac 和 Windows 两个安装包。各平台独立编号，未更新的平台沿用上次的安装包和版本号。[发布流程](docs/releases.md)

## macOS 3.0.3

- **四种布局**　点击顶栏的左右或上下分栏按钮，再点同一按钮即可交换源码和 PDF 的位置。下次打开时保留上次布局。
- **跨文件查找替换**　在源码区按 ⌘F，可区分大小写、全词匹配、使用正则表达式和保留原词大小写。点「项目…」按文件和行号预览，勾选后替换。「全部保存」后才写入磁盘。

[查看搜索示例](docs/guide.md#macos-303) · Windows x64 仍为 3.0.2。

## macOS 和 Windows 3.0.2

- 点击在线总数，查看 Mac、Windows 及各版本的在线人数。无法识别的平台单独列出。
- 在灯泡面板选择“提交功能申请”或“汇报 Bug”，再选择 Mac 或 Windows。
- 更新弹窗中的“更新说明”会打开对应的 GitHub 发布页。Mac 和 Windows 各自检查适用的安装包。
- 首次启动默认为英文，保留用户已选的语言。

### Windows 便携版

- 从 3.0.2 起，可在应用内下载更新，校验后选择“安装并重启”。安装程序会备份旧程序，保留 `data/`。从 3.0.1 升级仍需手动解压。
- Windows 工作区支持调节文件树和大纲的比例，按 F10 可打开菜单。
- 通过“文件 → 导出为 ZIP”打包项目。重复启动会返回已有窗口。
- 项目由 [Klawens](https://github.com/Klawens) 与 Windows 版共同维护者 [ZhongWang](https://github.com/zhongwang-boy) 合作维护。

## 公开反馈看板

点击**底栏在线人数旁的灯泡**，查看待处理的反馈和已完成的历史提交。绿点旁显示对应的发布版本。

每条反馈最多 300 个字符。按回车先预览，确认后才发送。**所有人都能看到留言，提交后无法编辑或撤回。** 请勿填写个人信息或论文内容。[查看使用说明](docs/guide.md#feature-requests)

## 写到哪，看到哪

- **双向滚动**　点击分栏间的链条，让源码和 PDF 按阅读进度相互跟随。点击 PDF 引用查看高亮文献，再点蓝色箭头，回到原位置和缩放比例。
- **悬停预览**　鼠标停在 `\ref{fig:results}` 等引用上，直接查看对应的图片、表格或公式。
- **按句改稿**　用「格式化」将选区或当前文件按句号分行，再点击行号选中整行。

点击左下角地球可切换中、英、日、韩、德五种语言。应用启动时和使用期间每小时检查更新，也可手动检查。

**平台说明**　Windows 版请完整解压到可写目录，运行 LumenTex.exe。请妥善保管同目录的 `data/`，其中可能包含稿件历史。[Windows 使用说明](windows/README.md)

## 开始写第一篇论文

1. [下载 LumenTex](https://github.com/Klawens/LumenTex/releases/tag/v3.0.3)，另行安装 TeX 发行版。安装包适用于 Apple 芯片和 macOS 14 及以上版本，采用临时签名，未经 Apple 公证。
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
