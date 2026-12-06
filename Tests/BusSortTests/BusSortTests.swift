import Foundation
import Testing
@testable import BusSortKit

@Suite("Anya's Bus Sorting Core Mechanics, Solvability & Regression Tests")
struct BusSortTests {

    @Test("Bus capacities are strictly [3, 9, 18, 27], 1:1 with grid lengths [2, 3, 4, 5], and match passenger totals")
    func testCapacityFootprintsAndPassengerParity() {
        #expect(Bus.allValidCapacities == [3, 9, 18, 27])
        for level in 1...55 {
            let generated = LevelGenerator.generate(levelNumber: level, customSeed: UInt64(1000 + level))
            #expect(generated.config.gridRows >= 16)
            #expect(generated.config.gridCols >= 16)

            var expectedTriadsByColor: [PassengerColor: Int] = [:]
            for bus in generated.buses {
                #expect([3, 9, 18, 27].contains(bus.capacity))
                #expect(bus.cells.count == Bus.gridLength(forCapacity: bus.capacity))
                #expect(bus.primaryCapacity % LevelConfig.groupBatchSize == 0)
                expectedTriadsByColor[bus.color, default: 0] += bus.primaryCapacity / LevelConfig.groupBatchSize
                if let sec = bus.secondaryColor {
                    #expect(sec != bus.color)
                    #expect(bus.secondaryCapacity % LevelConfig.groupBatchSize == 0)
                    expectedTriadsByColor[sec, default: 0] += bus.secondaryCapacity / LevelConfig.groupBatchSize
                }
            }

            var actualTriadsByColor: [PassengerColor: Int] = [:]
            for p in generated.circlePassengers {
                actualTriadsByColor[p.color, default: 0] += 1
            }
            for q in generated.queues {
                for p in q {
                    actualTriadsByColor[p.color, default: 0] += 1
                }
            }
            #expect(actualTriadsByColor == expectedTriadsByColor)
        }
    }

    @Test("Levels 1 through 55 are 100% solvable without boosters (including Boss, Strict Gate, Split & Countdown levels)")
    @MainActor
    func testLevels1To55SolvableWithoutBoosters() {
        for level in 1...55 {
            let generated = LevelGenerator.generate(levelNumber: level, customSeed: UInt64(5000 + level))
            #expect(LevelGenerator.verifySolvableWithoutBoosters(generated) == true)

            let vm = GameViewModel(
                levelNumber: level,
                animationsEnabled: false,
                persistenceEnabled: false
            )
            vm.applyGeneratedLevel(generated)

            for busID in generated.solutionOrder {
                let moved = vm.tapBus(busID)
                #expect(moved == true)
            }

            #expect(vm.status == .won)
            #expect(vm.remainingPassengersCount == 0)
            #expect(vm.remainingBusesInLotCount == 0)
        }
    }

