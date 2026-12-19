import SwiftUI

/// Primary container view for Anya's Bus Sorting (100% Ad-Free):
/// - Top 36.5% height: Promenade Carousel + Fixed -35° Echelon Dock
/// - Middle 53.0% height: Parking Lot Grid
/// - Bottom 10.5% height: 4 Large Chunky Circular 3D Booster Buttons
public struct BusSortMainView: View {
    private let externalViewModel: GameViewModel?
    private let initialLevel: Int?
    @State private var ownedViewModel: GameViewModel?
    @State private var showingLevelSheet = false
    @State private var menuSheetInitialTab: MenuSheetTab = .settings
    @State private var showingGuideSheet = false
    @State private var boardAnchors = BoardAnchors()
    @Environment(\.scenePhase) private var scenePhase

    public init(viewModel: GameViewModel) {
        self.externalViewModel = viewModel
        self.initialLevel = nil
    }

    public init(initialLevel: Int? = nil) {
        self.externalViewModel = nil
        self.initialLevel = initialLevel
    }

    private var activeViewModel: GameViewModel? {
        externalViewModel ?? ownedViewModel
    }

    public var body: some View {
        let _ = PerformanceTelemetryManager.shared.recordRender(.mainBody)
        if let viewModel = activeViewModel {
            boardContent(viewModel: viewModel)
        } else {
            Color.clear
                .onAppear {
                    if externalViewModel == nil && ownedViewModel == nil {
                        ownedViewModel = GameViewModel(levelNumber: initialLevel)
                    }
                }
        }
    }

    private func boardContent(viewModel: GameViewModel) -> some View {
        GeometryReader { screenGeo in
            let totalWidth = max(320, screenGeo.size.width)
            let totalHeight = max(640, screenGeo.size.height)

            // Compact Dock & Balanced Proportions (36.5% Top: 21.5% Promenade + 15.0% Fixed -35° Echelon Dock) + 53.0% Lot + 10.5% Boosters
            let topBayQueueTotalHeight = totalHeight * 0.365
            let queueHeight = totalHeight * 0.215
            let baysHeight = totalHeight * 0.150
            let gridAreaHeight = totalHeight * 0.530
            let bottomControlsHeight = totalHeight * 0.105

            // Unified arcade board width so Queue, Bays, Grid, and Controls share the exact same aligned width
            let boardWidth = min(totalWidth, max(380, totalHeight * 0.62))

            let rows = max(10, viewModel.levelConfig.gridRows)
            let cols = max(10, viewModel.levelConfig.gridCols)
            // Align the 16x16 grid's outer perimeter road directly to the dock width (`boardWidth - 24`)
            // and snap `cellSize` to 0.5pt for razor-sharp Retina rendering.
            let dockWidth = boardWidth - 24
            let maxGridW = max(160, dockWidth - 22)
            let mutatorTopReserve: CGFloat = viewModel.levelConfig.levelMutator == nil ? 26 : 30
            let maxGridH = max(160, gridAreaHeight - mutatorTopReserve)
            let rawCellSize = min(maxGridW / CGFloat(cols), maxGridH / CGFloat(rows))
            let cellSize = floor(rawCellSize * 2.0) / 2.0

            ZStack {
                // Continuous Two-Tone Pastel District Background (evolves every 2 levels)
                let district = viewModel.worldTheme
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [district.topGradientStart, district.topGradientEnd],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: topBayQueueTotalHeight)

                    LinearGradient(
                        colors: [district.lotTop, district.lotBottom],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: gridAreaHeight + bottomControlsHeight)
                }
                .animation(.easeInOut(duration: 0.45), value: district)
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    // 1. TOP 36.5%: QUEUE + UPRIGHT LOADING DOCK BAYS (Aligned to boardWidth)
                    ZStack(alignment: .top) {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            HoldingBaysDockSection(
                                viewModel: viewModel,
                                cellSize: cellSize
                            )
                            .frame(width: boardWidth, height: baysHeight)
                        }
                        .frame(width: boardWidth, height: topBayQueueTotalHeight)

                        // Queue & 28-Row Revolving Carousel anchored at the top (Circle loads 1st, then Queues)
                        StationQueuesSection(
                            viewModel: viewModel,
                            worldTheme: district,
                            onOpenGuide: {
                                showingGuideSheet = true
                            },
                            onOpenLevels: {
                                menuSheetInitialTab = .settings
                                showingLevelSheet = true
                            },
                            onOpenLevelPicker: {
                                menuSheetInitialTab = .levels
                                showingLevelSheet = true
                            }
                        )
                        .frame(width: boardWidth, height: queueHeight)
                    }
                    .frame(width: boardWidth, height: topBayQueueTotalHeight)

