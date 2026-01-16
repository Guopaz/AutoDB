//
//  AutoDBTable.swift
//  KZBasic
//
//  Created by 周兴 on 2025/6/24.
//

import Foundation
import GRDB
//import AutoTable

// 数据库模型遵循的协议
public typealias AutoDBModel = AutoTable & Codable & FetchableRecord & PersistableRecord

// MARK: - 索引信息结构体
internal struct IndexInfo {
    let name: String
    let sql: String
}

// MARK: - 定义AutoDBError错误类型
public enum AutoDBError: Error {
    case databaseNotInitialized
    case tableNotFound(String)
    case invalidManager
    
    var localizedDescription: String {
        switch self {
        case .databaseNotInitialized:
            return "数据库未初始化，可能用户未登录或登录信息无效"
        case .tableNotFound(let tableName):
            return "表不存在: \(tableName)"
        case .invalidManager:
            return "无效的数据库管理器"
        }
    }
}

// MARK: - 表管理器基类（精简版）
/// 表基类，业务table需继承自该类，重写dbName方法指定数据库
/// 核心功能：提供统一的表实例获取方式和CRUD操作接口
open class AutoDBTable<T: AutoDBModel> {
    /// 数据库管理器（直接依赖，去掉AutoDBStore中间层）
    public private(set) var manager: AutoDBManager

    /// 推荐的初始化方法
    required public init(manager: AutoDBManager) {
        self.manager = manager
    }

    /// 子类可以重写：返回表名（默认使用T.tableName）
    open var tableName: String {
        return T.getTableName()
    }

    /// 子类可以重写：返回表类型（默认使用T.self）
    open var tableType: T.Type {
        return T.self
    }
    
    /// 子类必须重写：返回数据库名称
    open class func getDatabaseName() -> String {
        return AutoDBName.common.rawValue
    }
    
    /// 兼容旧版本的实例属性（基于静态方法实现）
    open var dbName: String {
        return Self.getDatabaseName()
    }

    /// 统一的表实例获取方式 - 业务方核心API（懒加载 + 线程安全）
    /// 用法：await WorkbenchAppTable.current.selectAll()
    /// 自动获取当前用户信息并初始化数据库，无需业务方主动调用initDB
    public static var current: Self? {
        get async {
            do {
                let tableKey = String(describing: Self.self)
                let currentUserKey = await getCurrentUserKey()
                let fullTableKey = "\(currentUserKey)_\(tableKey)"
                
                // 使用AutoDB全局缓存检查是否已存在
                if let cachedTable = await AutoDB.shared.getCachedTable(key: fullTableKey, type: Self.self) {
                    return cachedTable
                }
                
                // 懒加载：确保当前用户数据库已初始化
                let dbInitSuccess = await AutoDB.shared.ensureCurrentDB()
                guard dbInitSuccess else {
                    throw AutoDBError.databaseNotInitialized
                }

                // 直接通过静态方法获取数据库名称，无需创建临时实例
                let targetDBName = Self.getDatabaseName()

                // 根据dbName获取对应的数据库管理器
                let dbName = AutoDBName(targetDBName)
                guard let manager = await AutoDB.shared.currentManager(for: dbName) else {
                    throw AutoDBError.databaseNotInitialized
                }

                // 再次检查全局缓存（双重检查锁定模式）
                if let cachedTable = await AutoDB.shared.getCachedTable(key: fullTableKey, type: Self.self) {
                    return cachedTable
                }

                // 创建新的子类实例
                let newTable = Self.init(manager: manager)

                // 自动创建表结构（如果需要）
                await newTable.createTableIfNeeded()

                // 缓存到AutoDB全局缓存中
                await AutoDB.shared.setCachedTable(key: fullTableKey, table: newTable)
                
                // 同时缓存到manager中（保持兼容性）
                await manager.cacheTable(key: tableKey, table: newTable)

                return newTable
            } catch {
                AutoDBLog.logger.error("AutoTable懒加载获取表失败: \(error)")
                return nil
            }
        }
    }
    
    /// 获取当前用户标识（用于缓存key）
    private static func getCurrentUserKey() async -> String {
        let userId = AutoDBUser.provider.userId
        let identity = AutoDBUser.provider.identity
        return "\(userId)_\(identity)"
    }
    
    /// 清理指定用户的表缓存
    public static func clearTableCache(for userKey: String) async {
        let tableKey = String(describing: Self.self)
        let fullTableKey = "\(userKey)_\(tableKey)"
        await AutoDB.shared.removeCachedTable(key: fullTableKey)
    }
    
