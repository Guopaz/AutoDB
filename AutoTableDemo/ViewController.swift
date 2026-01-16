//
//  ViewController.swift
//  AutoTableDemo
//
//  Created by 周兴 on 2026/1/7.
//

import UIKit
import AutoTable

class ViewController: UIViewController {
    
    // MARK: - UI 组件
    
    private let scrollView = UIScrollView()
    private let contentView = UIView()
    private let titleLabel = UILabel()
    private let resultTextView = UITextView()
    
    // 按钮容器
    private let buttonStackView = UIStackView()
    
    // MARK: - 生命周期
    
    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        
        // 延迟执行，确保数据库初始化完成
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.appendLog("✅ AutoTable Demo 初始化完成\n\n请点击下方按钮测试数据库操作")
        }
        
        // 打印沙盒路径
        print("沙盒路径: \(NSHomeDirectory())")
    }
    
    // MARK: - 数据库操作
    
    /// 插入测试数据
    @objc private func insertTestData() {
        Task {
            appendLog("开始插入测试数据...")
            
            guard let table = await NoteTable.current else {
                appendLog("❌ 表初始化失败\n")
                return
            }
            
            // 插入3条测试笔记
            let notes = [
                NoteModel(title: "学习 Swift", content: "学习 Swift 最新特性和语法", priority: 2),
                NoteModel(title: "购物清单", content: "买苹果、香蕉、牛奶", priority: 1),
                NoteModel(title: "周末计划", content: "看电影、健身、读书", priority: 0)
            ]
            
            for note in notes {
                let result = await table.insert(note)
                if result {
                    appendLog("✅ 插入笔记: \(note.title)")
                } else {
                    appendLog("❌ 插入失败: \(note.title)")
                }
            }
            
            appendLog("✅ 插入完成，共 \(notes.count) 条数据\n")
        }
    }
    
    /// 查询所有笔记
    @objc private func queryAllNotes() {
        Task {
            appendLog("开始查询所有笔记...")
            
            guard let table = await NoteTable.current else {
                appendLog("❌ 表初始化失败\n")
                return
            }
            
            let notes = await table.selectAll()
            
            if notes.isEmpty {
                appendLog("📭 没有找到任何笔记\n")
            } else {
                appendLog("📋 找到 \(notes.count) 条笔记:")
                for (index, note) in notes.enumerated() {
                    appendLog("  \(index + 1). [\(note.priorityDescription)] \(note.title)")
                    appendLog("     内容: \(note.content)")
                    appendLog("     创建: \(note.formattedCreateTime)")
                }
                appendLog("")
            }
        }
    }
    
    /// 查询单条笔记
    @objc private func querySingleNote() {
        Task {
            appendLog("查询单条笔记...")
            
            guard let table = await NoteTable.current else {
                appendLog("❌ 表初始化失败\n")
                return
            }
            
            let allNotes = await table.selectAll()
            
            guard let firstNote = allNotes.first else {
                appendLog("❌ 没有可查询的笔记，请先插入数据\n")
                return
            }
            
            let condition = QueryCondition.equal("noteId", firstNote.noteId)
            let notes = await table.selectAll(where: condition)
            
            if let note = notes.first {
                appendLog("✅ 查询成功:")
                appendLog("   ID: \(note.noteId)")
                appendLog("   标题: \(note.title)")
                appendLog("   内容: \(note.content)")
                appendLog("   优先级: \(note.priorityDescription)")
                appendLog("   创建时间: \(note.formattedCreateTime)\n")
            } else {
                appendLog("❌ 查询失败\n")
            }
        }
    }
    
    /// 更新笔记
    @objc private func updateNote() {
        Task {
            appendLog("开始更新笔记...")
            
            guard let table = await NoteTable.current else {
                appendLog("❌ 表初始化失败\n")
                return
            }
            
            let allNotes = await table.selectAll()
            
            guard let note = allNotes.first else {
                appendLog("❌ 没有可更新的笔记，请先插入数据\n")
                return
            }
            
            // 更新内容
            note.title = "\(note.title) [已更新]"
            note.content = "\(note.content)\n\n更新于: \(Date())"
            note.updateTime = Int(Date().timeIntervalSince1970)
            note.isCompleted = true
            
            // 使用 save 方法，会根据主键（noteId）自动判断是插入还是更新
            let result = await table.save(note)
            if result {
                appendLog("✅ 更新成功: \(note.title)\n")
            } else {
                appendLog("❌ 更新失败\n")
            }
        }
    }
    
    /// 删除笔记
    @objc private func deleteNote() {
        Task {
            appendLog("开始删除笔记...")
            
            guard let table = await NoteTable.current else {
                appendLog("❌ 表初始化失败\n")
                return
            }
            
            let allNotes = await table.selectAll()
            
            guard let firstNote = allNotes.first else {
                appendLog("❌ 没有可删除的笔记\n")
                return
            }
            
            let condition = QueryCondition.equal("noteId", firstNote.noteId)
            let deletedCount = await table.deleteBatch(where: condition)
            
            if deletedCount > 0 {
                appendLog("✅ 删除成功: \(firstNote.title)\n")
            } else {
                appendLog("❌ 删除失败\n")
            }
        }
    }
    
    /// 清空所有数据
    @objc private func deleteAllNotes() {
        Task {
            appendLog("开始清空所有笔记...")
            
            guard let table = await NoteTable.current else {
                appendLog("❌ 表初始化失败\n")
                return
            }
            
            let allNotes = await table.selectAll()
            let count = allNotes.count
            
            // 使用批量删除
            let success = await table.deleteAll()
            
            appendLog("✅ 清空完成，删除 \(success ? "成功" : "失败")（预期 \(count) 条）\n")
        }
    }
    
    /// 切换用户
    @objc private func switchUser() {
        let provider = DemoUserProvider.shared
        let currentUserId = provider.userId
        
        // 切换用户
        if currentUserId.contains("001") {
            provider.switchToUser2()
        } else {
            provider.switchToUser1()
        }
        
        clearLog()
        appendLog("🔄 用户已切换")
        appendLog("当前用户: \(provider.userId)")
        appendLog("用户身份: \(provider.identity)\n")
        appendLog("💡 提示: 不同用户的数据是隔离的，请尝试插入和查询数据\n")
        
        // 重新初始化数据库
        Task {
            let success = await AutoDB.shared.initDB(
                for: provider.userId,
                identity: provider.identity,
                passphrase: nil
            )
            
            if success {
                appendLog("✅ 数据库初始化成功\n")
            } else {
                appendLog("❌ 数据库初始化失败\n")
            }
        }
    }
    
    // MARK: - UI 设置
    
    private func setupUI() {
        view.backgroundColor = .systemBackground
        title = "AutoTable Demo"
        
        // 配置 ScrollView
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)
        
        contentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentView)
        
        // 配置标题
        titleLabel.text = "AutoTable 数据库操作示例"
        titleLabel.font = .boldSystemFont(ofSize: 20)
        titleLabel.textAlignment = .center
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(titleLabel)
        
        // 配置结果显示
        resultTextView.backgroundColor = .systemGray6
        resultTextView.layer.cornerRadius = 8
        resultTextView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        resultTextView.isEditable = false
        resultTextView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(resultTextView)
        
        // 配置按钮容器
        buttonStackView.axis = .vertical
        buttonStackView.spacing = 12
        buttonStackView.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(buttonStackView)
        
        // 添加操作按钮
        addButton(title: "➕ 插入测试数据", action: #selector(insertTestData))
        addButton(title: "📋 查询所有笔记", action: #selector(queryAllNotes))
        addButton(title: "🔍 查询单条笔记", action: #selector(querySingleNote))
        addButton(title: "✏️ 更新笔记", action: #selector(updateNote))
        addButton(title: "🗑️ 删除笔记", action: #selector(deleteNote))
        addButton(title: "🧹 清空所有数据", action: #selector(deleteAllNotes))
        addButton(title: "👥 切换用户", action: #selector(switchUser))
        
        // 布局约束
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            
            contentView.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentView.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            contentView.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor),
            contentView.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
            
            titleLabel.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            
            resultTextView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 20),
            resultTextView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            resultTextView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            resultTextView.heightAnchor.constraint(equalToConstant: 200),
            
            buttonStackView.topAnchor.constraint(equalTo: resultTextView.bottomAnchor, constant: 20),
            buttonStackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            buttonStackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            buttonStackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -20)
        ])
    }
    
    private func addButton(title: String, action: Selector) {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.backgroundColor = .systemBlue
        button.setTitleColor(.white, for: .normal)
        button.layer.cornerRadius = 8
        button.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        button.addTarget(self, action: action, for: .touchUpInside)
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        buttonStackView.addArrangedSubview(button)
    }
    
    // MARK: - 日志输出
    
    private func appendLog(_ message: String) {
        let timestamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let logMessage = "[\(timestamp)] \(message)\n"
        resultTextView.text += logMessage
        
        // 自动滚动到底部
        let range = NSRange(location: resultTextView.text.count, length: 0)
        resultTextView.scrollRangeToVisible(range)
    }
    
    private func clearLog() {
        resultTextView.text = ""
    }
}

