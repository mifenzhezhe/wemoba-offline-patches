# 全民超神离线补丁

这里维护 V43 之后的补丁代码和构建流程，供群友提交 Issue 和 Pull Request。每个补丁对应一个版本，构建时会按顺序应用到本地提供的 V43 安装包。

| 版本 | 改动 |
| --- | --- |
| V49 | 修正本地对战宝石的基础属性与等级加成读取 |
| V50 | 补充挑战模式的英雄头像初始化 |
| V51 | 困难对战敌方人机的最大生命、物攻和法强各加 10% |
| V52 | 普通对战敌方人机的上述属性各加 5% |
| V53 | 挑战模式等待战斗界面和队伍都就绪，再绑定原版切换头像 |
| V54 | 离线角斗场进攻阵容使用玩家已装备的英雄皮肤 |

## 当前版本

V54 已发布为预发布版。[下载 V54 APK](https://github.com/mifenzhezhe/wemoba-offline-patches/releases/download/v54/game-adventure-v54.apk) · [开发进度与待测清单](PROGRESS.md)

## 本地构建

准备 PowerShell 7、Mono.Cecil 0.11.x 的 `netstandard2.0/Mono.Cecil.dll`，以及你本地已有的 V43 APK。V43 基线的 SHA-256 为 `DB7DE22096D558EABCBFDC6F9C43016725710BEACEBD7078615A3DBBE569340C`。

```powershell
pwsh -File ./Build.ps1 -BaseApk 'C:/path/game-adventure-v43.apk' -CecilDll 'C:/path/Mono.Cecil.dll'
```

默认输出 `out/game-adventure-v54-unsigned.apk`。用 `-Version 52` 可构建指定版本。若需安装，请使用 Android SDK 的签名工具和自己的本地签名密钥。

仓库包含 V49–V54 的补丁。V43 基线和签名材料由各维护者在本地管理。对外提供的安装包见 GitHub Releases。

## 提交改动

Fork 后从 `dev` 开分支，提交补丁和验证记录，再给本仓库的 `dev` 发 PR。请在 PR 里写清基线版本、涉及的模式、复现步骤和实际测试结果。
