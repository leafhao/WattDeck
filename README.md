<img src="docs/assets/wattdeck-icon.png" width="80" height="80" alt="WattDeck 应用图标">

# WattDeck

WattDeck 是 MacBook 的菜单栏电池管理 App。看一眼电池图标就能知道当前电量，以及 Mac 正在充电、接电保持还是使用电池。日常插电时可以设定充电上限，出门前可以点「一次充满」。

<img src="docs/assets/wattdeck-menu.png" width="350" height="110" alt="四种供电状态的电池图标在浅色、青色和深色菜单栏上的效果">

## 下载与安装

**[下载最新版 WattDeck.dmg](https://github.com/leafhao/WattDeck/releases/latest/download/WattDeck.dmg)** · [发行记录与 SHA-256 校验文件](https://github.com/leafhao/WattDeck/releases/latest)

适用于 macOS 14 或更高版本。通用安装包包含 Apple Silicon 和 Intel 两种架构。Apple Silicon MacBook 支持监测和充电管理，Intel MacBook 提供电池监测。

1. 打开 DMG，将 WattDeck 拖入 Applications（应用程序），然后从「应用程序」启动。
2. 首次启动即可查看电池状态。本构建使用本地签名，未经 Apple 公证。如果系统阻止打开，请核对下载来源与校验值，参阅 [Apple 打开应用说明](https://support.apple.com/zh-cn/102445)。
3. 如需控制充电，从「充电策略」选择「启用 WattDeck 充电控制」或「更新充电后台」，按系统提示授权。已有标准 batt 后台时，安装器会迁移配置并接管服务。通过「交还充电控制」可恢复原服务。

## 日常使用

| 想做什么 | 在哪里操作 |
| --- | --- |
| 平时限制到 80%，出门前充满 | 在「充电策略」设定上限。点菜单栏里的「一次充满」，或临时解除限额 1 至 24 小时，到时自动恢复。 |
| 看电从哪里来、用到哪里去 | 「电池总览」显示电源输入、系统负载估算和电池净功率。「历史记录」可以回看 App 运行期间采集的电量、功率和温度。 |
| 预约充电 | 在「自动化」里创建单次、每日、每周或每月计划。可跳过本次、推迟一小时，或查看执行结果。 |
| 只在菜单栏保留一个小电池 | 在「外观」中关闭 Dock 图标，选择登录时启动。电量数字和状态符号可收进电池轮廓，支持单色或状态色。 |

「快捷指令」支持设置充电上限、一次充满、恢复日常限额，以及读取电量、供电状态和电池温度。过热保护、MagSafe 指示灯、睡眠控制和自动校准的可用性取决于机型和控制模式；适配器调节模式下无法执行自动校准。

## 从源码运行

构建需要完整的 Xcode（含命令行工具）及 Go 1.24.5 或更高版本。

```sh
git clone https://github.com/leafhao/WattDeck.git
cd WattDeck
make wattdeck
open bin/WattDeck.app
```

执行 `make wattdeck-dmg` 会构建通用 App、挂载验证镜像，并将 DMG 和校验文件写入 `bin/release/`。每次推送到默认分支 `wattdeck` 都会触发 [自动发布](.github/workflows/wattdeck-release.yml)，版本号与提交短哈希共同标识构建。[设计与后台接管说明](docs/wattdeck-design.md)

## 来源与许可

WattDeck 的原生 SwiftUI 界面、菜单栏、历史记录和计划调度在本项目中开发。充电后台基于 charlie0129 和社区维护的 batt v0.10.0，沿用其硬件通信与充电控制代码。感谢上游作者及贡献者。[batt 上游项目](https://github.com/charlie0129/batt) · [上游致谢](https://github.com/charlie0129/batt/blob/v0.10.0/README.md#acknowledgements) · [GNU GPL v2 许可证](LICENSE)
