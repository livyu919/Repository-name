# 构建与验证

此目录的源码来自提交 `6b6e07275c285ccca8a3c8d27eec0ffd636f1f61`。从外层工作区运行 `apelin_project_build`，脚本入口为 `bg2/scripts/build-apelin.sh`。语法检查用 `sh -n bg2/scripts/build-apelin.sh`。

`Tweak.xm` 以 Objective-C 编译为 AOWUnlock，仅加载到 SpringBoard。它先记录初始锁定状态，随后在锁定转为解锁时读取设置，等待 `unlockDelay` 后复核锁定状态和开关，并按 `unlockCooldown` 限频。快捷指令名称作为单个查询参数编码，通过 `shortcuts://run-shortcut` 交给快捷指令 App。系统接受 URL 后，指令仍可能因名称不存在、需要确认或动作报错而中断。验收应使用末步可观察的指令，例如向指定文件追加时间戳，核对每次触发的次数。另测加载后静置、冷却期内解锁和延迟期间重新锁屏。

`Worker.m` 仍处理手动和定时请求，沿用 `ShortcutsRunner.m` 的后台桥接与有限后台时间。设置域为 `com.user.autoonlinewallpaper`。
