import SwiftUI

/// A quick reminder made in Pop In: a few words and a time. It rings like a meeting, with the bubble.
/// Story 8.10: quick time chips, Add only once there's a title, delete from the list, and "this device".
struct AddReminderSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var choice: ReminderTime = .in30
    @State private var picked = Date.now.addingTimeInterval(30 * 60)
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                TextField("What for? (Pick up Nora)", text: $title)
                    .focused($focused)
                    .submitLabel(.done)
                Section("When") {
                    chips
                    if choice == .pick {
                        DatePicker("Time", selection: $picked, in: Date.now..., displayedComponents: [.date, .hourAndMinute])
                    }
                    if let rings = ringsHint {
                        Text(rings)
                            .font(.footnote)
                            .foregroundStyle(Brand.secondary)
                    }
                }
                if !model.ownReminders.isEmpty {
                    Section {
                        ForEach(model.ownReminders) { r in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(r.title).foregroundStyle(Brand.ink)
                                    Text(r.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.footnote)
                                        .foregroundStyle(Brand.secondary)
                                }
                                Spacer()
                                Button {
                                    model.deleteReminder(r.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(Brand.accentText)
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Delete \(r.title)")
                            }
                        }
                        .onDelete { offsets in
                            for i in offsets { model.deleteReminder(model.ownReminders[i].id) }
                        }
                    } header: {
                        Text("Your reminders")
                    } footer: {
                        Text("Tap the trash or swipe left to delete. Reminders stay on this iPhone and ring just like your meetings.")
                    }
                } else {
                    Section {
                        EmptyView()
                    } footer: {
                        Text("Reminders stay on this iPhone and ring just like your meetings.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Brand.grouped)
            .navigationTitle("New reminder")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .frame(minWidth: 44, minHeight: 44)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        model.addReminder(title: title, at: choice.date(from: .now) ?? picked)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!ReminderTime.canAdd(title: title))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(ReminderTime.canAdd(title: title) ? Brand.ink : Brand.quietFill))
                    .foregroundStyle(ReminderTime.canAdd(title: title) ? Brand.onInk : Brand.secondary)
                }
                ToolbarItem(placement: .primaryAction) {
                    EditButton()
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var ringsHint: String? {
        let date = choice.date(from: .now) ?? (choice == .pick ? picked : nil)
        guard let date else { return nil }
        return "Rings at \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// 15 min · 30 min · 1 hr · Custom: one row if it fits, else two rows of two, else one per row.
    private var chips: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { ForEach(ReminderTime.allCases) { chip($0) } }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) { chip(.in15); chip(.in30) }
                HStack(spacing: 8) { chip(.in60); chip(.pick) }
            }
            VStack(alignment: .leading, spacing: 8) { ForEach(ReminderTime.allCases) { chip($0) } }
        }
    }

    private func chip(_ option: ReminderTime) -> some View {
        let on = option == choice
        return Button { choice = option } label: {
            Text(option.label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? Brand.onInk : Brand.ink)
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Capsule().fill(on ? Brand.ink : Brand.quietFill))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
