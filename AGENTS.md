# 构建与验证

Apelin 工作区使用 `apelin_project_build` 执行 `scripts/build-apelin.sh`。新导入工作区时，在本机 `apelin-project.json` 中设置 `external.script` 为 `scripts/build-apelin.sh`，`external.interpreter` 为 `sh`。脚本从 Apelin 接收 SDK、目标架构、安装前缀和包输出目录。

插件入口是 `Tweak.m`，依赖 UIKit、Foundation、CoreFoundation 和 ImageIO。过滤器位于 `layout/Library/MobileSubstrate/DynamicLibraries/AutoOnlineWallpaper.plist`，目标进程是 SpringBoard。维护 Theos 构建时同步更新根目录 Makefile 的入口、框架和部署版本。

设置面板由 `Preferences/AOWRootListController.m` 与 `Preferences/Resources/` 构成。保留 PreferenceLoader 入口和图标，以及现有设置域 `com.user.autoonlinewallpaper` 和 Darwin 通知名。

使用 `sh -n scripts/build-apelin.sh` 检查脚本语法。构建时按目标选择 roothide 或 rootless。脚本对插件和面板签名，取 `control` 的包信息并写入目标架构，产出一个 deb。验证安装后行为时，先用该构建的 ID 确认 SpringBoard 加载标记，再在系统设置打开“锁屏画报”，分别检查面板显示、立即更换与解锁触发。
