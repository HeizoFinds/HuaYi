# 划译 · HuaYi

**拖选一句话，松开鼠标就能看译文。** 也可以双击一个单词。划译常驻 Mac 菜单栏，调用苹果设备端翻译，外语默认译成简体中文，中文译成英文。

[首次使用](docs/first-run.md) · [取词与隐私](#取词与隐私) · [构建和测试](#构建和测试) · [GPL-3.0-only](LICENSE)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/trial-dark.png">
    <img width="510" src="docs/trial.png" alt="划译试用页，选中 The meeting starts at nine. 后显示会议在九点开始。">
  </picture>
</p>

## 安装

当前提供源码，在本机编译和签名。需要 **Apple 芯片 Mac、macOS 26.4 或更高版本、包含 macOS 26.4 或更高版本 SDK 的 Xcode**。已在 macOS 27.3、Xcode 27 环境测试。无需第三方依赖、账号或 API 密钥。

1. 安装并打开一次 Xcode，完成首次配置。
2. [下载源码 ZIP](https://github.com/HeizoFinds/HuaYi/archive/refs/heads/main.zip)，解压。在访达中右键点解压后的文件夹，选择「服务 → 新建位于文件夹位置的终端窗口」。
3. 查看 [安装脚本](install.sh) 后，在终端运行下面的命令。

```sh
bash install.sh
```

脚本将应用安装到当前用户的「应用程序」目录，不会覆盖已有的划译。用聚焦搜索打开「划译」，在试用页拖选 **The meeting starts at nine.**，松手后应出现中文译文。**这一步无需跨应用权限。**

## 在其他应用里使用

试译成功后，点「设置跨应用划词」。先了解权限范围，再决定是否开启。不同 macOS 版本的菜单名称和逐步示意见[首次使用指南](docs/first-run.md)。

- 授权后，在浏览器或文稿中拖选可读取的文字。点浮窗右上角可复制译文，点别处或滚动原页面可收起浮窗。
- 关闭引导窗口后，点菜单栏「划译」可暂停、恢复、重新打开「试译与权限」或退出。
- 图片、视频、游戏画面、部分 PDF 和自绘界面可能无法提供选区。当前不支持 OCR、纯键盘选区和自动开机启动。
- 短词、同形词、没有假名的日文以及混合语言容易误判。语言可用性由本机翻译模型决定。缺少语言包时，可在「系统设置 → 通用 → 语言与地区 → 翻译语言」下载对应语言。

## 取词与隐私

**请先了解权限再授权。** macOS 27.3 的全局控制权限允许访问和更改数据、查看其他窗口并控制应用。只给你信任的代码授权。划译当前需要系统报告全局辅助功能已获信任，逐个应用的有限授权可能无法触发全局划词。你可以跳过授权，仅试用内置例句。详见 [Apple 的权限说明](https://support.apple.com/en-us/149699)。

- [鼠标事件](Sources/HuaYi.swift)仅在已授权且未暂停时进行全局监听。程序不记录按键、不录屏、不读取剪贴板。只有主动复制译文才会写入剪贴板。
- [取词逻辑](Sources/Selection.swift)向前台应用请求选中的文字，跳过可识别的受保护输入框。为支持部分 Chromium 应用，划译会请求它们提供辅助功能树。
- [翻译逻辑](Sources/TranslationEngine.swift)使用 Natural Language 和 [TranslationSession](https://developer.apple.com/documentation/translation/translationsession)。优先使用已安装的高质量模型，必要时使用已安装的低延迟模型。应用没有接入网络翻译、分析或历史存储服务。Apple 可能采集不含原文和译文的系统使用指标。

## 更新与卸载

先在菜单栏退出划译。更新前保留旧应用的备份，将它移出「应用程序」，再从新版源码安装。重新构建会改变本地签名，系统可能要求重新授权。卸载时在「隐私与安全性」撤销权限，再将「划译.app」移到废纸篓。

## 构建和测试

如果只想在仓库里运行，执行以下命令。构建产物位于 `build/划译.app`。

```sh
bash build.sh
bash test.sh
```

使用 `bash test.sh --translate` 额外验证英文、中文和日文固定例句，需要本机已装对应翻译模型。测试不会读取你在其他应用中选中的文字。跨应用手动验收步骤见[指南](docs/first-run.md#验证跨应用划词)。

遇到问题可提交 [Issue](https://github.com/HeizoFinds/HuaYi/issues)，附上 macOS 版本、应用版本、操作步骤和可公开的示例句。请隐去账户、私人文档和屏幕上的敏感内容。

## 许可

划译按 [GNU 通用公共许可证第 3 版](LICENSE)（`GPL-3.0-only`）发布。

- 允许商业使用和收费分发。仅在本地修改、自用，无需公开修改。
- 向他人分发修改版时，应保留许可和版权声明，标明修改及日期，按 GPLv3 授权整个受许可的修改版。分发可执行程序时，须按第 6 条向接收者提供对应的完整源码或符合条款的获取方式，包括构建和安装脚本。

完整条款见 [LICENSE](LICENSE)，版权声明见 [NOTICE](NOTICE)。