                    // 2. MIDDLE 53.0%: 16x16 PARKING LOT GRID
                    ParkingLotGridView(
                        viewModel: viewModel,
                        explicitCellSize: cellSize
                    )
                    .frame(width: boardWidth, height: gridAreaHeight)

                    // 3. BOTTOM 10.5%: 4 LARGE ROUND BOOSTER CONTROLS
                    BottomBoosterDockSection(
                        viewModel: viewModel,
                        height: bottomControlsHeight
                    )
                    .padding(.horizontal, 14)
                    .frame(width: boardWidth, height: bottomControlsHeight)
                }
                .frame(width: boardWidth, height: totalHeight)

                // Smooth Lot-to-Bay Bus Driving & VIP Airlift Overlay (shared "BusSortBoard" coordinate space)
                BusTransitsOverlayLayer(
                    viewModel: viewModel,
                    cellSize: cellSize,
                    boardAnchors: boardAnchors
                )
                .allowsHitTesting(false)
                .zIndex(900)

                // Floating Coin Popups above bays on departure / Express Chain / VIP bonus
                FloatingCoinRewardsOverlayLayer(
                    viewModel: viewModel,
                    boardAnchors: boardAnchors,
                    fallbackCenterX: totalWidth * 0.5,
                    fallbackY: queueHeight + 12
                )
                .allowsHitTesting(false)
                .zIndex(940)

                // macOS Keyboard Shortcuts (safe no-op when sheets are presented or Victory overlay is active)
                #if os(macOS)
                if !showingLevelSheet && !showingGuideSheet {
                    MacOSKeyboardShortcutsOverlay(viewModel: viewModel)
                }
                #endif

                // Win / Loss Rescue Overlays, Mutator Chip, and Floating Banner isolated from boarding ticks
                StatusAndMutatorOverlayLayer(
                    viewModel: viewModel,
                    boardWidth: boardWidth,
                    totalHeight: totalHeight,
                    topBayQueueTotalHeight: topBayQueueTotalHeight
                )
            }
            .coordinateSpace(name: "BusSortBoard")
            .onPreferenceChange(BoardAnchorsPreferenceKey.self) { anchors in
                if !boardAnchors.isApproximatelyEqual(to: anchors) {
                    boardAnchors = anchors
                }
            }
        }
        .overlay {
            SensoryFeedbackBridgeView(isActive: !showingLevelSheet && !showingGuideSheet)
        }
        .overlay(alignment: .bottomLeading) {
            DebugTelemetryHUDView(onTapExport: {
                menuSheetInitialTab = .settings
                showingLevelSheet = true
            })
        }
        .sheet(isPresented: $showingLevelSheet) {
            LevelAndCapacitySettingsSheet(viewModel: viewModel, initialTab: menuSheetInitialTab)
        }
        .sheet(isPresented: $showingGuideSheet) {
            GameGuideSheet()
                .presentationDetents([.medium, .large])
        }
        .onChange(of: scenePhase) { _, newPhase in
            PerformanceTelemetryManager.shared.setAppActive(newPhase == .active)
            if newPhase == .inactive || newPhase == .background {
                viewModel.saveProgress(immediate: true)
                TactileFeedbackEngine.shared.suspendAudioIfNeeded()
            }
        }
    }
}

// MARK: - Isolated Observation Subviews

private struct HoldingBaysDockSection: View {
    var viewModel: GameViewModel
    let cellSize: CGFloat

