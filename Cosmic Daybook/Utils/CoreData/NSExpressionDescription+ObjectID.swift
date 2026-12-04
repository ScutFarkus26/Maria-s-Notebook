import CoreData

nonisolated extension NSExpressionDescription {
    /// A dictionary fetch's column that holds each row's object ID, so a
    /// narrow read can still find the row later (`context.object(with:)`).
    static func objectIDColumn(named name: String = "objectID") -> NSExpressionDescription {
        let column = NSExpressionDescription()
        column.name = name
        column.expression = NSExpression.expressionForEvaluatedObject()
        column.expressionResultType = .objectIDAttributeType
        return column
    }
}
