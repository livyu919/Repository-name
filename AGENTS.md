# 构建与验证

本工作区当前构建 `bg2/` 下的指定提交快照与解锁改动。运行 `apelin_project_build`，具体行为及验证方法见 `bg2/AGENTS.md`。下文记录外层 main 分支原有流程。

Apelin 工作区通过 `apelin_project_build` 运行 `scripts/build-apelin.sh`。新导入时设置 `external.script` 为该路径，`external.interpreter` 为 `sh`。用 `sh -n scripts/build-apelin.sh` 检查脚本。

`Worker.m` 是 mobile 身份的 launchd 服务入口，处理解锁、定时及手动请求。51bg1 通过 `ShortcutBridge.h` 写入带唯一编号与有效期的请求，并通知 `ShortcutsRunner.m`（仅注入 `com.apple.shortcuts`）。包安装服务、设置面板、PreferenceLoader 入口和 Shortcuts 组件；不安装旧 SpringBoard 组件或 tools 诊断程序。`packaging/` 提供服务描述及安装卸载脚本。

51bg1 使用系统默认 presentationMode；不启用模式 3、不隐藏全局活动、不调用 URL、不自动重试、不在加载时运行快捷指令。Darwin 通知不保证唤醒挂起/已退出的 Shortcuts，跨沙盒请求文件读取也必须实测。过期请求丢弃。主插件执行、后台行为、界面展示均须单独验证，不能用构建成功替代。

bg2 在已收到有效请求后为 WFWorkflowRunnerClient 申请有限后台时间，终态、异常或系统到期时释放；到期不清除运行器及忙碌状态，不重试。记录申请、到期和终态的 uptime 耗时及应用状态。它不能唤醒挂起或退出的应用，也不隐藏灵动岛。测试时前台发起一次，出现进度后退回 Apelin，不再打开快捷指令，检查是否收到完成回执；系统到期分支需单独验证。

测试设备上先验证服务启动及手动换图时桌面响应，再验证解锁和定时触发。用日志区分请求和错误，用可见壁纸及滑动行为验证结果。设置域是 `com.user.autoonlinewallpaper`。
