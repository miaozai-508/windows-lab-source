# Windows 实验室 · 源代码仓库

本项目包含 **Windows 11 远程控制门户**、**Windows 10/11/XP 虚拟机部署脚本**、**Windows 原生应用综述文档** 等全部文本源代码与配置文件。

> **安全说明**：公开发布前已将登录凭据哈希统一替换为 `<redacted>` / `<redacted-sha256>`。仓库仅包含文本源码、配置与公钥证书，**不含**虚拟机磁盘镜像、ISO、安装包、截图等二进制资源。

## 目录结构

| 路径 | 内容 |
| --- | --- |
| `win11_remote/` | Web 门户后端（FastAPI）、前端页面、远程注入与控制脚本、8090 端口守护脚本 |
| `win11_deploy/` | Win11/Win10 KVM 部署脚本、无人值守安装配置、软件分发脚本、Windows 端批处理 |
| `xp_vm/` | Windows XP 虚拟机启动脚本、WinPE / Ghost 恢复脚本 |
| `Windows原生应用软件综述.docx` | 原生应用综述原始文档 |

## 主要文件

- `win11_remote/app.py` — 门户主程序：登录、文件管理、远程控制、`/native` 原生应用专区
- `win11_remote/content.py` — 系统数据与原生应用分组数据
- `win11_remote/portal_guard.sh` — 8090 端口守护与自愈脚本
- `win11_remote/inject.py` — QEMU monitor `sendkey` / QGA 注入工具
- `win11_deploy/deploy-linux-kvm.sh` — Linux KVM 宿主部署脚本
- `win11_deploy/pack/scripts/` — Windows 端一键安装、自启部署、原生工具启动脚本
- `xp_vm/boot-winpe-bios.sh` — BIOS WinPE 恢复环境启动脚本

## 使用说明

1. 启动门户：`cd win11_remote && python app.py`，默认监听 `0.0.0.0:8090`。
2. 首次运行前请按本地环境重新生成 `config.json` 与 `users.json` 中的凭据；仓库中的哈希已脱敏，无法直接登录。
3. 虚拟机脚本依赖 QEMU/KVM、OVMF、VNC 等组件，请按各脚本头部注释配置实际路径。

## 免责声明

本项目仅用于个人学习与实验环境。Windows 操作系统及相关软件版权归各自所有者所有，请遵守相应许可协议。
