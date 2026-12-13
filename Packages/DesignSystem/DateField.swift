import Core
import SwiftUI

/// Campo "Data" degli editor (§ 8.5, § 8.8): il `DatePicker` di sistema anche sul Mac (MIGLIORIE-GRAFICHE M4), per
/// coerenza con le altre app. Sul Mac si scrive da tastiera, si cambia con le frecce e un clic apre il calendario di
/// sistema.
public struct DateField: View {
    private let title: LocalizedStringKey
    @Binding private var date: Date

    public init(_ title: LocalizedStringKey, selection: Binding<Date>) {
        self.title = title
        _date = selection
    }

    public var body: some View {
        DatePicker(title, selection: $date, displayedComponents: .date)
    }
}
