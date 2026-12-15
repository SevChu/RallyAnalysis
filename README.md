# RallyScope 2.3

RallyAnalysis 是 RallyScope 的项目仓库。RallyScope 是一款支持中英文的 macOS 网球复盘应用，可以导入比赛视频、选择分析片段，按球员逐拍查看球路、落点和估算球速。

## 快速开始

适用于 Apple 芯片 Mac 和 macOS 15 或更新版本。安装 Xcode 后，在项目根目录运行以下命令。

```sh
./build.sh
open RallyScope.app
```

生成的 `RallyScope.app` 可以单独移动。仓库不含 API Key、比赛录像或真实分析记录。请使用自己的视频。本地预览无需密钥，云端分析需要自己的 OpenAI API Key，按用量计费。

## 版权与许可

© 2026 Severus Chu. All rights reserved.

RallyScope 为闭源软件，仅限个人非商业使用。商业使用须事先另行取得 Severus Chu 的书面授权。在「RallyScope → 关于 RallyScope」中切换「中文」和「English」，即可离线阅读[双语软件许可协议](LICENSE.txt)。

## 界面语言

首次启动会按 macOS 的首选语言顺序，在简体中文和英文中选择首个匹配项。两者都没有时使用英文。在 **RallyScope → 语言 / Language** 中选择「跟随系统」「简体中文」或「English」，即时生效并记住选择。系统文件选择器等 macOS 自带控件可能仍使用系统语言。

切换语言不会中断播放、改变已选片段、丢失球员修正或重新发起分析。新分析会按确认上传时的语言向 Astra 请求文字摘要。已有摘要、原文件名和球员姓名保持原文。

## 使用

1. 在齿轮菜单或 ⌘, 中设置 OpenAI API Key。密钥保存在本机登录钥匙串，可在同一处替换或移除。
2. 点击「导入视频」或按 ⌘O 选择系统可解码的 MOV、MP4 或 M4V。预览只读取原片，不会上传。也可以用 RallyScope 打开视频文件。
3. 点击「云端分析」或按 ⌘R，用秒数或分秒指定范围，或选择全片。同一对单打球员的多分录像可以一起分析，建议保留记分牌和换场画面。单个上传文件上限为 512 MB。
4. 点击「上传并分析」后，选中片段和原声将发送给 OpenAI，按 API 实际用量计费。请只上传有权分享的录像。处理结束后进入同步回放。
5. 按空格播放或暂停，用左右键逐拍跳转。Home 回到开头，End 跳到末拍。支持点击、拖动时间轴，以及长片段的全片和逐拍视图。

## 本次回放与退出清理

- 点击顶部时钟图标或按 ⌘Y 查看「本次回放」。在同一次使用期间可以切换回放、重新定位原片或移除记录，无需重复分析。
- 分析结果、视频路径、波形、末拍调整和球员归属修正仅放在内存中。关闭窗口（⌘W）或退出应用（⌘Q）会清空它们。最小化或隐藏窗口仍保留本次回放。再次启动从导入页开始，重新分析需再次付费。
- 原视频、钥匙串中的密钥、窗口和球速显示偏好均保留。应用不会往原片旁边写分析结果，也不会创建跨次使用的回放库。
- 临时 MP4 和上传包在任务结束、失败或取消后清理。退出时会取消未完成的任务并等待清理。若进程被强制终止，下次启动会检查系统临时目录下的 `RallyScope-Jobs`，回收已结束进程留下的任务目录。系统管理的网络临时文件及缓存遵循 macOS 自己的清理机制。
- [云端分析](https://developers.openai.com/api/docs/guides/tools-video-understanding)采用 GPT-6.3 Astra、结构化输出及[流式接收](https://developers.openai.com/api/docs/guides/streaming-responses)。应用在收到完整成功事件后建立回放。请求设为 `store: false`，上传文件设置一小时过期。取得上传编号后，无论分析成功、出错还是取消，应用都会请求删除已上传文件。断网和强制退出可能使即时删除失败，已产生的用量也可能计费。服务端保留规则见 [OpenAI 数据控制说明](https://developers.openai.com/api/docs/guides/your-data)。本机不会自动重试付费分析。

## 阅读回放

- 第一回合近端为 A、远端为 B。上轨始终对应 A，下轨始终对应 B。能从记分牌或字幕确认姓名时显示姓名，否则显示「球员 A」「球员 B」。换场后更新姓名下方的近端、远端提示，两幅球场图保持原视角。
- 在底部分析详情中点击回合可跳到首拍。若某一分判错，手动选择近端球员即可调整整回合，选「自动」恢复原判断。身份不明的击球在波形上显示问号。切镜可能把同一分分成多个编号，回合数只用于导航。
- SV、FH、BH、VO、SM、UN 依次表示发球、正手、反手、截击、高压和待定。金色细框表示模型对本拍信心较低。
- 亮点为球心，实线和虚线分别表示已走过和剩余的轨迹，圆环为估算落点。「回放」菜单可切换出球速度和飞行估速，或调整末拍结果。单机位估计的坐标和球速供复盘参考，不能用于精确测速或压线判罚。

## 构建与离线测试

安装 Xcode 后运行 `./build.sh` 重新生成应用并本地签名。开发测试使用独立窗口和模拟响应，无需密钥。将下面的路径替换为一段至少 17 秒、有音轨的本机录像。测试截图及编译缓存仅由开发命令写入 `.build`，正式应用不使用这个目录。

```sh
movie="/path/to/clip.mov"
./build.sh --test
.build/TestRallyScope.app/Contents/MacOS/RallyScope "$movie"
.build/TestRallyScope.app/Contents/MacOS/RallyScope "$movie" --launch-only
.build/TestRallyScope.app/Contents/MacOS/RallyScope "$movie" --check-language
swiftc -swift-version 6 -target arm64-apple-macosx15.0 -module-cache-path .build/Modules App/{Cloud,Language,Model,Media,Schema,Session}.swift Tests/{Stub,CloudChecks}.swift -o .build/cloud-checks
.build/cloud-checks
swiftc -swift-version 6 -target arm64-apple-macosx15.0 -module-cache-path .build/Modules App/{Cloud,Language,Model,Media,Schema,Session}.swift Tests/{Stub,SessionChecks}.swift -o .build/session-checks
.build/session-checks "$movie"
swiftc -swift-version 6 -target arm64-apple-macosx15.0 -module-cache-path .build/Modules App/{Cloud,Language,Model,Media,Schema,Session}.swift Tests/Loopback.swift -o .build/loopback
python3 Tests/loopback.py
```
