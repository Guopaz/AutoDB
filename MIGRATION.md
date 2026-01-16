# AutoTable 迁移指南

本文档说明如何从项目内嵌的 AutoDB 迁移到独立的 AutoTable 库。

## 主要变更

### 1. 依赖解耦

**旧版本**：AutoDB 直接依赖 `MBLogger` 和 `UserConfig`

**新版本**：通过协议抽象，使用依赖注入

### 2. 日志系统迁移

#### 变更内容

- **旧代码**：
  ```swift
  MBLogger.info(tag: .autoDB, msg: "消息")
  MBLogger.error(tag: .autoDB, msg: "错误")
  ```

- **新代码**：
  ```swift
  AutoDBLog.logger.info("消息")
  AutoDBLog.logger.error("错误")
  ```

#### 配置步骤

在 `AppDelegate.swift` 的 `didFinishLaunchingWithOptions` 中添加：

```swift
// 配置日志适配器
AutoDBLog.logger = MBLoggerAdapter()
```

### 3. 用户信息系统迁移

#### 变更内容

- **旧代码**：
  ```swift
  let userId = UserConfig.userId
  let identity = UserConfig.identity.rawValue
  let isLoggedIn = UserConfig.identity != .unKnow
  ```

- **新代码**：
  ```swift
  let userId = AutoDBUser.provider.userId
  let identity = AutoDBUser.provider.identity
  let isLoggedIn = AutoDBUser.provider.isLoggedIn
  ```

#### 配置步骤

在 `AppDelegate.swift` 的 `didFinishLaunchingWithOptions` 中添加：

```swift
// 配置用户信息提供者
AutoDBUser.provider = UserConfigAdapter()
```

## 完整配置示例

```swift
import UIKit
import KZBasic

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, 
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        
        MBLogger.setup()
        
        // ✅ 配置 AutoDB 依赖注入
        AutoDBLog.logger = MBLoggerAdapter()
        AutoDBUser.provider = UserConfigAdapter()
        
        // ... 其他初始化代码
        
        return true
    }
}
```

## 文件结构变更

### 新增文件

**在 autotable 库中**：
- `autotable/AutoDB/AutoDBLogger.swift` - 日志协议定义
- `autotable/AutoDB/AutoDBUserProvider.swift` - 用户信息协议定义
- `autotable/AutoDB/MBLoggerAdapter.swift` - MBLogger 适配器（条件编译）

**在主项目中**（`Modules/KZBasic/KZBasic/Classes/AutoDB/Adapters/`）：
- `AutoDBLoggerAdapter.swift` - MBLogger 适配器实现
- `AutoDBUserProviderAdapter.swift` - UserConfig 适配器实现

### 修改的文件

**在 autotable 库中**：
- `autotable/AutoDB/AutoDB.swift` - 替换所有 MBLogger 调用
- `autotable/AutoDB/AutoDBManager.swift` - 替换所有 MBLogger 调用
- `autotable/AutoDB/AutoDBTable.swift` - 替换所有 MBLogger 和 UserConfig 调用

**在主项目中**：
- `MeeBoss/AppDelegate.swift` - 添加适配器配置

## 验证迁移

### 1. 编译检查

```bash
cd autotable
pod install
# 确保 autotable 库可以独立编译
```

### 2. 运行时检查

在应用启动时，应该看到类似的日志输出：

```
[AutoDB] ℹ️ AutoDB 用户数据库初始化完成: xxx_1，共 1 个数据库，耗时：xx ms
[AutoDB] ℹ️ AutoTable开始创建表: xxx
```

### 3. 功能测试

确保以下功能正常：
- ✅ 数据库懒加载初始化
- ✅ 表自动创建和升级
- ✅ 字段升级（支持可选类型和指定默认值）
- ✅ 索引自动创建和更新（使用字段名组合命名）
- ✅ 数据 CRUD 操作
- ✅ 用户切换和数据隔离
- ✅ 日志正常输出
- ✅ 多数据库按需创建

## 常见问题

### Q: 编译时提示 "No such module 'AutoTable'"

**A**: 确保已经运行 `pod install`，并且 `Podfile` 中正确引用了 AutoTable：

```ruby
pod 'AutoTable', :path => './autotable'
```

### Q: 日志没有输出

**A**: 检查是否在 `AppDelegate` 中配置了日志适配器：

```swift
AutoDBLog.logger = MBLoggerAdapter()
```

### Q: 提示用户未登录，无法初始化数据库

**A**: 有两种解决方案：

1. **配置用户信息提供者**（推荐）：
   ```swift
   AutoDBUser.provider = UserConfigAdapter()
   ```

2. **使用默认用户**（测试场景）：
   ```swift
   // 不需要配置，默认就是使用 "default_user"
   ```

### Q: 如何在单元测试中使用？

**A**: 使用测试专用的用户提供者：

```swift
// 在测试 setUp 中
AutoDBUser.setTestProvider(userId: "test_user", identity: 0, isLoggedIn: true)

// 在测试 tearDown 中
AutoDBUser.resetToDefault()
```

### Q: 数据库需要预先配置吗？

**A**: 不需要！AutoTable 采用懒加载机制：
- 数据库会在首次访问对应 Table 时自动创建
- 无需预先注册或配置数据库列表
- 业务方只需定义 Table 并指定数据库名称即可

```swift
// 1. 定义数据库名称
extension AutoDBName {
    static let user = AutoDBName("user")
    static let cache = AutoDBName("cache")
}

// 2. Table 中指定数据库
class UserProfileTable: AutoDBTable<UserProfile> {
    override class func getDatabaseName() -> String {
        return AutoDBName.user.rawValue
    }
}

// 3. 直接使用，数据库自动创建
let profile = await UserProfileTable.current?.selectOne(...)
```

## 回滚方案

如果遇到无法解决的问题，可以暂时回滚到旧版本：

1. 在 `Podfile` 中注释掉 AutoTable 依赖
2. 使用 `Modules/KZBasic/KZBasic/Classes/AutoDB/` 目录下的旧代码
3. 回滚 `AppDelegate.swift` 中的配置代码

## 技术支持

如有问题，请联系：
- 周兴 <zhouxing@kanzhun.com>

