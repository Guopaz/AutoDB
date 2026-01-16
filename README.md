# AutoTable

基于 GRDB 的轻量级数据库 ORM 框架，使用 Swift Macro 自动生成样板代码。

## 特性

- 🚀 **Swift Macro 自动化**：使用宏自动生成表结构和列定义
- 📦 **稳定可靠**：基于 GRDB.swift 的成熟 SQLite 封装
- 👥 **多用户隔离**：支持多用户数据库隔离，按用户自动创建独立数据库
- 🔄 **智能升级**：自动表结构升级（添加新列、更新索引）
- 💤 **懒加载**：数据库按需创建，零配置开箱即用
- 🎯 **语义化索引**：复合索引使用字段名组合命名，易读易维护
- 🔌 **可插拔依赖**：通过协议抽象日志和用户信息，灵活集成
- ⚡️ **并发安全**：Actor 模型保证线程安全
- 🔒 **支持加密**：可选的数据库加密支持（SQLCipher）

## 安装

### CocoaPods

```ruby
pod 'AutoTable'

# 或者使用子库
pod 'AutoTable/AutoDB'
pod 'AutoTable/AutoTableMacros'
```

## 快速开始

### 1. 定义数据模型

```swift
import AutoTable
import GRDB

@AutoTable
class UserProfile: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var userId: String = ""
    
    @AutoColumn(notNull: true)
    var nickname: String = ""
    
    @AutoColumn
    var avatar: String?
    
    @AutoColumn
    var updateTime: Int = 0
    
    /// 配置索引
    static func getIndexes() -> [[String]] {
        [
            [#propertyName(\Self.updateTime)]  // 单列索引
        ]
    }
}

// 定义 Table 类
class UserProfileTable: AutoDBTable<UserProfile> {
    // 使用默认的 common 数据库
}
```

### 2. 配置依赖（应用启动时）

```swift
import AutoTable

// 配置日志系统（可选，默认使用控制台日志）
AutoDBLog.logger = MBLoggerAdapter()

// 配置用户信息提供者（可选，默认使用 "default_user"）
AutoDBUser.provider = UserConfigAdapter()
```

### 3. 使用数据库

```swift
// 获取表实例（自动初始化数据库和创建表）
guard let table = await UserProfileTable.current else {
    print("表初始化失败")
    return
}

// 插入数据
let profile = UserProfile()
profile.userId = "user123"
profile.nickname = "张三"
await table.insert(profile)

// 查询单条数据
let condition = QueryCondition.equal("userId", "user123")
if let user = await table.selectOne(where: condition) {
    print("用户昵称：\(user.nickname)")
}

// 查询所有数据
let allUsers = await table.selectAll()

// 更新数据（使用 save 方法，自动判断插入或更新）
profile.nickname = "李四"
await table.save(profile)

// 删除数据
let deleteCondition = QueryCondition.equal("userId", "user123")
await table.delete(where: deleteCondition)
```

## 依赖注入配置

### 日志系统

AutoTable 通过 `AutoDBLogger` 协议抽象了日志依赖，默认使用控制台日志。

#### 使用默认控制台日志（不需要配置）

```swift
// 默认已配置，日志会打印到控制台
// [AutoDB] ℹ️ AutoDB 初始化成功
// [AutoDB] ❌ AutoDB 错误信息
```

#### 集成自定义日志系统

**方案一：使用提供的 MBLoggerAdapter（仅限内部项目）**

```swift
import AutoTable
import KZLogger

// 在 AppDelegate 中配置
AutoDBLog.logger = MBLoggerAdapter()
```

**方案二：实现自定义日志**

```swift
import AutoTable

struct MyCustomLogger: AutoDBLogger {
    func info(_ message: String) {
        // 自定义 info 日志实现
        MyLogger.log(.info, message)
    }
    
    func error(_ message: String) {
        // 自定义 error 日志实现
        MyLogger.log(.error, message)
    }
}

// 配置使用自定义日志
AutoDBLog.logger = MyCustomLogger()
```

