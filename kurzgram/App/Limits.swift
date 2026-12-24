import Foundation

/// Einzige Stelle für die Grenzwerte. Absichtlich ohne Einstellung in der App:
/// Ändern geht nur über einen neuen Build.
enum Limits {
    /// Erlaubte Zeit pro Tag in Sekunden (15 Minuten).
    static let dailySeconds: Double = 15 * 60

    /// So viele Posts zeigt der Feed, bevor „Weiter“ getippt werden muss.
    static let postsPerPage = 10
}