    var body: some View {
        HoldingBaysView(
            holdingBays: viewModel.holdingBays,
            buses: viewModel.dockedBuses,
            activeEvents: viewModel.activeBoardingEvents,
            cellSize: cellSize,
            canUnlockExtraBay: viewModel.canAddExtraBay,
            extraBayFreeCount: viewModel.boosterCounts[.extraBay, default: 0],
            isVIPBoostSelected: viewModel.isVIPAirliftModeActive,
            isDangerLowBays: viewModel.isDangerLowBays,
            isFeverMode: viewModel.isFeverMode,
            busVisualStyle: viewModel.busVisualStyle,
            turboBayIndex: viewModel.turboBayIndex,
            turboBayColor: viewModel.turboBayColor,
            longestBusCellsInLevel: viewModel.maxBusCellLengthInLevel,
            onSelectVIPBay: {
                viewModel.activateBooster(.vipAirlift)
            },
            onUnlockExtraBay: {
                viewModel.activateBooster(.extraBay)
            }
        )
    }
}

private struct StationQueuesSection: View {
    var viewModel: GameViewModel
    let worldTheme: WorldTheme
    let onOpenGuide: () -> Void
    let onOpenLevels: () -> Void
    let onOpenLevelPicker: () -> Void

    var body: some View {
        StationQueuesView(
            circlePassengers: viewModel.circlePassengers,
            queues: viewModel.queues,
            activeBayColors: viewModel.activeBayAcceptedColors,
            activeEvents: [],
            isFeverMode: viewModel.isFeverMode,
            isZenMode: viewModel.isZenMode,
            hasStrictBoardingGate: viewModel.levelConfig.hasRestrictedBoardingArc,
            boardingGateWindow: viewModel.levelConfig.boardingGateWindow,
            levelNumber: viewModel.levelConfig.levelNumber,
            layoutArchetype: viewModel.levelConfig.layoutArchetype,
            worldTheme: worldTheme,
            coins: viewModel.coins,
            isSoundEnabled: viewModel.isSoundEnabled,
            onToggleSound: {
                viewModel.toggleSound()
            },
            onRestart: {
                viewModel.restartLevel()
            },
            onOpenGuide: onOpenGuide,
            onOpenLevels: onOpenLevels,
            onOpenLevelPicker: onOpenLevelPicker
        )
    }
}

private struct BusTransitsOverlayLayer: View {
    var viewModel: GameViewModel
    let cellSize: CGFloat
    let boardAnchors: BoardAnchors

    var body: some View {
        ZStack {
            ForEach(viewModel.activeBusTransits) { transit in
                let matchingBus = viewModel.bus(for: transit.busID)
                BusDrivingTransitHostView(
                    transit: transit,
                    cellSize: cellSize,
                    boardAnchors: boardAnchors,
                    isWildcard: matchingBus?.isWildcard ?? false,
                    hasAdoptedWildcardColor: matchingBus?.hasAdoptedWildcardColor ?? false,
                    isFeverMode: viewModel.isFeverMode,
                    busVisualStyle: viewModel.busVisualStyle
                )
            }
        }
    }
}

private struct FloatingCoinRewardsOverlayLayer: View {
    var viewModel: GameViewModel
    let boardAnchors: BoardAnchors
    let fallbackCenterX: CGFloat
    let fallbackY: CGFloat

    var body: some View {
        ZStack {
            ForEach(viewModel.floatingCoinRewards) { reward in
                let anchorPoint: CGPoint = {
                    if let bayFrame = boardAnchors.bayFrames[reward.bayIndex] {
                        return CGPoint(x: bayFrame.midX, y: bayFrame.minY - 6)
                    }
                    return CGPoint(x: fallbackCenterX, y: fallbackY)
                }()
                FloatingCoinRewardView(reward: reward)
                    .position(anchorPoint)
            }
        }
    }
}

#if os(macOS)
private struct MacOSKeyboardShortcutsOverlay: View {
    var viewModel: GameViewModel

