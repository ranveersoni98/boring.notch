//
//  TodoView.swift
//  boringNotch
//
//  Created by Sidharth Sangelia on 11/07/26.
//


import EventKit
import SwiftUI

struct TodoView: View {
    @AppStorage("useAppleReminders") private var useReminders = false
    @ObservedObject private var store = TodoStore.shared
    @EnvironmentObject var vm: BoringViewModel

    var body: some View {
        if useReminders {
            ReminderList().padding(.horizontal, 14)
        } else {
            localTodos
        }
    }

    private var localTodos: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Todos")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundColor(Color.white.opacity(0.5))

            AddTodoField()

            if !store.todos.isEmpty {
                Divider()
                    .background(Color.white.opacity(0.1))
                    .padding(.vertical, 2)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(store.todos) { todo in
                            TodoRow(todo: todo)
                                .transition(.opacity)
                        }
                    }
                }
                .scrollIndicators(.never)
                .onHover { vm.isHoveringTodos = $0 }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

#Preview {
    TodoView()
        .environmentObject(BoringViewModel())
        .frame(width: 320, height: 150)
        .background(.black)
}

private struct ReminderList: View {
    @EnvironmentObject private var vm: BoringViewModel
    @State private var store = EKEventStore()
    @State private var reminders: [EKReminder] = []
    @State private var draft = ""
    @State private var message: String?
    @State private var revision = 0
    @State private var list: EKCalendar?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(list?.title ?? "Reminders").font(.caption).foregroundStyle(.secondary)
            if let message {
                Text(message).font(.caption).lineLimit(2)
                Button("Retry") { revision += 1 }
            } else if let list {
                TextField("Add a reminder…", text: $draft)
                    .textFieldStyle(.plain)
                    .onAppear {
                        NSApp.windows.first(where: { $0 is BoringNotchSkyLightWindow })?.makeKey()
                    }
                    .onSubmit {
                        let title = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty else { return }
                        let item = EKReminder(eventStore: store)
                        item.calendar = list
                        item.title = title
                        if save(item) { draft = "" }
                    }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(reminders, id: \.calendarItemIdentifier) { item in
                            Button {
                                item.isCompleted = true
                                if !save(item) { item.isCompleted = false }
                            } label: {
                                Label(item.title ?? "", systemImage: "circle").lineLimit(1)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Mark complete in Reminders")
                        }
                    }
                }
                .onHover { vm.isHoveringTodos = $0 }
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onDisappear { vm.isHoveringTodos = false }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged, object: store)) { _ in
            revision += 1
        }
        .task(id: revision) {
            do {
                guard try await store.requestFullAccessToReminders() else {
                    message = "Allow Reminders access in System Settings."
                    return
                }
                guard let calendar = store.defaultCalendarForNewReminders() else {
                    message = "Select a default list in Reminders."
                    return
                }
                let predicate = store.predicateForIncompleteReminders(
                    withDueDateStarting: nil, ending: nil, calendars: [calendar])
                let items: [EKReminder]? = await withCheckedContinuation { continuation in
                    store.fetchReminders(matching: predicate) { continuation.resume(returning: $0) }
                }
                guard !Task.isCancelled else { return }
                guard let items else {
                    message = "Unable to read this list."
                    return
                }
                list = calendar
                reminders = items
                message = nil
            } catch { message = error.localizedDescription }
        }
    }

    private func save(_ item: EKReminder) -> Bool {
        do {
            try store.save(item, commit: true)
            revision += 1
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }
}
