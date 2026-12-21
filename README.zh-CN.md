<p align="center">
  <img src="assets/logo.png" alt="" width="76">
</p>

<h1 align="center">RemoteTalk Basic</h1>

<p align="center">
  <strong>让代码听你的</strong><br>
  为 Codex CLI 和 Claude Code 设计的免费开源 Mac 语音输入应用
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong> ·
  <a href="https://github.com/RemoteTalkApp/RemoteTalk/releases/download/v0.6.4/RemoteTalk-0.6.4-arm64.zip">下载官方版 0.6.4 (ZIP)</a> ·
  <a href="#编译和运行">编译和运行</a> ·
  <a href="https://remotetalkapp.com/?lang=zh#demo">观看 Basic 演示 (32 秒)</a> ·
  <a href="#basic-和-pro-对比">Basic 和 Pro 对比</a> ·
  <a href="https://remotetalkapp.com/?lang=zh">官网</a> · <a href="LICENSE">MIT</a>
</p>

在手机或蓝牙遥控器上按住语音键, 说 **"修复登录超时的问题, 再跑一遍测试."** 松手后在手机或终端里核对草稿, 按 **OK** 发送.

趁 Codex 跑测试, 长按 **右键** 切到 iTerm2 的下一个标签页, 或长按 **下键** 切到当前标签页的下一个分屏. 这两种切换方式在 Basic 里都免费.

<p align="center">
  <a href="https://remotetalkapp.com/?lang=zh#demo"><img src="assets/basic-zh.png" width="470" alt="RemoteTalk Basic 中文界面, 草稿等待核对. 点击观看 Basic 演示."></a>
</p>

