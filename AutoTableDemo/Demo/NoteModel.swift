//
//  NoteModel.swift
//  AutoTableDemo
//
//  Created by zhouxing on 2026/1/7.
//

import Foundation
import GRDB
import AutoTable

/// 笔记模型
/// 演示 AutoTable 的基本使用
@AutoTable
class NoteModel: FetchableRecord, PersistableRecord, Codable {
    // MARK: - 表配置
    
    /// 指定数据库表名
    static var databaseTableName: String {
        "notes"
    }
    
    /// 配置索引
    static func getIndexes() -> [[String]] {
        [
            [#propertyName(\Self.createTime)],  // 单列索引：创建时间
//            [#propertyName(\Self.updateTime)],  // 索引升级测试：可打开测试索引升级
            [#propertyName(\Self.priority), #propertyName(\Self.createTime)]  // 复合索引：优先级+创建时间
        ]
    }
    
    /// 可以自定义列信息，如将父类属性作为列信息
//    static func getCustomColumns() -> [ColumnConfig] {
//        [
//            ColumnConfig(propertyName: #propertyName(\Self.createdAt)),
//            ColumnConfig(propertyName: #propertyName(\Self.version), isPrimaryKey: true)
//        ]
//    }
    
    // MARK: - 属性定义
    
    /// 笔记ID（主键）
    @AutoColumn(primaryKey: true)
    var noteId: String = ""
    
    /// 笔记标题
    @AutoColumn(notNull: true)
    var title: String = ""
    
    /// 笔记内容
    @AutoColumn()
    var content: String = ""
    
    /// 升级测试：可打开注释测试数据库字段升级（注意非空属性需要给默认值，不然可能出现数据库解析错误）
//    @AutoColumn(defaultValue: "")
//    var contentV2: String = ""
    
    /// 创建时间戳
    @AutoColumn()
    var createTime: Int = 0
    
    /// 更新时间戳
    @AutoColumn()
    var updateTime: Int = 0
    
    /// 是否已完成
    @AutoColumn()
    var isCompleted: Bool = false
    
    /// 优先级（0-低，1-中，2-高）
    @AutoColumn()
    var priority: Int = 0
    
    
    /// 便捷初始化
    convenience init(title: String, content: String, priority: Int = 0) {
        self.init()
        self.noteId = UUID().uuidString
        self.title = title
        self.content = content
        self.priority = priority
        let timestamp = Int(Date().timeIntervalSince1970)
        self.createTime = timestamp
        self.updateTime = timestamp
    }
    
}





// MARK: - NoteModel 扩展（辅助方法）

extension NoteModel {
    /// 格式化创建时间
    var formattedCreateTime: String {
        let date = Date(timeIntervalSince1970: TimeInterval(createTime))
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
    
    /// 格式化更新时间
    var formattedUpdateTime: String {
        let date = Date(timeIntervalSince1970: TimeInterval(updateTime))
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }
    
    /// 优先级描述
    var priorityDescription: String {
        switch priority {
        case 0:
            return "低"
        case 1:
            return "中"
        case 2:
            return "高"
        default:
            return "未知"
        }
    }
}
