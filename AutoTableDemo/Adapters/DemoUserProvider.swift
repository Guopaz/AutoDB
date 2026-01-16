//
//  DemoUserProvider.swift
//  AutoTableDemo
//
//  Created by zhouxing on 2026/1/7.
//

import Foundation
import AutoTable

/// Demo 用户信息提供者
/// 用于演示多用户数据库隔离功能
public class DemoUserProvider: AutoDBUserProvider {
    // 单例
    public static let shared = DemoUserProvider()
    
    private init() {}
    
    // 当前用户ID（可通过 UI 切换）
    private var currentUserId: String = "1234"
    private var currentIdentity: Int = 1
    private var loggedIn: Bool = true
    
    
    // 下面三个方法业务方提供即可
    public var userId: String {
        return currentUserId
    }
    
    public var identity: Int {
        return currentIdentity
    }
    
    public var isLoggedIn: Bool {
        return loggedIn
    }
    
    
    // MARK: - 用于 Demo 的用户切换方法
    
    /// 切换到用户 1
    public func switchToUser1() {
        currentUserId = "1234"
        currentIdentity = 1
        loggedIn = true
        print("✅ 已切换到用户1: \(currentUserId)")
    }
    
    /// 切换到用户 2
    public func switchToUser2() {
        currentUserId = "5678"
        currentIdentity = 2
        loggedIn = true
        print("✅ 已切换到用户2: \(currentUserId)")
    }
    
    /// 退出登录
    public func logout() {
        loggedIn = false
        print("✅ 用户已退出登录")
    }
}

