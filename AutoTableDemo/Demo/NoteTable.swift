//
//  NoteTable.swift
//  AutoTableDemo
//
//  Created by 周兴 on 2026/1/7.
//

import Foundation
import AutoTable

// MARK: - NoteTable（表操作类）

/// 笔记表操作类
/// 继承 AutoDBTable 提供数据库 CRUD 操作
class NoteTable: AutoDBTable<NoteModel> {
    // MARK: - 业务查询方法
    
    /// 根据优先级查询笔记
    func selectByPriority(_ priority: Int) async -> [NoteModel] {
        let condition = QueryCondition.equal("priority", priority)
        return await selectAll(where: condition, orderBy: "createTime DESC")
    }
    
    /// 查询已完成的笔记
    func selectCompleted() async -> [NoteModel] {
        let condition = QueryCondition.equal("isCompleted", true)
        return await selectAll(where: condition, orderBy: "updateTime DESC")
    }
    
    /// 查询未完成的笔记
    func selectUncompleted() async -> [NoteModel] {
        let condition = QueryCondition.equal("isCompleted", false)
        return await selectAll(where: condition, orderBy: "priority DESC, createTime DESC")
    }
    
    /// 分页查询笔记
    func selectNotesPage(page: Int, pageSize: Int = 20) async -> (items: [NoteModel], total: Int) {
        return await selectPage(orderBy: "createTime DESC", page: page, pageSize: pageSize)
    }
    
    /// 根据标题搜索笔记
    func searchByTitle(_ keyword: String) async -> [NoteModel] {
        let condition = QueryCondition.contains("title", "%\(keyword)%")
        return await selectAll(where: condition, orderBy: "createTime DESC")
    }
}
