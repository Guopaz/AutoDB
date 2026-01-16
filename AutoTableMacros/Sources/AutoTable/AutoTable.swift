// The Swift Programming Language
// https://docs.swift.org/swift-book

import Foundation

// MARK: - 核心协议定义

/// 自动表协议
public protocol AutoTable {
    static func extractColumns(from type: Self.Type) -> [ColumnMetadata]
    static func createTable() -> String
    static func createIndexes() -> [String]
    
    /// 静态表名提供方法，支持类型级别的表名定义
    static func getTableName() -> String
    /// 统一的索引定义方法，支持单列和复合索引，配合 #propertyName 宏保持编译时属性存在性检查
    /// - 返回字符串数组的数组，每个内层数组代表一个索引
    /// - 单列索引：[["age"]] -> CREATE INDEX "idx_table_age" ON "table"("age")
    /// - 复合索引：[["name", "age"]] -> CREATE INDEX "idx_table_compound_0" ON "table"("name","age")
    /// - 混合索引：[["age"], ["name", "status"]] -> 生成一个单列索引和一个复合索引
    static func getIndexes() -> [[String]]
    
    /// 自定义列配置方法，用于配置父类属性或其他非 @AutoColumn 属性作为数据库列
    /// - 配合 #propertyName 宏保持编译时类型安全
    /// - 主要用于继承场景，将父类属性映射为数据库列
    static func getCustomColumns() -> [ColumnConfig]
}

// MARK: - 编译时类型安全的属性名宏

/// 提取属性名的宏，编译时检查属性是否存在
@freestanding(expression)
public macro propertyName<Root, Value>(_ keyPath: KeyPath<Root, Value>) -> String = #externalMacro(module: "AutoTableMacros", type: "PropertyNameMacro")

// MARK: - 协议扩展，提供默认实现

/// 为AutoTable提供默认实现
public extension AutoTable {
    /// 默认的索引实现：返回空数组（无索引）
    static func getIndexes() -> [[String]] {
        return []
    }
    
    /// 默认的自定义列实现：返回空数组（无自定义列）
    static func getCustomColumns() -> [ColumnConfig] {
        return []
    }
}

/// 列元数据协议
public protocol ColumnMetadata {
    var columnName: String { get }
    var columnType: ColumnType { get }
    var columnEnumType: ColumnEnumType? { get }
    var isNotNull: Bool { get }
    var defaultValue: String? { get }
    var isAutoIncrement: Bool { get }
    var isPrimaryKey: Bool { get }
    var isUnique: Bool { get }
}

// MARK: - 列类型定义

// 列类型定义
public enum ColumnType: String, CaseIterable {
    case text = "TEXT"
    case integer = "INTEGER"
    case real = "REAL"
    case blob = "BLOB"
    case boolean = "BOOLEAN"
    case codableType = "CODABLE" // 特殊类型，codable模型
    case enumType = "ENUM" // 特殊类型，枚举
}

// 枚举类型定义
public enum ColumnEnumType: String, CaseIterable {
    case int = "INT"
    case uint = "UINT"
    case int8 = "INT8"
    case int16 = "INT16"
    case int32 = "INT32"
    case int64 = "INT64"
    case string = "STRING"
    case character = "CHARACTER"
}

// MARK: - 自定义列配置

/// 自定义列配置，用于将父类属性或其他属性映射为数据库列
public struct ColumnConfig {
    /// 属性名（通过 #propertyName 宏获取，编译时类型安全）
    public let propertyName: String
    /// 列类型（可选，默认根据属性类型推断）
    public let columnType: ColumnType?
    /// 列枚举值类型（可选，当columnType为enum时需传递）
    public let columnEnumType: ColumnEnumType?
    /// 是否为主键
    public let isPrimaryKey: Bool
    /// 是否非空
    public let isNotNull: Bool
    /// 是否唯一
    public let isUnique: Bool
    /// 默认值
    public let defaultValue: String?
    
