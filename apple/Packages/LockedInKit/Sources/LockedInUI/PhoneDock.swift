import SwiftUI

extension EnvironmentValues {
  @Entry var dockScrollInset: CGFloat = 0
}

#if os(iOS)
import LockedInDomain
import LockedInData

struct PhoneDock: View {
  let screen: PhoneScreen
  let unread: Int
  let enabled: Bool
  let select: (PhoneScreen) -> Void
  let create: () -> Void
  @Namespace private var highlight
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var active: PhoneScreen {
    switch screen {
    case .section(.today), .section(.inbox), .section(.calendar): return screen
    default: return .menu
    }
  }

  var body: some View {
    HStack(spacing: 10) {
      HStack(spacing: 0) {
        tab(.section(.today), "Сегодня", "sun.max")
        tab(.section(.inbox), "Входящие", "tray")
        tab(.section(.calendar), "Календарь", "calendar")
        tab(.menu, "Доски", "rectangle.split.3x1")
      }
      .padding(4)
      .modifier(DockSurface())
      .animation(reduceMotion ? nil : .snappy(duration: 0.23), value: active)

      Button(action: create) {
        Image(systemName: "plus").font(.system(size: 23, weight: .medium))
          .foregroundStyle(.white).frame(width: 54, height: 54)
          .background(Color.accent.gradient, in: Circle())
          .shadow(color: Color.accent.opacity(0.25), radius: 8, y: 3)
      }.accessibilityLabel("Новая задача").disabled(!enabled).opacity(enabled ? 1 : 0.5)
    }.buttonStyle(.plain)
      .padding(.horizontal, 14).padding(.vertical, 6)
      .frame(maxWidth: 540)
  }

  private func tab(_ route: PhoneScreen, _ title: String, _ symbol: String) -> some View {
    let selected = active == route
    return Button { select(route) } label: {
      VStack(spacing: 3) {
        Image(systemName: symbol).font(.system(size: 19, weight: .medium)).frame(height: 22)
          .overlay(alignment: .topTrailing) {
            if route == .menu && unread > 0 {
              Circle().fill(.red).frame(width: 8, height: 8).offset(x: 4, y: -2)
            }
          }
        Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.72)
      }
      .foregroundStyle(selected ? Color.accent : Color.secondary)
      .frame(maxWidth: .infinity, minHeight: 48)
      .background {
        if selected {
          Capsule().fill(Color.accent.opacity(0.12)).matchedGeometryEffect(id: "tab", in: highlight)
        }
      }.contentShape(Rectangle())
    }
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityValue(route == .menu && unread > 0 ? "Новых просроченных задач: \(unread)" : "")
  }
}

private struct DockSurface: ViewModifier {
  func body(content: Content) -> some View {
    if #available(iOS 26, *) {
      content.glassEffect(.regular, in: Capsule())
    } else {
      content.background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.09)))
    }
  }
}

struct PhoneQuickTask: View {
  let model: AppModel
  @State private var draft: TaskInput
  @State private var editor: TaskPresentation?
  @State private var saving = false
  @State private var error: String?
  @State private var chooseDate = false
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  init(model: AppModel, input: TaskInput) {
    self.model = model
    _draft = State(initialValue: input)
  }

  var body: some View {
    if let editor {
      TaskEditor(model: model, presentation: editor)
    } else {
      VStack(spacing: 14) {
        HStack(spacing: 12) {
          TextField("Название задачи", text: $draft.title)
            .font(.title3.weight(.medium)).focused($focused)
            .submitLabel(.done).onSubmit { finish() }.keyboardInputArea()
          Button(action: expand) {
            Image(systemName: "arrow.up.left.and.arrow.down.right").frame(width: 36, height: 36)
          }.foregroundStyle(.secondary).accessibilityLabel("Открыть полную карточку")
        }
        HStack(spacing: 10) {
          ScrollView(.horizontal) {
            HStack(spacing: 6) {
              listMenu
              dateMenu
              tagsMenu
            }
          }.scrollIndicators(.hidden)
          Button(action: finish) {
            ZStack {
              Circle().fill(Color.accent.gradient)
              if saving { ProgressView().tint(.white) }
              else { Image(systemName: "arrow.up").font(.title3.bold()).foregroundStyle(.white) }
            }.frame(width: 44, height: 44)
          }.disabled(title.isEmpty).opacity(title.isEmpty ? 0.4 : 1).accessibilityLabel("Создать задачу")
        }
      }
      .keyboardInputArea()
      .disabled(saving).padding(.horizontal, 18).padding(.top, 8)
      .presentationDetents([.height(160)])
      .presentationDragIndicator(.visible)
      .presentationBackground(.regularMaterial)
      .task { await Task.yield(); focused = true }
      .background {
        TaskSwipeDismiss(enabled: !saving && !chooseDate && error == nil, attempt: finish)
          .allowsHitTesting(false)
      }
      .interactiveDismissDisabled(saving)
      .alert("Не удалось создать задачу", isPresented: Binding(get: { error != nil },
        set: { if !$0 { error = nil } })) {
        Button("Понятно") { focused = true }
      } message: { Text(error ?? "") }
    }
  }