    var body: some View {
        Group {
            Button("") {
                if viewModel.status != .won && viewModel.canUndo {
                    viewModel.activateBooster(.undoTow)
                }
            }
            .keyboardShortcut("z", modifiers: .command)

            Button("") {
                if viewModel.status == .playing {
                    viewModel.requestHint()
                }
            }
            .keyboardShortcut("h", modifiers: [])

            Button("") {
                if viewModel.status != .won {
                    viewModel.restartLevel()
                }
            }
            .keyboardShortcut("r", modifiers: [])

            Button("") {
                viewModel.toggleSound()
            }
            .keyboardShortcut("m", modifiers: [])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}
#endif

private struct BottomBoosterDockSection: View {
    var viewModel: GameViewModel
    let height: CGFloat

    var body: some View {
        let activeBayColors = viewModel.activeBayAcceptedColors
        let buttonDiameter = max(50, min(64, height * 0.64))
        return HStack(spacing: 16) {
            // 1. Queue Align
            LargeRoundBoosterButton(
                icon: "bus.fill",
                secondaryIcon: "person.2.fill",
                label: "Align",
                accentColor: Theme.accent,
                diameter: buttonDiameter,
                badgeText: "\(viewModel.boosterCounts[.sortQueues, default: 0])",
                badgeIsGreen: viewModel.boosterCounts[.sortQueues, default: 0] > 0,
                isActive: false,
                isDisabled: activeBayColors.isEmpty
            ) {
                viewModel.activateBooster(.sortQueues)
            }

            // 2. Undo / Tow Back
            LargeRoundBoosterButton(
                icon: "arrow.uturn.backward",
                secondaryIcon: nil,
                label: "Undo",
                accentColor: Color(red: 0.33, green: 0.62, blue: 0.86),
                diameter: buttonDiameter,
                badgeText: viewModel.boosterCounts[.undoTow, default: 0] > 0 ? "\(viewModel.boosterCounts[.undoTow, default: 0])" : "+",
                badgeIsGreen: viewModel.boosterCounts[.undoTow, default: 0] > 0,
                isActive: false,
                isDisabled: !viewModel.canUndo
            ) {
                viewModel.activateBooster(.undoTow)
            }

            // 3. VIP Airlift
            LargeRoundBoosterButton(
                icon: "star.fill",
                secondaryIcon: nil,
                label: "VIP",
                accentColor: Color(red: 0.60, green: 0.44, blue: 0.88),
                diameter: buttonDiameter,
                badgeText: "\(viewModel.boosterCounts[.vipAirlift, default: 0])",
                badgeIsGreen: viewModel.boosterCounts[.vipAirlift, default: 0] > 0,
                isActive: viewModel.isVIPAirliftModeActive,
                isDisabled: viewModel.remainingBusesInLotCount == 0
            ) {
                viewModel.activateBooster(.vipAirlift)
            }

            // 4. Smart Hint
            LargeRoundBoosterButton(
                icon: "lightbulb.max.fill",
                secondaryIcon: nil,
                label: "Hint",
                accentColor: Theme.gold,
                diameter: buttonDiameter,
                badgeText: nil,
                badgeIsGreen: true,
                isActive: false,
                isDisabled: viewModel.status != .playing
            ) {
                viewModel.requestHint()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct StatusAndMutatorOverlayLayer: View {
    var viewModel: GameViewModel
    let boardWidth: CGFloat
    let totalHeight: CGFloat
    let topBayQueueTotalHeight: CGFloat

    var body: some View {
        ZStack {
            // Win / Loss Rescue Overlays (No Ads!)
            if viewModel.status != .playing {
                endOfLevelOverlay
                    .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    .zIndex(1000)
            }

            // Active Endgame Rotating Mutator Chip (Levels 50+, tappable for details)
            if let mutator = viewModel.levelConfig.levelMutator,
               viewModel.status == .playing,
               viewModel.statusBannerMessage == nil {
                VStack {
                    Button {
                        viewModel.tapMutatorBadge()
                    } label: {
                        HStack(spacing: 4.5) {
                            Image(systemName: mutator.iconName)
                                .font(.system(size: 9.5, weight: .black))
                                .foregroundStyle(Theme.gold)
                            Text(mutator.title.uppercased())
                                .font(.system(size: 9.5, weight: .black, design: .rounded))
                                .tracking(0.5)
                                .foregroundStyle(Theme.ink)
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(Theme.inkFaint)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(Theme.card.opacity(0.95))
                                .overlay(
                                    Capsule().strokeBorder(Theme.gold.opacity(0.70), lineWidth: 1.0)
                                )
                        )
                        .shadow(color: Theme.ambientShadow, radius: 3, y: 1)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, max(0, topBayQueueTotalHeight - 6))
                    Spacer(minLength: 0)
                }
                .frame(width: boardWidth, height: totalHeight)
                .zIndex(850)
            }

            // Floating Status / Feedback Banner rendered ABOVE overlays so rescue feedback is always visible
            if let banner = viewModel.statusBannerMessage {
                VStack {
                    Text(banner)
                        .font(.system(size: 12, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(
                                    LinearGradient(
                                        colors: [
                                            Theme.accent,
                                            Color(red: 0.14, green: 0.25, blue: 0.68)
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.5))
                        )
                        .shadow(color: Theme.ambientShadow, radius: 6, y: 2)
                        .padding(.top, viewModel.status == .playing ? (topBayQueueTotalHeight + 4) : 48)
                    Spacer(minLength: 0)
                }
                .frame(width: boardWidth, height: totalHeight)
                .allowsHitTesting(false)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(1100)
            }
        }
    }

    @ViewBuilder
    private var endOfLevelOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            if viewModel.status == .won {
                VictoryConfettiBurstView()
                    .allowsHitTesting(false)
            }

            VStack(spacing: 16) {
                switch viewModel.status {
                case .won:
                    HStack(spacing: 8) {
                        ForEach(1...3, id: \.self) { starIdx in
                            let earned = starIdx <= viewModel.lastEarnedStars
                            Image(systemName: earned ? "star.fill" : "star")
                                .font(.system(size: starIdx == 2 ? 42 : 34, weight: .bold))
                                .foregroundStyle(earned ? Theme.gold : Theme.inkFaint.opacity(0.45))
                                .offset(y: starIdx == 2 ? -6 : 0)
                                .shadow(color: earned ? Theme.gold.opacity(0.45) : .clear, radius: 8, y: 3)
                        }
                    }
                    .padding(.top, 4)

                    VStack(spacing: 4) {
                        Text("Level \(viewModel.levelConfig.levelNumber) Cleared!")
                            .font(.system(size: 23, weight: .black, design: .rounded))
                            .foregroundStyle(Theme.ink)
                        Text(viewModel.worldTheme.districtName)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.inkSoft)
                    }

                    Text("All \(viewModel.totalPassengersInLevel) passengers boarded! (+80 Coins)")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.inkSoft)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)

                    HStack(spacing: 14) {
                        Button {
                            viewModel.restartLevel()
                        } label: {
                            Label("Replay", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 14, weight: .black, design: .rounded))
                                .foregroundStyle(Color(red: 0.20, green: 0.26, blue: 0.38))
                                .padding(.horizontal, 18)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(Color(red: 0.88, green: 0.91, blue: 0.96)))
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.nextLevel()
                        } label: {
                            Label("Next Level \(viewModel.levelConfig.levelNumber + 1)", systemImage: "arrow.right.circle.fill")
                                .font(.system(size: 15, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 12)
                                .background(
                                    Capsule().fill(
                                        LinearGradient(
                                            colors: [
                                                Color(red: 0.22, green: 0.84, blue: 0.38),
                                                Color(red: 0.12, green: 0.64, blue: 0.24)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                    }

                case .lost(let lossReason, let message):
                    if lossReason == .countdownExpired {
                        Image(systemName: "clock.badge.exclamationmark.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(Color(red: 0.88, green: 0.24, blue: 0.24))

                        Text("TIME'S UP!")
                            .font(.system(size: 24, weight: .black, design: .rounded))
                            .foregroundStyle(Theme.ink)

                        Text(message)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 10)

                        VStack(spacing: 10) {
                            if viewModel.canUndo {
                                OverlayRescueActionButton(
                                    icon: "arrow.uturn.backward",
                                    title: "Undo Last Bus",
                                    costText: viewModel.boosterCounts[.undoTow, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.undoTow.coinCost)",
                                    fillColor: Theme.dangerAmber,
                                    isEnabled: viewModel.canAffordOrUseBooster(.undoTow)
                                ) {
                                    viewModel.activateBooster(.undoTow)
                                }
                            }

                            Button {
                                viewModel.restartLevel()
                            } label: {
                                Label("Restart Level", systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 14, weight: .black, design: .rounded))
                                    .foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(Color(red: 0.88, green: 0.90, blue: 0.94)))
                            }
                            .buttonStyle(.plain)
                        }
                    } else if lossReason == .lotDeadlocked {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(Theme.dangerAmber)

                        Text("EXIT BLOCKED!")
                            .font(.system(size: 23, weight: .black, design: .rounded))
                            .foregroundStyle(Theme.ink)

                        Text(message)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 10)

                        VStack(spacing: 10) {
                            if viewModel.holdingBays.indices.contains(0) && viewModel.holdingBays[0] == nil {
                                OverlayRescueActionButton(
                                    icon: "star.fill",
                                    title: "VIP Airlift Trapped Bus",
                                    costText: viewModel.boosterCounts[.vipAirlift, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.vipAirlift.coinCost)",
                                    fillColor: Theme.gold,
                                    isEnabled: viewModel.canAffordOrUseBooster(.vipAirlift)
                                ) {
                                    viewModel.activateBooster(.vipAirlift)
                                }
                            }

                            if viewModel.canUndo {
                                OverlayRescueActionButton(
                                    icon: "arrow.uturn.backward",
                                    title: "Undo Last Bus",
                                    costText: viewModel.boosterCounts[.undoTow, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.undoTow.coinCost)",
                                    fillColor: Theme.dangerAmber,
                                    isEnabled: viewModel.canAffordOrUseBooster(.undoTow)
                                ) {
                                    viewModel.activateBooster(.undoTow)
                                }
                            }

                            Button {
                                viewModel.restartLevel()
                            } label: {
                                Label("Restart Level", systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 14, weight: .black, design: .rounded))
                                    .foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(Color(red: 0.88, green: 0.90, blue: 0.94)))
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Image(systemName: "bus.fill")
                            .font(.system(size: 46))
                            .foregroundStyle(Color(red: 0.86, green: 0.24, blue: 0.26))

                        Text("LOADING BAYS FULL!")
                            .font(.system(size: 23, weight: .black, design: .rounded))
                            .foregroundStyle(Theme.ink)

                        Text(message)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.inkSoft)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 10)

                        VStack(spacing: 10) {
                            if viewModel.canAddExtraBay {
                                OverlayRescueActionButton(
                                    icon: "plus.rectangle.on.rectangle.fill",
                                    title: "Unlock +1 Slot & Continue",
                                    costText: viewModel.boosterCounts[.extraBay, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.extraBay.coinCost)",
                                    fillColor: Theme.positive,
                                    isEnabled: viewModel.canAffordOrUseBooster(.extraBay)
                                ) {
                                    viewModel.activateBooster(.extraBay)
                                }
                            }

                            OverlayRescueActionButton(
                                icon: "wand.and.stars",
                                title: "Align Stream to Parked Buses",
                                costText: viewModel.boosterCounts[.sortQueues, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.sortQueues.coinCost)",
                                fillColor: Color(red: 0.52, green: 0.28, blue: 0.82),
                                isEnabled: viewModel.canAffordOrUseBooster(.sortQueues)
                            ) {
                                viewModel.activateBooster(.sortQueues)
                            }

                            HStack(spacing: 12) {
                                if viewModel.canUndo {
                                    let canAffordUndo = viewModel.canAffordOrUseBooster(.undoTow)
                                    Button {
                                        viewModel.activateBooster(.undoTow)
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: "arrow.uturn.backward")
                                            Text("Tow Last Bus")
                                            Text(viewModel.boosterCounts[.undoTow, default: 0] > 0 ? "•" : "\(BoosterType.undoTow.coinCost)")
                                                .font(.system(size: 10.5, weight: .black, design: .monospaced))
                                                .opacity(0.9)
                                        }
                                        .font(.system(size: 13, weight: .black, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(Theme.dangerAmber))
                                        .opacity(canAffordUndo ? 1.0 : 0.56)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    viewModel.restartLevel()
                                } label: {
                                    Label("Restart", systemImage: "arrow.counterclockwise")
                                        .font(.system(size: 13.5, weight: .black, design: .rounded))
                                        .foregroundStyle(Theme.ink)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(Color(red: 0.88, green: 0.90, blue: 0.94)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                case .playing:
                    EmptyView()
                }
            }
            .padding(24)
            .frame(maxWidth: 360)
            .background(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color.white)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .strokeBorder(Color(red: 0.24, green: 0.58, blue: 0.98), lineWidth: 3)
                    )
                    .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
            )
            .padding(20)
        }
    }
}

private struct OverlayRescueActionButton: View {
    let icon: String
    let title: String
    let costText: String
    let fillColor: Color
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon)
                Text(title)
                Spacer()
                Text(costText)
                    .font(.system(size: 12, weight: .black, design: .monospaced))
            }
            .font(.system(size: 14, weight: .black, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(Capsule().fill(fillColor))
            .opacity(isEnabled ? 1.0 : 0.56)
        }
        .buttonStyle(.plain)
    }
}

/// Minimal circular booster button with a crisp 1-word micro-label underneath.
private struct LargeRoundBoosterButton: View {
    let icon: String
    let secondaryIcon: String?
    let label: String
    let accentColor: Color
    let diameter: CGFloat
    let badgeText: String?
    let badgeIsGreen: Bool
    let isActive: Bool
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        let d = diameter * 0.86
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    ZStack {
                        Circle()
                            .fill(isActive ? accentColor : Theme.card)
                            .frame(width: d, height: d)
                            .shadow(color: Theme.ambientShadow, radius: 8, y: 3)
                            .overlay(
                                Circle().strokeBorder(accentColor.opacity(isActive ? 0 : 0.18), lineWidth: 1)
                            )

                        HStack(spacing: 2) {
                            Image(systemName: icon)
                                .font(.system(size: d * 0.34, weight: .semibold))
                            if let secondaryIcon {
                                Image(systemName: secondaryIcon)
                                    .font(.system(size: d * 0.18, weight: .bold))
                                    .offset(y: d * 0.10)
                            }
                        }
                        .foregroundStyle(isActive ? Color.white : accentColor)
                    }

                    if let badgeText {
                        Text(badgeText)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .frame(minWidth: 18, minHeight: 18)
                            .padding(.horizontal, 2)
                            .background(Capsule().fill(badgeIsGreen ? Theme.ink : Theme.inkFaint))
                            .overlay(Capsule().strokeBorder(Theme.card, lineWidth: 1.5))
                            .offset(x: 3, y: -3)
                    }
                }

                Text(label)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(isActive ? accentColor : Theme.inkSoft)
            }
            .opacity(isDisabled ? 0.5 : 1.0)
            .scaleEffect(isActive ? 1.06 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
    }
}

/// Lightweight pastel confetti burst displayed behind the victory card on level clear.
private struct VictoryConfettiBurstView: View {
    @State private var expanded = false

