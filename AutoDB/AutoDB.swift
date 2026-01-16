//
//  AutoDB.swift
//  KZBasic
//
//  Created by 周兴 on 2025/6/24.
//

import Foundation
import GRDB

// MARK: - 数据库名称枚举
/// 数据库名称命名空间
/// 提供预定义的数据库名称，业务方可以扩展自己的名称
public struct AutoDBName {
    /// 数据库名称（原始值）
    public let rawValue: String
    
    /// 数据库文件名
    public var fileName: String {
        return "\(rawValue).db"
    }
    
    /// 自定义初始化
    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }
    
    // MARK: - 预定义数据库名称
    
    /// 通用数据库（默认）
    public static let common = AutoDBName("common")
    
    // 业务方可以在 extension 中添加自己的数据库名称：
    // extension AutoDBName {
    //     static let user = AutoDBName("user")
    //     static let cache = AutoDBName("cache")
    // }
}

// MARK: - 便捷协议支持

extension AutoDBName: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self.init(value)
    }
}

extension AutoDBName: Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawValue)
    }
    
    public static func == (lhs: AutoDBName, rhs: AutoDBName) -> Bool {
        return lhs.rawValue == rhs.rawValue
    }
}

extension AutoDBName: CustomStringConvertible {
    public var description: String {
        return rawValue
    }
}