### 用户信息系统

AutoTable 通过 `AutoDBUserProvider` 协议抽象了用户信息依赖，支持多用户数据库隔离。

#### 使用默认用户（不需要配置）

```swift
// 默认已配置，使用 "default_user" 作为用户 ID
// 适合不需要用户隔离的场景
```

#### 集成自定义用户系统

**方案一：使用提供的 UserConfigAdapter（仅限内部项目）**

```swift
import AutoTable

// 在 AppDelegate 中配置
AutoDBUser.provider = UserConfigAdapter()
```

**方案二：实现自定义用户提供者**

```swift
import AutoTable

struct MyUserProvider: AutoDBUserProvider {
    var userId: String {
        return MyUserManager.currentUserId
    }
    
    var identity: Int {
        return MyUserManager.currentIdentity
    }
    
    var isLoggedIn: Bool {
        return MyUserManager.isUserLoggedIn
    }
}

// 配置使用自定义用户提供者
AutoDBUser.provider = MyUserProvider()
```

#### 测试场景配置

```swift
// 为单元测试设置测试用户
AutoDBUser.setTestProvider(userId: "test_user", identity: 0, isLoggedIn: true)

// 恢复默认配置
AutoDBUser.resetToDefault()
```

## 高级功能

### 表结构自动升级

当你在模型类中添加新的 `@AutoColumn` 字段时，AutoTable 会自动检测并添加新列到数据库表中。

```swift
@AutoTable
class UserProfile: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var userId: String = ""
    
    @AutoColumn(notNull: true)
    var nickname: String = ""
    
    // ✨ 新添加字段（可选类型，允许 NULL）
    @AutoColumn
    var age: Int?
    
    // ✨ 或指定默认值（推荐）
    @AutoColumn(defaultValue: "0")
    var score: Int = 0
}
```

**升级建议：**
- 新增字段建议使用**可选类型**或**手动指定 defaultValue**
- 可选类型允许旧数据为 NULL
- 指定 defaultValue 则旧数据会填充默认值

详细说明请参考 [字段升级指南](SCHEMA_UPGRADE_GUIDE.md)

### 自定义索引

```swift
@AutoTable
class Message: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var messageId: String = ""
    
    @AutoColumn
    var senderId: String = ""
    
    @AutoColumn
    var chatId: String = ""
    
    @AutoColumn
    var timestamp: Int = 0
    
    /// 配置索引（支持单列索引和复合索引）
    static func getIndexes() -> [[String]] {
        [
            [#propertyName(\Self.senderId)],                           // 单列索引: idx_message_senderId
            [#propertyName(\Self.chatId), #propertyName(\Self.timestamp)]  // 复合索引: idx_message_chatId_timestamp
        ]
    }
}
```

**索引命名规则：**
- 单列索引：`idx_{tableName}_{columnName}`
- 复合索引：`idx_{tableName}_{column1}_{column2}_{...}`

索引会在表创建时自动生成，变化时自动更新。

### 查询条件构建器（QueryCondition）

AutoTable 提供了类型安全的查询条件构建器：

```swift
// 简单条件
let condition1 = QueryCondition.equal("userId", "user123")
let condition2 = QueryCondition.greaterThan("age", 18)
let condition3 = QueryCondition.contains("nickname", "张")

// 组合条件
let combined = condition1.and(condition2).or(condition3)

// 使用查询
let users = await table.selectAll(where: combined)

// 更多条件方法
QueryCondition.notEqual("status", 0)
QueryCondition.in("userId", ["user1", "user2", "user3"])
QueryCondition.between("age", 18, 60)
QueryCondition.isNull("deletedAt")
QueryCondition.startsWith("email", "admin")
```

### 使用 propertyName 宏

获取属性名的字符串（用于类型安全的查询）：

```swift
let keyPath = #propertyName(UserProfile.nickname)  // "nickname"

// 在索引定义中使用
static func getIndexes() -> [[String]] {
    [
        [#propertyName(\Self.createTime)]
    ]
}
```