    /// 创建或升级表结构（如果需要）
    @discardableResult
    public func createTableIfNeeded() async -> Bool {
        let tableName = T.getTableName()
        let isTableExist = await manager.isTableExist(tableName)
        
        if !isTableExist {
            AutoDBLog.logger.info("AutoTable开始创建表: \(tableName)")
            return await createNewTable()
        } else {
            AutoDBLog.logger.info("AutoTable，表已存在，检查是否需要升级: \(tableName)")
            return await upgradeTableIfNeeded()
        }
    }
    
    /// 创建新表
    private func createNewTable() async -> Bool {
        let tableName = T.getTableName()
        
        // 分步骤执行，确保能定位问题
        let success = await manager.write { db in
            do {
                // 第一步：创建表
                let createSQL = self.tableType.createTable()
                try db.execute(sql: createSQL)
                AutoDBLog.logger.info("AutoTable创建表成功: \(createSQL)")
                
                // 第二步：创建索引
                let indexSQLs = self.tableType.createIndexes()
                AutoDBLog.logger.info("AutoTable准备创建 \(indexSQLs.count) 个索引")
                
                for (index, indexSQL) in indexSQLs.enumerated() {
                    AutoDBLog.logger.info("AutoTable创建索引 \(index + 1)/\(indexSQLs.count): \(indexSQL)")
                    try db.execute(sql: indexSQL)
                    AutoDBLog.logger.info("AutoTable索引 \(index + 1) 创建成功")
                }
                
                AutoDBLog.logger.info("AutoTable所有索引创建完成")
                
                // 验证表是否真的创建成功
                let tableExists = try db.tableExists(tableName)
                AutoDBLog.logger.info("AutoTable验证表存在性: \(tableExists)")
                
                return true
            } catch {
                AutoDBLog.logger.error("AutoTable创建表失败: \(error)")
                throw error // 重新抛出错误让事务回滚
            }
        } ?? false
        
        // 再次验证表是否存在
        let finalCheck = await manager.isTableExist(tableName)
        AutoDBLog.logger.info("AutoTable最终验证表存在性: \(finalCheck)")
        
        return success
    }
    
    /// 升级表结构（如果需要）
    private func upgradeTableIfNeeded() async -> Bool {
        // 1. 检查并添加新列
        let addColumnSuccess = await addMissingColumns()
        
        // 2. 检查并更新索引
        let updateIndexSuccess = await updateIndexesIfNeeded()
        
        // 3. 关键修复：如果有任何升级操作，重建 DatabasePool 以刷新 schema cache
        if addColumnSuccess && updateIndexSuccess {
            let hasUpgrade = await checkIfUpgradeOccurred()
            if hasUpgrade {
                await rebuildDatabasePoolAfterUpgrade()
            }
        }
        
        return addColumnSuccess && updateIndexSuccess
    }
    
    /// 升级状态跟踪
    private var hasSchemaUpgrade = false
    
    /// 添加缺失的列
    private func addMissingColumns() async -> Bool {
        let tableName = T.getTableName()
        
        return await manager.write { db in
            do {
                // 获取当前表的列信息
                let currentColumns = try db.columns(in: tableName)
                let currentColumnNames = Set(currentColumns.map { $0.name })

                // 获取期望的列信息（从createTable SQL中解析）
                let expectedColumns = self.parseExpectedColumns()

                // 找出需要添加的新列
                var addedColumns = 0
                for (columnName, columnDefinition) in expectedColumns {
                    if !currentColumnNames.contains(columnName) {
                        // 🔥 关键优化：为新列添加 DEFAULT 子句，避免旧数据出现 NULL 导致解码失败
                        // let enhancedDefinition = self.addDefaultValueIfNeeded(columnDefinition)
                        // let alterSQL = "ALTER TABLE \"\(tableName)\" ADD COLUMN \(enhancedDefinition)"
                        let alterSQL = "ALTER TABLE \"\(tableName)\" ADD COLUMN \(columnDefinition)"
                        AutoDBLog.logger.info("AutoTable，命中升级，添加新列: \(alterSQL)")
                        try db.execute(sql: alterSQL)
                        addedColumns += 1
                        self.hasSchemaUpgrade = true
                        AutoDBLog.logger.info("AutoTable，命中升级，新列添加成功: \(columnName)")
                    }
                }

                if addedColumns > 0 {
                    AutoDBLog.logger.info("AutoTable，命中升级，共添加了 \(addedColumns) 个新列")
                } else {
                    AutoDBLog.logger.info("AutoTable，无需添加新列")
                }

                return true
            } catch {
                AutoDBLog.logger.error("AutoTable，命中升级，添加新列失败: \(error)")
                return false
            }
        } ?? false
    }
    
