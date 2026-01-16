//
//  AutoDBUserProvider.swift
//  KZBasic
//
//  Created by 周兴 on 2025/1/7.
//

import Foundation

/// 用户信息提供者协议
/// 用于解耦 AutoDB 对 UserConfig 的直接依赖
public protocol AutoDBUserProvider {
    /// 用户ID
    var userId: String { get }
    /// 用户身份标识
    var identity: Int { get }
    /// 用户是否已登录
    var isLoggedIn: Bool { get }
}

/// 默认用户信息提供者（使用默认用户，允许在未登录状态下使用数据库）
public struct DefaultAutoDBUserProvider: AutoDBUserProvider {
    public init() {}
    
    /// 默认用户ID，用于未配置 provider 的场景
    public var userId: String { "default_user" }
    
    /// 默认身份标识
    public var identity: Int { 0 }
    
    /// 默认为已登录状态，允许创建数据库
    /// 注意：这不代表真实的用户登录状态，仅表示允许使用数据库
    public var isLoggedIn: Bool { true }
}

/// 全局用户信息管理器
public struct AutoDBUser {
    /// 用户信息提供者
    /// 
    /// **默认行为**：使用 `DefaultAutoDBUserProvider`，返回默认用户信息
    /// - userId: "default_user"
    /// - identity: 0
    /// - isLoggedIn: true
    /// 
    /// **推荐配置**：在 AppDelegate 中配置为 `UserConfigAdapter()`
    /// ```swift
    /// AutoDBUser.provider = UserConfigAdapter()
    /// ```
    /// 
    /// **自定义配置**：实现 `AutoDBUserProvider` 协议
    /// ```swift
    /// struct MyProvider: AutoDBUserProvider {
    ///     var userId: String { ... }
    ///     var identity: Int { ... }
    ///     var isLoggedIn: Bool { ... }
    /// }
    /// AutoDBUser.provider = MyProvider()
    /// ```
    public static var provider: AutoDBUserProvider = DefaultAutoDBUserProvider()
    
    /// 为测试设置临时用户提供者
    /// - Parameters:
    ///   - userId: 测试用户ID
    ///   - identity: 测试用户身份
    ///   - isLoggedIn: 测试登录状态
    public static func setTestProvider(userId: String, identity: Int = 0, isLoggedIn: Bool = true) {
        provider = TestAutoDBUserProvider(userId: userId, identity: identity, isLoggedIn: isLoggedIn)
    }
    
    /// 重置为默认提供者
    public static func resetToDefault() {
        provider = DefaultAutoDBUserProvider()
    }
}

/// 测试用的用户信息提供者（内部使用）
fileprivate struct TestAutoDBUserProvider: AutoDBUserProvider {
    let userId: String
    let identity: Int
    let isLoggedIn: Bool
}