    public init(
        propertyName: String,
        columnType: ColumnType? = nil,
        enumType: ColumnEnumType? = nil,
        isPrimaryKey: Bool = false,
        isNotNull: Bool = false,
        isUnique: Bool = false,
        defaultValue: String? = nil
    ) {
        self.propertyName = propertyName
        self.columnType = columnType
        self.columnEnumType = enumType
        self.isPrimaryKey = isPrimaryKey
        self.isNotNull = isNotNull
        self.isUnique = isUnique
        self.defaultValue = defaultValue
    }
}

// MARK: - 列元数据实现

public struct ColumnMetadataImpl: ColumnMetadata {
    public let columnName: String
    public let columnType: ColumnType
    public let columnEnumType: ColumnEnumType?
    public let isAutoIncrement: Bool
    public let isNotNull: Bool
    public let defaultValue: String?
    public let isPrimaryKey: Bool
    public let isUnique: Bool

    public init(
        columnName: String,
        columnType: ColumnType,
        columnEnumType: ColumnEnumType? = nil,
        isAutoIncrement: Bool = false,
        isNotNull: Bool = false,
        isPrimaryKey: Bool = false,
        isUnique: Bool = false,
        defaultValue: String? = nil
    ) {
        self.columnName = columnName
        self.columnType = columnType
        self.columnEnumType = columnEnumType
        self.isAutoIncrement = isAutoIncrement
        self.isNotNull = isNotNull
        self.isPrimaryKey = isPrimaryKey
        self.isUnique = isUnique
        self.defaultValue = defaultValue
    }
}

// MARK: - 表生成器

public struct TableGenerator {

    /// 生成CREATE TABLE SQL语句
    public static func generateCreateTableSQL<T: AutoTable>(for type: T.Type) -> String {
        let tableName = type.getTableName()
        let columns = type.extractColumns(from: type)
        
        // 从列中直接获取主键信息
        let primaryKeyColumns = columns.filter { $0.isPrimaryKey }.map { $0.columnName }

        var columnDefinitions: [String] = []

        for column in columns {
            var definition = "\"\(column.columnName)\" \(column.columnType.rawValue)"

            // 检查是否为主键列
            let isPrimaryKey = column.isPrimaryKey
            
            if isPrimaryKey {
                if column.isAutoIncrement && column.columnType == .integer && primaryKeyColumns.count == 1 {
                    definition += " PRIMARY KEY AUTOINCREMENT"
                } else if primaryKeyColumns.count == 1 {
                    definition += " PRIMARY KEY"
                }
                // 复合主键会在后面单独处理
            }

            if column.isNotNull {
                definition += " NOT NULL"
            }

            // 添加UNIQUE约束支持（只有非主键列才需要UNIQUE，因为主键本身就是唯一的）
            if column.isUnique && !column.isPrimaryKey {
                definition += " UNIQUE"
            }

            if let defaultValue = column.defaultValue {
                definition += " DEFAULT \(defaultValue)"
            }

            columnDefinitions.append(definition)
        }

        // 处理复合主键
        if primaryKeyColumns.count > 1 {
            columnDefinitions.append("PRIMARY KEY (\(primaryKeyColumns.map { "\"\($0)\"" }.joined(separator: ", ")))")
        }

        var sql = "CREATE TABLE IF NOT EXISTS \"\(tableName)\" (\n"
        sql += "    " + columnDefinitions.joined(separator: ",\n    ")
        sql += "\n)"

        return sql
    }
}

// MARK: - 宏定义

/// 自动表宏，用于生成表相关的代码
@attached(member, names: named(extractColumns), named(createTable), named(createIndexes), named(getTableName))
@attached(extension, conformances: AutoTable)
public macro AutoTable() = #externalMacro(module: "AutoTableMacros", type: "AutoTableMacro")

/// 自动列宏，用于标记数据库列属性
@attached(peer)
public macro AutoColumn(
    type: ColumnType? = nil,
    enumType: ColumnEnumType? = nil,
    autoIncrement: Bool = false,
    notNull: Bool = false,
    primaryKey: Bool = false,
    unique: Bool = false,
    defaultValue: String? = nil
) = #externalMacro(module: "AutoTableMacros", type: "AutoColumnMacro")
