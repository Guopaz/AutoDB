//
//  AutoDBManager.swift
//  KZBasic
//
//  Created by 周兴 on 2025/6/24.
//

import Foundation
import GRDB

// MARK: - AutoDB 表缓存容器（支持并发，避免直接在异步环境中加锁）
actor AutoDBTableCacheBox {
    private var storage: [String: Any] = [:]
    
    func get(_ key: String) -> Any? {
        return storage[key]
    }
    
    func set(_ key: String, value: Any) {
        storage[key] = value
    }
    
    func removeAll() {
        storage.removeAll()
    }
}

// MARK: - AutoDBManager（合并版数据库管理器）
/// 直接管理数据库连接和表实例缓存，简化架构层级
public class AutoDBManager {
    /// 数据库名称
    public let dbName: AutoDBName
    
    /// 数据库文件路径
    public let dbPath: String
    
    /// 数据库连接池（直接管理，去掉AutoDBStore中间层）
    private var _databasePool: DatabasePool
    
    /// 数据库连接池访问器（支持重建）
    public var databasePool: DatabasePool {
        return _databasePool
    }
    
    /// 表缓存容器（使用actor保证并发安全）
    private let tableCache = AutoDBTableCacheBox()
    
    /// 数据库配置（用于重建连接池）
    private let dbConfig: Configuration
    private let passphrase: String?
    
    /// 初始化
    /// - Parameters:
    ///   - dbName: 数据库名称
    ///   - dbPath: 数据库路径
    ///   - passphrase: 可选的加密密码
    public init?(dbName: AutoDBName, dbPath: String, passphrase: String? = nil) {
        self.dbName = dbName
        self.dbPath = dbPath
        self.passphrase = passphrase
        
        // 配置数据库连接池
        var config = Configuration()
        config.busyMode = .timeout(5) // 设置5秒超时
        self.dbConfig = config
        
        // 直接初始化数据库连接池
        do {
            self._databasePool = try DatabasePool(path: dbPath, configuration: config)
            
            // 设置加密（如果提供了密码）
            if let passphrase {
                try _databasePool.write { db in
                    try db.usePassphrase(passphrase)
                }
            }
            
            AutoDBLog.logger.info("AutoDBManager 初始化成功: \(dbName.rawValue) -> \(dbPath)")
        } catch {
            AutoDBLog.logger.error("AutoDBManager 初始化失败: \(error)")
            return nil
        }
    }
    
    /// 获取或创建指定类型的表实例（线程安全 + 懒加载）
    public func getTable<T: AutoDBModel>(for tableType: T.Type) async -> AutoDBTable<T> {
        let tableName = String(describing: tableType)
        
        // 检查缓存
        if let existingTable = await tableCache.get(tableName) as? AutoDBTable<T> {
            return existingTable
        }
        
        // 创建新表实例
        let newTable = AutoDBTable<T>(manager: self)
        
        // 自动创建表结构（如果需要）
        await newTable.createTableIfNeeded()
        
        // 缓存表实例
        await tableCache.set(tableName, value: newTable)
        
        return newTable
    }
    
    /// 获取缓存的表实例（支持子类查询）
    public func getCachedTable(key: String) async -> Any? {
        return await tableCache.get(key)
    }
    
    /// 缓存表实例（支持子类缓存）
    public func cacheTable(key: String, table: Any) async {
        await tableCache.set(key, value: table)
    }
    
    /// 获取数据库信息
    public func getDatabaseInfo() async -> (name: String, path: String, version: Int) {
        let name = dbName.rawValue
        let path = dbPath
        let version = await read { db in
            try? Int.fetchOne(db, sql: "PRAGMA user_version") ?? 0
        } ?? 0
        
        return (name: name, path: path, version: version)
    }
    
    /// 清理表缓存
    public func clearTableCache() async {
        await tableCache.removeAll()
    }
    
    /// 重建数据库连接池（用于 schema 升级后刷新缓存）
    public func rebuildDatabasePool() async throws {
        AutoDBLog.logger.info("AutoDBManager 开始重建数据库连接池: \(dbName.rawValue)")
        
        // 1. 清理表缓存
        await clearTableCache()
        
        // 2. 创建新的数据库连接池
        let newPool = try DatabasePool(path: dbPath, configuration: dbConfig)
        
        // 3. 设置加密（如果需要）
        if let passphrase {
            try await newPool.write { db in
                try db.usePassphrase(passphrase)
            }
        }
        
        // 4. 替换旧的连接池
        _databasePool = newPool
        
        AutoDBLog.logger.info("AutoDBManager 数据库连接池重建完成: \(dbName.rawValue)")
    }
}

// MARK: - 数据库操作方法（直接操作databasePool）
public extension AutoDBManager {
    /// 异步读取操作
    @discardableResult
    func read<T>(_ operation: @Sendable @escaping (Database) throws -> T?) async -> T? {
        do {
            return try await databasePool.read(operation)
        } catch {
            AutoDBLog.logger.error("AutoDBManager read error: \(error)")
        }
        return nil
    }
    
    /// 异步写入操作
    @discardableResult
    func write<T>(_ operation: @Sendable @escaping (Database) throws -> T) async -> T? {
        do {
            let result = try await databasePool.write(operation)
            return result
        } catch {
            AutoDBLog.logger.error("AutoDBManager write error: \(error)")
            return nil
        }
    }
    
    /// 执行SQL语句
    func execute(sql: String, arguments: StatementArguments? = nil) async {
        await write { db in
            try db.execute(sql: sql, arguments: arguments ?? [])
        }
    }
    
    /// 执行SQL并返回受影响的行数
    func executeReturningAffectedRows(sql: String, arguments: StatementArguments? = nil) async -> Int {
        return await write { db in
            try db.execute(sql: sql, arguments: arguments ?? [])
            return db.changesCount
        } ?? 0
    }
    
    /// 检查表是否存在
    func isTableExist(_ tableName: String) async -> Bool {
        let result: Bool? = await read { db in
            return try? db.tableExists(tableName)
        }
        return result ?? false
    }
    
    /// 获取数据库版本
    func getDatabaseVersion() async -> Int {
        let result: Int? = await read { db in
            return try? Int.fetchOne(db, sql: "PRAGMA user_version")
        }
        return result ?? 0
    }
    
    /// 设置数据库版本
    func setDatabaseVersion(_ version: Int) async {
        await write { db in
            try db.execute(sql: "PRAGMA user_version = \(version)")
        }
    }
}
