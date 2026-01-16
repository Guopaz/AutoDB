#if canImport(SwiftCompilerPlugin)
import SwiftCompilerPlugin
#endif
import SwiftSyntax
import SwiftSyntaxBuilder
import SwiftSyntaxMacros
import Foundation

/// 属性名宏，在编译时从KeyPath提取属性名
public struct PropertyNameMacro: ExpressionMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax,
        in context: some MacroExpansionContext
    ) throws -> ExprSyntax {
        guard let argument = node.argumentList.first?.expression else {
            throw AutoTableError.onlyApplicableToStructOrClass
        }
        
        // 提取KeyPath的属性名
        let keyPathString = argument.description.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // 从KeyPath字符串中提取属性名
        // 例如：\Self.name -> "name"
        if let dotIndex = keyPathString.lastIndex(of: ".") {
            let propertyName = String(keyPathString.suffix(from: keyPathString.index(after: dotIndex)))
            return ExprSyntax(stringLiteral: "\"\(propertyName)\"")
        }
        
        throw AutoTableError.onlyApplicableToStructOrClass
    }
}

/// 自定义列配置结构
private struct CustomColumnConfig {
    let propertyName: String
    let columnType: String
    let enumType: String? // 新增：枚举类型
    let isPrimaryKey: Bool // 新增：是否为主键
}

/// 自动表宏实现
public struct AutoTableMacro: MemberMacro, ExtensionMacro {

    // MARK: - MemberMacro Implementation

