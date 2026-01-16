# AutoTable Demo

这是 AutoTable 框架的演示项目，展示了如何使用 AutoTable 进行数据库操作。

## 功能演示

### 1. 数据模型定义

`NoteModel.swift` 展示了如何定义一个数据模型：

```swift
@AutoTable
class NoteModel: AutoDBTable, Codable {
    @AutoColumn(primaryKey: true)
    var noteId: String = ""
    
    @AutoColumn
    var title: String = ""
    
    @AutoColumn
    var content: String = ""
    
    @AutoColumn(index: "idx_create_time")
    var createTime: Int = 0
    
    required init() {}
}
```

### 2. 依赖注入配置

在 `AppDelegate.swift` 中配置日志和用户信息提供者：

```swift
// 配置日志适配器
AutoDBLog.logger = DemoLoggerAdapter()

// 配置用户信息提供者
AutoDBUser.provider = DemoUserProvider.shared

// 初始化数据库
await AutoDB.shared.initDB(
    for: provider.userId,
    identity: provider.identity,
    passphrase: nil
)
```

### 3. CRUD 操作

#### 插入数据

```swift
let table = await NoteModel.table
let note = NoteModel(title: "学习 Swift", content: "学习最新特性")
await table.insertOrReplace(note)
```

#### 查询数据

```swift
// 查询所有
let notes = await table.queryAll()

// 查询单条
let note = await table.query(by: noteId)
```

#### 更新数据

```swift
var note = await table.query(by: noteId)
note?.title = "新标题"
await table.update(note)
```

#### 删除数据

```swift
await table.delete(noteId)
```

## 演示功能

### 基本操作

1. **插入测试数据** - 插入 3 条示例笔记
2. **查询所有笔记** - 查看当前用户的所有笔记
3. **查询单条笔记** - 查询第一条笔记的详细信息
4. **更新笔记** - 更新第一条笔记的内容
5. **删除笔记** - 删除第一条笔记
6. **清空所有数据** - 删除当前用户的所有笔记

### 多用户隔离

7. **切换用户** - 演示多用户数据库隔离功能
   - 用户 1: `1234`
   - 用户 2: `5678`
   - 不同用户的数据互相隔离，互不影响

## 运行步骤

1. 打开 `AutoTableDemo.xcodeproj`
2. 运行项目
3. 在界面上点击按钮测试各种数据库操作
4. 查看日志输出了解操作结果

## 文件结构

```
AutoTableDemo/
├── AppDelegate.swift           # 应用启动配置
├── SceneDelegate.swift         # 场景管理
├── ViewController.swift        # 主界面和 CRUD 操作
├── Adapters/
│   ├── DemoLoggerAdapter.swift     # 日志适配器
│   └── DemoUserProvider.swift      # 用户信息提供者
├── Models/
│   └── NoteModel.swift             # 笔记数据模型
└── README.md                   # 本文档
```

## 学习要点

### 1. 依赖注入

AutoTable 通过协议抽象了外部依赖：

- `AutoDBLogger` - 日志系统
- `AutoDBUserProvider` - 用户信息系统

这使得框架可以在不同项目中使用，无需修改核心代码。

### 2. Actor 并发模型

所有数据库操作都是 `async/await` 的，使用 `Actor` 保证线程安全：

```swift
Task {
    let notes = await table.queryAll()
}
```

### 3. 自动表结构升级

当你在模型中添加新字段时，AutoTable 会自动检测并添加新列到数据库。

### 4. 用户数据隔离

每个用户的数据存储在独立的数据库文件中，切换用户时自动切换数据库。

## 常见问题

### Q: 如何查看数据库文件？

A: 数据库文件位于沙盒的 `Documents/AutoDB/` 目录下，文件名格式为 `{userId}_{identity}/common.db`。

### Q: 如何清空所有用户的数据？

A: 可以删除整个 `Documents/AutoDB/` 目录，或者在代码中调用 `AutoDB.shared.clearAllCache()`。

### Q: 支持哪些数据类型？

A: 支持 SQLite 的所有基本类型：
- String
- Int, Int64
- Double, Float
- Bool
- Data
- Date (存储为时间戳)

## 进阶使用

### 自定义查询

```swift
let table = await NoteModel.table
let manager = await AutoDB.shared.currentManager(for: .common)

let highPriorityNotes = await manager?.read { db in
    try NoteModel.filter(Column("priority") == 2)
        .order(Column("createTime").desc)
        .fetchAll(db)
}
```

### 索引优化

```swift
@AutoColumn(index: "idx_priority_time")
var priority: Int = 0

@AutoColumn(index: "idx_priority_time")
var createTime: Int = 0
```

### 数据加密

```swift
await AutoDB.shared.initDB(
    for: userId,
    identity: identity,
    passphrase: "your_encryption_key"  // 启用数据库加密
)
```

## 技术支持

如有问题，请参考：
- 主项目 README: `../README.md`
- 迁移指南: `../MIGRATION.md`