    private let palette: [Color] = [
        PassengerColor.crimson.primaryColor,
        PassengerColor.cyan.primaryColor,
        PassengerColor.amber.primaryColor,
        PassengerColor.emerald.primaryColor,
        PassengerColor.amethyst.primaryColor,
        PassengerColor.magenta.primaryColor
    ]

    var body: some View {
        ZStack {
            ForEach(0..<22, id: \.self) { idx in
                let angle = Double(idx) * (2.0 * .pi / 22.0) + Double(idx % 3) * 0.14
                let radius: CGFloat = expanded ? CGFloat(130 + (idx % 4) * 38) : 8
                let dx = CGFloat(cos(angle)) * radius
                let dy = CGFloat(sin(angle)) * radius - (expanded ? 24 : 0)

                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(palette[idx % palette.count])
                    .frame(width: idx % 2 == 0 ? 9 : 6, height: idx % 2 == 0 ? 5 : 10)
                    .rotationEffect(.degrees(expanded ? Double(idx * 47) : 0))
                    .offset(x: dx, y: dy)
                    .opacity(expanded ? 0.0 : 0.95)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 1.25)) {
                expanded = true
            }
        }
    }
}

/// Animated floating coin popup pill (`+amount`, coin icon, and optional chain/VIP label) that drifts upward and fades out.
private struct FloatingCoinRewardView: View {
    let reward: FloatingCoinReward