    public static func expansion(
        of node: AttributeSyntax,
        providingMembersOf declaration: some DeclGroupSyntax,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {

        // 确保是 struct 或 class
        let typeName: String
        
        if let structDecl = declaration.as(StructDeclSyntax.self) {
            typeName = structDecl.name.text
        } else if let classDecl = declaration.as(ClassDeclSyntax.self) {
            typeName = classDecl.name.text
        } else {
            return []
        }

        // 提取@Column属性
        let columnProperties = extractColumnProperties(from: declaration)

        // 只生成DDL相关的方法，移除与GRDB重复的ORM功能
        
        // 生成 extractColumns 方法
        let extractColumnsMethod = try generateExtractColumnsMethod(
            structName: typeName,
            properties: columnProperties,
            declaration: declaration
        )

        // 生成 createTable 方法
        let createTableMethod = try generateCreateTableMethod()

        // 生成 createIndexes 方法
        let createIndexesMethod = try generateCreateIndexesMethod(typeName: typeName, declaration: declaration)
        
        // 生成 getTableName 方法
        let getTableNameMethod = try generateGetTableNameMethod()
        
        // 移除 populateFromRow 和 init(row:) 方法 - 这些与GRDB的FetchableRecord重复
        // 用户应该使用GRDB的原生ORM机制

        return [
            extractColumnsMethod,
            createTableMethod,
            createIndexesMethod,
            getTableNameMethod
        ]
    }

    // MARK: - ExtensionMacro Implementation

    public static func expansion(
        of node: AttributeSyntax,
        attachedTo declaration: some DeclGroupSyntax,
        providingExtensionsOf type: some TypeSyntaxProtocol,
        conformingTo protocols: [TypeSyntax],
        in context: some MacroExpansionContext
    ) throws -> [ExtensionDeclSyntax] {

        // 处理结构体和类
        let typeName: String
        let alreadyConformsToAutoTable: Bool
        
        if let structDecl = declaration.as(StructDeclSyntax.self) {
            typeName = structDecl.name.text
            alreadyConformsToAutoTable = checkIfAlreadyConformsToAutoTable(structDecl.inheritanceClause)
        } else if let classDecl = declaration.as(ClassDeclSyntax.self) {
            typeName = classDecl.name.text
            alreadyConformsToAutoTable = checkIfAlreadyConformsToAutoTable(classDecl.inheritanceClause)
        } else {
            return []
        }

        // 只有在用户没有明确遵循AutoTable协议时才生成扩展
        if alreadyConformsToAutoTable {
            return [] // 用户已经遵循协议，不需要生成扩展
        }

        // 生成 AutoTable 协议扩展
        let autoTableExtension = try ExtensionDeclSyntax(
            """
            extension \(raw: typeName): AutoTable {
            }
            """
        )

        return [autoTableExtension]
    }

    // MARK: - Helper Methods

    /// 检查继承子句中是否已经遵循了AutoTable协议
    private static func checkIfAlreadyConformsToAutoTable(_ inheritanceClause: InheritanceClauseSyntax?) -> Bool {
        guard let inheritanceClause else { return false }
        
        for inheritedType in inheritanceClause.inheritedTypes {
            if let simpleType = inheritedType.type.as(IdentifierTypeSyntax.self) {
                if simpleType.name.text == "AutoTable" {
                    return true
                }
            }
        }
        return false
    }
    
    /// 检查是否自定义实现了getIndexes方法
    private static func checkForCustomIndexesMethod(in declaration: some DeclGroupSyntax) -> Bool {
        if let members = (declaration as? StructDeclSyntax)?.memberBlock.members ?? (declaration as? ClassDeclSyntax)?.memberBlock.members {
            for member in members {
                if let functionDecl = member.decl.as(FunctionDeclSyntax.self) {
                    if functionDecl.name.text == "getIndexes" {
                        return true
                    }
                }
            }
        }
        return false
    }
    
    /// 检查是否自定义实现了getCustomColumns方法
    private static func checkForCustomColumnsMethod(in declaration: some DeclGroupSyntax) -> Bool {
        if let members = (declaration as? StructDeclSyntax)?.memberBlock.members ?? (declaration as? ClassDeclSyntax)?.memberBlock.members {
            for member in members {
                if let functionDecl = member.decl.as(FunctionDeclSyntax.self) {
                    if functionDecl.name.text == "getCustomColumns" {
                        return true
                    }
                }
            }
        }
        return false
    }
    
    /// 检查是否自定义实现了populateCustomColumns方法
    private static func checkForCustomPopulateMethod(in declaration: some DeclGroupSyntax) -> Bool {
        if let members = (declaration as? StructDeclSyntax)?.memberBlock.members ?? (declaration as? ClassDeclSyntax)?.memberBlock.members {
            for member in members {
                if let functionDecl = member.decl.as(FunctionDeclSyntax.self) {
                    if functionDecl.name.text == "populateCustomColumns" {
                        return true
                    }
                }
            }
        }
        return false
    }
    
    /// 解析getCustomColumns方法的配置信息
    private static func parseCustomColumnsConfig(in declaration: some DeclGroupSyntax) -> [CustomColumnConfig] {
        var configs: [CustomColumnConfig] = []
        
        if let members = (declaration as? StructDeclSyntax)?.memberBlock.members ?? (declaration as? ClassDeclSyntax)?.memberBlock.members {
            for member in members {
                if let functionDecl = member.decl.as(FunctionDeclSyntax.self),
                   functionDecl.name.text == "getCustomColumns" {
                    // 分析函数体中的ColumnConfig配置
                    configs = extractColumnConfigs(from: functionDecl)
                    break
                }
            }
        }
        
        return configs
    }
    
    /// 从getCustomColumns方法体中提取ColumnConfig配置 - 使用AST解析
    private static func extractColumnConfigs(from functionDecl: FunctionDeclSyntax) -> [CustomColumnConfig] {
        var configs: [CustomColumnConfig] = []
        
        // 使用AST解析而不是正则表达式，更健壮
        guard let body = functionDecl.body else { return configs }
        
        // 查找返回语句中的数组表达式
        for statement in body.statements {
            if let returnStmt = statement.item.as(ReturnStmtSyntax.self),
               let arrayExpr = returnStmt.expression?.as(ArrayExprSyntax.self) {
                
                // 遍历数组中的每个元素（ColumnConfig调用）
                for element in arrayExpr.elements {
                    if let functionCall = element.expression.as(FunctionCallExprSyntax.self),
                       let config = parseColumnConfigFromAST(functionCall) {
                        configs.append(config)
                    }
                }
                break // 找到返回的数组就停止
            }
        }
        
        return configs
    }
    
    /// 从AST中解析ColumnConfig函数调用 - 健壮的解析方式
    private static func parseColumnConfigFromAST(_ functionCall: FunctionCallExprSyntax) -> CustomColumnConfig? {
        // 确认是ColumnConfig调用
        guard let calledExpression = functionCall.calledExpression.as(DeclReferenceExprSyntax.self),
              calledExpression.baseName.text == "ColumnConfig" else {
            return nil
        }
        
        var propertyName: String?
        var columnType: String = "text" // 默认类型
        var enumType: String? // 新增：枚举类型
        var isPrimaryKey: Bool = false // 新增：是否为主键
        
        // 解析参数列表
        for argument in functionCall.arguments {
            let label = argument.label?.text
            
            switch label {
            case "propertyName":
                // 解析 #propertyName(\Self.property) 或 #propertyName(\ClassName.property)
                if let macroCall = argument.expression.as(MacroExpansionExprSyntax.self),
                   macroCall.macroName.text == "propertyName",
                   let keyPathArg = macroCall.arguments.first?.expression.as(KeyPathExprSyntax.self) {
                    
                    // 从KeyPath中提取属性名
                    for component in keyPathArg.components {
                        if let propertyComponent = component.component.as(KeyPathPropertyComponentSyntax.self) {
                            propertyName = propertyComponent.declName.baseName.text
                            break
                        }
                    }
                }
                
            case "columnType":
                // 解析 .integer, .text 等枚举值
                if let memberAccess = argument.expression.as(MemberAccessExprSyntax.self) {
                    columnType = memberAccess.declName.baseName.text
                }
                
            case "enumType":
                // 解析枚举类型参数
                if let memberAccess = argument.expression.as(MemberAccessExprSyntax.self) {
                    enumType = memberAccess.declName.baseName.text
                }
                
            case "isPrimaryKey":
                // 解析是否为主键参数
                if let boolLiteral = argument.expression.as(BooleanLiteralExprSyntax.self) {
                    isPrimaryKey = boolLiteral.literal.text == "true"
                }
                
            case nil:
                // 无标签参数，可能是第一个propertyName参数的简写形式
                if propertyName == nil {
                    if let macroCall = argument.expression.as(MacroExpansionExprSyntax.self),
                       macroCall.macroName.text == "propertyName",
                       let keyPathArg = macroCall.arguments.first?.expression.as(KeyPathExprSyntax.self) {
                        
                        for component in keyPathArg.components {
                            if let propertyComponent = component.component.as(KeyPathPropertyComponentSyntax.self) {
                                propertyName = propertyComponent.declName.baseName.text
                                break
                            }
                        }
                    }
                }
                
            default:
                continue
            }
        }
        
        guard let propName = propertyName else {
            return nil
        }
        
        return CustomColumnConfig(
            propertyName: propName,
            columnType: columnType,
            enumType: enumType,
            isPrimaryKey: isPrimaryKey
        )
    }

    /// 提取@AutoColumn属性
    private static func extractColumnProperties(from declaration: some DeclGroupSyntax) -> [ColumnProperty] {
        var properties: [ColumnProperty] = []

        for member in declaration.memberBlock.members {
            guard let variableDecl = member.decl.as(VariableDeclSyntax.self) else { continue }

            // 是否含有 AutoColumn 属性
            guard let columnAttr: AttributeSyntax = variableDecl.attributes
                .compactMap({ $0.as(AttributeSyntax.self) })
                .first(where: {
                    if let name = $0.attributeName.as(IdentifierTypeSyntax.self)?.name.text {
                        return name == "AutoColumn"
                    }
                    return false
                }) else {
                continue
            }

            // 逐个处理绑定的变量（可能是多个 var a = 1, b = 2）
            for binding in variableDecl.bindings {
                guard let pattern = binding.pattern.as(IdentifierPatternSyntax.self) else { continue }

                let name = pattern.identifier.text
                let type = getPropertyType(from: binding) ?? "String"
                let columnInfo = parseColumnAttribute(columnAttr, propertyType: type)

                properties.append(ColumnProperty(
                    name: name,
                    swiftType: type,
                    columnInfo: columnInfo
                ))
            }
        }

        return properties
    }

    /// 获取属性的类型注解
    private static func getPropertyType(from binding: PatternBindingSyntax) -> String? {
        if let typeAnnotation = binding.typeAnnotation?.type {
            // 提取纯粹的类型名，去掉注释
            let fullType = typeAnnotation.description.trimmingCharacters(in: .whitespacesAndNewlines)
            // 如果包含注释，只取注释前的部分
            if let commentIndex = fullType.firstIndex(of: "/") {
                return String(fullType[..<commentIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return fullType
        }
        return nil
    }

    /// 解析@Column属性参数
    private static func parseColumnAttribute(_ attribute: AttributeSyntax, propertyType: String?) -> ColumnInfo {
        var columnInfo = ColumnInfo()

        // 根据属性类型自动推断SQL类型
        if let propertyType {
            columnInfo.type = inferSQLType(from: propertyType)
        }

        if let arguments = attribute.arguments?.as(LabeledExprListSyntax.self) {
            for (index, argument) in arguments.enumerated() {
                // 处理第一个无标签参数（通常是初始值）
                if argument.label == nil && index == 0 {
                    continue // 忽略初始值参数
                }
                
                guard let label = argument.label?.text else { continue }

                switch label {
                case "type":
                    // 如果显式指定了type，使用显式指定的类型
                    if let memberAccess = argument.expression.as(MemberAccessExprSyntax.self) {
                        columnInfo.type = memberAccess.declName.baseName.text
                    }
                case "enumType":
                    // 解析枚举类型参数
                    if let memberAccess = argument.expression.as(MemberAccessExprSyntax.self) {
                        let enumTypeName = memberAccess.declName.baseName.text
                        columnInfo.enumType = enumTypeName
                        // 当指定了enumType时，自动设置type为枚举类型，并根据枚举类型推断存储类型
                        columnInfo.type = "enumType"
                    }
                case "autoIncrement":
                    if let boolLiteral = argument.expression.as(BooleanLiteralExprSyntax.self) {
                        columnInfo.isAutoIncrement = boolLiteral.literal.text == "true"
                    }
                case "notNull":
                    if let boolLiteral = argument.expression.as(BooleanLiteralExprSyntax.self) {
                        columnInfo.isNotNull = boolLiteral.literal.text == "true"
                    }
                case "primaryKey":
                    if let boolLiteral = argument.expression.as(BooleanLiteralExprSyntax.self) {
                        columnInfo.isPrimaryKey = boolLiteral.literal.text == "true"
                    }
                case "unique":
                    if let boolLiteral = argument.expression.as(BooleanLiteralExprSyntax.self) {
                        columnInfo.isUnique = boolLiteral.literal.text == "true"
                    }

                case "defaultValue":
                    // 处理不同类型的默认值字面量
                    if let stringLiteral = argument.expression.as(StringLiteralExprSyntax.self) {
                        // 字符串字面量
                        let stringValue = stringLiteral.segments.description.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                        columnInfo.defaultValue = "'\(stringValue)'" // 字符串需要加引号
                    } else if let intLiteral = argument.expression.as(IntegerLiteralExprSyntax.self) {
                        // 整数字面量
                        columnInfo.defaultValue = intLiteral.literal.text
                    } else if let floatLiteral = argument.expression.as(FloatLiteralExprSyntax.self) {
                        // 浮点数字面量
                        columnInfo.defaultValue = floatLiteral.literal.text
                    } else if let boolLiteral = argument.expression.as(BooleanLiteralExprSyntax.self) {
                        // 布尔字面量转为数字
                        columnInfo.defaultValue = boolLiteral.literal.text == "true" ? "1" : "0"
                    }
                default:
                    break
                }
            }
        }

        return columnInfo
    }

    /// 根据Swift类型推断SQL类型
    private static func inferSQLType(from swiftType: String) -> String {
        // 处理可选类型：去掉?后缀
        let baseType = swiftType.hasSuffix("?") ? String(swiftType.dropLast()) : swiftType
        
        switch baseType {
        case "String":
            return "text"
        case "Int", "Int8", "Int16", "Int32", "Int64", "UInt", "UInt8", "UInt16", "UInt32", "UInt64":
            return "integer"
        case "Float", "Double":
            return "real"
        case "Bool":
            return "boolean"
        case "Data":
            return "blob"
        default:
            // 检查是否是Codable类型（包含协议后缀的复杂类型）
            if baseType.contains("Codable") || baseType.contains("&") {
                return "codableType"
            }
            // 检查是否可能是枚举类型（包含:的类型声明）
            if baseType.contains(":") {
                return "enumType"
            }
            // 对于未知类型，默认使用text
            return "text"
        }
    }

    // swiftlint:disable all
    /// 生成 extractColumns 方法
    private static func generateExtractColumnsMethod(
        structName: String,
        properties: [ColumnProperty],
        declaration: some DeclGroupSyntax
    ) throws -> DeclSyntax {

        var columnInitializations: [String] = []

        // 处理 @AutoColumn 属性
        for property in properties {
            let columnName = property.name
            let type = property.columnInfo.type ?? "text"
            let enumType = property.columnInfo.enumType
            let isAutoIncrement = property.columnInfo.isAutoIncrement
            let isNotNull = property.columnInfo.isNotNull
            let isPrimaryKey = property.columnInfo.isPrimaryKey
            let isUnique = property.columnInfo.isUnique
            let defaultValue = property.columnInfo.defaultValue

            // 生成列元数据，包含类型转换逻辑
            let columnInit: String
            if type == "enumType" && enumType != nil {
                // 枚举类型需要根据enumType推断实际存储类型
                // 在编译时直接推断类型，避免运行时switch导致的警告
                let actualSQLType: String
                switch enumType! {
                case "int", "uint", "int8", "int16", "int32", "int64":
                    actualSQLType = ".integer"
                case "string", "character":
                    actualSQLType = ".text"
                default:
                    actualSQLType = ".text" // 默认使用text
                }
                
                columnInit = """
                ColumnMetadataImpl(
                    columnName: "\(columnName)",
                    columnType: \(actualSQLType),
                    columnEnumType: .\(enumType!),
                    isAutoIncrement: \(isAutoIncrement),
                    isNotNull: \(isNotNull),
                    isPrimaryKey: \(isPrimaryKey),
                    isUnique: \(isUnique),
                    defaultValue: \(defaultValue != nil ? "\"\(defaultValue!)\"" : "nil")
                )
                """
            } else if type == "codableType" {
                // Codable类型统一用TEXT存储
                columnInit = """
                ColumnMetadataImpl(
                    columnName: "\(columnName)",
                    columnType: .text,
                    columnEnumType: nil,
                    isAutoIncrement: \(isAutoIncrement),
                    isNotNull: \(isNotNull),
                    isPrimaryKey: \(isPrimaryKey),
                    isUnique: \(isUnique),
                    defaultValue: \(defaultValue != nil ? "\"\(defaultValue!)\"" : "nil")
                )
                """
            } else {
                // 普通类型
                columnInit = """
                ColumnMetadataImpl(
                    columnName: "\(columnName)",
                    columnType: .\(type),
                    columnEnumType: nil,
                    isAutoIncrement: \(isAutoIncrement),
                    isNotNull: \(isNotNull),
                    isPrimaryKey: \(isPrimaryKey),
                    isUnique: \(isUnique),
                    defaultValue: \(defaultValue != nil ? "\"\(defaultValue!)\"" : "nil")
                )
                """
            }

            columnInitializations.append(columnInit)
        }

        // 检查是否有自定义列配置
        let hasCustomColumns = checkForCustomColumnsMethod(in: declaration)

        let methodBody: String
        if hasCustomColumns {
            methodBody = """
        static func extractColumns(from type: \(structName).Type) -> [ColumnMetadata] {
            var columns: [ColumnMetadata] = [
                \(columnInitializations.joined(separator: ",\n                "))
            ]
            
            // 添加自定义列（如父类属性等）
            let customColumns = type.getCustomColumns()
            for config in customColumns {
                let columnName = config.propertyName
                let columnType = config.columnType ?? .text  // 默认为text类型
                let columnEnumType = config.columnEnumType  // 获取枚举类型
                
                let column = ColumnMetadataImpl(
                    columnName: columnName,
                    columnType: columnType,
                    columnEnumType: columnEnumType,
                    isAutoIncrement: false,  // 自定义列不支持自增
                    isNotNull: config.isNotNull,
                    isPrimaryKey: config.isPrimaryKey,  // 支持自定义列主键
                    isUnique: config.isUnique,  // 支持自定义列唯一约束
                    defaultValue: config.defaultValue
                )
                columns.append(column)
            }
            
            return columns
        }
        """
        } else {
            methodBody = """
        static func extractColumns(from type: \(structName).Type) -> [ColumnMetadata] {
            return [
                \(columnInitializations.joined(separator: ",\n                "))
            ]
        }
        """
        }

        return DeclSyntax(stringLiteral: methodBody)
    }
    // swiftlint:enable all

    /// 生成 createTable 方法
    private static func generateCreateTableMethod() throws -> DeclSyntax {
        let methodBody = """
        static func createTable() -> String {
            return TableGenerator.generateCreateTableSQL(for: Self.self)
        }
        """

        return DeclSyntax(stringLiteral: methodBody)
    }

    /// 生成 createIndexes 方法，通过解析 compoundIndexes AST 在编译期生成真实 SQL
    private static func generateCreateIndexesMethod(typeName: String, declaration: some DeclGroupSyntax) throws -> DeclSyntax {
        
        // 检查是否自定义实现了索引方法
        let customIndexes = checkForCustomIndexesMethod(in: declaration)
        
        let methodBody: String
        if customIndexes {
            // 检查是否有自定义列配置
            let hasCustomColumns = checkForCustomColumnsMethod(in: declaration)
            
            // 使用自定义的索引方法，智能生成单列和复合索引
            methodBody = """
static func createIndexes() -> [String] {
    let tableName = Self.getTableName()
    var indexSQLs: [String] = []
    
    \(hasCustomColumns ? """
    // 建立属性名到列名的映射（仅用于自定义列）
    var propertyToColumnMap: [String: String] = [:]
    let customConfigs = Self.getCustomColumns()
    for config in customConfigs {
        propertyToColumnMap[config.propertyName] = config.propertyName
    }
    """ : "// 没有自定义列配置")
    
    // 获取所有索引定义
    let indexes = Self.getIndexes()
    
    for propertyNames in indexes {
        if propertyNames.count == 1 {
            // 单列索引
            let propertyName = propertyNames[0]
            \(hasCustomColumns ? "let columnName = propertyToColumnMap[propertyName] ?? propertyName" : "let columnName = propertyName")
            let indexName = "idx_\\(tableName)_\\(propertyName)"
            let sql = "CREATE INDEX IF NOT EXISTS \\"\\(indexName)\\" ON \\"\\(tableName)\\"(\\"\\(columnName)\\\")"
            indexSQLs.append(sql)
        } else if propertyNames.count > 1 {
            // 复合索引：使用字段名组合命名，语义化且不受顺序影响
            let columnNames = propertyNames.map { propertyName in
                \(hasCustomColumns ? "return propertyToColumnMap[propertyName] ?? propertyName" : "return propertyName")
            }
            let quotedCols = columnNames.map { "\\"\\($0)\\"" }.joined(separator: ",")
            // 使用下划线连接字段名，生成语义化的索引名
            let indexName = "idx_\\(tableName)_\\(propertyNames.joined(separator: "_"))"
            let sql = "CREATE INDEX IF NOT EXISTS \\"\\(indexName)\\" ON \\"\\(tableName)\\"(\\(quotedCols))"
            indexSQLs.append(sql)
        }
    }
    
    return indexSQLs
}
"""
        } else {
            // 没有自定义索引方法，返回空数组
            methodBody = """
static func createIndexes() -> [String] {
    return []
}
"""
        }
        return DeclSyntax(stringLiteral: methodBody)
    }

    /// 生成 getTableName 方法
    private static func generateGetTableNameMethod() throws -> DeclSyntax {
        let methodBody = """
        static func getTableName() -> String {
            return Self.databaseTableName
        }
        """

        return DeclSyntax(stringLiteral: methodBody)
    }
}

// MARK: - 注意：@Column 是属性包装器，不是宏

// MARK: - 数据结构

struct ColumnProperty {
    let name: String
    let swiftType: String
    let columnInfo: ColumnInfo
}

struct ColumnInfo {
    var type: String?
    var enumType: String? // 新增：存储枚举类型
    var isAutoIncrement: Bool = false
    var isNotNull: Bool = false
    var isPrimaryKey: Bool = false // 新增：是否为主键
    var isUnique: Bool = false // 新增：是否为唯一
    var defaultValue: String?
}

// MARK: - 错误定义

enum AutoTableError: Error, CustomStringConvertible {
    case onlyApplicableToStructOrClass

    var description: String {
        switch self {
        case .onlyApplicableToStructOrClass:
            return "@AutoTable can only be applied to struct or class declarations"
        }
    }
}

// MARK: - 编译器插件

@main
struct AutoTablePlugin: CompilerPlugin {
    let providingMacros: [Macro.Type] = [
        AutoTableMacro.self,
        PropertyNameMacro.self,
        AutoColumnMacro.self
         ]
 }

// MARK: - AutoColumnMacro 实现

/// AutoColumn宏实现，用于收集列元数据
public struct AutoColumnMacro: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax,
        providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        // PeerMacro不需要生成额外的代码，只需要收集元数据
        // 实际的代码生成在AutoTableMacro的providingMembersOf中处理
        return []
    }
}