    /// 为列定义添加默认值（如果需要）
    /// 解决字段升级时，旧数据为 NULL 但新字段定义为非可选类型导致的解码错误
    private func addDefaultValueIfNeeded(_ columnDefinition: String) -> String {
        let upperDefinition = columnDefinition.uppercased()
        
        // 如果已经有 DEFAULT 子句，不需要处理
        if upperDefinition.contains("DEFAULT") {
            return columnDefinition
        }
        
        // 如果没有 NOT NULL 约束，说明是可选类型，不需要添加默认值
        // （可选类型可以为 NULL，GRDB 会正确处理）
        if !upperDefinition.contains("NOT NULL") {
            return columnDefinition
        }
        
        // 🎯 核心逻辑：根据数据类型添加合适的默认值
        var enhancedDefinition = columnDefinition
        
        // 提取列定义中的类型（第二个单词）
        let components = columnDefinition.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard components.count >= 2 else {
            return columnDefinition // 格式不正确，返回原定义
        }
        
        let columnType = String(components[1]).uppercased()
        
        // 根据 SQL 类型添加对应的默认值
        let defaultValue: String
        switch columnType {
        case "TEXT":
            defaultValue = " DEFAULT ''"
        case "INTEGER", "INT":
            defaultValue = " DEFAULT 0"
        case "REAL", "DOUBLE", "FLOAT":
            defaultValue = " DEFAULT 0.0"
        case "BOOLEAN", "BOOL":
            defaultValue = " DEFAULT 0"  // SQLite 中 Boolean 用 0/1 表示
        case "BLOB":
            // BLOB 类型不添加默认值，因为空 BLOB 的语义不明确
            return columnDefinition
        default:
            // 未知类型，使用 TEXT 的默认值（保守处理）
            defaultValue = " DEFAULT ''"
        }
        
        // 将 DEFAULT 子句插入到 NOT NULL 之前（如果有的话）
        if let notNullRange = enhancedDefinition.range(of: "NOT NULL", options: .caseInsensitive) {
            enhancedDefinition.insert(contentsOf: defaultValue, at: notNullRange.lowerBound)
        } else {
            // 没有 NOT NULL，添加到末尾（理论上不会到这里）
            enhancedDefinition += defaultValue
        }
        
        return enhancedDefinition
    }
    
