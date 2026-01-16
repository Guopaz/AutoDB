# AutoTable 字段升级解决方案

## 问题描述

在数据库字段升级时，添加新的非可选类型字段会导致以下错误：

```
❌ could not decode String from database value NULL - column: "contentV2"
```

**根本原因**：
- 新字段在模型中定义为**非可选**类型（如 `String`、`Int`）
- 数据库中的**旧数据**，该字段的值是 `NULL`
- GRDB 无法将 `NULL` 解码为非可选类型，导致查询失败

## 解决方案

新增字段时有两种推荐方案：

### 方案1：使用可选类型（简单）

```swift
@AutoTable
class NoteModel: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var noteId: String = ""
    
    @AutoColumn(notNull: true)
    var title: String = ""
    
    // ✅ 使用可选类型，允许旧数据为 NULL
    @AutoColumn
    var contentV2: String? = nil
}
```

**优点：**
- 简单直接，无需额外配置
- 旧数据保持为 NULL，不影响现有数据
- 业务逻辑中可以区分"未设置"和"空值"

### 方案2：手动指定默认值（推荐）

```swift
@AutoTable
class NoteModel: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var noteId: String = ""
    
    @AutoColumn(notNull: true)
    var title: String = ""
    
    // ✅ 手动指定默认值
    @AutoColumn(defaultValue: "")
    var contentV2: String = ""
}
```

**生成的 SQL：**
```sql
ALTER TABLE "notes" ADD COLUMN "contentV2" TEXT DEFAULT '' NOT NULL
```

**优点：**
- 明确表达默认值意图
- 旧数据自动填充指定的默认值
- 类型安全，避免可选类型解包

## 使用示例

### 示例1：使用可选类型

```swift
@AutoTable
class NoteModel: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var noteId: String = ""
    
    @AutoColumn(notNull: true)
    var title: String = ""
    
    // ✅ 新字段使用可选类型
    @AutoColumn
    var contentV2: String? = nil
}
```

**升级日志：**
```
ℹ️ AutoTable，命中升级，添加新列: ALTER TABLE "notes" ADD COLUMN "contentV2" TEXT
ℹ️ AutoTable，命中升级，新列添加成功: contentV2
```

**查询结果：**
```swift
let notes = await table.selectAll()
// ✅ 旧数据的 contentV2 为 nil
```

### 示例2：指定默认值

```swift
@AutoTable
class NoteModel: FetchableRecord, PersistableRecord, Codable {
    @AutoColumn(primaryKey: true)
    var noteId: String = ""
    
    @AutoColumn(notNull: true)
    var title: String = ""
    
    // ✅ 新字段指定默认值
    @AutoColumn(defaultValue: "")
    var contentV2: String = ""
}
```

**升级日志：**
```
ℹ️ AutoTable，命中升级，添加新列: ALTER TABLE "notes" ADD COLUMN "contentV2" TEXT DEFAULT ''
ℹ️ AutoTable，命中升级，新列添加成功: contentV2
```

**查询结果：**
```swift
let notes = await table.selectAll()
// ✅ 旧数据的 contentV2 自动填充为 ''
```

## 两种方案对比

| 特性 | 可选类型 | 指定默认值 |
|------|---------|-----------|
| **实现难度** | ✅ 简单 | ✅ 简单 |
| **旧数据处理** | NULL | 指定的默认值 |
| **业务语义** | 可区分"未设置"和"空值" | 统一默认值 |
| **类型安全** | 需要解包 | 不需要解包 |
| **推荐场景** | 可为空的字段 | 必填字段 |

## 最佳实践

### 推荐做法

1. **新增可为空的字段** → 使用可选类型
   ```swift
   @AutoColumn
   var tags: String? = nil
   ```

2. **新增必填字段** → 指定默认值
   ```swift
   @AutoColumn(defaultValue: "0")
   var status: Int = 0
   ```

3. **自定义默认值**
   ```swift
   @AutoColumn(defaultValue: "未知")
   var category: String = "未知"
   ```

### 注意事项

- ❌ 避免新增非可选类型且不指定 defaultValue（会导致旧数据解码失败）
- ✅ 建议使用可选类型或明确指定 defaultValue
- ✅ 根据业务语义选择合适的方案

## 常见错误

### 错误示例：非可选类型且无默认值

```swift
// ❌ 错误：新增非可选类型且不指定 defaultValue
@AutoColumn
var newField: String = ""
```

**后果：**
```
❌ could not decode String from database value NULL - column: "newField"
```

**原因：**
- 新字段在数据库中为 NULL
- Swift 中定义为非可选类型
- GRDB 无法将 NULL 解码为非可选类型

**解决方案：**
```swift
// ✅ 方案1：使用可选类型
@AutoColumn
var newField: String? = nil

// ✅ 方案2：指定默认值
@AutoColumn(defaultValue: "")
var newField: String = ""
```

## 索引升级优化

AutoTable 还优化了索引的升级机制，避免不必要的索引重建。

### 复合索引命名

**使用字段名组合而不是数字序号：**

```swift
static func getIndexes() -> [[String]] {
    [
        [#propertyName(\Self.createTime)],
        [#propertyName(\Self.priority), #propertyName(\Self.createTime)]
    ]
}
```

**生成的索引名：**
```sql
CREATE INDEX IF NOT EXISTS "idx_notes_createTime" ON "notes"("createTime")
CREATE INDEX IF NOT EXISTS "idx_notes_priority_createTime" ON "notes"("priority","createTime")
```

**优势：**
- ✅ 索引名语义化，一看就知道包含哪些字段
- ✅ 不受索引定义顺序影响
- ✅ 添加新索引时，已有索引不会被删除重建
- ✅ 便于调试和维护

## 总结

AutoTable 的字段升级方案：

**字段升级原则：**
- ✅ 可选类型 → 允许 NULL，旧数据保持为 NULL
- ✅ 指定 defaultValue → 旧数据填充默认值
- ❌ 非可选且无 defaultValue → **会导致解码错误**

**索引升级特性：**
- 使用字段名组合命名，语义化且稳定
- 自动检测索引变化，按需更新
- 避免不必要的索引重建

**建议：**
- 新增字段时明确选择可选类型或指定默认值
- 根据业务语义选择合适的方案
- 避免非可选类型且不指定默认值

