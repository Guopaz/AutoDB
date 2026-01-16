import AutoTable
import Foundation

// swiftlint:disable all
// MARK: - 结构体示例：简单用户表

@AutoTable
struct SimpleUser {
    static let databaseTableName = "simple_users"

    // 设置定义索引
    static func getIndexes() -> [[String]] {
        [
            [#propertyName(\Self.email)],                                    // 单列索引：邮箱
            [#propertyName(\Self.status), #propertyName(\Self.createdAt)],   // 复合索引：状态 + 创建时间
            [#propertyName(\Self.departmentId), #propertyName(\Self.roleId)] // 复合索引：部门 + 角色
        ]
    }

    @AutoColumn(primaryKey: true)
    var id: String = ""

    @AutoColumn()
    var name: String = ""

    @AutoColumn(notNull: true, unique: true)  // 邮箱应该是唯一的
    var email: String = ""

    @AutoColumn()
    var status: Int32 = 0

    @AutoColumn()
    var departmentId: Int = 0

    @AutoColumn(notNull: true)
    var roleId: Int = 0

    @AutoColumn()
    var createdAt: Int = 0
}

// MARK: - 类示例：复杂用户账户（继承 + Codable属性）

/// 用户配置信息（Codable模型，将作为JSON存储在数据库中）
struct UserProfile: Codable {
    var avatar: String = ""
    var nickname: String = ""
    var bio: String = ""
    var preferences: [String: String] = [:]
}

/// Swift String枚举示例
enum UserStatus: String, CaseIterable {
    case active
    case inactive
    case pending
    case suspended
}

/// Swift Int枚举示例（模拟OC枚举）
enum AccountType: Int, CaseIterable {
    case free = 0
    case premium = 1
    case enterprise = 2
    case trial = 3
}

/// 基础实体类（包含通用字段）
class BaseEntity {
    var createdAt: Int = 0
    var updatedAt: Int = 0
    var version: Int = 1

    init() {
        let now = Int(Date().timeIntervalSince1970)
        self.createdAt = now
        self.updatedAt = now
    }
}

@AutoTable
final class UserAccount: BaseEntity {
    static let databaseTableName = "user_accounts"
    
    static func getIndexes() -> [[String]] {
        [
            [#propertyName(\Self.username)],                                    // 单列索引：用户名
            [#propertyName(\Self.createdAt), #propertyName(\Self.version)],    // 复合索引：创建时间 + 版本（父类属性）
            [#propertyName(\Self.status), #propertyName(\Self.updatedAt)]      // 复合索引：状态 + 更新时间（父类属性）
        ]
    }
    
    // 配置父类属性作为数据库列
    static func getCustomColumns() -> [ColumnConfig] {
        [
            ColumnConfig(propertyName: #propertyName(\Self.createdAt), columnType: .integer, isPrimaryKey: true),
            ColumnConfig(propertyName: #propertyName(\Self.updatedAt), columnType: .integer),
            ColumnConfig(propertyName: #propertyName(\Self.version), columnType: .integer, isUnique: true)  // 版本号唯一
        ]
    }

    @AutoColumn(notNull: true, primaryKey: true)
    var userId: String = ""

    @AutoColumn(notNull: true, primaryKey: true)
    var username: String = ""

    @AutoColumn(unique: true)  // 重构后的简洁语法
    var phone: String?

    @AutoColumn(unique: true)
    var userBg: String = ""

    @AutoColumn()
    var status: Int = 0

    // 字符串枚举
    @AutoColumn(type: .text)
    var userStatus: UserStatus = .active

    // 整型枚举
    @AutoColumn(type: .integer)
    var accountType: AccountType = .free

    // Codable模型属性 - 存储为JSON字符串
    @AutoColumn()
    var profile: UserProfile = UserProfile()

    @AutoColumn()
    var optionalProfile: UserProfile?

    @AutoColumn()
    var balance: Double = 0.0
}

// MARK: - 测试函数

func testTableExample() {
    // 结构体示例
    print("🏗️ 结构体示例：SimpleUser（基础字段）")
    print("=" * 50)
    
    print("表名: \(SimpleUser.getTableName())")
    
    // 建表SQL
    print("\n🗄️ 建表SQL:")
    print(SimpleUser.createTable())
    
    // 索引SQL
    print("\n📍 索引SQL:")
    let indexSQLs = SimpleUser.createIndexes()
    if indexSQLs.isEmpty {
        print("无索引")
    } else {
        for sql in indexSQLs {
            print(sql)
        }
    }

    print("\n✅ 结构体示例测试完成\n")

    // 类示例
    print("🏢 类示例：UserAccount（包含索引和自定义列）")
    print("=" * 50)

    print("表名: \(UserAccount.getTableName())")
    
    // 建表SQL
    print("\n🗄️ 建表SQL:")
    print(UserAccount.createTable())
    
    // 索引SQL
    print("\n📍 索引SQL:")
    let accountIndexSQLs = UserAccount.createIndexes()
    if accountIndexSQLs.isEmpty {
        print("  无索引")
    } else {
        for (index, sql) in accountIndexSQLs.enumerated() {
            print("  \(index + 1). \(sql)")
        }
    }
    
    print("\n✅ 类示例测试完成\n")
}

// swiftlint:enable all
// MARK: - 主程序

func main() {
    // swiftlint:disable all
    print("🚀 AutoTable 宏系统演示")
    print("=" * 60)
    
    // 测试示例
    testTableExample()

    print("😄 AutoTable 宏系统演示完成")
    print("=" * 60)
    // swiftlint:enable all
}

// 扩展字符串，支持重复操作
extension String {
    static func * (left: String, right: Int) -> String {
        return String(repeating: left, count: right)
    }
}

// 执行主程序
main()