    /// 解析期望的列定义
    private func parseExpectedColumns() -> [String: String] {
        let createSQL = tableType.createTable()
        var columns: [String: String] = [:]
        
        // 简化的SQL解析：提取CREATE TABLE中的列定义
        // 找到CREATE TABLE语句中的列定义部分
        if let startRange = createSQL.range(of: "("),
           let endRange = createSQL.range(of: ")", options: .backwards) {
            let columnsSection = String(createSQL[startRange.upperBound..<endRange.lowerBound])
            
            // 按逗号分割列定义，但要注意括号内的逗号
            let columnDefinitions = splitColumnDefinitions(columnsSection)
            
            for definition in columnDefinitions {
                let trimmed = definition.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty && !trimmed.uppercased().hasPrefix("PRIMARY KEY") && !trimmed.uppercased().hasPrefix("FOREIGN KEY") {
                    // 提取列名（第一个单词，可能有引号）
                    if let firstSpaceIndex = trimmed.firstIndex(of: " ") {
                        let columnName = String(trimmed[..<firstSpaceIndex])
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`"))
                        columns[columnName] = trimmed
                    }
                }
            }
        }
        
        return columns
    }
    
    /// 检查是否进行了升级操作
    private func checkIfUpgradeOccurred() async -> Bool {
        return hasSchemaUpgrade
    }
    
    /// 在表升级后重建 DatabasePool 以刷新 schema cache
    private func rebuildDatabasePoolAfterUpgrade() async {
        do {
            try await manager.rebuildDatabasePool()
            AutoDBLog.logger.info("AutoTable，schema升级后成功重建DatabasePool")
        } catch {
            AutoDBLog.logger.error("AutoTable，重建DatabasePool失败: \(error)")
        }
    }
    
    /// 分割列定义（处理括号内的逗号）
    private func splitColumnDefinitions(_ text: String) -> [String] {
        var definitions: [String] = []
        var current = ""
        var parenthesesLevel = 0
        
        for char in text {
            if char == "(" {
                parenthesesLevel += 1
            } else if char == ")" {
                parenthesesLevel -= 1
            }
            
            if char == "," && parenthesesLevel == 0 {
                definitions.append(current)
                current = ""
            } else {
                current.append(char)
            }
        }
        
        if !current.isEmpty {
            definitions.append(current)
        }
        
        return definitions
    }
    
    /// 更新索引（如果需要）
    private func updateIndexesIfNeeded() async -> Bool {
        let tableName = T.getTableName()
        
        return await manager.write { db in
            do {
                // 获取当前索引信息
                let currentIndexes = try self.getCurrentIndexes(db: db, tableName: tableName)

                // 获取期望的索引信息
                let expectedIndexes = self.getExpectedIndexes()

                // 比较索引差异
                let indexesToDrop = currentIndexes.filter { currentIndex in
                    !expectedIndexes.contains { expectedIndex in
                        self.areIndexesEqual(currentIndex, expectedIndex)
                    }
                }

                let indexesToCreate = expectedIndexes.filter { expectedIndex in
                    !currentIndexes.contains { currentIndex in
                        self.areIndexesEqual(currentIndex, expectedIndex)
                    }
                }

                // 删除旧索引
                for indexInfo in indexesToDrop {
                    let dropSQL = "DROP INDEX IF EXISTS \"\(indexInfo.name)\""
                    AutoDBLog.logger.info("AutoTable，命中升级，删除索引: \(dropSQL)")
                    try db.execute(sql: dropSQL)
                    AutoDBLog.logger.info("AutoTable，命中升级，索引删除成功: \(indexInfo.name)")
                }

                // 创建新索引
                for (index, indexSQL) in indexesToCreate.enumerated() {
                    AutoDBLog.logger.info("AutoTable，命中升级，创建索引 \(index + 1)/\(indexesToCreate.count): \(indexSQL)")
                    try db.execute(sql: indexSQL)
                    AutoDBLog.logger.info("AutoTable，命中升级，索引创建成功")
                }

                if indexesToDrop.isEmpty && indexesToCreate.isEmpty {
                    AutoDBLog.logger.info("AutoTable，索引无需更新")
                } else {
                    AutoDBLog.logger.info("AutoTable，命中升级，索引更新完成：删除\(indexesToDrop.count)个，创建\(indexesToCreate.count)个")
                }

                return true

            } catch {
                AutoDBLog.logger.error("AutoTable，命中升级，更新索引失败: \(error)")
                return false
            }
        } ?? false
    }
    
    /// 获取当前表的索引信息
    private func getCurrentIndexes(db: Database, tableName: String) throws -> [IndexInfo] {
        let sql = """
            SELECT name, sql FROM sqlite_master 
            WHERE type = 'index' 
            AND tbl_name = ? 
            AND name NOT LIKE 'sqlite_%'
        """
        
        let rows = try Row.fetchAll(db, sql: sql, arguments: [tableName])
        return rows.compactMap { row in
            guard let name: String = row["name"],
                  let sql: String = row["sql"] else {
                return nil
            }
            return IndexInfo(name: name, sql: sql)
        }
    }
    
    /// 获取期望的索引信息
    private func getExpectedIndexes() -> [String] {
        return tableType.createIndexes()
    }
    
    /// 比较两个索引是否相等
    private func areIndexesEqual(_ current: IndexInfo, _ expected: String) -> Bool {
        // 标准化SQL：移除多余空格、统一大小写
        let normalizedCurrent = normalizeIndexSQL(current.sql)
        let normalizedExpected = normalizeIndexSQL(expected)
        
        return normalizedCurrent == normalizedExpected
    }
    
    /// 标准化索引SQL
    private func normalizeIndexSQL(_ sql: String) -> String {
        return sql
            .replacingOccurrences(of: "if not exists", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }
}

// MARK: - 插入方法
public extension AutoDBTable {
    /// 插入单个模型
    @discardableResult
    func insert(_ model: T) async -> Bool {
        return await manager.write { db in
            try model.insert(db)
            return true
        } ?? false
    }

    /// 批量插入（事务操作，要么全部成功要么全部失败）
    @discardableResult
    func insert(_ models: [T]) async -> Bool {
        guard !models.isEmpty else { return true }

        return await manager.write { db in
            // 在单个事务中执行所有插入操作
            for model in models {
                try model.insert(db)
            }
            return true
        } ?? false
    }

    /// 插入或更新（使用QueryCondition）
    @discardableResult
    func insertOrUpdate(_ model: T, where condition: QueryCondition) async -> Bool {
        // 先尝试更新
        let updated = await updateFields([:], where: condition)
        if !updated {
            // 更新失败说明不存在，执行插入
            return await insert(model)
        }
        return true
    }

    /// 插入或更新（使用原生SQL）
    @discardableResult
    func insertOrUpdate(_ model: T, whereSQL: String, arguments: StatementArguments = StatementArguments()) async -> Bool {
        // 先尝试更新
        let updated = await updateFields([:], whereSQL: whereSQL, arguments: arguments)
        if !updated {
            // 更新失败说明不存在，执行插入
            return await insert(model)
        }
        return true
    }
    
    /// 强制插入（替换已存在的记录）
    @discardableResult
    func insertOrReplace(_ model: T) async -> Bool {
        return await manager.write { db in
            try model.save(db) // GRDB的save方法相当于INSERT OR REPLACE
            return true
        } ?? false
    }
    
    /// 批量强制插入（事务操作，要么全部成功要么全部失败）
    @discardableResult
    func insertOrReplace(_ models: [T]) async -> Bool {
        guard !models.isEmpty else { return true }

        return await manager.write { db in
            // 在单个事务中执行所有强制插入操作
            for model in models {
                try model.save(db)
            }
            return true
        } ?? false
    }
}

// MARK: - 更新方法
public extension AutoDBTable {
    /// 保存模型（插入或更新，根据主键自动判断）
    @discardableResult
    func save(_ model: T) async -> Bool {
        return await manager.write { db in
            try model.save(db)
            return true
        } ?? false
    }

    /// 更新指定字段（使用QueryCondition）
    @discardableResult
    func updateFields(_ fields: [String: DatabaseValueConvertible], where condition: QueryCondition) async -> Bool {
        let (conditionSQL, conditionValues) = condition.buildSQL()
        return await updateFields(fields, whereSQL: conditionSQL, arguments: StatementArguments(conditionValues))
    }

    /// 更新指定字段（使用原生SQL）
    @discardableResult
    func updateFields(_ fields: [String: DatabaseValueConvertible], whereSQL: String, arguments: StatementArguments = StatementArguments()) async -> Bool {
        var updatePairs = [String]()
        var fieldValues = [DatabaseValueConvertible]()

        // 添加字段更新的参数
        for (key, value) in fields {
            updatePairs.append("\"\(key)\" = ?")
            fieldValues.append(value)
        }

        // 如果没有字段要更新，直接返回
        guard !updatePairs.isEmpty else { return false }

        let sql = "UPDATE \"\(tableName)\" SET \(updatePairs.joined(separator: ",")) WHERE \(whereSQL)"

        // 创建包含字段参数的StatementArguments，参考项目中的成功例子
        let fieldArguments = StatementArguments(fieldValues) ?? StatementArguments()

        let affectedRows = await manager.executeReturningAffectedRows(sql: sql, arguments: fieldArguments)
        return affectedRows > 0
    }
}

// MARK: - 删除方法
public extension AutoDBTable {
    /// 删除记录（使用QueryCondition）
    @discardableResult
    func delete(where condition: QueryCondition) async -> Bool {
        let (conditionSQL, conditionValues) = condition.buildSQL()
        return await delete(whereSQL: conditionSQL, arguments: StatementArguments(conditionValues))
    }

    /// 删除记录（使用原生SQL）
    @discardableResult
    func delete(whereSQL: String, arguments: StatementArguments = StatementArguments()) async -> Bool {
        let sql = "DELETE FROM \"\(tableName)\" WHERE \(whereSQL)"
        let affectedRows = await manager.executeReturningAffectedRows(sql: sql, arguments: arguments)
        return affectedRows > 0
    }

    /// 批量删除记录（使用QueryCondition）
    @discardableResult
    func deleteBatch(where condition: QueryCondition) async -> Int {
        let (conditionSQL, conditionValues) = condition.buildSQL()
        return await deleteBatch(whereSQL: conditionSQL, arguments: StatementArguments(conditionValues))
    }

    /// 批量删除记录（使用原生SQL）
    @discardableResult
    func deleteBatch(whereSQL: String, arguments: StatementArguments = StatementArguments()) async -> Int {
        let sql = "DELETE FROM \"\(tableName)\" WHERE \(whereSQL)"
        return await manager.executeReturningAffectedRows(sql: sql, arguments: arguments)
    }

    /// 删除所有记录
    @discardableResult
    func deleteAll() async -> Bool {
        let sql = "DELETE FROM \"\(tableName)\""
        let affectedRows = await manager.executeReturningAffectedRows(sql: sql, arguments: StatementArguments())
        return affectedRows > 0
    }
}

// MARK: - 查询方法
public extension AutoDBTable {
    /// 查询所有记录（使用QueryCondition）
    func selectAll(where condition: QueryCondition? = nil,
                   orderBy: String? = nil,
                   limit: Int? = nil,
                   offset: Int = 0) async -> [T] {
        if let condition {
            let (conditionSQL, conditionValues) = condition.buildSQL()
            return await selectAll(whereSQL: conditionSQL, arguments: StatementArguments(conditionValues), orderBy: orderBy, limit: limit, offset: offset)
        } else {
            return await selectAll(whereSQL: nil, arguments: StatementArguments(), orderBy: orderBy, limit: limit, offset: offset)
        }
    }

    /// 查询所有记录（使用原生SQL）
    func selectAll(whereSQL: String? = nil,
                   arguments: StatementArguments = StatementArguments(),
                   orderBy: String? = nil,
                   limit: Int? = nil,
                   offset: Int = 0) async -> [T] {
        return await manager.read { db in
            var sql = "SELECT * FROM \"\(self.tableName)\""

            if let whereSQL, !whereSQL.isEmpty {
                sql += " WHERE \(whereSQL)"
            }

            if let orderBy, !orderBy.isEmpty {
                sql += " ORDER BY \(orderBy)"
            }

            if let limit, limit > 0 {
                sql += " LIMIT \(limit)"
                if offset > 0 {
                    sql += " OFFSET \(offset)"
                }
            }

            return try T.fetchAll(db, sql: sql, arguments: arguments)
        } ?? []
    }

    /// 查询单个记录（使用QueryCondition）
    func selectOne(where condition: QueryCondition) async -> T? {
        let (conditionSQL, conditionValues) = condition.buildSQL()
        return await selectOne(whereSQL: conditionSQL, arguments: StatementArguments(conditionValues))
    }

    /// 查询单个记录（使用原生SQL）
    func selectOne(whereSQL: String, arguments: StatementArguments = StatementArguments()) async -> T? {
        return await manager.read { db in
            let sql = "SELECT * FROM \"\(self.tableName)\" WHERE \(whereSQL) LIMIT 1"
            return try T.fetchOne(db, sql: sql, arguments: arguments)
        }
    }

    /// 查询记录数量（使用QueryCondition）
    func count(where condition: QueryCondition? = nil) async -> Int {
        if let condition {
            let (conditionSQL, conditionValues) = condition.buildSQL()
            return await count(whereSQL: conditionSQL, arguments: StatementArguments(conditionValues))
        } else {
            return await count(whereSQL: nil, arguments: StatementArguments())
        }
    }

    /// 查询记录数量（使用原生SQL）
    func count(whereSQL: String? = nil, arguments: StatementArguments = StatementArguments()) async -> Int {
        return await manager.read { db in
            var sql = "SELECT COUNT(*) FROM \"\(self.tableName)\""

            if let whereSQL, !whereSQL.isEmpty {
                sql += " WHERE \(whereSQL)"
            }

            return try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
        } ?? 0
    }

    /// 检查记录是否存在（使用QueryCondition）
    func exists(where condition: QueryCondition) async -> Bool {
        let count = await count(where: condition)
        return count > 0
    }

    /// 检查记录是否存在（使用原生SQL）
    func exists(whereSQL: String, arguments: StatementArguments = StatementArguments()) async -> Bool {
        let count = await count(whereSQL: whereSQL, arguments: arguments)
        return count > 0
    }

    /// 自定义SQL查询
    func query(sql: String, arguments: StatementArguments = StatementArguments()) async -> [T] {
        return await manager.read { db in
            return try T.fetchAll(db, sql: sql, arguments: arguments)
        } ?? []
    }
    
    /// 分页查询（使用QueryCondition）
    func selectPage(where condition: QueryCondition? = nil,
                    orderBy: String? = nil,
                    page: Int,
                    pageSize: Int) async -> (items: [T], total: Int) {
        let total = await count(where: condition)
        let offset = (page - 1) * pageSize
        let items = await selectAll(where: condition, orderBy: orderBy, limit: pageSize, offset: offset)
        return (items: items, total: total)
    }

    /// 分页查询（使用原生SQL）
    func selectPage(whereSQL: String? = nil,
                    arguments: StatementArguments = StatementArguments(),
                    orderBy: String? = nil,
                    page: Int,
                    pageSize: Int) async -> (items: [T], total: Int) {
        let total = await count(whereSQL: whereSQL, arguments: arguments)
        let offset = (page - 1) * pageSize
        let items = await selectAll(whereSQL: whereSQL, arguments: arguments, orderBy: orderBy, limit: pageSize, offset: offset)
        return (items: items, total: total)
    }
    
    /// 查询第一个记录（使用QueryCondition）
    func selectFirst(where condition: QueryCondition? = nil, orderBy: String? = nil) async -> T? {
        let results = await selectAll(where: condition, orderBy: orderBy, limit: 1)
        return results.first
    }

    /// 查询第一个记录（使用原生SQL）
    func selectFirst(whereSQL: String? = nil, arguments: StatementArguments = StatementArguments(), orderBy: String? = nil) async -> T? {
        let results = await selectAll(whereSQL: whereSQL, arguments: arguments, orderBy: orderBy, limit: 1)
        return results.first
    }
}

// MARK: - 查询条件构建器
public struct QueryCondition {
    private let sql: String
    private let values: [DatabaseValueConvertible]

    private init(sql: String, values: [DatabaseValueConvertible] = []) {
        self.sql = sql
        self.values = values
    }

    /// 字段等于某个值
    public static func equal(_ field: String, _ value: DatabaseValueConvertible) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" = ?", values: [value])
    }

    /// 字段不等于某个值
    public static func notEqual(_ field: String, _ value: DatabaseValueConvertible) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" != ?", values: [value])
    }

    /// 字段在某个范围内
    public static func `in`(_ field: String, _ values: [DatabaseValueConvertible]) -> QueryCondition {
        let placeholders = Array(repeating: "?", count: values.count).joined(separator: ",")
        return QueryCondition(sql: "\"\(field)\" IN (\(placeholders))", values: values)
    }
    
    /// 字段不在某个范围内
    public static func notIn(_ field: String, _ values: [DatabaseValueConvertible]) -> QueryCondition {
        let placeholders = Array(repeating: "?", count: values.count).joined(separator: ",")
        return QueryCondition(sql: "\"\(field)\" NOT IN (\(placeholders))", values: values)
    }

    /// 字段大于某个值
    public static func greaterThan(_ field: String, _ value: DatabaseValueConvertible) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" > ?", values: [value])
    }
    
    /// 字段大于等于某个值
    public static func greaterThanOrEqual(_ field: String, _ value: DatabaseValueConvertible) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" >= ?", values: [value])
    }

    /// 字段小于某个值
    public static func lessThan(_ field: String, _ value: DatabaseValueConvertible) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" < ?", values: [value])
    }
    
    /// 字段小于等于某个值
    public static func lessThanOrEqual(_ field: String, _ value: DatabaseValueConvertible) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" <= ?", values: [value])
    }
    
    /// 字段在两个值之间
    public static func between(_ field: String, _ value1: DatabaseValueConvertible, _ value2: DatabaseValueConvertible) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" BETWEEN ? AND ?", values: [value1, value2])
    }

    /// 字段包含某个字符串（LIKE）
    public static func contains(_ field: String, _ value: String) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" LIKE ?", values: ["%\(value)%"])
    }
    
    /// 字段以某个字符串开头
    public static func startsWith(_ field: String, _ value: String) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" LIKE ?", values: ["\(value)%"])
    }
    
    /// 字段以某个字符串结尾
    public static func endsWith(_ field: String, _ value: String) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" LIKE ?", values: ["%\(value)"])
    }
    
    /// 字段为NULL
    public static func isNull(_ field: String) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" IS NULL", values: [])
    }
    
    /// 字段不为NULL
    public static func isNotNull(_ field: String) -> QueryCondition {
        return QueryCondition(sql: "\"\(field)\" IS NOT NULL", values: [])
    }

    /// 自定义SQL条件
    public static func custom(_ sql: String, values: [DatabaseValueConvertible] = []) -> QueryCondition {
        return QueryCondition(sql: sql, values: values)
    }

    /// AND 操作
    public func and(_ other: QueryCondition) -> QueryCondition {
        return QueryCondition(
            sql: "(\(self.sql)) AND (\(other.sql))",
            values: self.values + other.values
        )
    }

    /// OR 操作
    public func or(_ other: QueryCondition) -> QueryCondition {
        return QueryCondition(
            sql: "(\(self.sql)) OR (\(other.sql))",
            values: self.values + other.values
        )
    }
    
    /// NOT 操作
    public func not() -> QueryCondition {
        return QueryCondition(
            sql: "NOT (\(self.sql))",
            values: self.values
        )
    }

    internal func buildSQL() -> (String, [DatabaseValueConvertible]) {
        return (sql, values)
    }
}

// MARK: - ValueObservation监听支持
public extension AutoDBTable {
    /// 启动通用ValueObservation监听
    /// - Parameters:
    ///   - observation: 已构建的ValueObservation对象
    ///   - onError: 错误处理回调  
    ///   - onChange: 数据变化回调
    /// - Returns: 可取消的监听器
    func startObservation<Reducer: ValueReducer>(
        _ observation: ValueObservation<Reducer>,
        onError: @escaping (Error) -> Void,
        onChange: @escaping (Reducer.Value) -> Void
    ) -> AnyDatabaseCancellable {
        return observation.start(
            in: manager.databasePool,
            onError: onError,
            onChange: onChange
        )
    }
    
    /// 启动自定义ValueObservation监听
    /// - Parameters:
    ///   - observationBlock: 观察逻辑闭包
    ///   - onError: 错误处理回调
    ///   - onChange: 数据变化回调
    /// - Returns: 可取消的监听器
    func startCustomObservation<Value>(
        _ observationBlock: @escaping (Database) throws -> Value,
        onError: @escaping (Error) -> Void,
        onChange: @escaping (Value) -> Void
    ) -> AnyDatabaseCancellable {
        let observation = ValueObservation.tracking(observationBlock)
        
        return observation.start(
            in: manager.databasePool,
            onError: onError,
            onChange: onChange
        )
    }
    
    /// 启动计数查询监听
    /// - Parameters:
    ///   - sql: SQL查询语句
    ///   - arguments: SQL参数
    ///   - onError: 错误处理回调
    ///   - onChange: 数据变化回调
    /// - Returns: 可取消的监听器
    func startCountObservation(
        sql: String,
        arguments: StatementArguments = StatementArguments(),
        onError: @escaping (Error) -> Void,
        onChange: @escaping (Int) -> Void
    ) -> AnyDatabaseCancellable {
        return startCustomObservation({ db in
                return try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
            },
            onError: onError,
            onChange: onChange
        )
    }
    
    /// 启动布尔查询监听
    /// - Parameters:
    ///   - sql: SQL查询语句
    ///   - arguments: SQL参数
    ///   - onError: 错误处理回调
    ///   - onChange: 数据变化回调
    /// - Returns: 可取消的监听器
    func startBoolObservation(
        sql: String,
        arguments: StatementArguments = StatementArguments(),
        onError: @escaping (Error) -> Void,
        onChange: @escaping (Bool) -> Void
    ) -> AnyDatabaseCancellable {
        return startCustomObservation({ db in
                let count = try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
                return count > 0
            },
            onError: onError,
            onChange: onChange
        )
    }
    
    /// 启动表数据监听（监听当前表的数据变化）
    /// - Parameters:
    ///   - condition: 查询条件
    ///   - onError: 错误处理回调
    ///   - onChange: 数据变化回调
    /// - Returns: 可取消的监听器
    func startTableObservation(
        where condition: QueryCondition? = nil,
        onError: @escaping (Error) -> Void,
        onChange: @escaping ([T]) -> Void
    ) -> AnyDatabaseCancellable {
        return startCustomObservation({ [weak self] db in
                guard let self else { return [] }
                
                var sql = "SELECT * FROM \"\(self.tableName)\""
                var values = [DatabaseValueConvertible]()
                
                if let condition {
                    let (conditionSQL, conditionValues) = condition.buildSQL()
                    sql += " WHERE \(conditionSQL)"
                    values.append(contentsOf: conditionValues)
                }
                
                let rows = try Row.fetchAll(db, sql: sql, arguments: StatementArguments(values) ?? [])
                return try rows.map { row in
                    try T(row: row)
                }
            },
            onError: onError,
            onChange: onChange
        )
    }
}