### 多数据库支持（懒加载，按需创建）

```swift
// 1. 扩展定义数据库名称
extension AutoDBName {
    static let user = AutoDBName("user")
    static let cache = AutoDBName("cache")
}

// 2. 在 Table 中指定数据库
class UserProfileTable: AutoDBTable<UserProfile> {
    override class func getDatabaseName() -> String {
        return AutoDBName.user.rawValue
    }
}

class CacheDataTable: AutoDBTable<CacheData> {
    override class func getDatabaseName() -> String {
        return AutoDBName.cache.rawValue
    }
}

// 3. 直接使用，数据库会自动按需创建 ✨
let profile = await UserProfileTable.current?.selectOne(...)  // 自动创建 user.db
let cache = await CacheDataTable.current?.selectAll()         // 自动创建 cache.db
```

**零配置，完全自动化！** 数据库会在首次访问对应 Table 时自动按需创建（懒加载）。

## 完整示例

### 定义模型和 Table

```swift
import AutoTable
import GRDB

// 1. 定义数据模型
@AutoTable
class Note: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var noteId: String = ""
    
    @AutoColumn(notNull: true)
    var title: String = ""
    
    @AutoColumn
    var content: String = ""
    
    @AutoColumn
    var priority: Int = 0
    
    @AutoColumn
    var createTime: Int = 0
    
    // 配置索引
    static func getIndexes() -> [[String]] {
        [
            [#propertyName(\Self.createTime)],  // 单列索引
            [#propertyName(\Self.priority), #propertyName(\Self.createTime)]  // 复合索引
        ]
    }
    
    // 便捷初始化
    convenience init(title: String, content: String, priority: Int = 0) {
        self.init()
        self.noteId = UUID().uuidString
        self.title = title
        self.content = content
        self.priority = priority
        self.createTime = Int(Date().timeIntervalSince1970)
    }
}

// 2. 定义 Table
class NoteTable: AutoDBTable<Note> {
    // 使用默认的 common 数据库
}
```

### 使用

```swift
// 获取表实例（自动创建数据库和表）
guard let table = await NoteTable.current else { return }

// 插入
let note1 = Note(title: "学习 Swift", content: "学习 Swift 宏", priority: 2)
let note2 = Note(title: "购物清单", content: "买苹果和香蕉", priority: 1)
await table.insert([note1, note2])

// 查询所有
let allNotes = await table.selectAll()
print("共 \(allNotes.count) 条笔记")

// 条件查询
let highPriority = QueryCondition.greaterThanOrEqual("priority", 2)
let importantNotes = await table.selectAll(where: highPriority, orderBy: "createTime DESC")

// 更新
note1.content = "学习 Swift 宏和并发"
await table.save(note1)

// 删除
let condition = QueryCondition.equal("noteId", note1.noteId)
await table.delete(where: condition)

// 统计
let count = await table.count(where: QueryCondition.greaterThan("priority", 0))
print("重要笔记数量：\(count)")
```

## 文件结构

```
autotable/
├── AutoTable.podspec           # CocoaPods 配置
├── README.md                   # 本文档
├── AutoTableMacros/            # 宏定义和实现
│   ├── Package.swift
│   └── Sources/
│       ├── AutoTable/          # 宏定义（协议、枚举）
│       │   └── AutoTable.swift
│       └── AutoTableMacrosPlugin/  # 宏实现
│           └── AutoTableMacro.swift
└── AutoDB/                     # 运行时库
    ├── AutoDB.swift            # 全局数据库管理
    ├── AutoDBManager.swift     # 单数据库管理
    ├── AutoDBTable.swift       # 表基类
    ├── AutoDBLogger.swift      # 日志协议
    ├── AutoDBUserProvider.swift # 用户信息协议
    └── MBLoggerAdapter.swift   # MBLogger 适配器（内部使用）
```

## 许可证

MIT License

## 贡献

欢迎提交 Issue 和 Pull Request！

