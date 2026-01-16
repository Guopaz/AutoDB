//
//  AutoDBLogger.swift
//  AutoTable
//
//  Created by zhouxing on 2025/1/7.
//

import Foundation

/// AutoDB 日志协议
/// 允许外部自定义日志实现
public protocol AutoDBLogger {
    /// 记录信息日志
    /// - Parameter message: 日志消息
    func info(_ message: String)
    
    /// 记录错误日志
    /// - Parameter message: 错误消息
    func error(_ message: String)
}

/// 默认的控制台日志实现
public struct DefaultAutoDBLogger: AutoDBLogger {
    public init() {}
    
    public func info(_ message: String) {
        print("[AutoDB] ℹ️ \(message)")
    }
    
    public func error(_ message: String) {
        print("[AutoDB] ❌ \(message)")
    }
}

/// 全局日志管理器
public struct AutoDBLog {
    /// 当前使用的日志实现
    /// 默认使用控制台日志，可以在应用启动时替换为自定义实现
    public static var logger: AutoDBLogger = DefaultAutoDBLogger()
}

