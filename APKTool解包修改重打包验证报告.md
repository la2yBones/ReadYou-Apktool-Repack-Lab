# APKTool 解包、代码修改、重打包与验证报告

## 1. 实验目的

本实验面向移动应用测试大作业中的被测应用 ReadYou，使用 APKTool 对已签名 APK 进行反编译解包，修改解包后的 smali 代码，再重新打包、签名并验证生成 APK 的有效性。为保证过程可复现，本实验将相关流程实现为 PowerShell 自动化脚本，并整理为独立 GitHub 小项目。

## 2. 被测应用与实验环境

| 项目 | 内容 |
| --- | --- |
| 被测应用 | ReadYou |
| 原始 APK | `ReadYou-0.16.2-091c9207-signed.apk` |
| 应用包名 | `me.ash.reader` |
| APKTool | `D:\Code\Android\tools\apktool\apktool_2.11.1.jar` |
| Android SDK | `D:\Code\Android\android_sdk` |
| 签名工具 | `D:\Code\Android\android_sdk\build-tools\37.0.0\apksigner.bat` |
| 签名文件 | `signature/reader.keystore` |
| 脚本项目目录 | `ReadYou-Apktool-Repack-Lab` |

## 3. 脚本项目与托管链接

本实验将 APKTool 操作封装为独立脚本项目：

```text
ReadYou-Apktool-Repack-Lab
├── Invoke-ApktoolRepack.ps1
├── README.md
├── APKTool解包修改重打包验证报告.md
└── .gitignore
```

GitHub 仓库地址：

```text
https://github.com/la2yBones/ReadYou-Apktool-Repack-Lab
```

本地实验用的 ReadYou 项目仓库：

```text
https://github.com/la2yBones/ReadYou-MobileTesting-Coursework
```

说明：独立 GitHub 仓库只托管 APKTool 练习脚本、说明文档和本报告，不托管原始 APK、重打包 APK、解包目录、签名文件或本地配置文件。

## 4. 自动化脚本设计

脚本文件为：

```text
Invoke-ApktoolRepack.ps1
```

脚本主要流程如下：

1. 检查输入 APK 是否存在。
2. 读取 `APKTOOL` 环境变量，定位 APKTool jar 或 bat。
3. 从 `local.properties` 解析 Android SDK 路径。
4. 自动查找 Android SDK Build Tools 中的 `apksigner`。
5. 调用 APKTool 解包 APK。
6. 在解包目录中定位 `MainActivity.smali`。
7. 新增 `ApktoolLab.smali`，并向 `MainActivity.onCreate(Bundle)` 注入调用代码。
8. 调用 APKTool 重打包 APK。
9. 使用仓库已有 keystore 对 APK 签名。
10. 使用 `apksigner verify --verbose` 验证签名结果。

## 5. 解包过程

在独立脚本项目目录中设置 APKTool 路径：

```powershell
$env:APKTOOL = "D:\Code\Android\tools\apktool\apktool_2.11.1.jar"
```

执行脚本：

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\apktool-repack-lab\Invoke-ApktoolRepack.ps1 `
  -ApkPath .\ReadYou-0.16.2-091c9207-signed.apk
```

脚本独立运行时也可以显式指定 Android SDK 和签名文件：

```powershell
powershell -ExecutionPolicy Bypass -File .\Invoke-ApktoolRepack.ps1 `
  -ApkPath D:\Code\Android\AndroidProjects\ReadYou-MobileTesting-Coursework\ReadYou-0.16.2-091c9207-signed.apk `
  -AndroidSdkPath D:\Code\Android\android_sdk `
  -SigningKeystorePath D:\Code\Android\AndroidProjects\ReadYou-MobileTesting-Coursework\signature\reader.keystore `
  -KeystoreAlias <your-key-alias> `
  -KeystoreStorePassword "<your-store-password>" `
  -KeystoreKeyPassword "<your-key-password>"
```

脚本执行时调用 APKTool 解包命令，等价于：

```powershell
java -jar D:\Code\Android\tools\apktool\apktool_2.11.1.jar d .\ReadYou-0.16.2-091c9207-signed.apk -o <decode-dir>
```

实际生成的解包目录示例：

```text
tools/apktool-repack-lab/build/decode-20260611-091403
```

APKTool 输出显示已完成 dex 反汇编、资源解码、Manifest 解码和原始文件复制等步骤。

## 6. 代码修改内容

本实验不是只修改应用名称或资源文件，而是对 smali 代码进行实际注入。

脚本新增 smali 类：

```text
smali/me/ash/reader/apktoollab/ApktoolLab.smali
```

新增类中定义静态方法：

```smali
.method public static mark(Landroid/content/Context;)V
```

该方法执行两项验证动作：

- 向 Logcat 写入日志：`APKTool Lab: ReadYou repack verification`
- 弹出 Toast：`APKTool Lab`