    @State private var animateUp: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "dollarsign.circle.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Theme.gold)

            Text("+\(reward.amount)")
                .font(.system(size: 11.5, weight: .black, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(reward.isFever ? Color(red: 0.36, green: 0.21, blue: 0.02) : Theme.ink)

            if let label = reward.label, !label.isEmpty {
                Text(label)
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .tracking(0.3)
                    .foregroundStyle(reward.isFever ? Color.white : Color(red: 0.48, green: 0.30, blue: 0.02))
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule().fill(
                            reward.isFever ? Theme.gold : Theme.gold.opacity(0.20)
                        )
                    )
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill(
                    reward.isFever
                        ? Color(red: 1.0, green: 0.95, blue: 0.78)
                        : Theme.card.opacity(0.96)
                )
                .overlay(
                    Capsule().strokeBorder(
                        reward.isFever ? Theme.gold : Theme.gold.opacity(0.65),
                        lineWidth: reward.isFever ? 1.25 : 0.9
                    )
                )
        )
        .shadow(color: reward.isFever ? Theme.gold.opacity(0.35) : Theme.ambientShadow, radius: 5, y: 2)
        .scaleEffect(animateUp ? 1.05 : 0.90)
        .offset(y: animateUp ? -28 : 0)
        .opacity(animateUp ? 0.0 : 1.0)
        .onAppear {
            withAnimation(.easeOut(duration: 0.95)) {
                animateUp = true
            }
        }
    }
}

