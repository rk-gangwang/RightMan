# 右键侠 RightMan

右键侠是一款原生 macOS 访达右键菜单增强工具，由 SwiftUI 设置窗口、Finder Sync 扩展和本地 Swift Package 组成。项目不使用账号系统，也不包含云端同步或内建遥测。

![右键侠设置窗口](docs/screenshots/settings.webp)

## 功能

- **新建文件**：12 种内置空白模板（TXT、RTF、XML、Word、Excel、PPT、Pages、Numbers、Keynote、Ai、PSD、Markdown），支持自定义模板、重命名、后缀和排序；同名文件会自动编号，不覆盖原文件，创建后会在访达中显示并选中新文件。
- **移动 / 复制文件到**：把选中项目移动或复制到预设目录，也可以选择一次性自定义路径。
- **常用目录**：把常用文件夹固定到右键菜单，一键打开。
- **文件操作**：拷贝路径、剪切 / 粘贴、隐藏 / 显示选中文件、隐藏 / 显示当前目录的全部文件、彻底删除，以及用 Terminal、iTerm2、VS Code、Sublime Text 或 Emacs 打开目录。
- **文字服务**：对任意 App 中选中的文字调用百度翻译、Google 翻译，或生成二维码并放入剪贴板。
- **设置**：按需启用、改名和排序菜单项；检查访达扩展与「完全磁盘访问权限」状态；支持简体中文和英文界面。

## 系统要求

- macOS 14.0 或更高版本。
- 从源码构建需要 Xcode 和 Swift 5.9 或更高版本的 SwiftPM 工具链。
- 目前仅在 **macOS 26.5.2、Apple Silicon（arm64）、Xcode 26.5.2** 上完成实测；其他 macOS 版本和 Intel 架构尚未验证。
- 仓库只提供源码，不提供预编译安装包。

## 从源码运行

在仓库根目录执行：

```sh
./scripts/test.sh
open /tmp/RMDerived/Build/Products/Debug/RightMan.app
```

`./scripts/test.sh` 会运行全部单元测试，并重建一个本机可运行的 Debug 版 App。可通过环境变量更改构建目录：

```sh
RIGHTMAN_DERIVED="$PWD/.build/RMDerived" ./scripts/test.sh
```

也可以直接执行 `./scripts/build_dev.sh`，或打开 `RightMan.xcodeproj` 查看源码。

首次启动后：

1. 在设置窗口左栏进入 **设置**，检查访达扩展状态；按提示打开系统设置并启用右键侠的 Finder 扩展。不同 macOS 版本中，该入口可能叫「登录项与扩展」「文件提供程序」或「访达扩展」。
2. 若需要操作受保护目录，在系统设置中为右键侠开启「完全磁盘访问权限」，回到 App 点 **重新检测**。
3. 随后即可在访达中选中项目或空白处右键使用。若菜单未立即出现，退出并重新打开访达。
4. 百度翻译、Google 翻译和文字转二维码位于系统「服务」菜单，可在 **系统设置 → 键盘 → 键盘快捷键 → 服务** 中启用。

### 签名与分发说明

仓库的 Debug 流程面向本机开发：`scripts/build_dev.sh` 使用 ad-hoc 临时签名，并在 `#if DEBUG` 下通过 `/Users/Shared/RightManShared` 共享配置。Release 代码使用 App Group，但仓库没有附带开发者证书或公证配置。

如果你要公开发布自己的构建，请在 Xcode 中为 App 和 Finder 扩展配置自己的 Team、Bundle Identifier、App Group 与签名设置，并使用 Developer ID 签名和 Apple 公证。**本地 ad-hoc 构建的 DMG 只适合本机自用，不能作为可分发安装包上传到 Releases。** 仓库内的 `scripts/build_local_dmg.sh` 仅供生成本地自用测试包；仓库本身不包含任何已生成的 DMG。

## 项目结构

```text
RightMan/                 SwiftUI 主 App、设置窗口、系统服务
RightManFinder/           Finder Sync 扩展
RightManKit/              共享模型、存储、文件操作与资源（本地 Swift Package）
RightManTests/            单元与构建产物契约测试
RightMan.xcodeproj/       Xcode 工程
scripts/                  构建、测试、ad-hoc 签名与本地打 DMG 的脚本
docs/screenshots/         README 使用的界面截图
docs/licenses/            第三方许可证
project.yml               XcodeGen 工程定义
```

## 开放版本说明

为了让源码仓库可以公开再分发，公开版**不包含** WPS Office 的 `.wps`、`.et`、`.dps` 空白模板，也移除了它们在默认新建文件列表中的入口。原始开发版本中的这三个文件来自本机安装的 WPS Office，项目没有再次分发它们的授权。

其余 12 个内置模板和其他功能保留。需要 WPS 文件类型时，可以在「新建文件」设置中添加自己的模板文件；也可继续从 Finder 右键菜单创建其他内置格式。WPS Office 是其权利人的商标，本项目与其没有关联。

内置空白模板的来源、生成方式和许可证信息见 [NewFileTemplates/NOTICE.md](RightManKit/Sources/RightManKit/Resources/NewFileTemplates/NOTICE.md) 与 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

## 隐私

- 配置、剪切状态和自定义模板保存在本机共享容器中；Debug 构建使用 `/Users/Shared/RightManShared`，Release 设计使用 App Group。
- 没有账号系统、云端同步、崩溃上报或内建统计数据。
- 翻译功能会通过系统浏览器打开百度翻译或 Google 翻译页面，输入文本会按页面规则传给对应服务；这是浏览器中的正常网络访问。
- 设置页中的微信联系二维码是项目自带的联系素材。扫码会打开微信的联系方式链接。

## 测试

```sh
./scripts/test.sh
```

测试覆盖配置存储与菜单规划、文件操作、文字服务、本地化、品牌资源和构建产物契约。当前基线的 **117 个测试全部通过**。

## 将源码上传到 GitHub

这个文件夹本身就是一个独立的仓库根目录，不包含外层开发仓库的 Git 历史、内部文档或本地安装包。你可以直接把文件夹内容作为新仓库的首次提交：

```sh
git init
git add .
git commit -m "Initial public release"
git branch -M main
git remote add origin <你的 GitHub 仓库地址>
git push -u origin main
```

也可以只把这个文件夹内的 `README.md`、`LICENSE`、`.gitignore`、`project.yml`、`RightMan*` 目录、`scripts/` 和 `docs/` 上传到一个空仓库。

## 许可

除另有说明外，本项目采用 [MIT License](LICENSE)。

Pages、Numbers、Keynote 的空白模板来自 `cupertino-files`，采用单独的 MIT 许可证（© 2026 Ole Kristensen）。完整文本见 [docs/licenses/cupertino-files-MIT.txt](docs/licenses/cupertino-files-MIT.txt)。其他第三方组件与资源说明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
