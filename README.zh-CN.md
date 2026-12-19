<p align="center">
  <img src="assets/logo.png" alt="" width="76">
</p>

<h1 align="center">RemoteTalk Basic</h1>

<p align="center">
  <strong>让代码听你的</strong><br>
  为 Codex CLI 和 Claude Code 设计的开源 Mac 语音输入应用
</p>

<p align="center">
  <a href="README.md">English</a> · <strong>简体中文</strong> ·
  <a href="https://remotetalkapp.com/?lang=zh">官网</a> ·
  <a href="https://remotetalkapp.com/?lang=zh#demo">观看 32 秒 Basic 演示</a> ·
  <a href="#编译和运行">编译和运行</a> · <a href="LICENSE">MIT</a>
</p>

请自备兼容的蓝牙语音遥控器. 按住语音键, 说 **"修复登录超时的问题, 再跑一遍测试."** 松手后, 文字出现在终端里. 用方向键移动光标, 检查或修改草稿, 确认后按 **OK** 发送.

RemoteTalk 是一款用 Swift 编写的 Mac 菜单栏应用. 它直接通过蓝牙接收遥控器的声音, 无需另装输入法或虚拟麦克风, 也不用更改系统麦克风. 本机识别无需注册账号或提供 API 密钥.

<p align="center">
  <img src="assets/basic-zh.png" width="470" alt="RemoteTalk Basic 中文界面, 显示语音草稿、本机识别和遥控器按键设置">
</p>

## 准备工作

| 项目 | 兼容情况 |
| --- | --- |
| Mac | Apple 芯片, macOS 14 或更高版本. 仓库的 Makefile 面向 arm64 构建. |
| 实测遥控器 | 小米蓝牙遥控器 2 (RC001) 和 Chromecast 语音遥控器 (G9N9N). |
| 终端 | 已在 iTerm2 中测试 Codex CLI 和 Claude Code. 应用也能识别 Terminal、Ghostty、kitty、Alacritty、WezTerm 和 Warp. 各终端的快捷键可能不同. |
| 本机识别 | Mac 需支持所选语言的本机语音识别. 也可以自行配置语音转文字服务. |

其他遥控器需支持 Android TV 蓝牙语音协议 (ATVV) 1.0、16 kHz IMA ADPCM 音频和按住说话模式. 蓝牙配对成功不代表语音可用. 通用遥控器保留原生按键功能. 暂不支持 Apple TV 的 Siri Remote.

## 编译和运行

Basic 已开放源码, 暂未提供预编译安装包. 应用使用 Apple 系统框架, 无需安装第三方依赖包.

如果尚未安装 Apple 命令行工具, 先运行 `xcode-select --install` 并完成安装. 构建已在 Apple Swift 6.1.2 下验证.

```sh
git clone https://github.com/RemoteTalkApp/RemoteTalk.git
cd RemoteTalk
make test
make
open .build/RemoteTalk.app
```

测试使用模拟输入, 无需遥控器或 API 密钥. 如需长期使用, 建议先退出应用, 把编译好的 RemoteTalk.app 复制到应用程序文件夹, 再从那里打开并授权. 同时只运行一份.

## 说出第一条指令

1. 在 **系统设置 > 蓝牙** 配对遥控器. 小米 RC001 同时长按 **主页 + 菜单**, 选择 `MI RC`.
2. 点菜单栏里的声波图标, 允许蓝牙访问. 界面默认英文, 点击顶部的 **中文** 可切换语言. 如果出现多个遥控器, 选择你要用的那只. 等待显示 **支持按住说话, 松开后识别**.
3. 进入 **系统设置 > 隐私与安全性**, 允许 **辅助功能**, 用于向终端输入文字. 小米的编辑按键和 Chromecast 的换行快捷键还需要 **输入监控**. 按系统提示重新打开应用. 首次在本机听写时, 允许 **语音识别**.
4. 在支持的终端中运行 `codex` 或 `claude`. 点进编程助手的输入框, 按住语音键说话. 每段控制在 60 秒以内.
5. 松开语音键, 检查终端中的草稿. 用方向键移动光标, 修改后按 **OK** 提交.

> **按 OK 前请确认光标在哪个输入框里.** 中间键相当于回车, 在普通命令行中可能立即执行命令. 单独松开语音键不会提交指令.

## 用遥控器编辑

| 默认动作 | 小米 RC001 | Chromecast G9N9N |
| --- | --- | --- |
| 语音输入 | 按住语音键 | 按住语音键 |
| 移动光标 | 方向键 | 方向键 |
| 删除前一个字符 | 返回 | 返回 |
| 换行 (`Ctrl+J`) | 主页 | 主页 |
| 空格 | 菜单 | 静音 |
| 提交 (回车) | OK | 中间键 |