// MARK: - AutoDB（精简版全局数据库管理器）
/// 用来管理多用户的数据库隔离，核心功能：
/// 1. 用户数据库隔离和切换
/// 2. 多数据库自动创建和管理
/// 3. 表实例统一获取接口
public actor AutoDB {
    // 单例
    public static let shared = AutoDB()
    
    // MARK: - 内部状态
    
    // 用户数据库管理：[userKey: [dbName: manager]]
    private var userDatabases: [String: [AutoDBName: AutoDBManager]] = [:]
    private var currentUserId: String?
    
    // 🔒 初始化任务跟踪（防止重复初始化）
    private var initializingTasks: [String: Task<Bool, Never>] = [:]
    
    // 🔒 全局表实例缓存（替代独立的StaticTableCache actor）
    private var globalTableCache: [String: Any] = [:]
    
    private init() {}
    
    /// 为当前用户初始化数据库（根据AutoDBName枚举自动创建所有数据库）
    /// 内部会自动处理缓存逻辑，如果已存在则直接切换，不存在则创建
    /// - Parameters:
    ///   - userId: 用户ID
    ///   - identity: 身份ID，用于区分同一用户的不同身份（如游客、正式用户等）
    ///   - passphrase: 可选的加密密码
    /// - Returns: 是否初始化成功
    @discardableResult
    public func initDB(for userId: String, identity: Int = 0, passphrase: String? = nil) async -> Bool {
        let startTime = Date().timeIntervalSince1970
        let userKey = "\(userId)_\(identity)"

        // 🚀 智能缓存逻辑：如果已缓存则直接切换，否则创建新的
        if userDatabases[userKey] != nil {
            currentUserId = userKey
            AutoDBLog.logger.info("AutoDB 使用缓存的数据库: \(userKey)")
            return true
        }
        
        // 初始化用户的数据库字典（空的，按需懒加载创建）
        userDatabases[userKey] = [:]
        currentUserId = userKey

        let endTime = Date().timeIntervalSince1970
        let duration = Int((endTime - startTime) * 1000)
        AutoDBLog.logger.info("AutoDB 用户数据库初始化完成: \(userKey)，数据库将按需懒加载，耗时：\(duration)")
        return true
    }
    
    /// 获取当前用户的指定数据库管理器（懒加载，按需创建）
    func currentManager(for dbName: AutoDBName) async -> AutoDBManager? {
        guard let userId = currentUserId else { return nil }
        
        // 如果数据库管理器已存在，直接返回
        if let manager = userDatabases[userId]?[dbName] {
            return manager
        }
        
        // 懒加载：按需创建数据库管理器
        return await createDatabaseManager(for: userId, dbName: dbName)
    }
    
    /// 为指定用户创建数据库管理器（内部方法）
    private func createDatabaseManager(for userKey: String, dbName: AutoDBName) async -> AutoDBManager? {
        // 解析 userKey 获取 userId 和 identity
        // userKey 格式: "{userId}_{identity}"，其中 userId 可能包含下划线
        // 从右边找最后一个下划线
        guard let lastUnderscoreIndex = userKey.lastIndex(of: "_") else {
            AutoDBLog.logger.error("AutoDB 无法解析 userKey: \(userKey)")
            return nil
        }
        
        let userId = String(userKey[..<lastUnderscoreIndex])
        let identityString = String(userKey[userKey.index(after: lastUnderscoreIndex)...])
        
        guard let identity = Int(identityString) else {
            AutoDBLog.logger.error("AutoDB 无法解析 userKey: \(userKey)")
            return nil
        }
        
        // 创建数据库路径
        let dbPath = getDatabasePath(for: userId, identity: identity, dbName: dbName)
        
        // 创建数据库管理器
        let manager = AutoDBManager(dbName: dbName, dbPath: dbPath)
        
        guard let manager else {
            AutoDBLog.logger.error("AutoDB 懒加载创建数据库失败: \(userKey) - \(dbName.rawValue)")
            return nil
        }
        
        // 缓存数据库管理器
        if userDatabases[userKey] == nil {
            userDatabases[userKey] = [:]
        }
        userDatabases[userKey]?[dbName] = manager
        
        AutoDBLog.logger.info("AutoDB 懒加载创建数据库成功: \(userKey) - \(dbName.rawValue) -> \(dbPath)")
        return manager
    }
    
    /// 删除指定用户的数据库文件并移除缓存
    public func deleteDBAndRemoveCache(for userId: String, identity: Int = 0) {
        let userKey = "\(userId)_\(identity)"
        
        // 🗂️ 先删除数据库文件（扫描目录中的所有 .db 文件）
        var deletedFiles: [String] = []
        let userDBDirectory = getDatabaseDirectory(for: userId, identity: identity)
        
        if let enumerator = FileManager.default.enumerator(atPath: userDBDirectory) {
            while let file = enumerator.nextObject() as? String {
                if file.hasSuffix(".db") {
                    let fullPath = (userDBDirectory as NSString).appendingPathComponent(file)
                    do {
                        try FileManager.default.removeItem(atPath: fullPath)
                        deletedFiles.append(file)
                        AutoDBLog.logger.info("AutoDB 删除数据库文件成功: \(fullPath)")
                    } catch {
                        AutoDBLog.logger.error("AutoDB 删除数据库文件失败: \(fullPath), 错误: \(error)")
                    }
                }
            }
        }
        
        // 🔄 清理内存缓存
        userDatabases.removeValue(forKey: userKey)
        
        // 🔒 清理初始化任务
        initializingTasks.removeValue(forKey: userKey)
        
        // 🧹 清理相关的全局表缓存
        let keysToRemove = globalTableCache.keys.filter { $0.hasPrefix("\(userKey)_") }
        for key in keysToRemove {
            globalTableCache.removeValue(forKey: key)
        }
        
        // 如果移除的是当前用户，清空当前用户ID
        if currentUserId == userKey {
            currentUserId = nil
        }
        
        AutoDBLog.logger.info("AutoDB 完成删除用户数据库和缓存: \(userKey), 删除文件: \(deletedFiles)")
    }
    
    /// 清理所有数据库缓存
    public func clearAllCache() {
        userDatabases.removeAll()
        currentUserId = nil
        
        // 🔒 清理所有初始化任务
        initializingTasks.removeAll()
        
        AutoDBLog.logger.info("AutoDB 清理所有数据库缓存")
    }
    
    /// 🚀 用户切换时的完整清理（推荐在用户登出/切换时调用）
    public func userSwitchCleanup() {
        // 清理AutoDB缓存
        clearAllCache()
        
        // 清理全局表缓存
        clearGlobalTableCache()
        
        AutoDBLog.logger.info("AutoDB 用户切换清理完成")
    }
    
    // MARK: - 全局表缓存管理（替代StaticTableCache）
    
    /// 获取缓存的表实例
    public func getCachedTable<T>(key: String, type: T.Type) -> T? {
        return globalTableCache[key] as? T
    }
    
    /// 缓存表实例
    public func setCachedTable<T>(key: String, table: T) {
        globalTableCache[key] = table
    }
    
    /// 移除指定的表缓存
    public func removeCachedTable(key: String) {
        globalTableCache.removeValue(forKey: key)
    }
    
    /// 清理全局表缓存
    public func clearGlobalTableCache() {
        globalTableCache.removeAll()
        AutoDBLog.logger.info("AutoDB 清理全局表缓存")
    }
    
    /// 获取所有数据库信息
    public func getAllDatabaseInfo() async -> [String: [String: (name: String, path: String, version: Int)]] {
        var result: [String: [String: (name: String, path: String, version: Int)]] = [:]
        
        for (userKey, managers) in userDatabases {
            var userDBInfo: [String: (name: String, path: String, version: Int)] = [:]
            for (dbName, manager) in managers {
                let info = await manager.getDatabaseInfo()
                userDBInfo[dbName.rawValue] = info
            }
            result[userKey] = userDBInfo
        }
        
        return result
    }
    
    /// 🚀 确保当前用户数据库已初始化（懒加载方式 + 线程安全）
    /// 内部会自动获取当前用户信息并初始化数据库，如果已存在则直接返回
    /// 使用Task机制防止多线程重复初始化同一用户数据库
    /// - Parameters:
    ///   - passphrase: 可选的加密密码
    /// - Returns: 是否初始化成功
    @discardableResult
    public func ensureCurrentDB(passphrase: String? = nil) async -> Bool {
        // 获取当前用户信息
        let userId = AutoDBUser.provider.userId
        let identity = AutoDBUser.provider.identity
        
        // 检查用户是否已登录
        guard !userId.isEmpty, AutoDBUser.provider.isLoggedIn else {
            AutoDBLog.logger.info("AutoDB 用户未登录，无法初始化数据库")
            return false
        }
        
        let userKey = "\(userId)_\(identity)"
        
        // 🚀 智能缓存逻辑：如果已缓存则直接切换，否则创建新的
        if userDatabases[userKey] != nil {
            currentUserId = userKey
            AutoDBLog.logger.info("AutoDB 懒加载：使用缓存的数据库: \(userKey)")
            return true
        }
        
        // 🔒 并发控制：检查是否有正在进行的初始化任务
        if let existingTask = initializingTasks[userKey] {
            AutoDBLog.logger.info("AutoDB 懒加载：用户 \(userKey) 正在初始化中，等待完成...")
            return await existingTask.value
        }
        
        // 创建新的初始化任务
        let initTask = Task<Bool, Never> {
            // 再次检查缓存（双重检查锁定模式）
            if userDatabases[userKey] != nil {
                currentUserId = userKey
                AutoDBLog.logger.info("AutoDB 懒加载：任务中发现缓存: \(userKey)")
                return true
            }
            
            // 执行实际初始化
            AutoDBLog.logger.info("AutoDB 懒加载：开始初始化用户数据库: \(userKey)")
            let success = await initDB(for: userId, identity: identity, passphrase: passphrase)
            AutoDBLog.logger.info("AutoDB 懒加载：初始化完成 \(userKey), 结果: \(success)")
            return success
        }
        
        // 缓存任务
        initializingTasks[userKey] = initTask
        
        // 等待任务完成
        let result = await initTask.value
        
        // 清理任务缓存
        initializingTasks.removeValue(forKey: userKey)
        
        return result
    }
    
    // MARK: - 私有方法
    
    /// 生成数据库文件路径
    /// 新的命名格式：{userId}_{identity}_{dbName}.db
    /// 示例：123_0_common.db
    /// 获取用户数据库目录
    private func getDatabaseDirectory(for userId: String, identity: Int) -> String {
        let documentsPath = NSSearchPathForDirectoriesInDomains(.documentDirectory, .userDomainMask, true).first
            ?? NSTemporaryDirectory()
        let databaseDir = documentsPath.appendingFormat("/Database")
        
        // 确保 Database 目录存在
        try? FileManager.default.createDirectory(atPath: databaseDir, withIntermediateDirectories: true, attributes: nil)
        
        return databaseDir
    }
    
    private func getDatabasePath(for userId: String, identity: Int, dbName: AutoDBName) -> String {
        let databaseDir = getDatabaseDirectory(for: userId, identity: identity)
        
        // 新的文件命名格式：userId_identity_dbName.db
        let fileName = "\(userId)_\(identity)_\(dbName.rawValue).db"
        return databaseDir.appendingFormat("/%@", fileName)
    }
}