    @Test("Countdown timer expiration sets .countdownExpired loss, resists bay-full boosters, and restores cleanly on Undo")
    @MainActor
    func testCountdownTimerExpirationPopupAndUndo() {
        let busA = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let timerBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)],
            moveDeadline: 1
        )
        let config = LevelConfig(
            levelNumber: 41,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.3
        )
        let circle = [
            Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
            Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1)
        ]
        let level = GeneratedLevel(
            config: config,
            buses: [busA, timerBus],
            circlePassengers: circle,
            queues: [[], []],
            solutionOrder: [timerBus.id, busA.id]
        )

        let vm = GameViewModel(levelNumber: 41, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Tap busA instead of timerBus -> timerBus hits 0 and expires
        let tapped = vm.tapBus(busA.id)
        #expect(tapped == true)
        #expect(vm.status.lossReason == .countdownExpired)
        #expect(vm.expiredBusID == timerBus.id)

        // Bay-full rescues (+1 Bay and Align Stream) MUST NOT clear a countdownExpired loss or consume charges
        let extraBayBefore = vm.boosterCounts[.extraBay, default: 0]
        let sortBefore = vm.boosterCounts[.sortQueues, default: 0]
        let baysBefore = vm.holdingBays.count
        vm.activateBooster(.extraBay)
        vm.activateBooster(.sortQueues)
        #expect(vm.status.lossReason == .countdownExpired)
        #expect(vm.boosterCounts[.extraBay, default: 0] == extraBayBefore)
        #expect(vm.boosterCounts[.sortQueues, default: 0] == sortBefore)
        #expect(vm.holdingBays.count == baysBefore)

        // Undo / Tow Last Bus cleanly restores timerBus back to moveDeadline == 1 and resumes playing
        #expect(vm.canUndo == true)
        vm.activateBooster(.undoTow)
        #expect(vm.status == .playing)
        #expect(vm.expiredBusID == nil)
        #expect(vm.bus(for: timerBus.id)?.moveDeadline == 1)

        // Now dispatch timerBus first and win cleanly
        #expect(vm.tapBus(timerBus.id) == true)
        #expect(vm.tapBus(busA.id) == true)
        #expect(vm.status == .won)
        #expect(vm.canUndo == false)
    }

    @Test("Align Stream (sortQueues) re-indexes circleSlot on Strict Gate Boss levels, supports Split Coaches, and pulls from queues")
    @MainActor
    func testSortQueuesOnStrictGateSplitCoachAndQueuePull() {
        // Strict Boarding Gate Boss level (L25: only circleSlots 0..<6 can board!)
        // Split Coach needs 9 crimson (primary) + 9 cyan (secondary).
        // Circle is 28/28 full of emerald (non-matching), while crimson & cyan wait in queues[0]!
        let splitBus = Bus(
            color: .crimson,
            capacity: 18,
            boardedCount: 9, // primary already full -> ONLY needs secondaryColor (.cyan)!
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2), GridCoord(row: 4, col: 2), GridCoord(row: 5, col: 2)],
            state: .inBay(bayIndex: 1),
            secondaryColor: .cyan,
            secondaryBoardedCount: 0
        )
        let blocker1 = Bus(color: .amethyst, capacity: 3, direction: .up, cells: [GridCoord(row: 2, col: 4), GridCoord(row: 3, col: 4)], state: .inBay(bayIndex: 2))
        let blocker2 = Bus(color: .tangerine, capacity: 3, direction: .up, cells: [GridCoord(row: 2, col: 6), GridCoord(row: 3, col: 6)], state: .inBay(bayIndex: 3))

        let config = LevelConfig.forLevel(25) // 4 bays (1 VIP + 3 regular), hasStrictBoardingGate == true, window == 6
        let fullCircle: [Passenger] = (0..<28).map { slot in
            Passenger(color: .emerald, queueIndex: -1, circleSlot: slot)
        }
        let leftQueue: [Passenger] = [
            Passenger(color: .cyan, queueIndex: 0),
            Passenger(color: .cyan, queueIndex: 0),
            Passenger(color: .cyan, queueIndex: 0),
            Passenger(color: .amethyst, queueIndex: 0),
            Passenger(color: .tangerine, queueIndex: 0)
        ]

        let vm = GameViewModel(levelNumber: 25, animationsEnabled: false, persistenceEnabled: false)
        let level = GeneratedLevel(
            config: config,
            buses: [splitBus, blocker1, blocker2],
            circlePassengers: fullCircle,
            queues: [leftQueue, []],
            solutionOrder: []
        )
        vm.applyGeneratedLevel(level)

        // Manually simulate bays full loss via saved state restoration
        let testDefaults = UserDefaults(suiteName: "com.anya.BusSortTests.sortQueues.\(UUID().uuidString)")!
        let snapshot = SavedActiveLevelState(
            config: config,
            seed: 42,
            buses: [splitBus, blocker1, blocker2],
            obstacles: [],
            holdingBays: [nil, splitBus.id, blocker1.id, blocker2.id],
            circlePassengers: fullCircle,
            queues: [leftQueue, []],
            solutionOrder: [],
            totalPassengersInLevel: (fullCircle.count + leftQueue.count) * 3,
            totalBoardedPassengers: 9,
            departedBusCount: 0
        )
        let saved = SavedGameProgress(currentLevel: 25, activeLevel: snapshot)
        GameProgressStore.save(saved, key: "testKey", defaults: testDefaults)

        let restoredVM = GameViewModel(
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: "testKey",
            storageDefaults: testDefaults
        )
        // Restoring with all 3 regular bays full and 0 circle matches evaluates to holdingBaysFull
        #expect(restoredVM.status.lossReason == .holdingBaysFull)

        // Activating Align Stream must:
        // 1. Detect splitBus's secondaryColor (.cyan)
        // 2. Pull .cyan from queues[0] into circleSlots 0..5
        // 3. Board and depart splitBus, resuming to .playing!
        restoredVM.activateBooster(.sortQueues)
        #expect(restoredVM.status == .playing)
        #expect(restoredVM.bus(for: splitBus.id)?.state == .departed)
        #expect(restoredVM.holdingBays[1] == nil)
        // Verify circle slots remain strictly contiguous 0..<count
        let slots = restoredVM.circlePassengers.compactMap(\.circleSlot).sorted()
        #expect(slots == Array(0..<restoredVM.circlePassengers.count))
    }

    @Test("Persistence save/restore normalizes .drivingToBay and .departing states without softlocking")
    @MainActor
    func testPersistenceNormalizationDuringTransitAndDeparture() {
        let suiteName = "com.anya.BusSortTests.persist.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        let key = "persistTest"

        let drivingBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)],
            state: .drivingToBay(bayIndex: 1)
        )
        let departingBus = Bus(
            color: .cobalt,
            capacity: 3,
            boardedCount: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 4), GridCoord(row: 3, col: 4)],
            state: .departing(bayIndex: 2)
        )
        let config = LevelConfig.forLevel(1)
        let snapshot = SavedActiveLevelState(
            config: config,
            seed: 99,
            buses: [drivingBus, departingBus],
            obstacles: [],
            holdingBays: [nil, drivingBus.id, departingBus.id, nil, nil],
            circlePassengers: [Passenger(color: .crimson, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [],
            totalPassengersInLevel: 6,
            totalBoardedPassengers: 3,
            departedBusCount: 0
        )
        GameProgressStore.save(SavedGameProgress(currentLevel: 1, activeLevel: snapshot), key: key, defaults: testDefaults)

        // Restoring with animationsEnabled: false normalizes:
        // - departingBus -> .departed (bay 2 freed)
        // - drivingBus -> .inBay(1) -> immediately boards crimson passenger -> departs -> wins level!
        let restored = GameViewModel(
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(restored.status == .won)
        #expect(restored.bus(for: drivingBus.id)?.state == .departed)
        #expect(restored.bus(for: departingBus.id)?.state == .departed)
        #expect(restored.holdingBays.allSatisfy { $0 == nil })
    }

    @Test("Hint prioritizes urgent countdown buses and matches Split Coach secondary colors")
    @MainActor
    func testHintPrioritizesCountdownAndSplitCoaches() {
        let regularBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let urgentTimerBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)],
            moveDeadline: 2
        )
        let config = LevelConfig.forLevel(41)
        let level1 = GeneratedLevel(
            config: config,
            buses: [regularBus, urgentTimerBus],
            circlePassengers: [Passenger(color: .crimson, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [regularBus.id, urgentTimerBus.id]
        )

        let vm = GameViewModel(levelNumber: 41, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level1)
        vm.requestHint()
        #expect(vm.hintedBusID == urgentTimerBus.id)

        // Test Split Coach secondaryColor matching when no urgent countdown bus exists
        let unrelatedBus = Bus(
            color: .emerald,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let splitBus = Bus(
            color: .crimson,
            capacity: 18,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5), GridCoord(row: 4, col: 5), GridCoord(row: 5, col: 5)],
            secondaryColor: .cyan
        )
        let level2 = GeneratedLevel(
            config: LevelConfig.forLevel(31),
            buses: [unrelatedBus, splitBus],
            circlePassengers: [Passenger(color: .cyan, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [unrelatedBus.id, splitBus.id]
        )
        vm.applyGeneratedLevel(level2)
        vm.requestHint()
        #expect(vm.hintedBusID == splitBus.id)
    }

    @Test("Zen Mode clears countdown moveDeadlines on L41+ and grants +1 regular holding bay")
    @MainActor
    func testZenModeClearsDeadlinesAndGrantsExtraBay() {
        let generated = LevelGenerator.generate(levelNumber: 41, customSeed: 4141)
        #expect(generated.buses.contains(where: { $0.moveDeadline != nil }))

        let vm = GameViewModel(
            levelNumber: 41,
            animationsEnabled: false,
            persistenceEnabled: false
        )
        vm.applyGeneratedLevel(generated)

        #expect(vm.isZenMode == false)
        let baseBayCount = vm.holdingBays.count
        #expect(vm.buses.contains(where: { $0.moveDeadline != nil }))

        vm.setZenMode(true)
        #expect(vm.isZenMode == true)
        #expect(vm.holdingBays.count == baseBayCount + 1)
        #expect(vm.buses.allSatisfy { $0.moveDeadline == nil })
    }

    @Test("L12+ spawns a VIP Charter Wildcard Shuttle that adopts the first waiting passenger color and boards cleanly")
    @MainActor
    func testWildcardShuttleSpawnsAdoptsColorAndBoards() {
        let earlyLevel = LevelGenerator.generate(levelNumber: 11, customSeed: 1111)
        #expect(earlyLevel.buses.allSatisfy { !$0.isWildcard })

        let l12 = LevelGenerator.generate(levelNumber: 12, customSeed: 1212)
        let wildcards = l12.buses.filter(\.isWildcard)
        #expect(wildcards.count == 1)
        if let wc = wildcards.first {
            #expect(wc.capacity == 3 || wc.capacity == 9)
            #expect(wc.secondaryColor == nil)
            #expect(!wc.isMystery)
            #expect(wc.moveDeadline == nil)
            #expect(wc.lockRemaining == 0)
            #expect(wc.isUnassignedWildcard == true)
        }

        var wildcardBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        wildcardBus.isWildcard = true

        let companionBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)]
        )
        let config = LevelConfig(
            levelNumber: 12,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.3
        )
        let level = GeneratedLevel(
            config: config,
            buses: [wildcardBus, companionBus],
            circlePassengers: [
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 0),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [wildcardBus.id, companionBus.id]
        )

        let vm = GameViewModel(levelNumber: 12, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        #expect(vm.bus(for: wildcardBus.id)?.isUnassignedWildcard == true)
        #expect(vm.tapBus(wildcardBus.id) == true)

        let updatedWildcard = vm.bus(for: wildcardBus.id)
        #expect(updatedWildcard?.hasAdoptedWildcardColor == true)
        #expect(updatedWildcard?.color == .cobalt)
        #expect(updatedWildcard?.state == .departed)
    }

    @Test("L24+ spawns Priority VIP Riders and boarding them awards +15 bonus coins with a VIP 2x floating reward")
    @MainActor
    func testPriorityVIPRiderSpawnsAndAwardsBonusCoins() {
        let l23 = LevelGenerator.generate(levelNumber: 23, customSeed: 2323)
        let l23VIPs = (l23.circlePassengers + l23.queues.flatMap { $0 }).filter(\.isVIPRider)
        #expect(l23VIPs.isEmpty)

        let l24 = LevelGenerator.generate(levelNumber: 24, customSeed: 2424)
        let l24VIPs = (l24.circlePassengers + l24.queues.flatMap { $0 }).filter(\.isVIPRider)
        #expect(l24VIPs.count >= 1)
        #expect(l24VIPs.allSatisfy { $0.vipMovesRemaining == 5 })

        let l40 = LevelGenerator.generate(levelNumber: 40, customSeed: 4040)
        let l40VIPs = (l40.circlePassengers + l40.queues.flatMap { $0 }).filter(\.isVIPRider)
        #expect(l40VIPs.count >= 2)
        #expect(l40VIPs.allSatisfy { $0.vipMovesRemaining == 5 })

        let config = LevelConfig(
            levelNumber: 24,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.3
        )

        let normalBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let extraNormalBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)]
        )
        let normalLevel = GeneratedLevel(
            config: config,
            buses: [normalBus, extraNormalBus],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [normalBus.id, extraNormalBus.id]
        )
        let normalVM = GameViewModel(levelNumber: 24, animationsEnabled: false, persistenceEnabled: false)
        normalVM.applyGeneratedLevel(normalLevel)
        let normalCoinsBefore = normalVM.coins
        #expect(normalVM.tapBus(normalBus.id) == true)
        let normalCoinsEarned = normalVM.coins - normalCoinsBefore

        let vipBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let extraVIPBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)]
        )
        var vipPassenger = Passenger(color: .crimson, queueIndex: -1, circleSlot: 0)
        vipPassenger.isVIPRider = true
        vipPassenger.vipMovesRemaining = 5
        let vipLevel = GeneratedLevel(
            config: config,
            buses: [vipBus, extraVIPBus],
            circlePassengers: [
                vipPassenger,
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [vipBus.id, extraVIPBus.id]
        )
        let vipVM = GameViewModel(levelNumber: 24, animationsEnabled: false, persistenceEnabled: false)
        vipVM.applyGeneratedLevel(vipLevel)
        let vipCoinsBefore = vipVM.coins
        #expect(vipVM.tapBus(vipBus.id) == true)
        let vipCoinsEarned = vipVM.coins - vipCoinsBefore

        #expect(vipCoinsEarned - normalCoinsEarned == 15)
        #expect(vipVM.floatingCoinRewards.contains(where: { ($0.label?.contains("VIP 2×") ?? false) && $0.amount >= 15 }))
    }

    @Test("Consecutive full-bus departures increment departureChainCount and emit escalating FloatingCoinReward entries")
    @MainActor
    func testExpressChainIncrementsAndEscalatesCoinRewards() {
        let bus1 = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let bus2 = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)]
        )
        let bus3 = Bus(
            color: .emerald,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 8), GridCoord(row: 3, col: 8)]
        )
        let bus4 = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 11), GridCoord(row: 3, col: 11)]
        )
        let config = LevelConfig(
            levelNumber: 5,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 4,
            targetFillDensity: 0.3
        )
        let level = GeneratedLevel(
            config: config,
            buses: [bus1, bus2, bus3, bus4],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1),
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 2),
                Passenger(color: .amber, queueIndex: -1, circleSlot: 3)
            ],
            queues: [[], []],
            solutionOrder: [bus1.id, bus2.id, bus3.id, bus4.id]
        )

        let vm = GameViewModel(levelNumber: 5, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        #expect(vm.departureChainCount == 0)

        #expect(vm.tapBus(bus1.id) == true)
        #expect(vm.departureChainCount == 1)
        let reward1 = vm.floatingCoinRewards.last

        #expect(vm.tapBus(bus2.id) == true)
        #expect(vm.departureChainCount == 2)
        let reward2 = vm.floatingCoinRewards.last

        #expect(vm.tapBus(bus3.id) == true)
        #expect(vm.departureChainCount == 3)
        let reward3 = vm.floatingCoinRewards.last

        #expect(reward1 != nil)
        #expect(reward2 != nil)
        #expect(reward3 != nil)
        if let r1 = reward1, let r2 = reward2, let r3 = reward3 {
            #expect(r2.amount > r1.amount)
            #expect(r3.amount >= r2.amount)
            #expect(r3.amount > r1.amount)
        }
    }

    @Test("Fresh GameViewModel defaults busVisualStyle to .clayExtruded (Option 1B)")
    @MainActor
    func testFreshViewModelDefaultsBusVisualStyleToClayExtruded() {
        let suiteName = "com.anya.BusSortTests.styleDefault.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        let key = "styleDefaultTest"

        let vm = GameViewModel(
            levelNumber: 1,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(vm.busVisualStyle == .clayExtruded)
        #expect(BusVisualStyle.allCases == [.clayExtruded, .mattePillow, .classicSatin])
    }

    @Test("Changing busVisualStyle to .mattePillow and .classicSatin persists via GameProgressStore and reloads accurately")
    @MainActor
    func testBusVisualStylePersistsAndReloadsAllStyles() {
        let suiteName = "com.anya.BusSortTests.stylePersist.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        let key = "stylePersistTest"

        let vm1 = GameViewModel(
            levelNumber: 5,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(vm1.busVisualStyle == .clayExtruded)

        // Change to .mattePillow and verify persisted + reloaded
        vm1.busVisualStyle = .mattePillow
        let loadedMatte = GameProgressStore.load(key: key, defaults: testDefaults)
        #expect(loadedMatte?.busVisualStyle == .mattePillow)

        let vm2 = GameViewModel(
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(vm2.busVisualStyle == .mattePillow)

        // Change to .classicSatin and verify persisted + reloaded
        vm2.busVisualStyle = .classicSatin
        let loadedClassic = GameProgressStore.load(key: key, defaults: testDefaults)
        #expect(loadedClassic?.busVisualStyle == .classicSatin)

        let vm3 = GameViewModel(
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(vm3.busVisualStyle == .classicSatin)

        // Round-trip back to .clayExtruded
        vm3.busVisualStyle = .clayExtruded
        let loadedClay = GameProgressStore.load(key: key, defaults: testDefaults)
        #expect(loadedClay?.busVisualStyle == .clayExtruded)

        let vm4 = GameViewModel(
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(vm4.busVisualStyle == .clayExtruded)
    }

    @Test("Decoding legacy SavedGameProgress JSON (missing busVisualStyle) succeeds and defaults to .clayExtruded")
    @MainActor
    func testLegacySavedGameProgressDecodesWithoutBusVisualStyle() throws {
        let legacyJSON = """
        {
            "currentLevel": 7,
            "highestUnlockedLevel": 10,
            "completedLevels": [1, 2, 3, 4, 5, 6],
            "isSoundEnabled": true,
            "isZenMode": false,
            "coins": 420,
            "boosterCounts": {"extraBay": 2},
            "customCapacityFilter": [3, 9, 18, 27]
        }
        """
        let data = try #require(legacyJSON.data(using: .utf8))
        let decoded = try JSONDecoder().decode(SavedGameProgress.self, from: data)
        #expect(decoded.currentLevel == 7)
        #expect(decoded.highestUnlockedLevel == 10)
        #expect(decoded.coins == 420)
        #expect(decoded.busVisualStyle == nil)

        // Store raw legacy JSON in UserDefaults and verify GameViewModel defaults to .clayExtruded
        let suiteName = "com.anya.BusSortTests.legacyStyle.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        let key = "legacyStyleTest"
        testDefaults.set(data, forKey: key)

        let restoredVM = GameViewModel(
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(restoredVM.levelConfig.levelNumber == 7)
        #expect(restoredVM.busVisualStyle == .clayExtruded)
    }

    @Test("resetAllProgress() resets busVisualStyle to .clayExtruded")
    @MainActor
    func testResetAllProgressResetsBusVisualStyleToClayExtruded() {
        let suiteName = "com.anya.BusSortTests.resetStyle.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        let key = "resetStyleTest"

        let vm = GameViewModel(
            levelNumber: 5,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        vm.busVisualStyle = .classicSatin
        #expect(vm.busVisualStyle == .classicSatin)

        vm.resetAllProgress()
        #expect(vm.busVisualStyle == .clayExtruded)

        // Reloading after reset also yields .clayExtruded
        let reloadedVM = GameViewModel(
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: key,
            storageDefaults: testDefaults
        )
        #expect(reloadedVM.busVisualStyle == .clayExtruded)
    }
}
