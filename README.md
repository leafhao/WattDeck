<img src="docs/assets/wattdeck-icon.png" width="80" height="80" alt="WattDeck 应用图标">

# WattDeck

WattDeck 是 Apple Silicon MacBook 的菜单栏电池管理 App。看一眼电池图标就能知道当前电量，以及 Mac 正在充电、接电保持还是使用电池。日常插电时可以设定充电上限，出门前可以点「一次充满」。

<img src="docs/assets/wattdeck-menu.png" width="350" height="110" alt="四种供电状态的电池图标在浅色、青色和深色菜单栏上的效果">

## 日常使用

| 想做什么 | 在哪里操作 |
| --- | --- |
| 平时限制到 80%，出门前充满 | 在「充电策略」设定上限。点菜单栏里的「一次充满」，或临时解除限额 1 至 24 小时，到时自动恢复。 |
| 看电从哪里来、用到哪里去 | 「电池总览」显示电源输入、系统负载估算和电池净功率。「历史记录」可以回看 App 运行期间采集的电量、功率和温度。 |
| 预约充电 | 在「自动化」里创建单次、每日、每周或每月计划。可跳过本次、推迟一小时，或查看执行结果。 |
| 只在菜单栏保留一个小电池 | 在「外观」中关闭 Dock 图标，选择登录时启动。电量数字和状态符号可收进电池轮廓，支持单色或状态色。 |

「快捷指令」支持设置充电上限、一次充满、恢复日常限额，以及读取电量、供电状态和电池温度。过热保护、MagSafe 指示灯、睡眠控制和自动校准的可用性取决于机型和控制模式；适配器调节模式下无法执行自动校准。

## 从源码运行

运行环境为 Apple Silicon MacBook 和 macOS 14 或更高版本。构建需要完整的 Xcode（含命令行工具）及 Go 1.24.5 或更高版本。

```sh
git clone https://github.com/leafhao/WattDeck.git
cd WattDeck
make wattdeck
open bin/WattDeck.app
```

首次打开即可查看电量和功率。需要管理充电时，将构建好的 WattDeck.app 放进「应用程序」，从那里打开，在「充电策略」选择「启用 WattDeck 充电控制」，按 macOS 安装器提示授权。若已有标准 batt 后台，安装器会迁移配置并接管服务，之后可在同一页面选择「交还充电控制」。[设计与后台接管说明](docs/wattdeck-design.md)

## 来源与许可

WattDeck 的原生 SwiftUI 界面、菜单栏、历史记录和计划调度在本项目中开发。充电后台基于 charlie0129 和社区维护的 batt v0.10.0，沿用其硬件通信与充电控制代码。感谢上游作者及贡献者。[batt 上游项目](https://github.com/charlie0129/batt) · [上游致谢](https://github.com/charlie0129/batt/blob/v0.10.0/README.md#acknowledgements) · [GNU GPL v2 许可证](LICENSE)
