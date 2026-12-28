# Astar.DatabaseBypass

[English](README.md) | [简体中文](README.zh-CN.md)

精简的 **SPT 4.1.x / 5.0.x** 服务端 Mod，用于在数据库导入前绕过官方 Hash 校验。

- 仅在当前服务端进程的内存中跳过数据库 Hash 校验。
- **不会**修改或删除任何数据库文件或玩家存档。
- 正常的 JSON 解析、反序列化与服务端报错不受影响。

## 兼容性

支持版本：**SPT 4.1.0 – 4.1.7、5.0.0 – 5.0.1**

每个发布包均针对对应 SPT 小版本单独编译，请下载文件名中 `SPT-x.y.z` 与当前安装版本一致的 ZIP。

## 安装与卸载

1. 关闭 SPT 服务端。
2. 将对应版本 ZIP 中的 `SPT_Runtime` 解压合并到 SPT 根目录（SPT 4.1.7+ 如提示覆盖配置文件，选择覆盖即可）。
3. 正常启动 `SPT.Server.exe`。

**卸载：**
- **SPT 4.1.0 – 4.1.6：** 关闭服务端并删除 `SPT_Runtime\user\mods\Astar.DatabaseBypass`。
- **SPT 4.1.7+：** 关闭服务端并双击运行 `SPT_Runtime\Uninstall-Astar.DatabaseBypass.cmd`，即可一键移除 Mod 并将 `SPT.Server.runtimeconfig.json` 与 `SPT.Server.deps.json` 恢复如初。

## 构建

需要 **.NET 10 SDK** 和本地 SPT 4.1.x 安装目录：

```powershell
dotnet build src/Astar.DatabaseBypass/Astar.DatabaseBypass.csproj -c Release -p:SptInstallRoot="D:\path\to\SPT"
```

如需单版本暂存或批量打包，可使用 `scripts/` 下的 `Build.ps1` 和 `Package-VersionMatrix.ps1`。

## 免责声明与许可证

- 使用自定义或第三方数据库修改的风险由使用者自行承担，详见 [DISCLAIMER.md](DISCLAIMER.md)。
- 本项目采用 [CC-BY-NC-SA-4.0](LICENSE.md) 许可证。Copyright © 2026 Astar。
- 独立社区项目，与 Battlestate Games 或 SPT 官方无关。
