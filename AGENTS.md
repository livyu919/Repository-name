# 构建与验证

Apelin 工作区通过 `apelin_project_build` 运行 `scripts/build-apelin.sh`。新导入时设置 `external.script` 为该路径，`external.interpreter` 为 `sh`。用 `sh -n scripts/build-apelin.sh` 检查脚本。

`Worker.m` 是 mobile 身份的 launchd 服务入口，用 UIKit、Foundation、CoreFoundation、CoreGraphics 和 ImageIO 处理解锁、定时及手动请求。包只安装服务、设置面板及 PreferenceLoader 入口。不要把旧 SpringBoard 注入组件加入包。`packaging/` 提供服务描述及安装卸载脚本。

测试设备上先验证服务启动及手动换图时桌面响应，再验证解锁和定时触发。用日志区分请求和错误，用可见壁纸及滑动行为验证结果。设置域是 `com.user.autoonlinewallpaper`。