/// Full-bounds non-interactive SwiftUI `.sensoryFeedback` bridge mounted as an overlay on active
/// windows/sheets so iOS 17+ routes crisp tactile pulses natively with zero animation wrapping.
struct SensoryFeedbackBridgeView: View {
    let isActive: Bool
    private let bus = TactileFeedbackEngine.shared.hapticBus

    var body: some View {
        Color.clear
            .allowsHitTesting(false)
            .transaction { $0.animation = nil }
            .sensoryFeedback(trigger: bus.latestTrigger) { _, trigger in
                guard isActive, let trigger else { return nil }
                switch trigger.event {
                case .busTap:
                    return .impact(flexibility: .rigid, intensity: 0.95)
                case .passengerBoard:
                    return .impact(flexibility: .soft, intensity: 0.72)
                case .blocked:
                    return .warning
                case .booster:
                    return .impact(weight: .heavy, intensity: 1.0)
                case .levelWin:
                    return .success
                case .levelLose:
                    return .error
                }
            }
    }
}

/// Compact floating diagnostics strip shown ONLY while Debug Mode is turned ON.
private struct DebugTelemetryHUDView: View {
    let onTapExport: () -> Void
    private var telemetry: PerformanceTelemetryManager { PerformanceTelemetryManager.shared }

    private var thermalColor: Color {
        switch telemetry.thermalRawValue {
        case 0: return Theme.positive
        case 1: return Theme.gold
        case 2: return Theme.dangerAmber
        default: return Color(red: 0.90, green: 0.22, blue: 0.24)
        }
    }

    var body: some View {
        if telemetry.isDebugModeEnabled {
            Button(action: onTapExport) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(thermalColor)
                        .frame(width: 6, height: 6)
                    Text(
                        String(
                            format: "%.0f FPS • %.0f%% • %.0fMB • L%d/B%d/C%d",
                            telemetry.fpsEstimate,
                            telemetry.cpuUsagePercent,
                            telemetry.memoryFootprintMB,
                            telemetry.recentLotRendersPerSec,
                            telemetry.recentBayRendersPerSec,
                            telemetry.recentCarouselRendersPerSec
                        )
                    )
                    .font(.system(size: 9.0, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    Image(systemName: "icloud.and.arrow.up")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.black.opacity(0.72)))
            }
            .buttonStyle(.plain)
            .padding(.leading, 8)
            .padding(.bottom, 2)
        }
    }
}
