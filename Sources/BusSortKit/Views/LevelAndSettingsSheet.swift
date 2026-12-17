import SwiftUI

enum MenuSheetTab: String, CaseIterable, Identifiable {
    case settings = "Settings"
    case levels = "Levels"
    var id: String { rawValue }
}

/// Interactive sheet for jumping to any level and customizing vehicle capacities (3, 9, 18, 27) and visual style.
struct LevelAndCapacitySettingsSheet: View {
    var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: MenuSheetTab
    @State private var selectedRangeIndex: Int
    @State private var showingResetConfirmation = false
    @State private var showingJumpAlert = false
    @State private var jumpInput = ""
    @State private var initialCapacityFilter: Set<Int> = []
    @State private var didSelectExplicitLevel = false

    private let chapterSize = 20

    init(viewModel: GameViewModel, initialTab: MenuSheetTab = .settings) {
        self.viewModel = viewModel
        _selectedTab = State(initialValue: initialTab)
        _selectedRangeIndex = State(initialValue: max(0, (viewModel.levelConfig.levelNumber - 1) / 20))
    }

    private var maxSelectableLevel: Int {
        max(15, max(viewModel.highestUnlockedLevel, viewModel.levelConfig.levelNumber))
    }

    private var chapterCount: Int {
        max(1, (maxSelectableLevel + chapterSize - 1) / chapterSize)
    }

    private var currentLevelChapterIndex: Int {
        max(0, min(chapterCount - 1, (viewModel.levelConfig.levelNumber - 1) / chapterSize))
    }