在 **按键设置** 里修改映射. 选择 **保留原功能** 即可恢复该键原来的行为. 小米遥控器的音量加减键默认在终端中上下移动光标.

Basic 支持在终端里直接改稿. [Pro](https://remotetalkapp.com/?lang=zh#editions) 可以手动添加纠错规则, 让以后的草稿自动采用你指定的写法. 切回 Basic 后, 本机词条会保留, 纠错暂停.

## 录音和隐私

- **当地语言** 是每次启动时的默认选项. 识别跟随 Mac 的首选语言, 切换中英文界面不会改变识别语言. 如果本机识别不可用, 应用会提示你, 不会自动上传录音. 本机识别会参考 GitHub、Codex 和 Claude Code 等开发术语.
- **AI ASR** 可选. 在 **AI 设置** 中填写语音转文字服务的 HTTPS 地址和密钥, 启用前核对服务地址. 每次松开语音键后, Mac 都会把这段录音直接发到该地址. RemoteTalk 服务器不转发录音. 服务商的费用及数据政策另行适用.
- **回放上一段** 只在内存中保留最近的录音. **历史** 默认关闭. 如需回放或重新识别多段录音, 请在历史中选择条数并开启 **保留录音**. 用 AI 重新识别会再次上传选中的录音. 退出应用会清空本次历史和回放录音.

应用不收集使用统计. 直接输入通过键盘事件完成, 不会改写剪贴板. 提交给编程助手的内容由相应服务按其政策处理.

<details>
<summary>配置自定义语音识别接口</summary>

请使用支持 HTTPS multipart POST 的语音转文字接口. 上传内容包括 `file` 字段中的 WAV 文件、可选的 `model` 字段和用于验证的 Bearer 密钥. 接口需返回类似 `{"text":"运行测试"}` 的 JSON. 聊天和语音合成接口不适用.

在应用中输入的密钥按接口地址分别保存在 macOS 钥匙串中. 内置 DeepSeek 配置也可读取交互式 zsh 中的 `DS_APIKEY`. 自定义地址需要单独设置密钥. 请勿将密钥提交到仓库或问题反馈中.

</details>

## 常见问题

| 现象 | 排查方法 |
| --- | --- |
| 已配对但应用未连接 | 按方向键唤醒遥控器, 点 **检查连接**. 如果应用在等待上次使用的设备, 点 **更换遥控器**. |
| 文字只出现在 RemoteTalk | 检查辅助功能权限, 从按下语音键到出字都让同一个终端窗口保持焦点. 切换窗口后也可以点 **复制草稿**. |
| 句尾丢字 | 先点 **回放上一段**. 若录音也缺字, 说完稍等再松键, 也可尝试增加 **松键后等待** 的时间. |
| 重新编译后权限失效 | 退出旧副本, 重新检查系统权限. 本机构建默认使用临时签名. 如已有开发证书, 可用 `make SIGN_IDENTITY="Apple Development: Your Certificate Name"` 指定固定的签名身份. |

## 阅读代码和反馈

从 [蓝牙发现](Sources/RemoteManager.swift) 和 [收音](Sources/RemoteAudio.swift) 开始, 跟踪录音如何交给 [本机识别](Sources/OnDevice.swift) 或 [AI ASR](Sources/ASR.swift). [主会话](App/RemoteTalk.swift) 会整理[中英文间距](Sources/Corrections.swift), 再检查 [目标终端](Sources/Terminal.swift) 并输入文字.

欢迎 [提交问题或反馈兼容机型](https://github.com/RemoteTalkApp/RemoteTalk/issues). 请注明 macOS 版本、遥控器型号、终端和复现步骤, 不要附带录音、密钥、蓝牙地址或私人终端内容.

## 开源许可

RemoteTalk Basic 的应用代码、测试、构建文件和配套 README 文档采用 [MIT 许可证](LICENSE). 分发时请保留 [第三方许可声明](MiVibe-LICENSE). 本许可不涵盖官网、品牌素材、截图和视频. RemoteTalk Pro 独立开发, 本仓库不包含其源码.

[Basic 和 Pro 对比](https://remotetalkapp.com/?lang=zh#editions) · [隐私政策](https://remotetalkapp.com/privacy/?lang=zh) · [服务条款](https://remotetalkapp.com/terms/?lang=zh) · [联系我们](mailto:support@remotetalkapp.com)