RemoteTalk 是一款 Mac 菜单栏应用, 可以[用手机试用](#说出第一条指令), 也可以用[兼容的蓝牙语音遥控器](#准备工作). 你可以继续用原来的输入法和麦克风. Basic 在 Mac 上完成识别, 无需注册 RemoteTalk 账号, 也不用提供 API 密钥或安装虚拟音频驱动.

## Basic 免费提供哪些功能

- **口述开发指令.** Apple 本地识别配合 [340 组中英文开发词汇](Sources/DeveloperVocabulary.swift), 例如拉取请求和连接池. Basic 会请求系统自动添加标点, 并调整中英文之间的空格.
- **编辑草稿和切换会话.** 短按方向键移动光标, 长按切换 iTerm2 标签页或分屏. 也可以按习惯[自定义按键](#用遥控器编辑).
- **回听漏掉的字.** 直接回放上一段录音. 开启历史记录和保留录音后, 还可以重新识别之前的录音, 对照两次草稿.

## 准备工作

| 项目 | 兼容情况 |
| --- | --- |
| Mac | Apple 芯片, macOS 14 或更高版本. 仓库的 Makefile 面向 arm64 构建. |
| 手机遥控 | 已用 iPhone 实测. 安卓手机可试用 Chrome, 尚未做真机验证. |
| 实测遥控器 | 小米蓝牙遥控器 2 (RC001) 和 Chromecast 语音遥控器 (G9N9N). |
| 终端 | 已在 iTerm2 中测试 Codex CLI 和 Claude Code. 应用也能识别 Terminal、Ghostty、kitty、Alacritty、WezTerm 和 Warp. 各终端的快捷键可能不同. |
| 本地识别 | Mac 需支持所选语言的本机语音识别. |

其他遥控器需支持 Android TV 蓝牙语音协议 (ATVV) 1.0、16 kHz IMA ADPCM 音频和按住说话模式. 蓝牙配对成功不代表语音可用. 通用遥控器保留原生按键功能. 暂不支持 Apple TV 的 Siri Remote.

## 下载官方版

[下载 RemoteTalk 0.6.4 (ZIP)](https://github.com/RemoteTalkApp/RemoteTalk/releases/download/v0.6.4/RemoteTalk-0.6.4-arm64.zip) · [版本说明与 SHA-256 校验文件](https://github.com/RemoteTalkApp/RemoteTalk/releases/tag/v0.6.4)

1. 在 Apple 芯片 Mac (macOS 14+) 上解压 ZIP. 将已签名并经 Apple 公证的 RemoteTalk 拖入应用程序文件夹, 再打开.
2. 启动后即可免费使用 Basic, 无需注册. 官方版通过 Sparkle 检查更新.
3. 有激活码时, 点 **升级 Pro** > **已购买 · 激活 Pro**, 输入完整的 `RT-` 激活码, 点 **激活**. 可直接激活, 无需先试用. 试用期间点剩余天数即可输入激活码.

## 编译和运行

这里的源码构建仅提供 Basic. 需要激活 Pro 或自动更新时, 请下载上面的官方版. 应用使用 Apple 系统框架, 无需安装第三方依赖包.

如果尚未安装 Apple 命令行工具, 先运行 `xcode-select --install` 并完成安装. 构建已在 Apple Swift 6.1.2 下验证.

```sh
git clone https://github.com/RemoteTalkApp/RemoteTalk.git
cd RemoteTalk
make test
make
open .build/RemoteTalk.app
```

测试使用模拟输入, 无需遥控器或 API 密钥. 如需长期使用, 建议先退出应用, 把编译好的 RemoteTalk.app 复制到应用程序文件夹, 再从那里打开并授权. 同时只运行一份.

点窗口左上角的 RemoteTalk 图标, 选择 **复制版本信息**, 即可复制版本号、构建号和 Git 提交. 也可以运行 `.build/RemoteTalk.app/Contents/MacOS/RemoteTalk --version`. `-modified` 表示编译时工作区有改动, `unknown` 表示没有可用的 Git 信息.

## 说出第一条指令

### 没有遥控器? 先用手机试试

1. 手机和 Mac 连接同一可信 Wi-Fi. 配对需要联网, 无需安装手机 App 或配对蓝牙遥控器. 在 Mac 点 **连接手机**, 用手机相机扫描二维码.
2. 在浏览器允许使用麦克风. 核对两端的六位码, 数字一致才在 Mac 上点 **允许**. 不要分享二维码或链接.
3. 按提示允许 Mac 使用辅助功能和本地语音识别. 选中 Codex CLI 或 Claude Code 的输入框, 在手机上按住说话, 试试 **"只列出改动的文件"**.
4. 松开后在手机上轻点草稿修改, 点 **完成** 保存. 核对后按 **OK** 发送. 用完点 **断开**. [手机遥控隐私说明](https://remotetalkapp.com/privacy/?lang=zh#phone-remote)

### 使用蓝牙遥控器

1. 在 **系统设置 > 蓝牙** 配对遥控器. 小米 RC001 同时长按 **主页 + 菜单**, 选择 `MI RC`.
2. 点菜单栏里的声波图标, 允许蓝牙访问. 界面默认英文, 点击顶部的 **中文** 可切换语言. 如果出现多个遥控器, 选择你要用的那只. 等待显示 **支持按住说话, 松开后识别**.
3. 进入 **系统设置 > 隐私与安全性**, 允许 **辅助功能**, 用于向终端输入文字. 小米的编辑按键, Chromecast 的换行快捷键和 iTerm2 会话切换还需要 **输入监控**. 按系统提示重新打开应用. 首次在本机听写时, 允许 **语音识别**.
4. 在支持的终端中运行 `codex` 或 `claude`. 点进编程助手的输入框, 按住语音键说话. 每段控制在 60 秒以内.
5. 松开语音键, 检查终端中的草稿. 用方向键移动光标, 修改后按 **OK** 提交.

菜单栏图标上的橙点表示等待连接, 绿点表示已连接, 红点表示录音, 蓝点表示正在识别或处理. 悬停可看文字状态, 单击打开主窗口.

> **按 OK 前请确认光标在哪个输入框里.** 中间键相当于回车, 在普通命令行中可能立即执行命令. 单独松开语音键不会提交指令.

## 用遥控器编辑

| 默认动作 | 小米 RC001 | Chromecast G9N9N |
| --- | --- | --- |
| 语音输入 | 按住语音键 | 按住语音键 |
| 移动光标 | 短按方向键 | 短按方向键 |
| iTerm2 上一个 / 下一个标签页 | 长按左 / 右 | 长按左 / 右 |
| iTerm2 上一个 / 下一个分屏 | 长按上 / 下 | 长按上 / 下 |
| 删除前一个字符 | 返回 | 返回 |
| 换行 (`Ctrl+J`) | 主页 | 主页 |
| 空格 | 菜单 | 静音 |
| 提交 (回车) | OK | 中间键 |

iTerm2 位于前台时, 每次长按只切换一次. 在 **按键设置 > iTerm2 长按时长** 中可调整默认的 600 毫秒, 选择 **关闭** 可恢复方向键连续移动光标. 录音或识别期间用遥控器切换会话, 即使随后切回, 草稿也会留在应用里. 如果检测到键鼠操作使终端失去焦点, 也会停止自动输入. 切换后请检查当前分屏再按 OK.

打开 **按键设置** 查看当前遥控器的按键图. 未连接时可切换型号预览. 选择图上的键查看短按和长按功能, 或选中列表中的按键修改动作. 颜色和文字随选择即时更新, 点击 **保存** 后生效. 通用语音模式只显示语音键.

**测试按键** 需要辅助功能和输入监控权限. 开启后按图上的实体键查看高亮. 测试期间 RemoteTalk 暂停终端输入和语音转写. 关闭测试或退出设置即可恢复. 图中未列出的系统按键仍可能触发原功能.

在 **按键设置** 里修改映射. 选择 **保留原功能** 即可恢复该键原来的行为. 小米遥控器的音量加减键默认在终端中上下移动光标.

## Basic 和 Pro 对比

这个仓库提供 **Basic** 源码. [观看 Basic 演示 (32 秒)](https://remotetalkapp.com/?lang=zh#demo) · [观看 Pro 演示 (43 秒)](https://remotetalkapp.com/?lang=zh#pro-demo)

| 功能 | Basic | Pro |
| --- | :---: | :---: |
| 本地识别和 340 组中英文开发词汇 | 支持 | 支持 |
| 遥控器编辑, 自定义按键, 录音回放和可选历史记录 | 支持 | 支持 |
| 手机扫码配对, 口述和编辑草稿 | 支持 | 支持 |
| 长按方向键切换 iTerm2 标签页和分屏 | 支持 | 支持 |
| 长按 OK 查看 iTerm2 会话列表和分屏状态 | 不含 | 支持 |
| 可选的 iTerm2 Agent 状态计数 | 不含 | 支持 |
| 项目词库, 自定义纠错和本机自学习 | 不含 | 支持 |
| 从 Codex CLI 和 Claude Code 提交前的改词中学习 | 不含 | 手动开启 |
| AI ASR, AI 整理和 AI 建议 | 不含 | 可选, 需自备密钥 |

**官方版可免费试用 Pro 7 天, 也可以直接[购买 Pro](https://remotetalkapp.com/checkout/?lang=zh).** 项目词库和本机自学习无需 API 密钥. 如果选择云端功能, 服务商可能另行收费. [查看完整版本对比](https://remotetalkapp.com/?lang=zh#editions).

### Pro 怎样从终端改词中学习

假设语音草稿是 `请按方向剑`, 你在 iTerm2 里把 `方向剑` 改成 `方向键` 再提交. 开启 **自学习** 和 **终端改词**, 并配置好 CLI 的提交钩子后, Pro 可以把这组改动列为候选. 由你选择 **记住** 或 **忽略**.

提交钩子是 CLI 每次提交时运行的本机命令. Pro 将语音草稿输入终端后, 只比对同一分屏的下一次提交, 最多等待 3 分钟. 词对和简短语境保存在本机, 这次比对不会把改句发给 AI 服务. 关闭 **终端改词** 可暂停比对, 移除 CLI 中的钩子配置可停止调用本机命令. 使用 Basic 无需配置钩子.

### 从自编译 Basic 切换到官方版

1. 自编译版没有试用入口或自动更新. 记下原来的按键设置和松键等待时间, 用 **退出** 关闭旧版. 保留旧版作为备份, 只运行一份应用.
2. 按[下载官方版](#下载官方版)的步骤安装. 有激活码可直接激活, 跳过邮箱试用. 先用 Basic 检查语言、遥控器和按键, 按 macOS 提示重新授权. 在终端里说一句话, 确认松开只填入草稿.
3. 如需试用, 点 **升级 Pro** > **邮箱验证 · 免费试用**, 获取并输入 6 位验证码. 验证成功后开始 7 天试用, 无需绑卡或 API 密钥. 用一个经常识别错的项目名测试词库, 在 iTerm2 长按 OK 试试会话列表.
4. 到期后, 同一个应用自动回到 Basic. 项目词库保留, Pro 规则暂停生效. 遇到问题请附上版本信息、macOS 版本、遥控器型号、终端、复现步骤和预期与实际结果, 发送到 [技术支持](mailto:support@remotetalkapp.com). 请勿附带指令、录音、密钥、蓝牙地址或个人路径.

### 项目名能写对几次?

同一条测试语音, Basic 写成了 `运行新桥的单元测试`. 提前配好项目词库和纠错规则后, Pro 写成了 `运行星桥的单元测试`.

| 最终草稿中项目名完全匹配的次数 | Basic | 已配置的 Pro |
| --- | ---: | ---: |
| 英语 | 7 / 30 | 29 / 30 |
| 普通话 | 16 / 30 | 26 / 30 |
| **合计** | **23 / 60 (38.3%)** | **55 / 60 (91.7%)** |

两版使用同一批合成音频和 Apple 本地识别, 测试未经过遥控器, 也未使用云端识别或 AI 整理. 先用 20 条指令配置 Pro, 这部分不计分. 再为同样的 20 个项目名各换 3 句话测试. 只检查项目名是否完全匹配, 区分大小写和空格. 这些数字无法说明真人口述时的整句准确率. 测试也未覆盖陌生项目名或对其他词的误改.

[测试方法和示例](https://remotetalkapp.com/?lang=zh#accuracy) · [全部 80 条指令与结果 (CSV)](assets/project-names.csv)

## 录音和隐私

- **录音在 Mac 上识别.** Basic 跟随系统首选语言, 切换界面语言不会改变听写语言. 如缺少听写语言包, 请先在 macOS 中安装. 定制语音模型准备中或不可用时, 仍会使用本地识别和高频词提示.
- **草稿可能与识别原文不同.** 本地识别会在 Mac 上根据邻近词、发音和拼写[纠正部分开发术语](Sources/LocalTerms.swift), 无需调用 API. 例如, "检查 get up 仓库" 会变成 "检查 GitHub 仓库", "get up early" 保持原样. 开启历史记录后可以对照识别原文和草稿.
- **回放和历史记录只保留在内存中.** 回放保留最近一段录音. 历史记录默认关闭. 退出应用后两者都会清空.

Basic 不收集使用统计, 直接输入时不会改写剪贴板. 提交给编程助手的文字由相应服务按其政策处理.

## 常见问题

| 现象 | 排查方法 |
| --- | --- |
| 已配对但应用未连接 | Basic 会自动重试连接上次用过的遥控器. 按方向键唤醒, 再点 **检查连接**. 如果点过 **更换遥控器**, 请手动选择设备. 无法唤醒时先检查电池. |
| 文字只出现在 RemoteTalk | 检查辅助功能权限, 从按下语音键到出字都让同一个终端窗口保持焦点. 切换窗口后也可以点 **复制草稿**. |
| 句尾丢字 | 先点 **回放上一段**. 若录音也缺字, 说完稍等再松键, 也可尝试增加 **松键后等待** 的时间. |
| 重新编译后权限失效 | 退出旧副本. 如果权限已开启但仍然失效, 从对应的权限列表中移除旧条目, 重新添加实际使用的 RemoteTalk, 再打开应用. 本机构建默认使用临时签名. 如已有开发证书, 可用 `make SIGN_IDENTITY="Apple Development: Your Certificate Name"` 指定固定的签名身份. |

## 阅读代码和反馈

从 [蓝牙发现](Sources/RemoteManager.swift) 和 [收音](Sources/RemoteAudio.swift) 开始, 跟踪录音如何交给 [本地识别](Sources/OnDevice.swift). [主会话](App/RemoteTalk.swift) 会整理[中英文间距](Sources/Corrections.swift), 再检查 [目标终端](Sources/Terminal.swift) 并输入文字.

欢迎 [提交问题或反馈兼容机型](https://github.com/RemoteTalkApp/RemoteTalk/issues). 请注明 macOS 版本、遥控器型号、终端和复现步骤, 不要附带录音、密钥、蓝牙地址或私人终端内容.

## 开源许可

RemoteTalk Basic 的应用代码、测试、构建文件和配套 README 文档采用 [MIT 许可证](LICENSE). 分发时请保留 [第三方许可声明](MiVibe-LICENSE). 本许可不涵盖官网、品牌素材、截图和视频. RemoteTalk Pro 独立开发, 本仓库不包含其源码.

[Basic 和 Pro 对比](https://remotetalkapp.com/?lang=zh#editions) · [隐私政策](https://remotetalkapp.com/privacy/?lang=zh) · [服务条款](https://remotetalkapp.com/terms/?lang=zh) · [联系我们](mailto:support@remotetalkapp.com)
