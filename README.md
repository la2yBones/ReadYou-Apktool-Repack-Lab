# ReadYou APKTool 解包修改重打包练习

这个小项目用于完成移动应用测试大作业中的 APKTool 练习：对被测应用 ReadYou APK 进行解包、smali 代码修改、重打包、签名，并在设备或模拟器上执行安装启动验证。

## 练习目标

- 使用 APKTool 解包 `ReadYou-0.16.2-091c9207-signed.apk`。
- 修改解包后的 smali 代码。
- 使用 APKTool 重打包新的 APK。
- 使用 Android SDK `apksigner` 签名。
- 使用 `adb` 安装并启动应用，检查 logcat 验证标记。

## 环境要求

- Java 运行环境。
- APKTool，命令名为 `apktool`，或通过环境变量 `APKTOOL` 指向 `apktool.bat` / `apktool.jar`。
- Android SDK Build Tools，脚本会自动从 `-AndroidSdkPath`、`ANDROID_HOME`、`ANDROID_SDK_ROOT` 或 `local.properties` 中查找 `apksigner`。
- 签名文件，脚本可通过参数显式指定 keystore；如果在 ReadYou 仓库中运行，也会优先复用 `signature/keystore.properties` 和 `signature/reader.keystore`；如果不存在，再尝试生成本地调试 keystore。
- 可选：`adb`，用于安装和启动验证。

APKTool 当前命令约定来自官方文档：

```powershell
apktool d app.apk -o decoded
apktool b decoded -o rebuilt.apk
```

## 使用方式

在 ReadYou 项目根目录执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\apktool-repack-lab\Invoke-ApktoolRepack.ps1 `
  -ApkPath .\ReadYou-0.16.2-091c9207-signed.apk
```

如果脚本作为独立项目运行，可以显式指定 Android SDK 和签名文件：

```powershell
powershell -ExecutionPolicy Bypass -File .\Invoke-ApktoolRepack.ps1 `
  -ApkPath D:\Code\Android\AndroidProjects\ReadYou-MobileTesting-Coursework\ReadYou-0.16.2-091c9207-signed.apk `
  -AndroidSdkPath D:\Code\Android\android_sdk `
  -SigningKeystorePath D:\Code\Android\AndroidProjects\ReadYou-MobileTesting-Coursework\signature\reader.keystore `
  -KeystoreAlias <your-key-alias> `
  -KeystoreStorePassword "<your-store-password>" `
  -KeystoreKeyPassword "<your-key-password>"
```

如果 `apktool` 不在 `PATH`，可以指定：

```powershell
$env:APKTOOL = "D:\Tools\apktool\apktool.bat"
```

如果需要执行设备验证：

```powershell
powershell -ExecutionPolicy Bypass -File .\tools\apktool-repack-lab\Invoke-ApktoolRepack.ps1 `
  -ApkPath .\ReadYou-0.16.2-091c9207-signed.apk `
  -InstallAndVerify
```

## 脚本做了什么

1. 检查 APK、Java、APKTool、Android SDK 签名工具。
2. 使用 APKTool 解包 APK 到 `build/decode-时间戳`。
3. 定位 `me/ash/reader/infrastructure/android/MainActivity.smali`。
4. 新增 `me/ash/reader/apktoollab/ApktoolLab.smali`。
5. 在 `MainActivity.onCreate(Bundle)` 中插入：

```smali
invoke-static {p0}, Lme/ash/reader/apktoollab/ApktoolLab;->mark(Landroid/content/Context;)V
```

6. 使用 APKTool 重打包到 `dist/ReadYou-apktool-lab-unsigned.apk`。
7. 使用 `apksigner` 签名到 `dist/ReadYou-apktool-lab-signed.apk`。
8. 可选执行 `adb install`、`adb shell monkey`、`adb logcat -d` 验证。

## 验证证据

安装启动后，应用启动时会出现短 Toast：

```text
APKTool Lab
```

同时 logcat 中会出现：

```text
APKTool Lab: ReadYou repack verification
```

## GitHub 托管链接

独立 GitHub 仓库：

```text
https://github.com/la2yBones/ReadYou-Apktool-Repack-Lab
```

该仓库只托管脚本、说明和报告，不托管 APK、解包目录、重打包 APK、keystore 或本地配置。

本地实验用的 ReadYou 项目仓库为：

```text
https://github.com/la2yBones/ReadYou-MobileTesting-Coursework
```