脚本同时修改：

```text
smali/me/ash/reader/infrastructure/android/MainActivity.smali
```

在 `MainActivity.onCreate(Bundle)` 中插入：

```smali
invoke-static {p0}, Lme/ash/reader/apktoollab/ApktoolLab;->mark(Landroid/content/Context;)V
```

因此，重打包后的 APK 启动主界面时会执行新增代码，从而证明代码层修改已经生效。

## 7. 重打包与签名

脚本调用 APKTool 重打包命令，等价于：

```powershell
java -jar D:\Code\Android\tools\apktool\apktool_2.11.1.jar b <decode-dir> -o .\tools\apktool-repack-lab\dist\ReadYou-apktool-lab-unsigned.apk
```

重打包成功后生成：

```text
tools/apktool-repack-lab/dist/ReadYou-apktool-lab-unsigned.apk
```

随后脚本读取仓库签名配置：

```text
signature/keystore.properties
signature/reader.keystore
```

并使用 `apksigner` 对 APK 签名，生成：

```text
tools/apktool-repack-lab/dist/ReadYou-apktool-lab-signed.apk
```

## 8. 验证结果

本次脚本已经成功完成解包、代码注入、重打包、签名和验签。

最终产物如下：

| 产物 | 路径 | 大小 |
| --- | --- | --- |
| 未签名 APK | `tools/apktool-repack-lab/dist/ReadYou-apktool-lab-unsigned.apk` | 11,582,177 字节 |
| 已签名 APK | `tools/apktool-repack-lab/dist/ReadYou-apktool-lab-signed.apk` | 11,795,809 字节 |
| v4 签名辅助文件 | `tools/apktool-repack-lab/dist/ReadYou-apktool-lab-signed.apk.idsig` | 99,862 字节 |

`apksigner verify --verbose` 验签结果摘要：

```text
Verifies
Verified using v1 scheme (JAR signing): false
Verified using v2 scheme (APK Signature Scheme v2): true
Verified using v3 scheme (APK Signature Scheme v3): true
Verified using v3.1 scheme (APK Signature Scheme v3.1): false
Verified using v3.2 scheme (APK Signature Scheme v3.2): false
Verified using v4 scheme (APK Signature Scheme v4): false
Verified for SourceStamp: false
Number of signers: 1
```

其中 v2 和 v3 签名验证为 `true`，说明重打包后的 APK 已成功完成签名并可被 Android 识别为有效 APK。

## 9. 设备运行验证方法

如果连接模拟器或真机，可执行：

```powershell
$env:APKTOOL = "D:\Code\Android\tools\apktool\apktool_2.11.1.jar"

powershell -ExecutionPolicy Bypass -File .\tools\apktool-repack-lab\Invoke-ApktoolRepack.ps1 `
  -ApkPath .\ReadYou-0.16.2-091c9207-signed.apk `
  -InstallAndVerify
```

脚本会执行：

```powershell
adb install -r .\tools\apktool-repack-lab\dist\ReadYou-apktool-lab-signed.apk
adb shell monkey -p me.ash.reader -c android.intent.category.LAUNCHER 1
adb logcat -d -s "APKTool Lab"
```

预期验证现象：

- 应用启动时弹出 Toast：`APKTool Lab`
- Logcat 中出现：`APKTool Lab: ReadYou repack verification`

## 10. 遇到的问题与处理

实验过程中遇到以下问题，并在脚本中完成修复：

| 问题 | 原因 | 处理 |
| --- | --- | --- |
| APKTool 不在 PATH | 本机只下载了 `apktool_2.11.1.jar` | 脚本支持通过 `APKTOOL` 环境变量直接指定 jar |
| Android SDK 路径无法识别 | `local.properties` 中使用了 `D\:\\...` 形式 | 脚本增加对 Gradle 转义路径的解析 |
| smali 编译失败 | PowerShell 写入 smali 时产生 UTF-8 BOM | 对 smali 文件改用 ASCII 编码写入 |
| 找不到 keytool | 系统 PATH 中没有 keytool | 脚本优先复用仓库已有 keystore 签名 |
| keystore 相对路径解析错误 | Gradle 中 `../signature/reader.keystore` 以 `app` 模块为基准 | 脚本增加多个路径基准解析 |

## 11. 实验结论

本实验完成了对 ReadYou APK 的 APKTool 解包、smali 代码修改、重打包、签名和验签流程。通过自动化脚本，整个过程可重复执行，生成的 `ReadYou-apktool-lab-signed.apk` 已通过 v2 和 v3 签名验证。新增 smali 代码会在应用启动时输出 Logcat 标记并弹出 Toast，可用于后续真机或模拟器运行验证。

该实验说明 APKTool 可以用于对 Android APK 进行资源和 smali 层面的逆向分析与修改；同时，重打包后的 APK 必须重新签名，才能在 Android 系统中安装和运行。
