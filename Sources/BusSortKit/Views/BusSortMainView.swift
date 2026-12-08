import SwiftUI

/// Primary container view for Anya's Bus Sorting (100% Ad-Free), matching the exact vertical & horizontal
/// proportions of the reference layout for Queue, Bays, Grid, and Controls while using the 3D little train capsules:
/// - Top 42.5% height: Sunlit Meadow Queue (`29.5%`) + Flared Trapezoidal Diagonal Bays Island (`14.5%`, overlapping by `1.5%`)
/// - Middle 44.0% height: Light Cool-Grey Parking Lot Grid with 3D Little Train Capsules
/// - Bottom 13.5% height: 4 Large Chunky Circular 3D Booster Buttons with top-right count badges
public struct BusSortMainView: View {
    @StateObject private var viewModel: GameViewModel
    @State private var showingLevelSheet = false
    @State private var menuSheetInitialTab: MenuSheetTab = .settings
    @State private var showingGuideSheet = false
    @State private var boardAnchors = BoardAnchors()
    @Environment(\.scenePhase) private var scenePhase

    public init(initialLevel: Int? = nil) {
        _viewModel = StateObject(wrappedValue: GameViewModel(levelNumber: initialLevel))
    }

    public var body: some View {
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
            let maxGridH = max(160, gridAreaHeight - 26)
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
                    // =========================================================================
                    // 1. TOP 35.7%: QUEUE + UPRIGHT LOADING DOCK BAYS (Aligned to boardWidth)
                    // =========================================================================
                    ZStack(alignment: .top) {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            HoldingBaysView(
                                holdingBays: viewModel.holdingBays,
                                buses: viewModel.buses,
                                activeEvents: viewModel.activeBoardingEvents,
                                cellSize: cellSize,
                                canUnlockExtraBay: viewModel.canAddExtraBay,
                                extraBayFreeCount: viewModel.boosterCounts[.extraBay, default: 0],
                                isVIPBoostSelected: viewModel.isVIPAirliftModeActive,
                                isDangerLowBays: viewModel.isDangerLowBays,
                                busVisualStyle: viewModel.busVisualStyle,
                                turboBayIndex: viewModel.turboBayIndex,
                                turboBayColor: viewModel.turboBayColor,
                                onSelectVIPBay: {
                                    viewModel.activateBooster(.vipAirlift)
                                },
                                onUnlockExtraBay: {
                                    viewModel.activateBooster(.extraBay)
                                }
                            )
                            .frame(width: boardWidth, height: baysHeight)
                        }
                        .frame(width: boardWidth, height: topBayQueueTotalHeight)

                        // Queue & 28-Row Revolving Carousel anchored at the top (Circle loads 1st, then Queues)
                        StationQueuesView(
                            circlePassengers: viewModel.circlePassengers,
                            queues: viewModel.queues,
                            activeBayColors: activeBayBusColors,
                            activeEvents: viewModel.activeBoardingEvents,
                            isFeverMode: viewModel.isFeverMode,
                            isZenMode: viewModel.isZenMode,
                            hasStrictBoardingGate: viewModel.levelConfig.hasStrictBoardingGate,
                            boardingGateWindow: viewModel.levelConfig.boardingGateWindow,
                            levelNumber: viewModel.levelConfig.levelNumber,
                            layoutArchetype: viewModel.levelConfig.layoutArchetype,
                            worldTheme: district,
                            coins: viewModel.coins,
                            isSoundEnabled: viewModel.isSoundEnabled,
                            onToggleSound: {
                                viewModel.toggleSound()
                            },
                            onRestart: {
                                viewModel.restartLevel()
                            },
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

                    // =========================================================================
                    // 2. MIDDLE 53.0%: 16x16 PARKING LOT GRID
                    // =========================================================================
                    ParkingLotGridView(
                        viewModel: viewModel,
                        explicitCellSize: cellSize
                    )
                    .frame(width: boardWidth, height: gridAreaHeight)

                    // =========================================================================
                    // 3. BOTTOM 10.5%: 4 LARGE ROUND BOOSTER CONTROLS
                    // =========================================================================
                    bottomBoosterDock(height: bottomControlsHeight)
                        .padding(.horizontal, 14)
                        .frame(width: boardWidth, height: bottomControlsHeight)
                }
                .frame(width: boardWidth, height: totalHeight)

                // Smooth Lot-to-Bay Bus Driving & VIP Airlift Overlay (shared "BusSortBoard" coordinate space)
                ZStack {
                    ForEach(viewModel.activeBusTransits) { transit in
                        let matchingBus = viewModel.buses.first(where: { $0.id == transit.busID })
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
                .allowsHitTesting(false)
                .zIndex(900)

                // Floating Coin Popups above bays on departure / Express Chain / VIP bonus
                ZStack {
                    ForEach(viewModel.floatingCoinRewards) { reward in
                        let anchorPoint: CGPoint = {
                            if let bayFrame = boardAnchors.bayFrames[reward.bayIndex] {
                                return CGPoint(x: bayFrame.midX, y: bayFrame.minY - 6)
                            }
                            return CGPoint(x: totalWidth * 0.5, y: queueHeight + 12)
                        }()
                        FloatingCoinRewardView(reward: reward)
                            .position(anchorPoint)
                    }
                }
                .allowsHitTesting(false)
                .zIndex(940)

                // macOS Keyboard Shortcuts (safe no-op when sheets are presented or Victory overlay is active)
                #if os(macOS)
                if !showingLevelSheet && !showingGuideSheet {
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
                #endif

                // Win / Loss Rescue Overlays (No Ads!)
                if viewModel.status != .playing {
                    endOfLevelOverlay
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                        .zIndex(1000)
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
            .coordinateSpace(name: "BusSortBoard")
            .onPreferenceChange(BoardAnchorsPreferenceKey.self) { anchors in
                boardAnchors = anchors
            }
        }
        .sheet(isPresented: $showingLevelSheet) {
            LevelAndCapacitySettingsSheet(viewModel: viewModel, initialTab: menuSheetInitialTab)
        }
        .sheet(isPresented: $showingGuideSheet) {
            GameGuideSheet()
                .presentationDetents([.medium, .large])
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .inactive || newPhase == .background {
                viewModel.saveProgress()
            }
        }
    }

    // MARK: - Subviews

    private var activeBayBusColors: Set<PassengerColor> {
        Set(
            viewModel.buses.flatMap { bus -> [PassengerColor] in
                if case .inBay = bus.state, !bus.isFull {
                    return bus.activeAcceptedColors
                }
                return []
            }
        )
    }

    private func bottomBoosterDock(height: CGFloat) -> some View {
        let buttonDiameter = max(50, min(64, height * 0.64))
        return HStack(spacing: 16) {
            // 1. Queue Align
            LargeRoundBoosterButton(
                icon: "bus.fill",
                secondaryIcon: "person.2.fill",
                label: "Align",
                topColor: Theme.accent,
                bottomColor: Theme.accent,
                diameter: buttonDiameter,
                badgeText: "\(viewModel.boosterCounts[.sortQueues, default: 0])",
                badgeIsGreen: viewModel.boosterCounts[.sortQueues, default: 0] > 0,
                isActive: false,
                isDisabled: activeBayBusColors.isEmpty
            ) {
                viewModel.activateBooster(.sortQueues)
            }

            // 2. Undo / Tow Back
            LargeRoundBoosterButton(
                icon: "arrow.uturn.backward",
                secondaryIcon: nil,
                label: "Undo",
                topColor: Color(red: 0.33, green: 0.62, blue: 0.86),
                bottomColor: Color(red: 0.33, green: 0.62, blue: 0.86),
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
                topColor: Color(red: 0.60, green: 0.44, blue: 0.88),
                bottomColor: Color(red: 0.60, green: 0.44, blue: 0.88),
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
                topColor: Theme.gold,
                bottomColor: Theme.gold,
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
                                let canAffordUndo = viewModel.canAffordOrUseBooster(.undoTow)
                                Button {
                                    viewModel.activateBooster(.undoTow)
                                } label: {
                                    HStack {
                                        Image(systemName: "arrow.uturn.backward")
                                        Text("Undo Last Bus")
                                        Spacer()
                                        Text(viewModel.boosterCounts[.undoTow, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.undoTow.coinCost)")
                                            .font(.system(size: 12, weight: .black, design: .monospaced))
                                    }
                                    .font(.system(size: 14, weight: .black, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(Theme.dangerAmber))
                                    .opacity(canAffordUndo ? 1.0 : 0.56)
                                }
                                .buttonStyle(.plain)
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
                                let canAffordBay = viewModel.canAffordOrUseBooster(.extraBay)
                                Button {
                                    viewModel.activateBooster(.extraBay)
                                } label: {
                                    HStack {
                                        Image(systemName: "plus.rectangle.on.rectangle.fill")
                                        Text("Unlock +1 Slot & Continue")
                                        Spacer()
                                        Text(viewModel.boosterCounts[.extraBay, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.extraBay.coinCost)")
                                            .font(.system(size: 12, weight: .black, design: .monospaced))
                                    }
                                    .font(.system(size: 14, weight: .black, design: .rounded))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(Theme.positive))
                                    .opacity(canAffordBay ? 1.0 : 0.56)
                                }
                                .buttonStyle(.plain)
                            }

                            let canAffordAlign = viewModel.canAffordOrUseBooster(.sortQueues)
                            Button {
                                viewModel.activateBooster(.sortQueues)
                            } label: {
                                HStack {
                                    Image(systemName: "wand.and.stars")
                                    Text("Align Stream to Parked Buses")
                                    Spacer()
                                    Text(viewModel.boosterCounts[.sortQueues, default: 0] > 0 ? "FREE" : "🪙 \(BoosterType.sortQueues.coinCost)")
                                        .font(.system(size: 12, weight: .black, design: .monospaced))
                                }
                                .font(.system(size: 14, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(Color(red: 0.52, green: 0.28, blue: 0.82)))
                                .opacity(canAffordAlign ? 1.0 : 0.56)
                            }
                            .buttonStyle(.plain)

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

/// Minimal circular booster button with a crisp 1-word micro-label underneath.
private struct LargeRoundBoosterButton: View {
    let icon: String
    let secondaryIcon: String?
    let label: String
    let topColor: Color
    let bottomColor: Color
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
                            .fill(isActive ? topColor : Theme.card)
                            .frame(width: d, height: d)
                            .shadow(color: Theme.ambientShadow, radius: 8, y: 3)
                            .overlay(
                                Circle().strokeBorder(topColor.opacity(isActive ? 0 : 0.18), lineWidth: 1)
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
                        .foregroundStyle(isActive ? Color.white : topColor)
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
                    .foregroundStyle(isActive ? topColor : Theme.inkSoft)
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

private enum MenuSheetTab: String, CaseIterable, Identifiable {
    case settings = "Settings"
    case levels = "Levels"
    var id: String { rawValue }
}

/// Interactive sheet for jumping to any level and customizing vehicle capacities (3, 9, 18, 27).
private struct LevelAndCapacitySettingsSheet: View {
    @ObservedObject var viewModel: GameViewModel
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
                            Text("Current: L\(viewModel.levelConfig.levelNumber)")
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
                        .onAppear {
                            let target = selectedRangeIndex
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                                chipProxy.scrollTo(target, anchor: .center)
                            }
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
                                    Text(LevelConfig.forLevel(lvl).layoutArchetype.title)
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
                    Text("Completed: \(viewModel.completedLevels.count) / \(maxSelectableLevel)  •  Gold border = Boss Level")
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

/// Short visual reference card explaining every bus size, special bus, and board mechanic with live mini previews.
private struct GameGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Bus Sizes Strip
                    VStack(alignment: .leading, spacing: 8) {
                        Text("BUS SIZES (LONGER BUS = MORE SEATS)")
                            .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            sizePreview(label: "Car", seats: 3, length: 30, color: .crimson)
                            sizePreview(label: "Minibus", seats: 9, length: 42, color: .cyan)
                            sizePreview(label: "Coach", seats: 18, length: 54, color: .tangerine)
                            sizePreview(label: "XL", seats: 27, length: 66, color: .amethyst)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.secondary.opacity(0.10)))
                    }

                    // 2. Special Buses & Mechanics
                    VStack(alignment: .leading, spacing: 8) {
                        Text("SPECIAL BUSES & MECHANICS")
                            .font(.system(size: 11.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(.secondary)

                        guideRow(
                            title: "VIP Charter Shuttle (★, Level 12+)",
                            subtitle: "Champagne-gold wildcard shuttle! Automatically adapts to the first waiting passenger color once it docks in a bay."
                        ) {
                            UniformBusSpriteView(
                                color: .amber,
                                capacity: 9,
                                thickness: 18,
                                length: 46,
                                isWildcard: true,
                                hasAdoptedWildcardColor: false,
                                uprightCounterRotation: .degrees(-90)
                            )
                            .rotationEffect(.degrees(90))
                            .frame(width: 56, height: 22)
                        }

                        guideRow(
                            title: "Priority VIP Rider (👑, Level 24+)",
                            subtitle: "Crowned VIP passengers! Board them before their move counter runs out to earn a 2× coin bonus."
                        ) {
                            CutePassengerPawnView(
                                color: .amethyst,
                                size: 28,
                                isMatchingBay: true,
                                isVIPRider: true,
                                vipMovesRemaining: 4
                            )
                            .frame(width: 56, height: 28)
                        }

                        guideRow(
                            title: "Half-and-Half (Split) Coach",
                            subtitle: "Front half boards the front color, rear half boards the back color. Departs only once BOTH halves are full!"
                        ) {
                            UniformBusSpriteView(
                                color: .crimson,
                                secondaryColor: .cyan,
                                capacity: 18,
                                thickness: 18,
                                length: 54
                            )
                            .rotationEffect(.degrees(90))
                            .frame(width: 56, height: 22)
                        }

                        guideRow(
                            title: "Mystery Bus (?)",
                            subtitle: "Color stays hidden until an adjacent bus leaves or its exit lane opens. The chevron shows its direction."
                        ) {
                            UniformBusSpriteView(
                                color: .cobalt,
                                capacity: 9,
                                thickness: 18,
                                length: 46,
                                isMystery: true,
                                uprightCounterRotation: .degrees(-90)
                            )
                            .rotationEffect(.degrees(90))
                            .frame(width: 56, height: 22)
                        }

                        guideRow(
                            title: "Ice-Locked Bus (🔒)",
                            subtitle: "Frozen in place. Every bus you dispatch lowers the countdown by 1 until the ice melts."
                        ) {
                            UniformBusSpriteView(
                                color: .emerald,
                                capacity: 9,
                                thickness: 18,
                                length: 46,
                                lockRemaining: 2,
                                uprightCounterRotation: .degrees(-90)
                            )
                            .rotationEffect(.degrees(90))
                            .frame(width: 56, height: 22)
                        }

                        guideRow(
                            title: "Rush-Hour Countdown (⏱)",
                            subtitle: "Ticks down on every move! Dispatch this bus before its timer hits 0 or the level fails."
                        ) {
                            UniformBusSpriteView(
                                color: .tangerine,
                                capacity: 9,
                                thickness: 18,
                                length: 46,
                                moveDeadline: 5,
                                uprightCounterRotation: .degrees(-90)
                            )
                            .rotationEffect(.degrees(90))
                            .frame(width: 56, height: 22)
                        }

                        guideRow(
                            title: "Rare Sparkle Bus (✦)",
                            subtitle: "Rare specialty color — only 1–2 exist on the board. Watch for its matching passenger block!"
                        ) {
                            UniformBusSpriteView(
                                color: .lime,
                                capacity: 9,
                                thickness: 18,
                                length: 46
                            )
                            .rotationEffect(.degrees(90))
                            .frame(width: 56, height: 22)
                        }

                        guideRow(
                            title: "Planter Curb & Boss Gold Gate",
                            subtitle: "Curbs block exit lanes permanently. On Boss levels (every 5th from L25), only the 6 bright rows inside the gold GATE can board."
                        ) {
                            VStack(spacing: 4) {
                                HStack(spacing: 2) {
                                    Text("GATE")
                                        .font(.system(size: 7.5, weight: .black, design: .rounded))
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 7, weight: .black))
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(Theme.gold))

                                ZStack {
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color(red: 0.84, green: 0.86, blue: 0.88))
                                    Circle()
                                        .fill(Color(red: 0.30, green: 0.74, blue: 0.36))
                                        .frame(width: 11, height: 11)
                                }
                                .frame(width: 18, height: 18)
                            }
                            .frame(width: 56)
                        }

                        guideRow(
                            title: "Underground Deck (Level 35+)",
                            subtitle: "Hidden buses sit beneath surface traffic. Clear every surface bus above them and they pop up ready to roll!"
                        ) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color(red: 0.16, green: 0.21, blue: 0.30).opacity(0.18))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(
                                                PassengerColor.cyan.primaryColor.opacity(0.70),
                                                style: StrokeStyle(lineWidth: 1.1, dash: [3, 2])
                                            )
                                    )
                                    .frame(width: 44, height: 18)
                                    .offset(x: 4, y: 5)

                                UniformBusSpriteView(
                                    color: .cyan,
                                    capacity: 9,
                                    thickness: 12,
                                    length: 36
                                )
                                .rotationEffect(.degrees(90))
                                .opacity(0.45)
                                .offset(x: 4, y: 5)

                                UniformBusSpriteView(
                                    color: .crimson,
                                    capacity: 3,
                                    thickness: 13,
                                    length: 26
                                )
                                .rotationEffect(.degrees(90))
                                .shadow(color: Theme.ambientShadow, radius: 2.5, y: 1.5)
                                .offset(x: -7, y: -4)
                            }
                            .frame(width: 56, height: 32)
                        }

                        guideRow(
                            title: "Garage Tunnel (Level 28+)",
                            subtitle: "Spawns queued buses whenever its exit lane clears. The blue badge shows how many buses remain inside."
                        ) {
                            ZStack(alignment: .topTrailing) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    Color(red: 0.30, green: 0.35, blue: 0.44),
                                                    Color(red: 0.18, green: 0.22, blue: 0.30)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .strokeBorder(Color.white.opacity(0.45), lineWidth: 1)
                                        )
                                        .frame(width: 40, height: 24)

                                    HStack(spacing: 3) {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(Color.black.opacity(0.55))
                                            .frame(width: 18, height: 14)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 9, weight: .black))
                                            .foregroundStyle(Color.white.opacity(0.9))
                                    }
                                }

                                Text("3")
                                    .font(.system(size: 8.5, weight: .black, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundStyle(.white)
                                    .frame(width: 15, height: 15)
                                    .background(
                                        Circle()
                                            .fill(Theme.accent)
                                            .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.25))
                                    )
                                    .offset(x: 4, y: -4)
                            }
                            .frame(width: 56, height: 32)
                        }

