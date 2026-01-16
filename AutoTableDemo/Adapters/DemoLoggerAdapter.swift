//
//  DemoLoggerAdapter.swift
//  AutoTableDemo
//
//  Created by zhouxing on 2026/1/7.
//

import Foundation
import AutoTable

/// Demo 日志适配器
/// 将日志打印到控制台，带时间戳和颜色标识
public struct DemoLoggerAdapter: AutoDBLogger {
    public init() {}
    
    public func info(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        print("[\(timestamp)] ℹ️ \(message)")
    }
    
    public func error(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        print("[\(timestamp)] ❌ \(message)")
    }
}

