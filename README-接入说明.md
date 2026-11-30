# 在 RoamControl 源码里加卡密验证 —— 操作说明

## 三个文件

| 文件 | 放到哪里 | 作用 |
|------|---------|------|
| `LicenseGate.swift` | `RoamControl/App/` | 卡密验证逻辑（网络、心跳、Keychain） |
| `LicenseView.swift` | `RoamControl/App/` | 验证界面（SwiftUI） |
| `RoamControlApp.swift` | `RoamControl/App/` | 替换原有的同名文件 |

---

## 第 1 步：Fork 仓库

打开 https://github.com/ios151/wloc-ios-source

点右上角 **Fork** → 创建到你自己的账号下（比如 `liangshyu123/wloc-ios-source`）

---

## 第 2 步：上传三个文件

在你的 fork 仓库里：

1. 进入 `RoamControl/App/` 目录
2. 点 **Add file** → **Upload files**
3. 上传 `LicenseGate.swift` 和 `LicenseView.swift`
4. 再次 Add file → Upload files，上传 `RoamControlApp.swift`（会覆盖原文件）
5. 点 **Commit changes**

---

## 第 3 步：在 Xcode 工程里注册新文件 ⚠️ 关键

**不加这一步，编译时会报「找不到 LicenseGate」**

### 方法 A：改 project.pbxproj（命令行，推荐）

在服务器/电脑上 clone 仓库后执行：

```bash
cd wloc-ios-source

# 备份
cp RoamControl.xcodeproj/project.pbxproj RoamControl.xcodeproj/project.pbxproj.bak

# 用 Ruby 脚本插入（macOS 自带 ruby）
ruby -e '
require "xcodeproj"
proj = Xcodeproj::Project.open("RoamControl.xcodeproj")
target = proj.targets.find { |t| t.name == "RoamControl" }
group = proj.main_group.find_subpath("RoamControl/App", true)

["LicenseGate.swift", "LicenseView.swift"].each do |f|
  next if target.source_build_phase.files.any? { |bf| bf.file_ref&.path == f }
  ref = group.new_reference(f)
  target.source_build_phase.add_file_reference(ref)
end

proj.save
puts "OK"
'
```

**如果没装 xcodeproj gem：**

```bash
gem install xcodeproj
```

### 方法 B：Xcode 手动加（有 Mac 时）

1. 打开 `RoamControl.xcodeproj`
2. 在左侧 Project navigator 找到 `RoamControl/App` 分组
3. 右键 → **Add Files to "RoamControl"...**
4. 选中 `LicenseGate.swift` 和 `LicenseView.swift`
5. **勾选 "Copy items if needed" 和 target「RoamControl」**
6. 点 Add

---

## 第 4 步：编译

### 方式 1：GitHub Actions（免费，需配置证书）

在仓库里创建 `.github/workflows/build.yml`：

```yaml
name: Build IPA

on:
  push:
    branches: [ main ]
  workflow_dispatch:

jobs:
  build:
    runs-on: macos-latest
    steps:
      - uses: actions/checkout@v4

      - name: Show project
        run: ls -la && ls RoamControl.xcodeproj

      - name: Build
        run: |
          xcodebuild \
            -project RoamControl.xcodeproj \
            -scheme RoamControl \
            -configuration Release \
            -sdk iphoneos \
            -derivedDataPath build \
            CODE_SIGN_IDENTITY="" \
            CODE_SIGNING_REQUIRED=NO \
            CODE_SIGNING_ALLOWED=NO \
            build

      - name: Package IPA
        run: |
          mkdir -p Payload
          cp -R build/Build/Products/Release-iphoneos/RoamControl.app Payload/
          zip -r RoamControl-unsigned.ipa Payload
          ls -la RoamControl-unsigned.ipa

      - uses: actions/upload-artifact@v4
        with:
          name: RoamControl-ipa
          path: RoamControl-unsigned.ipa
```

**这个产出未签名 IPA，你用全能签签名即可。**

⚠️ 注意：`WlocTunnel.appex` 和 `WlocLiveActivity.appex` 是扩展目标，也需要一起打包。上面的脚本已包含（`cp -R RoamControl.app` 会把 PlugIns 一起带走）。

### 方式 2：Codemagic

类似上面，把 `xcodebuild` 命令放进 `codemagic.yaml` 的 scripts 里。

---

## 第 5 步：验证

安装后打开 App：

| 现象 | 说明 |
|------|------|
| **显示卡密验证界面** | ✅ 成功 |
| **直接进主界面** | ❌ 验证层没生效（检查 Xcode 工程是否注册了文件） |
| **编译报错「找不到 LicenseGate」** | ❌ 第 3 步没做 |

---

## 关键设计说明

### 为什么源码方案防护更强

```
注入 dylib：
  主二进制 → 引用 dylib → 删掉就失效

源码编译：
  卡密验证代码 → 编译进主二进制本体 → 无法删除
```

**用户即使越狱，也删不掉已经编译进二进制的代码。**

### 防护层次

1. **界面层**：未验证只显示 `LicenseView`，主界面根本不存在
2. **心跳层**：5 秒一次，后台封禁/删除卡密 → 立刻踢回验证页
3. **Keychain**：卸载重装仍然记得试用过

### 要额外加「未授权禁用定位」

在 `PathSimulationController` 的关键方法里加检查：

```swift
// 在 PathSimulationController.swift 里
private var licenseCheck: (() -> Bool)?

// 或者更简单：在 MapViewModel 的定位执行处加
guard LicenseGate.shared.isVerified else { return }
```

**需要我做这一步吗？告诉我，我给出具体的修改点。**

---

## 服务端配置

已有配置，无需改动：

```
服务器：https://www.liangshukeji.uno
appKey：AK_0fcf4063e8755a56
appSecret：SK_a2123252299cae65eb557b7cafb2303e8fb009a640a036eb
```

**这两个密钥已经写死在 `LicenseGate.swift` 里。**