  private var title: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var date: Date? { draft.plannedAt ?? draft.plannedDate.flatMap(DateOnly.parse) }

  private func expand() {
    guard !saving, editor == nil else { return }
    focused = false
    editor = TaskPresentation(input: draft)
  }

  private func finish() {
    guard !saving else { return }
    guard !title.isEmpty else { dismiss(); return }
    saving = true
    var input = draft
    input.title = title
    Task {
      do {
        try await model.mutate(.task(nil, input))
        dismiss()
      } catch {
        saving = false
        self.error = UserFacingErrors.message(error)
      }
    }
  }

  private func chip(_ symbol: String, _ title: String, selected: Bool = false) -> some View {
    HStack(spacing: 5) {
      Image(systemName: symbol)
      Text(title).lineLimit(1).truncationMode(.tail).frame(maxWidth: 106)
    }.font(.system(size: 13, weight: .medium))
      .foregroundStyle(selected ? Color.accent : Color.primary)
      .padding(.horizontal, 10).frame(height: 36)
      .background((selected ? Color.accent : Color.primary).opacity(0.085), in: Capsule())
  }

  private var listMenu: some View {
    Menu {
      Picker("Список", selection: $draft.listID) {
        Text("Входящие").tag(UUID?.none)
        ForEach(model.snapshot.rootLists) { Text($0.name).tag(Optional($0.id)) }
      }.pickerStyle(.inline)
    } label: {
      chip("tray", model.snapshot.rootLists.first { $0.id == draft.listID }?.name ?? "Входящие",
        selected: draft.listID != nil)
    }
  }

  private var dateTitle: String {
    guard let date else { return "Когда" }
    let day = Calendar.current.isDateInToday(date) ? "Сегодня" :
      Calendar.current.isDateInTomorrow(date) ? "Завтра" : date.formatted(.dateTime.day().month(.abbreviated))
    return draft.plannedAt == nil ? day : day + " " + date.formatted(date: .omitted, time: .shortened)
  }

  private func plan(_ day: Date?) {
    draft.plannedDate = day.map { DateOnly.string($0) }
    draft.plannedAt = nil
    draft.durationMinutes = nil
  }

  private var dateMenu: some View {
    Menu {
      Button("Сегодня") { plan(.now) }
      Button("Завтра") { plan(Calendar.current.date(byAdding: .day, value: 1, to: .now)) }
      Button("Выбрать дату…") { chooseDate = true }
      if date != nil { Button("Без даты") { plan(nil) } }
    } label: { chip("calendar", dateTitle, selected: date != nil) }
    .popover(isPresented: $chooseDate) {
      DatePicker("Дата", selection: Binding(get: { date ?? .now }, set: { plan($0); chooseDate = false }),
        displayedComponents: .date)
        .datePickerStyle(.graphical).padding().frame(width: 330)
        .presentationCompactAdaptation(.popover)
    }
  }

  private var tagsMenu: some View {
    Menu {
      if model.snapshot.tags.isEmpty { Text("Пока нет тегов") }
      ForEach(model.snapshot.tags) { tag in
        Toggle(tag.name, isOn: Binding(get: { draft.tagIDs.contains(tag.id) }, set: { selected in
          draft = TaskTagInheritance.setting(tag.id, selected: selected, input: draft, inherited: [])
        }))
      }
    } label: {
      chip("number", draft.tagIDs.isEmpty ? "Тег" : "Теги · \(draft.tagIDs.count)", selected: !draft.tagIDs.isEmpty)
    }.menuActionDismissBehavior(.disabled)
  }
}

struct PhoneSearchPlacement: ViewModifier {
  let phone: Bool
  @Binding var text: String
  @Binding var presented: Bool
  func body(content: Content) -> some View {
    if phone {
      content.safeAreaInset(edge: .top, spacing: 0) {
        if presented {
          PhoneTaskSearch(text: $text, presented: $presented)
        }
      }
    } else {
      content.searchable(text: $text, isPresented: $presented, prompt: "Найти задачу")
    }
  }
}

private struct PhoneTaskSearch: View {
  @Binding var text: String
  @Binding var presented: Bool
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
      TextField("Найти задачу", text: $text)
        .focused($focused).keyboardInputArea().submitLabel(.search)
        .autocorrectionDisabled().onSubmit { focused = false }
      Button {
        text = ""
        presented = false
      } label: {
        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
          .frame(width: 44, height: 44)
      }.accessibilityLabel("Закрыть поиск")
    }
    .padding(.leading, 14).background(.regularMaterial, in: Capsule())
    .padding(.horizontal, 16).padding(.vertical, 6)
    .task { focused = true }
  }
}
#endif