// MARK: - 便捷访问方法
public extension AutoDB {
    /// 执行读操作（默认在 common 数据库）
    @discardableResult
    func read<T>(_ operation: @Sendable @escaping (Database) throws -> T?) async -> T? {
        guard let manager = await currentManager(for: .common) else {
            AutoDBLog.logger.error("AutoDB 错误：当前没有活跃的数据库管理器")
            return nil
        }
        return await manager.read(operation)
    }
    
    /// 执行写操作（默认在 common 数据库）
    @discardableResult
    func write<T>(_ operation: @Sendable @escaping (Database) throws -> T) async -> T? {
        guard let manager = await currentManager(for: .common) else {
            AutoDBLog.logger.error("AutoDB 错误：当前没有活跃的数据库管理器")
            return nil
        }
        return await manager.write(operation)
    }
    
    /// 重建指定数据库的连接池（用于 schema 升级后刷新）
    func rebuildDatabasePool(for dbName: AutoDBName) async throws {
        guard let currentUserKey = currentUserId,
              let manager = userDatabases[currentUserKey]?[dbName] else {
            AutoDBLog.logger.error("AutoDB 错误：无法找到数据库管理器进行重建")
            return
        }
        
        try await manager.rebuildDatabasePool()
        
        // 清理全局表缓存
        globalTableCache.removeAll()
        AutoDBLog.logger.info("AutoDB 已重建数据库连接池并清理全局缓存: \(dbName.rawValue)")
    }
}
