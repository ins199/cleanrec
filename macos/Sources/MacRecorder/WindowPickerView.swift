import ScreenCaptureKit
import SwiftUI

struct WindowPickerView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.windowPickerIntent == .screenshot ? "选择要截屏的窗口" : "选择要录制的窗口")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                Button("刷新") {
                    Task { await model.loadWindowChoices() }
                }
                .controlSize(.small)
            }
            .padding(14)

            Divider()

            Group {
                if model.windowChoices.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("正在查找可录制的窗口…")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(model.windowChoices) { choice in
                                WindowChoiceRow(
                                    choice: choice,
                                    isSelected: model.selectedWindow?.id == choice.id
                                )
                                .contentShape(Rectangle())
                                .onTapGesture { model.selectedWindow = choice }
                            }
                        }
                        .padding(8)
                    }
                }
            }

            Divider()

            HStack {
                Text(model.windowPickerIntent == .screenshot ? "选中后点「截屏此窗口」" : "选中后点「开始录制」")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("取消") { model.showWindowPicker = false }
                    .keyboardShortcut(.cancelAction)
                Button(model.windowPickerIntent == .screenshot ? "截屏此窗口" : "开始录制") {
                    model.confirmWindowPicker()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.selectedWindow == nil)
            }
            .padding(12)
        }
        .frame(width: 480, height: 520)
        .task { await model.loadWindowChoices() }
    }
}

struct WindowChoiceRow: View {
    let choice: WindowChoice
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if let icon = choice.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "macwindow")
                }
            }
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(choice.title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                Text("\(choice.appName) · \(choice.subtitle)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
        )
    }
}