    private func chapterRange(for index: Int) -> ClosedRange<Int> {
        let clamped = max(0, min(index, chapterCount - 1))
        let start = clamped * chapterSize + 1
        let end = min(maxSelectableLevel, start + chapterSize - 1)
        return start...max(start, end)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("", selection: $selectedTab) {
                    ForEach(MenuSheetTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                Divider()

                if selectedTab == .settings {
                    settingsTabContent
                } else {
                    levelsTabContent
                }
            }
            .onAppear {
                if initialCapacityFilter.isEmpty {
                    initialCapacityFilter = viewModel.customCapacityFilter
                }
                selectedRangeIndex = currentLevelChapterIndex
            }
            .onDisappear {
                if !didSelectExplicitLevel && !initialCapacityFilter.isEmpty && viewModel.customCapacityFilter != initialCapacityFilter {
                    viewModel.loadLevel(viewModel.levelConfig.levelNumber)
                }
            }
            .navigationTitle("Anya's Bus Sorting")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .alert("Reset Progress?", isPresented: $showingResetConfirmation) {
                Button("Cancel", role: .cancel) {}
                Button("Reset", role: .destructive) {
                    viewModel.resetAllProgress()
                    dismiss()
                }
            } message: {
                Text("This clears your completed levels, coins, boosters, and returns to Level 1.")
            }
            .alert("Jump to Level", isPresented: $showingJumpAlert) {
                TextField("1–\(maxSelectableLevel)", text: $jumpInput)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
                Button("Cancel", role: .cancel) {}
                Button("Go") {
                    if let lvl = Int(jumpInput.trimmingCharacters(in: .whitespacesAndNewlines)),
                       (1...maxSelectableLevel).contains(lvl) {
                        didSelectExplicitLevel = true
                        viewModel.loadLevel(lvl)
                        dismiss()
                    }
                }
            } message: {
                Text("Enter a level number between 1 and \(maxSelectableLevel).")
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Settings Tab

    private var settingsTabContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Stats Banner (compact 2-column card)
                HStack(spacing: 12) {
                    Label(viewModel.coins.formatted(.number), systemImage: "dollarsign.circle.fill")
                        .font(.system(size: 14.5, weight: .black, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Label(
                        "L\(viewModel.levelConfig.levelNumber) • \(viewModel.totalBoardedPassengers)/\(viewModel.totalPassengersInLevel)",
                        systemImage: "person.3.fill"
                    )
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.blue)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.12)))

                // Zen / Relaxed Mode Toggle
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(Theme.positive.opacity(0.16))
                            .frame(width: 34, height: 34)
                        Image(systemName: "leaf.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(Theme.positive)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Zen / Relaxed Mode")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                        Text("No countdown timers & +1 extra loading bay")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 4)

                    Toggle(
                        "",
                        isOn: Binding(
                            get: { viewModel.isZenMode },
                            set: { viewModel.setZenMode($0) }
                        )
                    )
                    .labelsHidden()
                    .tint(Theme.positive)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(viewModel.isZenMode ? Theme.positive.opacity(0.10) : Color.secondary.opacity(0.09))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(viewModel.isZenMode ? Theme.positive.opacity(0.45) : Color.clear, lineWidth: 1.2)
                        )
                )

                Divider()

                // BUS VISUAL STYLE
                VStack(alignment: .leading, spacing: 10) {
                    Text("BUS VISUAL STYLE")
                        .font(.system(size: 13, weight: .heavy, design: .rounded))
                        .foregroundStyle(.secondary)

                    VStack(spacing: 8) {
                        ForEach(BusVisualStyle.allCases) { style in
                            let isSelected = viewModel.busVisualStyle == style
                            Button {
                                viewModel.busVisualStyle = style
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        if style == .clayExtruded {
                                            BusExtrudedSkirtView(
                                                color: .crimson,
                                                thickness: 16,
                                                length: 42
                                            )
                                            .rotationEffect(.degrees(90))
                                            .offset(y: 3.0)
                                        }
                                        UniformBusSpriteView(
                                            color: .crimson,
                                            capacity: 9,
                                            thickness: 16,
                                            length: 42,
                                            style: style
                                        )
                                        .rotationEffect(.degrees(90))
                                    }
                                    .frame(width: 48, height: 24)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(style.rawValue)
                                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                                .foregroundStyle(.primary)
                                            if style == .clayExtruded {
                                                Text("Default")
                                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                                    .foregroundStyle(isSelected ? Theme.positive : Theme.inkSoft)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(
                                                        Capsule().fill(
                                                            isSelected
                                                                ? Theme.positive.opacity(0.16)
                                                                : Color.secondary.opacity(0.14)
                                                        )
                                                    )
                                            }
                                        }
                                        Text(style.subtitle)
                                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer(minLength: 4)

                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundStyle(isSelected ? Color.green : Color.secondary.opacity(0.45))
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(isSelected ? Color.green.opacity(0.16) : Color.secondary.opacity(0.09))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(isSelected ? Color.green : Color.clear, lineWidth: 1.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                // VEHICLE CAPACITIES
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("VEHICLE CAPACITIES (3, 9, 18, 27 SEATS)")
                            .font(.system(size: 13, weight: .heavy, design: .rounded))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if viewModel.customCapacityFilter != initialCapacityFilter && !initialCapacityFilter.isEmpty {
                            Text("Reloads on Done")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.accent)
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(Bus.allValidCapacities, id: \.self) { cap in
                            let isSelected = viewModel.customCapacityFilter.contains(cap)
                            Button {
                                if isSelected && viewModel.customCapacityFilter.count > 1 {
                                    viewModel.customCapacityFilter.remove(cap)
                                } else {
                                    viewModel.customCapacityFilter.insert(cap)
                                }
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(cap)")
                                        .font(.system(size: 15, weight: .heavy, design: .monospaced))
                                    Text("seats")
                                        .font(.system(size: 9, weight: .medium))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(isSelected ? Color.green.opacity(0.22) : Color.secondary.opacity(0.1))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .strokeBorder(isSelected ? Color.green : Color.clear, lineWidth: 1.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                Button(role: .destructive) {
                    showingResetConfirmation = true
                } label: {
                    Label("Reset Saved Progress", systemImage: "trash")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.red.opacity(0.12)))
                }
                .buttonStyle(.plain)

                if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                   let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
                    Text("Version \(version) (Build \(build))")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Levels Tab

    private var levelsTabContent: some View {
        ScrollView {
            ScrollViewReader { chipProxy in
                VStack(alignment: .leading, spacing: 12) {
                    // Quick-Action Bar
                    HStack(spacing: 8) {
                        Button {
                            let targetChapter = currentLevelChapterIndex
                            withAnimation(.easeInOut(duration: 0.22)) {
                                selectedRangeIndex = targetChapter
                                chipProxy.scrollTo(targetChapter, anchor: .center)
                            }
                        } label: {
                            Text("Current L\(viewModel.levelConfig.levelNumber)")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(Theme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Theme.accent.opacity(0.14)))
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        if maxSelectableLevel > chapterSize {
                            Button {
                                jumpInput = ""
                                showingJumpAlert = true
                            } label: {
                                Label("Jump", systemImage: "magnifyingglass")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(.primary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(Color.secondary.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Chapter / Range Chip Strip (20-level chapters)
                    if maxSelectableLevel > chapterSize {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(0..<chapterCount, id: \.self) { index in
                                    let range = chapterRange(for: index)
                                    let isSelected = index == selectedRangeIndex
                                    let isCurrentChapter = index == currentLevelChapterIndex
                                    let isAllCompleted = range.allSatisfy { viewModel.completedLevels.contains($0) }

                                    Button {
                                        withAnimation(.easeInOut(duration: 0.2)) {
                                            selectedRangeIndex = index
                                            chipProxy.scrollTo(index, anchor: .center)
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            if isAllCompleted {
                                                Circle()
                                                    .fill(Theme.positive)
                                                    .frame(width: 5, height: 5)
                                            }
                                            Text("\(range.lowerBound)–\(range.upperBound)")
                                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                                .monospacedDigit()
                                        }
                                        .foregroundStyle(isSelected ? .white : .primary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule()
                                                .fill(isSelected ? Theme.accent : Color.secondary.opacity(0.12))
                                                .overlay(
                                                    Capsule()
                                                        .strokeBorder(
                                                            isCurrentChapter && !isSelected ? Theme.accent.opacity(0.75) : Color.clear,
                                                            lineWidth: 1.25
                                                        )
                                                )
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .id(index)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .task {
                            try? await Task.sleep(nanoseconds: 50_000_000)
                            guard !Task.isCancelled else { return }
                            chipProxy.scrollTo(selectedRangeIndex, anchor: .center)
                        }
                    }

                    // 20-Level Grid (only selected chapter range)
                    let activeRange = chapterRange(for: selectedRangeIndex)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                        ForEach(activeRange, id: \.self) { lvl in
                            let isCurrent = viewModel.levelConfig.levelNumber == lvl
                            let isCompleted = viewModel.completedLevels.contains(lvl)
                            let isBoss = lvl >= 15 && lvl % 5 == 0
                            let stars = viewModel.levelStars[lvl, default: isCompleted ? 3 : 0]
                            Button {
                                didSelectExplicitLevel = true
                                viewModel.loadLevel(lvl)
                                dismiss()
                            } label: {
                                VStack(spacing: 2) {
                                    Text("\(lvl)")
                                        .font(.system(size: 16, weight: .black, design: .rounded))
                                    Text(LevelLayoutArchetype.forLevel(lvl).title)
                                        .font(.system(size: 7.5, weight: .semibold, design: .rounded))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .opacity(0.75)
                                    if stars > 0 {
                                        HStack(spacing: 1) {
                                            ForEach(1...3, id: \.self) { s in
                                                Image(systemName: s <= stars ? "star.fill" : "star")
                                                    .font(.system(size: 7.5))
                                                    .foregroundStyle(isCurrent ? Color.yellow : (s <= stars ? Theme.gold : Theme.inkFaint))
                                            }
                                        }
                                        .padding(.top, 1)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(isCurrent ? Theme.accent : (isCompleted ? Theme.positive.opacity(0.16) : Color.secondary.opacity(0.14)))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(isBoss && !isCurrent ? Theme.gold.opacity(0.55) : Color.clear, lineWidth: 1.2)
                                        )
                                )
                                .foregroundStyle(isCurrent ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Compact Footer
                    Text("\(viewModel.completedLevels.count) / \(maxSelectableLevel) completed  •  Gold border denotes Boss Level")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 2)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }
}
