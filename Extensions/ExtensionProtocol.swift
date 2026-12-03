import Foundation

struct ReadOnlyDocumentSnapshot { let document: StudioDocument }
enum DocumentCommand { case changeElementType(UUID, ElementType) }
protocol DocumentReadAPI { func snapshot() -> ReadOnlyDocumentSnapshot }
protocol DocumentCommandAPI { func proposedCommands(for snapshot: ReadOnlyDocumentSnapshot) throws -> [DocumentCommand] }
protocol StudioExtension: DocumentCommandAPI { var identifier: String { get } }