                        guideRow(
                            title: "Linked Tandem Pair (Level 45+)",
                            subtitle: "Two buses joined by a gold coupler launch together! Make sure BOTH exit paths are clear and 2 bays are open."
                        ) {
                            ZStack {
                                HStack(spacing: 5) {
                                    UniformBusSpriteView(
                                        color: .crimson,
                                        capacity: 3,
                                        thickness: 12,
                                        length: 22
                                    )
                                    .rotationEffect(.degrees(90))
                                    .frame(width: 22, height: 12)

                                    UniformBusSpriteView(
                                        color: .amber,
                                        capacity: 3,
                                        thickness: 12,
                                        length: 22
                                    )
                                    .rotationEffect(.degrees(90))
                                    .frame(width: 22, height: 12)
                                }

                                Capsule()
                                    .fill(Theme.gold)
                                    .overlay(Capsule().strokeBorder(Color.white, lineWidth: 1))
                                    .frame(width: 14, height: 6)
                                    .shadow(color: Theme.gold.opacity(0.45), radius: 2, y: 1)
                            }
                            .frame(width: 56, height: 28)
                        }

                        guideRow(
                            title: "Color-Keyed Barrier (Level 22+)",
                            subtitle: "Blocks the lane until any full bus of the matching color departs — then the gate drops open!"
                        ) {
                            ZStack {
                                HStack(spacing: 0) {
                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(Color(red: 0.36, green: 0.41, blue: 0.48))
                                        .frame(width: 5, height: 18)

                                    Capsule()
                                        .fill(PassengerColor.emerald.primaryColor)
                                        .overlay(
                                            HStack(spacing: 5) {
                                                ForEach(0..<4, id: \.self) { _ in
                                                    Rectangle()
                                                        .fill(Color.white.opacity(0.65))
                                                        .frame(width: 3, height: 9)
                                                        .rotationEffect(.degrees(22))
                                                }
                                            }
                                            .clipped()
                                        )
                                        .overlay(
                                            Capsule().strokeBorder(Color.white.opacity(0.85), lineWidth: 0.8)
                                        )
                                        .frame(width: 38, height: 7)

                                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                                        .fill(Color(red: 0.36, green: 0.41, blue: 0.48))
                                        .frame(width: 5, height: 18)
                                }

                                ZStack {
                                    Circle()
                                        .fill(PassengerColor.emerald.primaryColor)
                                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.25))
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 7.5, weight: .black))
                                        .foregroundStyle(.white)
                                }
                                .frame(width: 16, height: 16)
                                .shadow(color: PassengerColor.emerald.primaryColor.opacity(0.35), radius: 2, y: 1)
                            }
                            .frame(width: 56, height: 28)
                        }

                        guideRow(
                            title: "Turbo Bonus Bay (⚡, Level 18+)",
                            subtitle: "Park a matching-color bus in the ⚡ bay for +25 bonus coins and +35% Fever! Any bus can still park there normally."
                        ) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(PassengerColor.magenta.primaryColor.opacity(0.16))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(PassengerColor.magenta.primaryColor.opacity(0.84), lineWidth: 1.5)
                                    )
                                    .shadow(color: PassengerColor.magenta.primaryColor.opacity(0.30), radius: 3, y: 0)
                                    .frame(width: 18, height: 34)
                                    .rotationEffect(.degrees(HoldingBaysView.echelonAngleDegrees))

                                ZStack {
                                    Circle()
                                        .fill(PassengerColor.magenta.primaryColor)
                                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.25))
                                    Image(systemName: "bolt.fill")
                                        .font(.system(size: 8.5, weight: .black))
                                        .foregroundStyle(.white)
                                }
                                .frame(width: 16, height: 16)
                                .shadow(color: PassengerColor.magenta.primaryColor.opacity(0.32), radius: 2, y: 1)
                            }
                            .frame(width: 56, height: 34)
                        }
                    }
                }
                .padding(18)
            }
            .navigationTitle("Game Guide")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Got It") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func sizePreview(label: String, seats: Int, length: CGFloat, color: PassengerColor) -> some View {
        VStack(spacing: 5) {
            ZStack {
                UniformBusSpriteView(color: color, capacity: seats, thickness: 16, length: length)
            }
            .frame(height: 68, alignment: .bottom)
            Text("\(seats) seats")
                .font(.system(size: 11, weight: .black, design: .rounded))
            Text(label)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func guideRow<Icon: View>(
        title: String,
        subtitle: String,
        @ViewBuilder icon: () -> Icon
    ) -> some View {
        HStack(spacing: 12) {
            icon()
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                Text(subtitle)
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.secondary.opacity(0.09)))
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

/// Host wrapper driving the `Animatable` lot-to-bay bus transit animation from `0 -> 1`.
private struct BusDrivingTransitHostView: View {
    let transit: ActiveBusTransit
    let cellSize: CGFloat
    let boardAnchors: BoardAnchors
    var isWildcard: Bool = false
    var hasAdoptedWildcardColor: Bool = false
    var isFeverMode: Bool = false
    var busVisualStyle: BusVisualStyle = .clayExtruded

    @State private var progress: CGFloat = 0.0

    var body: some View {
        BusDrivingTransitView(
            transit: transit,
            cellSize: cellSize,
            boardAnchors: boardAnchors,
            isWildcard: isWildcard,
            hasAdoptedWildcardColor: hasAdoptedWildcardColor,
            isFeverMode: isFeverMode,
            busVisualStyle: busVisualStyle,
            progress: progress
        )
        .onAppear {
            withAnimation(.easeInOut(duration: transit.duration)) {
                progress = 1.0
            }
        }
    }
}

/// Smooth `Animatable` overlay rendering a bus driving from its exact lot stall out along its
/// exit lane, around the perimeter ring road, and nose-first (`0°`) into its upright holding bay
/// (or arcing overhead via VIP Airlift).
private struct BusDrivingTransitView: View, Animatable {
    let transit: ActiveBusTransit
    let cellSize: CGFloat
    let boardAnchors: BoardAnchors
    let isWildcard: Bool
    let hasAdoptedWildcardColor: Bool
    let isFeverMode: Bool
    let busVisualStyle: BusVisualStyle
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        if let lotFrame = boardAnchors.lotGridFrame,
           let bayFrame = boardAnchors.bayFrames[transit.targetBayIndex] {
            let t = max(0.0, min(1.0, progress))
            let bayScale = boardAnchors.bayScale ?? 1.0
            let busThickness = HoldingBaysView.gridBusWidth(for: cellSize)
            let cellSpan = CGFloat(max(2, transit.cells.count))
            let busLength = max(busThickness * 1.4, cellSpan * cellSize - 2.6)

            // Exact lot center in `"BusSortBoard"` coordinates
            let rows = transit.cells.map(\.row)
            let cols = transit.cells.map(\.col)
            let minR = rows.min() ?? 0
            let maxR = rows.max() ?? 0
            let minC = cols.min() ?? 0
            let maxC = cols.max() ?? 0
            let spanCols = CGFloat(maxC - minC + 1)
            let spanRows = CGFloat(maxR - minR + 1)
            let startPt = CGPoint(
                x: lotFrame.minX + (CGFloat(minC) + spanCols * 0.5) * cellSize,
                y: lotFrame.minY + (CGFloat(minR) + spanRows * 0.5) * cellSize
            )

            // Exact parked center inside the fixed `-35°` echelon bay (nose-anchored at `padding(.top, 3.2)` curb)
            let scaledLength = busLength * bayScale
            let targetAngleDeg = HoldingBaysView.echelonAngleDegrees
            let targetTheta = targetAngleDeg * .pi / 180.0
            let dyLocal = -bayFrame.height * 0.5 + 3.2 + scaledLength * 0.5
            let endPt = CGPoint(
                x: bayFrame.midX - dyLocal * CGFloat(sin(targetTheta)),
                y: bayFrame.midY + dyLocal * CGFloat(cos(targetTheta))
            )

            let startAngleDeg = Self.degrees(for: transit.direction)

            if transit.isVIP {
                // VIP Airlift: elevated parabolic Bézier arc straight over traffic into `-35°` VIP bay 0
                let midX = (startPt.x + endPt.x) * 0.5
                let midY = min(startPt.y, endPt.y) - 62.0
                let u = 1.0 - t
                let px = u * u * startPt.x + 2.0 * u * t * midX + t * t * endPt.x
                let py = u * u * startPt.y + 2.0 * u * t * midY + t * t * endPt.y
                let lift = sin(t * .pi)
                let baseScale = 1.0 + (bayScale - 1.0) * t
                let activeScale = baseScale * (1.0 + 0.18 * lift)
                let angleDeg = Self.lerpShortestDegrees(from: startAngleDeg, to: targetAngleDeg, t: t)

                UniformBusSpriteView(
                    color: transit.color,
                    secondaryColor: transit.secondaryColor,
                    capacity: transit.capacity,
                    thickness: busThickness,
                    length: busLength,
                    isWildcard: isWildcard,
                    hasAdoptedWildcardColor: hasAdoptedWildcardColor,
                    uprightCounterRotation: .degrees(-angleDeg),
                    style: busVisualStyle
                )
                .rotationEffect(.degrees(angleDeg))
                .scaleEffect(activeScale)
                .shadow(color: Theme.gold.opacity(0.45 * lift), radius: 10 * lift, y: 0)
                .shadow(color: Theme.ink.opacity(0.26), radius: 4 + 10 * lift, y: 3 + 12 * lift)
                .position(x: px, y: py)
            } else {
                // Normal Drive: rounded-corner polyline out along facing direction -> perimeter road -> `-35°` nose-first into bay
                let waypoints = Self.buildDrivingWaypoints(
                    start: startPt,
                    end: endPt,
                    direction: transit.direction,
                    lotFrame: lotFrame,
                    targetAngleDegrees: targetAngleDeg
                )
                let sampled = Self.sampleSmoothedPolyline(waypoints, at: t, fallbackAngleDeg: startAngleDeg)

                // Smoothly blend angle into `-35°` over final approach so handoff to CurbsideLoadingBayView is seamless
                let finalApproachT = max(0.0, min(1.0, (t - 0.80) / 0.20))
                let blendedAngleDeg = Self.lerpShortestDegrees(from: sampled.angleDeg, to: targetAngleDeg, t: finalApproachT)

                // Uniform scale transitions cleanly over the final 35% into bayScale
                let scaleT = max(0.0, min(1.0, (t - 0.65) / 0.35))
                let activeScale = 1.0 + (bayScale - 1.0) * scaleT

                ZStack {
                    // Subtle fading motion/dust dots trailing behind the driving bus (warm gold during Express Chain Fever!)
                    ForEach(1...3, id: \.self) { trailIdx in
                        let trailT = max(0.0, t - CGFloat(trailIdx) * 0.032)
                        if trailT > 0.02 && t < 0.94 {
                            let trailPt = Self.sampleSmoothedPolyline(waypoints, at: trailT, fallbackAngleDeg: startAngleDeg).point
                            Circle()
                                .fill(
                                    isFeverMode
                                        ? Theme.gold.opacity(0.82 - Double(trailIdx) * 0.18)
                                        : Theme.slot.opacity(0.48 - Double(trailIdx) * 0.12)
                                )
                                .shadow(
                                    color: isFeverMode ? Theme.gold.opacity(0.45) : .clear,
                                    radius: isFeverMode ? 2.5 : 0
                                )
                                .frame(width: 5.5 - CGFloat(trailIdx) * 1.1, height: 5.5 - CGFloat(trailIdx) * 1.1)
                                .position(trailPt)
                        }
                    }

                    UniformBusSpriteView(
                        color: transit.color,
                        secondaryColor: transit.secondaryColor,
                        capacity: transit.capacity,
                        thickness: busThickness,
                        length: busLength,
                        isWildcard: isWildcard,
                        hasAdoptedWildcardColor: hasAdoptedWildcardColor,
                        uprightCounterRotation: .degrees(-blendedAngleDeg),
                        style: busVisualStyle
                    )
                    .rotationEffect(.degrees(blendedAngleDeg))
                    .scaleEffect(activeScale)
                    .shadow(color: Theme.ambientShadow, radius: 4, x: 0, y: 3)
                    .position(sampled.point)
                }
            }
        }
    }

    private static func degrees(for dir: GridDirection) -> Double {
        switch dir {
        case .up:    return 0
        case .right: return 90
        case .down:  return 180
        case .left:  return -90
        }
    }

    private static func lerpShortestDegrees(from a: Double, to b: Double, t: CGFloat) -> Double {
        var delta = (b - a).truncatingRemainder(dividingBy: 360.0)
        if delta > 180.0 { delta -= 360.0 }
        if delta < -180.0 { delta += 360.0 }
        return a + delta * Double(t)
    }

    private static func buildDrivingWaypoints(
        start: CGPoint,
        end: CGPoint,
        direction: GridDirection,
        lotFrame: CGRect,
        targetAngleDegrees: Double
    ) -> [CGPoint] {
        let pad: CGFloat = 11.0
        let leftX = lotFrame.minX - pad
        let rightX = lotFrame.maxX + pad
        let bottomY = lotFrame.maxY + pad
        let theta = targetAngleDegrees * .pi / 180.0
        let approachPt = CGPoint(
            x: end.x - 14.0 * CGFloat(sin(theta)),
            y: end.y + 14.0 * CGFloat(cos(theta))
        )
        let topLaneY = min(lotFrame.minY - pad, max(approachPt.y + 14.0, (lotFrame.minY + approachPt.y) * 0.5))

        var raw: [CGPoint] = [start]
        switch direction {
        case .up:
            raw.append(CGPoint(x: start.x, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        case .left:
            raw.append(CGPoint(x: leftX, y: start.y))
            raw.append(CGPoint(x: leftX, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        case .right:
            raw.append(CGPoint(x: rightX, y: start.y))
            raw.append(CGPoint(x: rightX, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        case .down:
            let sideX = (start.x <= lotFrame.midX) ? leftX : rightX
            raw.append(CGPoint(x: start.x, y: bottomY))
            raw.append(CGPoint(x: sideX, y: bottomY))
            raw.append(CGPoint(x: sideX, y: topLaneY))
            raw.append(CGPoint(x: approachPt.x, y: topLaneY))
        }
        raw.append(approachPt)
        raw.append(end)

        // Collapse near-duplicate consecutive vertices so tangents stay clean
        var cleaned: [CGPoint] = []
        for pt in raw {
            if let last = cleaned.last, hypot(pt.x - last.x, pt.y - last.y) < 1.5 {
                continue
            }
            cleaned.append(pt)
        }
        return cleaned.count >= 2 ? cleaned : [start, end]
    }

    /// Samples a corner-filleted polyline at normalized arc-length `t` (`0...1`) and returns smooth position & heading angle.
    private static func sampleSmoothedPolyline(
        _ pts: [CGPoint],
        at t: CGFloat,
        fallbackAngleDeg: Double
    ) -> (point: CGPoint, angleDeg: Double) {
        // Subdivide sharp corners with small quadratic fillets so turns glide smoothly
        var dense: [CGPoint] = []
        let cornerRadius: CGFloat = 14.0
        if pts.count <= 2 {
            dense = pts
        } else {
            dense.append(pts[0])
            for i in 1..<(pts.count - 1) {
                let prev = pts[i - 1]
                let curr = pts[i]
                let next = pts[i + 1]
                let d1 = hypot(curr.x - prev.x, curr.y - prev.y)
                let d2 = hypot(next.x - curr.x, next.y - curr.y)
                let r = min(cornerRadius, d1 * 0.42, d2 * 0.42)
                if r < 1.0 {
                    dense.append(curr)
                    continue
                }
                let entry = CGPoint(
                    x: curr.x - (curr.x - prev.x) / d1 * r,
                    y: curr.y - (curr.y - prev.y) / d1 * r
                )
                let exit = CGPoint(
                    x: curr.x + (next.x - curr.x) / d2 * r,
                    y: curr.y + (next.y - curr.y) / d2 * r
                )
                let filletSteps = 6
                for s in 0...filletSteps {
                    let u = CGFloat(s) / CGFloat(filletSteps)
                    let inv = 1.0 - u
                    let fx = inv * inv * entry.x + 2.0 * inv * u * curr.x + u * u * exit.x
                    let fy = inv * inv * entry.y + 2.0 * inv * u * curr.y + u * u * exit.y
                    dense.append(CGPoint(x: fx, y: fy))
                }
            }
            dense.append(pts[pts.count - 1])
        }

        var cumLen: [CGFloat] = [0]
        for i in 1..<dense.count {
            let d = hypot(dense[i].x - dense[i - 1].x, dense[i].y - dense[i - 1].y)
            cumLen.append(cumLen[i - 1] + d)
        }
        let totalLen = max(0.001, cumLen.last ?? 0.001)
        let targetDist = max(0, min(totalLen, t * totalLen))

        var seg = 0
        while seg + 1 < cumLen.count && cumLen[seg + 1] < targetDist {
            seg += 1
        }
        let s0 = cumLen[seg]
        let s1 = cumLen[min(seg + 1, cumLen.count - 1)]
        let frac = (s1 > s0) ? (targetDist - s0) / (s1 - s0) : 0
        let p0 = dense[seg]
        let p1 = dense[min(seg + 1, dense.count - 1)]
        let pt = CGPoint(x: p0.x + (p1.x - p0.x) * frac, y: p0.y + (p1.y - p0.y) * frac)

        // Compute tangent from a slightly wider look-ahead/behind window for silky rotation
        let dx = p1.x - p0.x
        let dy = p1.y - p0.y
        let angleDeg: Double
        if hypot(dx, dy) > 0.01 {
            angleDeg = Double(atan2(dy, dx)) * 180.0 / .pi + 90.0
        } else {
            angleDeg = fallbackAngleDeg
        }
        return (pt, angleDeg)
    }
}
