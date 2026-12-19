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
            let allBuses = generated.buses + generated.tunnels.flatMap(\.queuedBuses)
            for bus in allBuses {
                #expect([3, 9, 18, 27].contains(bus.capacity))
                #expect(bus.cells.count == Bus.gridLength(forCapacity: bus.capacity))
                #expect(bus.primaryCapacity % LevelConfig.groupBatchSize == 0)
                let primaryParityColor = bus.chameleonParityColor ?? bus.color
                expectedTriadsByColor[primaryParityColor, default: 0] += bus.primaryCapacity / LevelConfig.groupBatchSize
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

            var dispatchedViaLink = Set<UUID>()
            for busID in generated.solutionOrder {
                if dispatchedViaLink.contains(busID) {
                    continue
                }
                if let bus = vm.bus(for: busID),
                   let groupID = bus.linkedGroupID,
                   let partner = vm.buses.first(where: { $0.id != busID && $0.linkedGroupID == groupID && $0.state == .inLot }) {
                    dispatchedViaLink.insert(partner.id)
                }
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

        // Test Sequential Front-First Split Coach hinting:
        // Only the front cabin color (.crimson) matches until primary cabin fills, so .crimson hints splitBus
        // while a .cyan-only circle does NOT prematurely hint splitBus!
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
            circlePassengers: [Passenger(color: .crimson, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [unrelatedBus.id, splitBus.id]
        )
        vm.applyGeneratedLevel(level2)
        vm.requestHint()
        #expect(vm.hintedBusID == splitBus.id)

        // When only .cyan is in the circle, splitBus's rear cabin is still locked -> falls back to solutionOrder[0] (unrelatedBus)
        let level3 = GeneratedLevel(
            config: LevelConfig.forLevel(31),
            buses: [unrelatedBus, splitBus],
            circlePassengers: [Passenger(color: .cyan, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [unrelatedBus.id, splitBus.id]
        )
        vm.applyGeneratedLevel(level3)
        vm.requestHint()
        #expect(vm.hintedBusID == unrelatedBus.id)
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

    @Test("Multi-Layer Underground Deck blocks taps while covered and promotes to layer 0 once surface cover departs")
    @MainActor
    func testMultiLayerUndergroundDeckBlocksAndPromotes() {
        let surfaceBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 5), GridCoord(row: 5, col: 5)],
            layer: 0
        )
        let undergroundBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 5, col: 5), GridCoord(row: 6, col: 5)],
            layer: 1
        )
        let config = LevelConfig(
            levelNumber: 35,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.3
        )
        let level = GeneratedLevel(
            config: config,
            buses: [surfaceBus, undergroundBus],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [surfaceBus.id, undergroundBus.id]
        )

        let vm = GameViewModel(levelNumber: 35, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Tapping covered underground bus returns false and keeps it at layer 1 in the lot
        #expect(vm.tapBus(undergroundBus.id) == false)
        #expect(vm.bus(for: undergroundBus.id)?.layer == 1)
        #expect(vm.bus(for: undergroundBus.id)?.state == .inLot)

        // Dispatching covering surface bus promotes underground bus to layer 0
        #expect(vm.tapBus(surfaceBus.id) == true)
        #expect(vm.bus(for: undergroundBus.id)?.layer == 0)
        #expect(vm.bus(for: undergroundBus.id)?.state == .inLot)

        // Now the surfaced bus is playable and completes the level
        #expect(vm.tapBus(undergroundBus.id) == true)
        #expect(vm.status == .won)
    }

    @Test("Garage Tunnels roll out queuedBuses when spawn lane clears and prevent premature win while queued")
    @MainActor
    func testGarageTunnelRolloutAndWinGating() {
        let blockerBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 6), GridCoord(row: 5, col: 6)]
        )
        let queuedBus1 = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .right,
            cells: [GridCoord(row: 4, col: 7), GridCoord(row: 4, col: 6)]
        )
        let queuedBus2 = Bus(
            color: .emerald,
            capacity: 3,
            direction: .right,
            cells: [GridCoord(row: 4, col: 7), GridCoord(row: 4, col: 6)]
        )
        let tunnel = GarageTunnel(
            coord: GridCoord(row: 4, col: 5),
            direction: .right,
            queuedBuses: [queuedBus1, queuedBus2]
        )
        let config = LevelConfig(
            levelNumber: 28,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 3,
            targetFillDensity: 0.3
        )
        let level = GeneratedLevel(
            config: config,
            buses: [blockerBus],
            tunnels: [tunnel],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1),
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 2)
            ],
            queues: [[], []],
            solutionOrder: [blockerBus.id, queuedBus1.id, queuedBus2.id]
        )

        let vm = GameViewModel(levelNumber: 28, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        #expect(vm.tunnels.first?.queuedBuses.count == 2)
        #expect(vm.bus(for: queuedBus1.id) == nil)

        // Dispatch blockerBus -> clears spawn lane -> queuedBus1 rolls out onto lot as .inLot (layer == 0)
        #expect(vm.tapBus(blockerBus.id) == true)
        #expect(vm.tunnels.first?.queuedBuses.count == 1)
        #expect(vm.bus(for: queuedBus1.id)?.state == .inLot)
        #expect(vm.bus(for: queuedBus1.id)?.layer == 0)
        #expect(vm.status == .playing)

        // Even if all surface passengers were somehow gone, win state must NOT trigger while a tunnel still has queuedBuses
        let blockingTunnelOnly = GarageTunnel(
            coord: GridCoord(row: 10, col: 2),
            direction: .right,
            queuedBuses: [
                Bus(color: .amber, capacity: 3, direction: .right, cells: [GridCoord(row: 10, col: 4), GridCoord(row: 10, col: 3)])
            ]
        )
        let staticBlocker = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        // Put a tunnel whose spawn cell is blocked by a second tunnel's queued bus? No, put a single crimson bus
        // whose departure leaves 0 passengers and 0 surface buses, while a tunnel still has a queued bus blocked by nothing?
        // Actually, keep the tunnel's spawn lane blocked by an obstacle? Wait: spawnReadyTunnelBuses checks surfaceOccupiedCells.
        // Instead, dispatch queuedBus1 -> queuedBus2 rolls out; verify still .playing until queuedBus2 departs!
        #expect(vm.tapBus(queuedBus1.id) == true)
        #expect(vm.tunnels.first?.queuedBuses.isEmpty == true)
        #expect(vm.bus(for: queuedBus2.id)?.state == .inLot)
        #expect(vm.status == .playing)

        // Also explicitly verify win-gating with 0 passengers remaining while a tunnel still has a queued bus
        let winGateVM = GameViewModel(levelNumber: 28, animationsEnabled: false, persistenceEnabled: false)
        let winGateLevel = GeneratedLevel(
            config: config,
            buses: [staticBlocker],
            tunnels: [blockingTunnelOnly],
            circlePassengers: [Passenger(color: .crimson, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [staticBlocker.id]
        )
        winGateVM.applyGeneratedLevel(winGateLevel)
        // Block the tunnel spawn cell with a parked crimson bus that doesn't move? Actually staticBlocker is at (2,2)-(3,2)
        // so tapping staticBlocker clears crimson passenger and spawns blockingTunnelOnly's bus onto lot -> still .playing (not .won)!
        #expect(winGateVM.tapBus(staticBlocker.id) == true)
        #expect(winGateVM.remainingPassengersCount == 0)
        #expect(winGateVM.status == .playing)

        // Finish main test by dispatching queuedBus2 -> now wins!
        #expect(vm.tapBus(queuedBus2.id) == true)
        #expect(vm.status == .won)
    }

    @Test("Linked Tandem Pair requires 2 free regular bays (sets blockedLinkedGroupID with 1) and dispatches atomically with 2")
    @MainActor
    func testLinkedTandemPairDispatchAndBayRequirement() {
        let groupID = UUID()
        let tandemA = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 4), GridCoord(row: 5, col: 4)],
            linkedGroupID: groupID
        )
        let tandemB = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 5), GridCoord(row: 5, col: 5)],
            linkedGroupID: groupID
        )
        let filler1 = Bus(
            color: .emerald,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 8), GridCoord(row: 5, col: 8)]
        )
        let filler2 = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 10), GridCoord(row: 5, col: 10)]
        )
        // 4 total bays = 1 VIP bay (index 0) + 3 regular bays (indices 1, 2, 3)
        let config = LevelConfig(
            levelNumber: 45,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 4,
            allowedCapacities: [3],
            colorCount: 4,
            targetFillDensity: 0.3
        )
        let level = GeneratedLevel(
            config: config,
            buses: [tandemA, tandemB, filler1, filler2],
            circlePassengers: [
                Passenger(color: .tangerine, queueIndex: -1, circleSlot: 0)
            ],
            queues: [[], []],
            solutionOrder: [tandemA.id, tandemB.id, filler1.id, filler2.id]
        )

        let vm = GameViewModel(levelNumber: 45, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Occupy 2 of the 3 regular bays -> only 1 regular bay remains free
        #expect(vm.tapBus(filler1.id) == true)
        #expect(vm.tapBus(filler2.id) == true)
        #expect(vm.holdingBays.dropFirst().filter { $0 == nil }.count == 1)

        // Tapping linked bus with only 1 free regular bay must fail and set blockedLinkedGroupID
        #expect(vm.tapBus(tandemA.id) == false)
        #expect(vm.blockedLinkedGroupID == groupID)
        #expect(vm.bus(for: tandemA.id)?.state == .inLot)
        #expect(vm.bus(for: tandemB.id)?.state == .inLot)

        // Fresh board with 2+ free regular bays: tapping tandemA dispatches BOTH tandemA & tandemB atomically
        let vm2 = GameViewModel(levelNumber: 45, animationsEnabled: false, persistenceEnabled: false)
        vm2.applyGeneratedLevel(level)
        #expect(vm2.tapBus(tandemA.id) == true)
        #expect(vm2.blockedLinkedGroupID == nil)
        #expect(vm2.bus(for: tandemA.id)?.state == .inBay(bayIndex: 1))
        #expect(vm2.bus(for: tandemB.id)?.state == .inBay(bayIndex: 2))
        #expect(vm2.holdingBays[1] == tandemA.id)
        #expect(vm2.holdingBays[2] == tandemB.id)
    }

    @Test("Animated Linked Tandem Pair boards BOTH buses immediately upon arrival without waiting for a third bus")
    @MainActor
    func testLinkedTandemAnimatedDualBoardingWithoutNextBus() async throws {
        let groupID = UUID()
        let tandemA = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 4), GridCoord(row: 5, col: 4)],
            linkedGroupID: groupID
        )
        let tandemB = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 5), GridCoord(row: 5, col: 5)],
            linkedGroupID: groupID
        )
        let config = LevelConfig(
            levelNumber: 45,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [tandemA, tandemB],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [tandemA.id, tandemB.id]
        )

        let vm = GameViewModel(levelNumber: 45, animationsEnabled: true, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        #expect(vm.tapBus(tandemA.id) == true)

        // Wait up to 2.5s for both animated transits (0.38s) + boarding + departure to settle automatically
        for _ in 0..<50 {
            if vm.status == .won { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        #expect(vm.bus(for: tandemA.id)?.state == .departed)
        #expect(vm.bus(for: tandemB.id)?.state == .departed)
        #expect(vm.status == .won)
    }

    @Test("Animated Linked Tandem Pair dispatched alongside an active wave boards both tandem partner and docked buses, then re-enables Undo")
    @MainActor
    func testLinkedTandemAnimatedAlongsideActiveWaveAndCanUndo() async throws {
        let groupID = UUID()
        let leadBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let tandemA = Bus(
            color: .amethyst,
            capacity: 9,
            direction: .up,
            cells: [GridCoord(row: 4, col: 4), GridCoord(row: 5, col: 4), GridCoord(row: 6, col: 4)],
            linkedGroupID: groupID
        )
        let tandemB = Bus(
            color: .cyan,
            capacity: 9,
            direction: .up,
            cells: [GridCoord(row: 4, col: 5), GridCoord(row: 5, col: 5), GridCoord(row: 6, col: 5)],
            linkedGroupID: groupID
        )
        let config = LevelConfig(
            levelNumber: 158,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3, 9],
            colorCount: 3,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [leadBus, tandemA, tandemB],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 1),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 2),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 3)
            ],
            queues: [[
                Passenger(color: .amethyst, queueIndex: 0),
                Passenger(color: .amethyst, queueIndex: 0),
                Passenger(color: .amethyst, queueIndex: 0)
            ], []],
            solutionOrder: [leadBus.id, tandemA.id, tandemB.id]
        )

        let vm = GameViewModel(levelNumber: 158, animationsEnabled: true, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        #expect(vm.tapBus(leadBus.id) == true)
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(vm.tapBus(tandemA.id) == true)

        for _ in 0..<80 {
            if vm.status == .won { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        #expect(vm.bus(for: leadBus.id)?.state == .departed)
        #expect(vm.bus(for: tandemA.id)?.state == .departed)
        #expect(vm.bus(for: tandemB.id)?.state == .departed)
        #expect(!vm.isProcessingWave)
        #expect(vm.status == .won)
    }

    @Test("Color-Keyed Barrier blocks exit lane until a full matching-color bus departs and sets isOpen = true")
    @MainActor
    func testColorKeyedBarrierBlocksAndOpensOnMatchingDeparture() {
        let keyBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 3), GridCoord(row: 5, col: 3)]
        )
        let gatedBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 6, col: 8), GridCoord(row: 7, col: 8)]
        )
        let barrier = ColorBarrier(
            coord: GridCoord(row: 3, col: 8),
            color: .crimson,
            isOpen: false
        )
        let config = LevelConfig(
            levelNumber: 22,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.3
        )
        let level = GeneratedLevel(
            config: config,
            buses: [keyBus, gatedBus],
            barriers: [barrier],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [keyBus.id, gatedBus.id]
        )

        let vm = GameViewModel(levelNumber: 22, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Closed crimson barrier blocks gatedBus's upward exit ray
        #expect(vm.tapBus(gatedBus.id) == false)
        #expect(vm.blockedBarrierID == barrier.id)
        #expect(vm.barriers.first?.isOpen == false)

        // Departing full crimson keyBus opens the crimson barrier
        #expect(vm.tapBus(keyBus.id) == true)
        #expect(vm.bus(for: keyBus.id)?.state == .departed)
        #expect(vm.barriers.first?.isOpen == true)

        // Now gatedBus exits cleanly and wins the level
        #expect(vm.tapBus(gatedBus.id) == true)
        #expect(vm.status == .won)
    }

    @Test("Tapping a closed Color-Keyed Barrier flashes it and displays an unlock explanation banner")
    @MainActor
    func testTapBarrierExplainsUnlockRule() {
        let barrier = ColorBarrier(
            coord: GridCoord(row: 3, col: 8),
            color: .amethyst,
            isOpen: false
        )
        let purpleBus = Bus(
            color: .amethyst,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 3), GridCoord(row: 5, col: 3)]
        )
        let config = LevelConfig(
            levelNumber: 22,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 1,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [purpleBus],
            barriers: [barrier],
            circlePassengers: [Passenger(color: .amethyst, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [purpleBus.id]
        )

        let vm = GameViewModel(levelNumber: 22, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        vm.tapBarrier(barrier.id)
        #expect(vm.blockedBarrierID == barrier.id)
        #expect(vm.statusBannerMessage == "Depart a full Purple bus to open this gate!")
    }

    @Test("Color-Bonus Turbo Dock Bay awards +25 coins, boosts feverProgress, and cycles turboBayColor")
    @MainActor
    func testColorBonusTurboDockBayRewardsAndCycles() {
        let spacerBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 2), GridCoord(row: 5, col: 2)]
        )
        let turboMatchBus = Bus(
            color: .crimson,
            capacity: 9,
            direction: .up,
            cells: [GridCoord(row: 4, col: 6), GridCoord(row: 5, col: 6), GridCoord(row: 6, col: 6)]
        )
        let thirdBus = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 10), GridCoord(row: 5, col: 10)]
        )
        let config = LevelConfig(
            levelNumber: 18,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3, 9],
            colorCount: 3,
            targetFillDensity: 0.3
        )
        let level = GeneratedLevel(
            config: config,
            buses: [spacerBus, turboMatchBus, thirdBus],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .amber, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [spacerBus.id, turboMatchBus.id, thirdBus.id]
        )

        let vm = GameViewModel(levelNumber: 18, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // L18 with 5 bays activates turboBayIndex == 2 and picks first reachable color (.crimson)
        #expect(vm.turboBayIndex == 2)
        #expect(vm.turboBayColor == .crimson)

        // Park spacerBus into bay 1 so the next tap lands directly in bay 2 (turboBayIndex)
        #expect(vm.tapBus(spacerBus.id) == true)
        #expect(vm.holdingBays[1] == spacerBus.id)

        let coinsBefore = vm.coins
        let feverBefore = vm.feverProgress
        let turboColorBefore = vm.turboBayColor

        // Park matching crimson bus into bay 2 -> +25 turbo coins (+2 boarding + 10 departure), +0.35 fever, cycles color
        #expect(vm.tapBus(turboMatchBus.id) == true)
        #expect(vm.bus(for: turboMatchBus.id)?.state == .departed)
        #expect(vm.coins - coinsBefore == 37)
        let hasTurboReward = vm.floatingCoinRewards.contains { reward in
            reward.label == "⚡ TURBO" && reward.amount == 25 && reward.bayIndex == 2
        }
        #expect(hasTurboReward)
        #expect(vm.feverProgress >= feverBefore + 0.35)
        #expect(vm.turboBayColor != nil)
        #expect(vm.turboBayColor != turboColorBefore)
    }

    @Test("Level 140 generation has exact passenger-to-bus+tunnel capacity parity and legacy JSON saves decode cleanly")
    @MainActor
    func testLevel140GenerationParityAndLegacyJSONDecoding() throws {
        let generated = LevelGenerator.generate(levelNumber: 140, customSeed: 140140)
        #expect(generated.config.levelNumber == 140)
        #expect(!generated.buses.isEmpty)
        #expect(!generated.tunnels.isEmpty)
        #expect(!generated.barriers.isEmpty)
        #expect(generated.buses.contains(where: { $0.layer == 1 }))
        #expect(generated.buses.contains(where: { $0.linkedGroupID != nil }))

        let totalBusCapacity = generated.buses.reduce(0) { $0 + $1.capacity }
        let totalTunnelCapacity = generated.tunnels.flatMap(\.queuedBuses).reduce(0) { $0 + $1.capacity }
        let totalPassengers = (generated.circlePassengers.count + generated.queues.reduce(0) { $0 + $1.count }) * LevelConfig.groupBatchSize
        #expect(totalPassengers == totalBusCapacity + totalTunnelCapacity)

        // Legacy JSON save missing `tunnels`, `barriers`, `layer`, `linkedGroupID`, `turboBayIndex`, `turboBayColor`
        let busID = UUID()
        let passengerID = UUID()
        let legacyActiveJSON = """
        {
            "config": {
                "levelNumber": 12,
                "layoutArchetype": "twinIslands",
                "gridRows": 16,
                "gridCols": 16,
                "holdingBayCount": 5,
                "allowedCapacities": [3, 9, 18],
                "colorCount": 6,
                "queueShuffleWindow": 2,
                "maxColorRunLength": 2,
                "targetFillDensity": 0.7,
                "mysteryBusRatio": 0.0,
                "lockedBusCount": 0
            },
            "seed": 12345,
            "buses": [
                {
                    "id": "\(busID.uuidString)",
                    "color": "Red",
                    "capacity": 3,
                    "boardedCount": 0,
                    "direction": "up",
                    "cells": [{"row": 4, "col": 4}, {"row": 5, "col": 4}],
                    "state": {"inLot": {}}
                }
            ],
            "obstacles": [],
            "holdingBays": [null, null, null, null, null],
            "circlePassengers": [
                {
                    "id": "\(passengerID.uuidString)",
                    "color": "Red",
                    "queueIndex": -1,
                    "circleSlot": 0
                }
            ],
            "queues": [[], []],
            "solutionOrder": ["\(busID.uuidString)"],
            "totalPassengersInLevel": 3,
            "totalBoardedPassengers": 0,
            "departedBusCount": 0
        }
        """
        let data = try #require(legacyActiveJSON.data(using: .utf8))
        let decoded = try JSONDecoder().decode(SavedActiveLevelState.self, from: data)
        #expect(decoded.tunnels == nil)
        #expect(decoded.barriers == nil)
        #expect(decoded.turboBayIndex == nil)
        #expect(decoded.turboBayColor == nil)
        #expect(decoded.buses.count == 1)
        #expect(decoded.buses[0].layer == 0)
        #expect(decoded.buses[0].linkedGroupID == nil)

        // Also verify legacy GeneratedLevel without `tunnels` / `barriers` decodes cleanly
        let legacyLevelJSON = """
        {
            "config": {
                "levelNumber": 12,
                "layoutArchetype": "twinIslands",
                "gridRows": 16,
                "gridCols": 16,
                "holdingBayCount": 5,
                "allowedCapacities": [3, 9, 18],
                "colorCount": 6,
                "queueShuffleWindow": 2,
                "maxColorRunLength": 2,
                "targetFillDensity": 0.7,
                "mysteryBusRatio": 0.0,
                "lockedBusCount": 0
            },
            "buses": [
                {
                    "id": "\(busID.uuidString)",
                    "color": "Red",
                    "capacity": 3,
                    "boardedCount": 0,
                    "direction": "up",
                    "cells": [{"row": 4, "col": 4}, {"row": 5, "col": 4}],
                    "state": {"inLot": {}}
                }
            ],
            "queues": [[], []],
            "solutionOrder": ["\(busID.uuidString)"]
        }
        """
        let levelData = try #require(legacyLevelJSON.data(using: .utf8))
        let decodedLevel = try JSONDecoder().decode(GeneratedLevel.self, from: levelData)
        #expect(decodedLevel.tunnels.isEmpty)
        #expect(decodedLevel.barriers.isEmpty)
        #expect(decodedLevel.buses[0].layer == 0)
        #expect(decodedLevel.buses[0].linkedGroupID == nil)
    }

    @Test("VIP Airlifting one bus of a Linked Tandem Pair and then Undoing restores linkedGroupID on both buses")
    @MainActor
    func testVIPAirliftLinkedTandemUndoRestoresCouplingOnBothBuses() {
        let groupID = UUID()
        let tandemA = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 4), GridCoord(row: 5, col: 4)],
            linkedGroupID: groupID
        )
        let tandemB = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 4, col: 5), GridCoord(row: 5, col: 5)],
            linkedGroupID: groupID
        )
        let config = LevelConfig(
            levelNumber: 45,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 3,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [tandemA, tandemB],
            circlePassengers: [
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 0)
            ],
            queues: [[], []],
            solutionOrder: [tandemA.id, tandemB.id]
        )

        let vm = GameViewModel(levelNumber: 45, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Activate VIP Airlift and airlift tandemA into VIP bay 0
        vm.activateBooster(.vipAirlift)
        #expect(vm.isVIPAirliftModeActive == true)
        #expect(vm.tapBus(tandemA.id) == true)
        #expect(vm.holdingBays[0] == tandemA.id)
        #expect(vm.bus(for: tandemA.id)?.state == .inBay(bayIndex: 0))
        #expect(vm.bus(for: tandemA.id)?.linkedGroupID == nil)
        #expect(vm.bus(for: tandemB.id)?.state == .inLot)
        #expect(vm.bus(for: tandemB.id)?.linkedGroupID == nil)

        // Undo / Tow Back must restore linkedGroupID on BOTH tandemA and tandemB
        #expect(vm.canUndo == true)
        vm.activateBooster(.undoTow)
        #expect(vm.holdingBays[0] == nil)
        #expect(vm.bus(for: tandemA.id)?.state == .inLot)
        #expect(vm.bus(for: tandemB.id)?.state == .inLot)
        #expect(vm.bus(for: tandemA.id)?.linkedGroupID == groupID)
        #expect(vm.bus(for: tandemB.id)?.linkedGroupID == groupID)

        // Tapping tandemA now dispatches the restored pair together into regular bays 1 & 2
        #expect(vm.tapBus(tandemA.id) == true)
        #expect(vm.bus(for: tandemA.id)?.state == .inBay(bayIndex: 1))
        #expect(vm.bus(for: tandemB.id)?.state == .inBay(bayIndex: 2))
    }

    @Test("iOS Energy & Thermal Guardrails — zero repeatForever animations and single Canvas-backed paused TimelineView")
    func testEnergyAndThermalViewGuardrails() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let viewsDir = testFileURL
            .deletingLastPathComponent() // BusSortTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // BusSort
            .appendingPathComponent("Sources/BusSortKit/Views")

        let fileManager = FileManager.default
        let viewFiles = try fileManager.contentsOfDirectory(at: viewsDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(!viewFiles.isEmpty)

        var repeatForeverHits: [String] = []
        var randomHasherHits: [String] = []
        var timelineViewCount = 0
        var stationQueuesSource = ""

        for fileURL in viewFiles {
            let source = try String(contentsOf: fileURL, encoding: .utf8)
            if fileURL.lastPathComponent == "StationQueuesView.swift" {
                stationQueuesSource = source
            }
            for (lineIndex, line) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("//") { continue }
                if trimmed.contains("repeatForever") {
                    repeatForeverHits.append("\(fileURL.lastPathComponent):\(lineIndex + 1)")
                }
                if trimmed.contains("Hasher()") {
                    randomHasherHits.append("\(fileURL.lastPathComponent):\(lineIndex + 1)")
                }
                if trimmed.contains("TimelineView(") {
                    timelineViewCount += 1
                }
            }
        }

        // Zero continuous repeatForever animations keeps ProMotion from locking at 120Hz while idle
        #expect(repeatForeverHits.isEmpty, "Found forbidden repeatForever animations: \(repeatForeverHits)")
        // Swift Hasher() uses a random seed per invocation; using it in SwiftUI views causes infinite .task(id:) render loops
        #expect(randomHasherHits.isEmpty, "Found forbidden non-deterministic Hasher() in Views: \(randomHasherHits)")
        // Only the single isolated carousel Canvas may use TimelineView, and it must pause when inactive,
        // during Low Power Mode, during Reduce Motion, and after inactivity
        #expect(timelineViewCount == 1)
        #expect(stationQueuesSource.contains("Canvas("))
        #expect(stationQueuesSource.components(separatedBy: "Canvas(").count - 1 >= 2)
        #expect(stationQueuesSource.contains("scenePhase != .active"))
        #expect(stationQueuesSource.contains("isLowPowerModeEnabled"))
        #expect(stationQueuesSource.contains("accessibilityReduceMotion"))
        #expect(!stationQueuesSource.contains("1.0 / 30.0"))
        #expect(!stationQueuesSource.contains("1.0 / 60.0"))

        let gameVMURL = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/BusSortKit/Engine/GameViewModel.swift")
        let gameVMSource = try String(contentsOf: gameVMURL, encoding: .utf8)
        #expect(gameVMSource.contains("@Observable"))
        #expect(!gameVMSource.contains("ObservableObject"))
    }

    @Test("TactileFeedbackEngine suspends AVAudioEngine when muted or suspended so audio DSP never idles awake")
    @MainActor
    func testTactileFeedbackEngineSuspendsOnMuteAndBackground() {
        let engine = TactileFeedbackEngine.shared
        let originalEnabled = engine.isEnabled
        defer {
            engine.suspendAudioIfNeeded()
            engine.isEnabled = originalEnabled
        }

        // Muting immediately suspends the audio engine
        engine.isEnabled = false
        #expect(!engine.isAudioEngineRunning)

        // Calling playBusTap while muted must never start AVAudioEngine
        engine.playBusTap()
        #expect(!engine.isAudioEngineRunning)

        // Explicit suspension leaves engine stopped
        engine.suspendAudioIfNeeded()
        #expect(!engine.isAudioEngineRunning)
    }

    @Test("Turbo Bonus Bay only picks colors from remaining buses and refreshes when a color leaves the lot")
    @MainActor
    func testTurboBayColorAlwaysMatchesRemainingBusesAndRefreshesOnDispatch() {
        let crimsonBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let cobaltBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)]
        )
        let config = LevelConfig(
            levelNumber: 25,
            gridRows: 10,
            gridCols: 10,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 3,
            targetFillDensity: 0.2
        )
        // Emerald passengers are first in the circle, but NO emerald bus remains in the lot.
        let level = GeneratedLevel(
            config: config,
            buses: [crimsonBus, cobaltBus],
            circlePassengers: [
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 0),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 1),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 2)
            ],
            queues: [[], []],
            solutionOrder: [crimsonBus.id, cobaltBus.id]
        )

        let vm = GameViewModel(levelNumber: 25, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        #expect(vm.turboBayIndex == 2)
        // Must NOT pick .emerald (no remaining emerald bus); should pick .crimson (earliest passenger-matched remaining bus)
        #expect(vm.turboBayColor == .crimson)

        // Dispatch the only crimson bus into regular bay 1 (NOT turbo bay 2)
        // Note: crimsonBus boards immediately and departs because crimson passenger is in circle.
        #expect(vm.tapBus(crimsonBus.id) == true)
        // Turbo bay must immediately refresh away from .crimson to the only remaining bus color (.cobalt)
        #expect(vm.turboBayColor == .cobalt)

        // Occupy bay 1 with a dummy state or just tap cobaltBus — wait: crimsonBus departed bay 1,
        // so let's test dispatching a bus into bay 2 when bay 1 is occupied.
        // Setup a second scenario where bay 1 is full (unmatched) so cobaltBus lands in turbo bay 2.
        let amberBus = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let violetBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)]
        )
        let level2 = GeneratedLevel(
            config: config,
            buses: [amberBus, violetBus],
            circlePassengers: [
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 0)
            ],
            queues: [[], []],
            solutionOrder: [amberBus.id, violetBus.id]
        )
        vm.applyGeneratedLevel(level2)
        #expect(vm.turboBayIndex == 2)
        #expect(vm.turboBayColor == .amber)

        // Dispatch amberBus into bay 1 (stays parked since only emerald passengers exist)
        let coinsBefore = vm.coins
        #expect(vm.tapBus(amberBus.id) == true)
        #expect(vm.holdingBays[1] == amberBus.id)
        // No amber bus left in lot -> turboBayColor immediately refreshes to .cobalt
        #expect(vm.turboBayColor == .cobalt)
        #expect(vm.coins == coinsBefore)

        // Dispatch violetBus into bay 2 (the Turbo Bay!) -> earns +25 coins, then clears to nil since no buses remain
        #expect(vm.tapBus(violetBus.id) == true)
        #expect(vm.holdingBays[2] == violetBus.id)
        #expect(vm.coins == coinsBefore + 25)
        #expect(vm.turboBayColor == nil)
    }

    @Test("Turbo Bonus Bay preserves color during animated drive into Turbo Bay and self-heals stale saved color")
    @MainActor
    func testTurboBayColorAnimatedMatchAndPersistenceSelfHeal() async throws {
        let amberBus = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let cobaltBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)]
        )
        let config = LevelConfig(
            levelNumber: 25,
            gridRows: 10,
            gridCols: 10,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 3,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [amberBus, cobaltBus],
            circlePassengers: [Passenger(color: .emerald, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [amberBus.id, cobaltBus.id]
        )

        let vm = GameViewModel(levelNumber: 25, animationsEnabled: true, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)
        #expect(vm.turboBayIndex == 2)
        #expect(vm.turboBayColor == .amber)

        // Dispatch amberBus into bay 1 -> immediately refreshes turboBayColor to .cobalt
        #expect(vm.tapBus(amberBus.id) == true)
        #expect(vm.turboBayColor == .cobalt)

        // Dispatch cobaltBus into turbo bay 2 while animations are enabled:
        // turboBayColor must stay .cobalt during the in-flight drive so arrival awards +25 coins
        let coinsBefore = vm.coins
        #expect(vm.tapBus(cobaltBus.id) == true)
        #expect(vm.turboBayColor == .cobalt)

        for _ in 0..<40 where !vm.activeBusTransits.isEmpty {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        #expect(vm.activeBusTransits.isEmpty)
        #expect(vm.coins == coinsBefore + 25)
        #expect(vm.turboBayColor == nil)

        // Persistence self-heal: a saved state with stale turboBayColor (.emerald) heals to .cobalt
        let suiteName = "BusSortTest.TurboHeal.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storageKey = "test.turbo.heal"

        let staleActive = SavedActiveLevelState(
            config: config,
            seed: 42,
            buses: [cobaltBus],
            obstacles: [],
            tunnels: [],
            barriers: [],
            turboBayIndex: 2,
            turboBayColor: .emerald,
            holdingBays: [nil, nil, nil, nil, nil],
            circlePassengers: [Passenger(color: .emerald, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [cobaltBus.id],
            totalPassengersInLevel: 3,
            totalBoardedPassengers: 0,
            departedBusCount: 0,
            boostersUsedInCurrentLevel: 0
        )
        let snapshot = SavedGameProgress(
            currentLevel: 25,
            highestUnlockedLevel: 25,
            completedLevels: [],
            levelStars: [:],
            isSoundEnabled: true,
            isZenMode: false,
            coins: 100,
            boosterCounts: [:],
            customCapacityFilter: [3, 9, 18, 27],
            activeLevel: staleActive,
            busVisualStyle: .clayExtruded
        )
        GameProgressStore.save(snapshot, key: storageKey, defaults: defaults)

        let restoredVM = GameViewModel(
            levelNumber: nil,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: defaults
        )
        #expect(restoredVM.turboBayIndex == 2)
        #expect(restoredVM.turboBayColor == .cobalt)
    }

    @Test("All 6 new weird grid layouts (Levels 11-16) generate valid, capacity-matched, 100% solvable levels covering all 16 archetypes")
    @MainActor
    func testSixWeirdLayoutsGenerateSolvableLevels() {
        #expect(LevelLayoutArchetype.allCases.count == 16)
        let cycledArchetypes = (1...16).map { LevelLayoutArchetype.forLevel($0) }
        #expect(cycledArchetypes == LevelLayoutArchetype.allCases)

        let weirdLevels: [(level: Int, archetype: LevelLayoutArchetype)] = [
            (11, .spiralCanyon),
            (12, .twinChasm),
            (13, .pinwheelHub),
            (14, .zigzagStaircase),
            (15, .archipelago),
            (16, .pierDocks)
        ]

        for entry in weirdLevels {
            let generated = LevelGenerator.generate(
                levelNumber: entry.level,
                customSeed: UInt64(9000 + entry.level)
            )
            #expect(generated.config.layoutArchetype == entry.archetype)
            #expect(!generated.buses.isEmpty)

            // Verify capacity-to-passenger parity across all buses (including any tunnel queues)
            var expectedTriadsByColor: [PassengerColor: Int] = [:]
            let allBuses = generated.buses + generated.tunnels.flatMap(\.queuedBuses)
            for bus in allBuses {
                #expect(Bus.allValidCapacities.contains(bus.capacity))
                #expect(bus.cells.count == Bus.gridLength(forCapacity: bus.capacity))
                expectedTriadsByColor[bus.color, default: 0] += bus.primaryCapacity / LevelConfig.groupBatchSize
                if let sec = bus.secondaryColor {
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

            // Verify 100% solvable without boosters both via verifier and live GameViewModel replay
            #expect(LevelGenerator.verifySolvableWithoutBoosters(generated) == true)

            let vm = GameViewModel(
                levelNumber: entry.level,
                animationsEnabled: false,
                persistenceEnabled: false
            )
            vm.applyGeneratedLevel(generated)

            var dispatchedViaLink = Set<UUID>()
            for busID in generated.solutionOrder {
                if dispatchedViaLink.contains(busID) {
                    continue
                }
                if let bus = vm.bus(for: busID),
                   let groupID = bus.linkedGroupID,
                   let partner = vm.buses.first(where: { $0.id != busID && $0.linkedGroupID == groupID && $0.state == .inLot }) {
                    dispatchedViaLink.insert(partner.id)
                }
                #expect(vm.tapBus(busID) == true)
            }

            #expect(vm.status == .won)
            #expect(vm.remainingPassengersCount == 0)
            #expect(vm.remainingBusesInLotCount == 0)
        }
    }

    @Test("Moving Runway shifts riding buses 1 tile per move, bounces off bumpers, restores on Undo, explains on tap, and decodes legacy JSON")
    @MainActor
    func testMovingRunwayShiftsBusesBouncesOffBumpersRestoresOnUndoAndExplainsOnTap() throws {
        let runwayCells = [
            GridCoord(row: 6, col: 4),
            GridCoord(row: 6, col: 5),
            GridCoord(row: 6, col: 6),
            GridCoord(row: 6, col: 7)
        ]
        let runway = MovingRunway(cells: runwayCells, direction: .right)

        let riderBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .right,
            cells: [GridCoord(row: 6, col: 4), GridCoord(row: 6, col: 5)]
        )
        let trigger1 = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let trigger2 = Bus(
            color: .emerald,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 9), GridCoord(row: 3, col: 9)]
        )
        let trigger3 = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 12), GridCoord(row: 3, col: 12)]
        )

        let config = LevelConfig(
            levelNumber: 20,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 4,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [riderBus, trigger1, trigger2, trigger3],
            runways: [runway],
            circlePassengers: [
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 0),
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 1),
                Passenger(color: .amber, queueIndex: -1, circleSlot: 2),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 3)
            ],
            queues: [[], []],
            solutionOrder: [trigger1.id, trigger2.id, trigger3.id, riderBus.id]
        )

        let vm = GameViewModel(levelNumber: 20, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // 1. Tap-to-explain banner on runway track
        vm.tapRunway(runway.id)
        #expect(vm.statusBannerMessage?.contains("Moving Runway") == true)

        // 2. Deterministic 1-cell shift right on dispatch #1
        #expect(vm.tapBus(trigger1.id) == true)
        #expect(vm.bus(for: riderBus.id)?.cells == [GridCoord(row: 6, col: 5), GridCoord(row: 6, col: 6)])
        #expect(vm.runways.first?.direction == .right)

        // 3. Deterministic 1-cell shift right on dispatch #2 (now flush with right bumper at col 7)
        #expect(vm.tapBus(trigger2.id) == true)
        #expect(vm.bus(for: riderBus.id)?.cells == [GridCoord(row: 6, col: 6), GridCoord(row: 6, col: 7)])
        #expect(vm.runways.first?.direction == .right)

        // 4. Bumper bounce at track end on dispatch #3 -> direction flips to .left and shifts 1 tile left
        #expect(vm.tapBus(trigger3.id) == true)
        #expect(vm.runways.first?.direction == .left)
        #expect(vm.bus(for: riderBus.id)?.cells == [GridCoord(row: 6, col: 5), GridCoord(row: 6, col: 6)])

        // 5. Undo restores exact bus position AND pre-bounce runway direction (.right)
        #expect(vm.canUndo == true)
        vm.activateBooster(.undoTow)
        #expect(vm.bus(for: trigger3.id)?.state == .inLot)
        #expect(vm.runways.first?.direction == .right)
        #expect(vm.bus(for: riderBus.id)?.cells == [GridCoord(row: 6, col: 6), GridCoord(row: 6, col: 7)])

        // 6. Legacy JSON decoding backward compatibility (missing "runways" key)
        let encodedLevel = try JSONEncoder().encode(level)
        var levelDict = try #require(JSONSerialization.jsonObject(with: encodedLevel) as? [String: Any])
        levelDict.removeValue(forKey: "runways")
        let legacyLevelData = try JSONSerialization.data(withJSONObject: levelDict)
        let decodedLegacyLevel = try JSONDecoder().decode(GeneratedLevel.self, from: legacyLevelData)
        #expect(decodedLegacyLevel.runways.isEmpty)

        let activeState = SavedActiveLevelState(
            config: config,
            seed: 2020,
            buses: [riderBus],
            obstacles: [],
            tunnels: [],
            barriers: [],
            runways: [runway],
            holdingBays: [nil, nil, nil, nil, nil],
            circlePassengers: [Passenger(color: .cobalt, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [riderBus.id],
            totalPassengersInLevel: 3,
            totalBoardedPassengers: 0,
            departedBusCount: 0
        )
        let encodedActive = try JSONEncoder().encode(activeState)
        var activeDict = try #require(JSONSerialization.jsonObject(with: encodedActive) as? [String: Any])
        activeDict.removeValue(forKey: "runways")
        let legacyActiveData = try JSONSerialization.data(withJSONObject: activeDict)
        let decodedLegacyActive = try JSONDecoder().decode(SavedActiveLevelState.self, from: legacyActiveData)
        #expect(decodedLegacyActive.runways == nil)
    }

    @Test("Rare specialty color buses appear strictly 1-of-1 per color and stay pure single-color visible buses")
    func testRareColorBusesAreStrictlyOneOfOne() {
        for levelNumber in [8, 18, 35, 140] {
            let level = LevelGenerator.generate(levelNumber: levelNumber)
            let allBuses = level.buses + level.tunnels.flatMap(\.queuedBuses)
            var rareCounts: [PassengerColor: Int] = [:]

            for bus in allBuses {
                if bus.color.isRare {
                    rareCounts[bus.color, default: 0] += 1
                    #expect(!bus.isMystery, "Level \(levelNumber): 1-of-1 rare bus should not be hidden as Mystery")
                    #expect(bus.secondaryColor == nil, "Level \(levelNumber): 1-of-1 rare bus should not be a Split Coach")
                    #expect(!bus.isWildcard, "Level \(levelNumber): 1-of-1 rare bus should not be overwritten as Wildcard")
                }
                if let sec = bus.secondaryColor {
                    #expect(!sec.isRare, "Level \(levelNumber): rare color should not appear as a Split Coach secondary cabin")
                }
            }

            let expectedRareColors = levelNumber >= 30 ? 3 : (levelNumber >= 10 ? 2 : 1)
            #expect(rareCounts.count == expectedRareColors, "Level \(levelNumber) expected \(expectedRareColors) rare colors, got \(rareCounts.count)")
            for (color, count) in rareCounts {
                #expect(count == 1, "Level \(levelNumber): rare color \(color.displayName) appeared \(count) times instead of strictly 1")
            }
        }
    }

    // MARK: - Endgame Difficulty Overhaul Unit Tests & Harness² Playtest Probe Suite

    @Test("Sequential Split Coach locks rear cabin until front cabin fills 100%, then unlocks and departs")
    @MainActor
    func testSequentialSplitCoachFrontFirstLockAndUnlock() {
        let splitBus = Bus(
            color: .crimson,
            capacity: 18,
            direction: .up,
            cells: [
                GridCoord(row: 2, col: 4),
                GridCoord(row: 3, col: 4),
                GridCoord(row: 4, col: 4),
                GridCoord(row: 5, col: 4)
            ],
            secondaryColor: .cyan
        )
        #expect(splitBus.primaryCapacity == 9)
        #expect(splitBus.secondaryCapacity == 9)
        #expect(splitBus.isRearCabinLocked == true)
        #expect(splitBus.acceptsColor(.crimson) == true)
        #expect(splitBus.acceptsColor(.cyan) == false)
        #expect(splitBus.activeAcceptedColors == [.crimson])

        // 1. Circle starts with only .cyan passengers (rear color) and 2/3 of .crimson (6 of 9 seats) ->
        //    front cabin stays partially filled (6/9), so ZERO .cyan passengers may board!
        let config = LevelConfig(
            levelNumber: 35,
            gridRows: 12,
            gridCols: 12,
            holdingBayCount: 5,
            allowedCapacities: [18],
            colorCount: 2,
            targetFillDensity: 0.2
        )
        let partialLevel = GeneratedLevel(
            config: config,
            buses: [splitBus],
            circlePassengers: [
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 1),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 2),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 3),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 4)
            ],
            queues: [[], []],
            solutionOrder: [splitBus.id]
        )

        let vm = GameViewModel(levelNumber: 35, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(partialLevel)
        #expect(vm.tapBus(splitBus.id) == true)

        let dockedPartial = vm.bus(for: splitBus.id)
        #expect(dockedPartial?.boardedCount == 6)
        #expect(dockedPartial?.secondaryBoardedCount == 0)
        #expect(dockedPartial?.isRearCabinLocked == true)
        #expect(dockedPartial?.activeAcceptedColors == [.crimson])

        // 2. Once all 3 .crimson triads (9 seats) are available, front fills first, rear unlocks, and all 3 .cyan triads board -> win!
        let fullLevel = GeneratedLevel(
            config: config,
            buses: [splitBus],
            circlePassengers: [
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 1),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 2),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 3),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 4),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 5)
            ],
            queues: [[], []],
            solutionOrder: [splitBus.id]
        )
        vm.applyGeneratedLevel(fullLevel)
        #expect(vm.tapBus(splitBus.id) == true)
        #expect(vm.status == .won)
        #expect(vm.bus(for: splitBus.id)?.state == .departed)
        #expect(vm.bus(for: splitBus.id)?.boardedCount == 9)
        #expect(vm.bus(for: splitBus.id)?.secondaryBoardedCount == 9)
    }

    @Test("Shrinking Boarding Arc & Rotating Endgame Mutators scale smoothly across Levels 1-250")
    func testShrinkingBoardingArcAndRotatingEndgameMutators() {
        #expect(LevelConfig.forLevel(10).boardingGateWindow == 28)
        #expect(LevelConfig.forLevel(10).hasRestrictedBoardingArc == false)
        #expect(LevelConfig.forLevel(10).levelMutator == nil)
        #expect(LevelConfig.forLevel(49).levelMutator == nil)

        #expect(LevelConfig.forLevel(50).boardingGateWindow == 6) // Boss (50 % 5 == 0)
        #expect(LevelConfig.forLevel(51).boardingGateWindow == 16)
        #expect(LevelConfig.forLevel(51).hasRestrictedBoardingArc == true)
        #expect(LevelConfig.forLevel(101).boardingGateWindow == 12)
        #expect(LevelConfig.forLevel(161).boardingGateWindow == 9)
        #expect(LevelConfig.forLevel(230).boardingGateWindow == 6) // Boss (230 % 5 == 0)
        #expect(LevelConfig.forLevel(231).boardingGateWindow == 9)
        #expect(LevelConfig.forLevel(231).hasRestrictedBoardingArc == true)

        // All 6 mutators appear across L50..L57 (with L51 & L56 acting as sawtooth breather levels)
        #expect(LevelConfig.forLevel(51).levelMutator == nil)
        #expect(LevelConfig.forLevel(56).levelMutator == nil)
        let mutators50To57 = (50...57).compactMap { LevelConfig.forLevel($0).levelMutator }
        #expect(mutators50To57.count == 6)
        #expect(Set(mutators50To57) == Set(LevelMutator.allCases))

        // Tight Docks mutator reduces total holding bays to 4 (1 VIP + 3 regular)
        let tightDockLevel = (50...60).first { LevelConfig.forLevel($0).levelMutator == .tightDocks }
        #expect(tightDockLevel != nil)
        if let lvl = tightDockLevel {
            #expect(LevelConfig.forLevel(lvl).holdingBayCount == 4)
        }

        // Across L225..L236, adjacent levels never share the same archetype, and consecutive non-breather levels rotate distinct mutators
        var prevMutator: LevelMutator?
        for lvl in 225...235 {
            let a = LevelConfig.forLevel(lvl)
            let b = LevelConfig.forLevel(lvl + 1)
            #expect(a.layoutArchetype != b.layoutArchetype)
            if lvl % 5 == 1 {
                #expect(a.levelMutator == nil)
            } else {
                #expect(a.levelMutator != nil)
                if let prev = prevMutator {
                    #expect(a.levelMutator != prev)
                }
                prevMutator = a.levelMutator
            }
        }
    }

    @Test("Chameleon Flip Bus swaps color each turn, locks on dispatch, rebalances parity on alternate phase, and restores on Undo")
    @MainActor
    func testChameleonFlipBusFlipsLocksRebalancesAndUndoes() {
        let triggerBus = Bus(
            color: .emerald,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let chameleonBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)],
            chameleonAlternateColor: .cyan,
            chameleonParityColor: .crimson
        )
        let companionCyanBus = Bus(
            color: .cyan,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 8), GridCoord(row: 3, col: 8)]
        )

        let config = LevelConfig(
            levelNumber: 46,
            gridRows: 12,
            gridCols: 12,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 3,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [triggerBus, chameleonBus, companionCyanBus],
            circlePassengers: [
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cyan, queueIndex: -1, circleSlot: 1),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 2)
            ],
            queues: [[], []],
            solutionOrder: [triggerBus.id, chameleonBus.id, companionCyanBus.id]
        )

        let vm = GameViewModel(levelNumber: 46, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Move 1: Dispatch triggerBus -> chameleon flips from .crimson to .cyan!
        #expect(vm.tapBus(triggerBus.id) == true)
        #expect(vm.bus(for: chameleonBus.id)?.color == .cyan)
        #expect(vm.bus(for: chameleonBus.id)?.chameleonAlternateColor == .crimson)

        // Move 2: Dispatch chameleonBus on its ALTERNATE phase (.cyan instead of parityColor .crimson) ->
        //         locks onto .cyan, rebalances companionCyanBus to .crimson so global parity stays 100% exact!
        #expect(vm.tapBus(chameleonBus.id) == true)
        #expect(vm.bus(for: chameleonBus.id)?.isChameleon == false)
        #expect(vm.bus(for: chameleonBus.id)?.color == .cyan)
        #expect(vm.bus(for: chameleonBus.id)?.state == .departed)
        #expect(vm.bus(for: companionCyanBus.id)?.color == .crimson)

        // Undo restores chameleonBus back to .inLot as an active Chameleon (.cyan / alt .crimson) and restores companionCyanBus to .cyan
        vm.activateBooster(.undoTow)
        #expect(vm.bus(for: chameleonBus.id)?.state == .inLot)
        #expect(vm.bus(for: chameleonBus.id)?.isChameleon == true)
        #expect(vm.bus(for: chameleonBus.id)?.color == .cyan)
        #expect(vm.bus(for: companionCyanBus.id)?.color == .cyan)

        // Re-dispatch chameleonBus (.cyan) then rebalanced companionCyanBus (.crimson) -> clean win!
        #expect(vm.tapBus(chameleonBus.id) == true)
        #expect(vm.tapBus(companionCyanBus.id) == true)
        #expect(vm.status == .won)
    }

    @Test("Alternating Phase Gate blocks on RED, flips GREEN after any dispatch, explains on tap, and restores on Undo")
    @MainActor
    func testAlternatingPhaseGateBlocksFlipsAndUndoes() {
        let gate = PhaseGate(coord: GridCoord(row: 1, col: 5), isOpen: false)
        let gatedBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 3, col: 5), GridCoord(row: 4, col: 5)]
        )
        let freeBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 3, col: 2), GridCoord(row: 4, col: 2)]
        )
        let config = LevelConfig(
            levelNumber: 34,
            gridRows: 12,
            gridCols: 12,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [gatedBus, freeBus],
            phaseGates: [gate],
            circlePassengers: [
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 0),
                Passenger(color: .crimson, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [freeBus.id, gatedBus.id]
        )

        let vm = GameViewModel(levelNumber: 34, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Tapping closed gate directly explains rule
        vm.tapPhaseGate(gate.id)
        #expect(vm.statusBannerMessage?.contains("RED") == true)

        // Tapping gatedBus while gate is RED is blocked
        #expect(vm.tapBus(gatedBus.id) == false)
        #expect(vm.blockedPhaseGateID == gate.id)

        // Dispatching freeBus flips the Phase Gate GREEN!
        #expect(vm.tapBus(freeBus.id) == true)
        #expect(vm.phaseGates.first?.isOpen == true)

        // Undo returns the Phase Gate back to RED
        vm.activateBooster(.undoTow)
        #expect(vm.phaseGates.first?.isOpen == false)

        // Re-dispatch freeBus -> gate flips GREEN -> gatedBus exits cleanly and wins!
        #expect(vm.tapBus(freeBus.id) == true)
        #expect(vm.tapBus(gatedBus.id) == true)
        #expect(vm.status == .won)
    }

    @Test("Pressure-Plate Bridge stays open while plate is held, retracts when vacated, and restores on Undo")
    @MainActor
    func testPressurePlateBridgeHoldRetractAndUndo() {
        let bridge = PressureBridge(
            plateCoord: GridCoord(row: 4, col: 2),
            bridgeCoord: GridCoord(row: 1, col: 6),
            color: .cyan
        )
        let plateBus = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 3, col: 2), GridCoord(row: 4, col: 2)]
        )
        let crossingBus = Bus(
            color: .emerald,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 3, col: 6), GridCoord(row: 4, col: 6)]
        )
        let config = LevelConfig(
            levelNumber: 40,
            gridRows: 12,
            gridCols: 12,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [plateBus, crossingBus],
            pressureBridges: [bridge],
            circlePassengers: [
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 0),
                Passenger(color: .amber, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [crossingBus.id, plateBus.id]
        )

        let vm = GameViewModel(levelNumber: 40, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Initially plateBus holds the plate -> bridge is OPEN
        #expect(vm.isPressureBridgeOpen(bridge) == true)

        // Wrong order: removing plateBus first retracts the bridge and blocks crossingBus!
        #expect(vm.tapBus(plateBus.id) == true)
        #expect(vm.isPressureBridgeOpen(bridge) == false)
        #expect(vm.tapBus(crossingBus.id) == false)
        #expect(vm.blockedPressureBridgeID == bridge.id)

        // Undo puts plateBus back on the plate -> bridge re-opens -> send crossingBus FIRST, then plateBus -> win!
        vm.activateBooster(.undoTow)
        #expect(vm.isPressureBridgeOpen(bridge) == true)
        #expect(vm.tapBus(crossingBus.id) == true)
        #expect(vm.tapBus(plateBus.id) == true)
        #expect(vm.status == .won)
    }

    @Test("Color-Locked Bus blocks until key color departs, and legacy JSON without new fields decodes cleanly")
    @MainActor
    func testColorLockedBusUnlockAndLegacyJSONCompatibility() throws {
        let keyBus = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)]
        )
        let lockedBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)],
            requiredUnlockColor: .amber
        )
        let config = LevelConfig(
            levelNumber: 38,
            gridRows: 12,
            gridCols: 12,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.2
        )
        let level = GeneratedLevel(
            config: config,
            buses: [keyBus, lockedBus],
            circlePassengers: [
                Passenger(color: .amber, queueIndex: -1, circleSlot: 0),
                Passenger(color: .cobalt, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [keyBus.id, lockedBus.id]
        )

        let vm = GameViewModel(levelNumber: 38, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Tapping lockedBus before an amber bus departs is rejected
        #expect(vm.tapBus(lockedBus.id) == false)
        #expect(vm.statusBannerMessage?.contains(PassengerColor.amber.displayName) == true)

        // Dispatch keyBus -> boards amber and departs -> lockedBus unlocks -> tap lockedBus -> win!
        #expect(vm.tapBus(keyBus.id) == true)
        #expect(vm.bus(for: lockedBus.id)?.isColorLocked == false)
        #expect(vm.tapBus(lockedBus.id) == true)
        #expect(vm.status == .won)

        // Verify backward-compatible JSON decoding when new keys are absent (legacy saves)
        let encodedLevel = try JSONEncoder().encode(level)
        var levelDict = try #require(JSONSerialization.jsonObject(with: encodedLevel) as? [String: Any])
        levelDict.removeValue(forKey: "phaseGates")
        levelDict.removeValue(forKey: "pressureBridges")
        if var cfgDict = levelDict["config"] as? [String: Any] {
            cfgDict.removeValue(forKey: "levelMutator")
            levelDict["config"] = cfgDict
        }
        if var busArray = levelDict["buses"] as? [[String: Any]] {
            for i in busArray.indices {
                busArray[i].removeValue(forKey: "chameleonAlternateColor")
                busArray[i].removeValue(forKey: "chameleonParityColor")
                busArray[i].removeValue(forKey: "requiredUnlockColor")
            }
            levelDict["buses"] = busArray
        }
        let legacyData = try JSONSerialization.data(withJSONObject: levelDict)
        let decoded = try JSONDecoder().decode(GeneratedLevel.self, from: legacyData)
        #expect(decoded.phaseGates.isEmpty)
        #expect(decoded.pressureBridges.isEmpty)
        #expect(decoded.config.levelMutator == nil)
        #expect(decoded.buses.allSatisfy { !$0.isChameleon && !$0.isColorLocked })
    }

    /// Harness² Difficulty & Playtest Probe Suite:
    /// 1) Verifies 100% booster-free solvability (both fast verifier & live GameViewModel replay) across 20 endgame milestones (L50–L250).
    /// 2) Runs a zero-lookahead naive greedy bot across Early (1...5), Mid (31...36), and Endgame (225...235) to quantify genuine
    ///    strategic difficulty contrast, mechanic presence, mutator/archetype variety, and tight bay pressure.
    @Test("Harness² Endgame Difficulty & Playtest Probe — 100% booster-free solvability, mechanic variety, and strategic tension across L50-L250")
    @MainActor
    func testHarness2EndgameDifficultyAndSolvabilityProbe() {
        let endgameMilestones = [50, 60, 80, 100, 120, 150, 180, 200, 225, 226, 227, 228, 229, 230, 231, 232, 233, 234, 235, 250]

        var totalSplitCoaches = 0
        var totalChameleons = 0
        var totalPhaseGates = 0
        var totalPressureBridges = 0
        var totalColorLocks = 0
        var observedMutators = Set<LevelMutator>()
        var observedArchetypes225To235 = Set<LevelLayoutArchetype>()
        var observedMutators225To235 = Set<LevelMutator>()

        // Probe 1: 100% booster-free solvability & live GameViewModel parity across all 20 endgame milestones
        for lvl in endgameMilestones {
            let generated = LevelGenerator.generate(levelNumber: lvl, customSeed: UInt64(230_000 + lvl))
            #expect(
                LevelGenerator.verifySolvableWithoutBoosters(generated) == true,
                "Harness² Probe FAILED verifier on Level \(lvl) (mutator: \(String(describing: generated.config.levelMutator)), layout: \(generated.config.layoutArchetype.rawValue))"
            )

            let vm = GameViewModel(levelNumber: lvl, animationsEnabled: false, persistenceEnabled: false)
            vm.applyGeneratedLevel(generated)

            var dispatchedViaLink = Set<UUID>()
            for busID in generated.solutionOrder {
                if dispatchedViaLink.contains(busID) { continue }
                if let bus = vm.bus(for: busID),
                   let gid = bus.linkedGroupID,
                   let partner = vm.buses.first(where: { $0.id != busID && $0.linkedGroupID == gid && $0.state == .inLot }) {
                    dispatchedViaLink.insert(partner.id)
                }
                let ok = vm.tapBus(busID)
                #expect(ok == true, "Harness² live replay rejected solutionOrder bus on Level \(lvl)")
            }
            #expect(vm.status == .won, "Harness² live replay did not win Level \(lvl) (status: \(vm.status))")
            #expect(vm.remainingPassengersCount == 0)
            #expect(vm.remainingBusesInLotCount == 0)

            let allBuses = generated.buses + generated.tunnels.flatMap(\.queuedBuses)
            totalSplitCoaches += allBuses.filter { $0.secondaryColor != nil }.count
            totalChameleons += allBuses.filter(\.isChameleon).count
            totalPhaseGates += generated.phaseGates.count
            totalPressureBridges += generated.pressureBridges.count
            totalColorLocks += allBuses.filter(\.isColorLocked).count
            if let m = generated.config.levelMutator {
                observedMutators.insert(m)
                if (225...235).contains(lvl) {
                    observedMutators225To235.insert(m)
                }
            }
            if (225...235).contains(lvl) {
                observedArchetypes225To235.insert(generated.config.layoutArchetype)
            }
        }

        #expect(observedMutators == Set(LevelMutator.allCases), "All 6 rotating mutators should appear across endgame milestones")
        #expect(observedMutators225To235.count == 6, "L225-235 should showcase all 6 distinct mutators")
        #expect(observedArchetypes225To235.count >= 8, "L225-235 should showcase >= 8 distinct grid archetypes")
        #expect(totalSplitCoaches > 0, "Endgame milestones should include Sequential Split Coaches")
        #expect(totalChameleons > 0, "Endgame milestones should include Chameleon Flip Buses")
        #expect(totalPhaseGates > 0, "Endgame milestones should include Alternating Phase Gates")
        #expect(totalPressureBridges > 0, "Endgame milestones should include Pressure-Plate Bridges")
        #expect(totalColorLocks > 0, "Endgame milestones should include Color-Locked Buses")

        // Probe 2: Behavioral Contrast — Naive zero-lookahead greedy playtest across Early, Mid, and Endgame tiers
        func runNaiveGreedyTier(levels: [Int]) -> (wins: Int, avgPeakBayFillRatio: Double, avgArcWindow: Double) {
            var wins = 0
            var peakRatioSum = 0.0
            var arcSum = 0.0
            for lvl in levels {
                let generated = LevelGenerator.generate(levelNumber: lvl, customSeed: UInt64(500_000 + lvl))
                arcSum += Double(generated.config.boardingGateWindow)
                let vm = GameViewModel(levelNumber: lvl, animationsEnabled: false, persistenceEnabled: false)
                vm.applyGeneratedLevel(generated)

                let regularBayCap = max(1, vm.holdingBays.count - 1)
                var maxOccupied = 0
                var steps = 0
                while vm.status == .playing && steps < 240 {
                    steps += 1
                    let reachable = Set(
                        vm.levelConfig.hasRestrictedBoardingArc
                            ? vm.circlePassengers
                                .sorted { ($0.circleSlot ?? Int.max) < ($1.circleSlot ?? Int.max) }
                                .prefix(vm.levelConfig.boardingGateWindow)
                                .map(\.color)
                            : vm.circlePassengers.map(\.color)
                    )
                    let candidates = vm.buses.filter { b in
                        b.state == .inLot && b.layer == 0 && !b.isLocked && !b.isColorLocked && vm.checkExitPath(for: b).canExit
                    }
                    guard !candidates.isEmpty else { break }
                    let chosen = candidates.first(where: { b in
                        b.activeAcceptedColors.contains(where: { reachable.contains($0) })
                    }) ?? candidates[0]
                    if !vm.tapBus(chosen.id) {
                        // Try any other unblocked candidate (e.g., if chosen was a Tandem Pair needing 2 bays)
                        if let alt = candidates.first(where: { $0.id != chosen.id && vm.tapBus($0.id) }) {
                            _ = alt
                        } else {
                            break
                        }
                    }
                    let occupiedNow = vm.holdingBays.dropFirst().compactMap { $0 }.count
                    if occupiedNow > maxOccupied { maxOccupied = occupiedNow }
                }
                if vm.status == .won { wins += 1 }
                peakRatioSum += Double(maxOccupied) / Double(regularBayCap)
            }
            let n = Double(max(1, levels.count))
            return (wins, peakRatioSum / n, arcSum / n)
        }

        let earlyStats = runNaiveGreedyTier(levels: Array(1...5))
        let midStats = runNaiveGreedyTier(levels: Array(31...36))
        let endgameStats = runNaiveGreedyTier(levels: Array(225...235))

        print(
            """
            [Harness² Probe Summary]
              Early   (L1-L5):    naiveWins=\(earlyStats.wins)/5,  peakBayRatio=\(String(format: "%.2f", earlyStats.avgPeakBayFillRatio)), avgArc=\(String(format: "%.1f", earlyStats.avgArcWindow))
              Mid     (L31-L36):  naiveWins=\(midStats.wins)/6,  peakBayRatio=\(String(format: "%.2f", midStats.avgPeakBayFillRatio)), avgArc=\(String(format: "%.1f", midStats.avgArcWindow))
              Endgame (L225-235): naiveWins=\(endgameStats.wins)/11, peakBayRatio=\(String(format: "%.2f", endgameStats.avgPeakBayFillRatio)), avgArc=\(String(format: "%.1f", endgameStats.avgArcWindow))
              Endgame Mechanics (20 milestones): splits=\(totalSplitCoaches), chameleons=\(totalChameleons), phaseGates=\(totalPhaseGates), pressureBridges=\(totalPressureBridges), colorLocks=\(totalColorLocks)
            """
        )

        #expect(endgameStats.avgArcWindow < earlyStats.avgArcWindow)
        #expect(endgameStats.avgArcWindow <= 9.5)
        let earlyWinRate = Double(earlyStats.wins) / 5.0
        let endgameWinRate = Double(endgameStats.wins) / 11.0
        #expect(
            endgameWinRate < earlyWinRate || endgameStats.avgPeakBayFillRatio > earlyStats.avgPeakBayFillRatio,
            "Endgame levels should exert stronger strategic resistance against a zero-lookahead greedy player than early levels"
        )
    }

    @Test("Capacity override preserves levelMutator, LevelFeaturePolicy scales cleanly, and mutator banner does not duplicate title")
    @MainActor
    func testCapacityOverridePreservesMutatorAndFeaturePolicyScalesCleanly() {
        let l52Base = LevelConfig.forLevel(52)
        let expectedMutator = l52Base.levelMutator
        #expect(expectedMutator != nil)

        let overriddenConfig = l52Base.withAllowedCapacities([3, 9, 18])
        #expect(overriddenConfig.levelMutator == expectedMutator)
        #expect(overriddenConfig.allowedCapacities == [3, 9, 18])

        let generated = LevelGenerator.generate(
            levelNumber: 52,
            customSeed: 5252,
            allowedCapacitiesOverride: [3, 9, 18]
        )
        #expect(generated.config.levelMutator == expectedMutator)
        #expect(generated.buses.allSatisfy { [3, 9, 18].contains($0.capacity) })
        #expect(LevelGenerator.verifySolvableWithoutBoosters(generated) == true)

        let vm = GameViewModel(levelNumber: 52, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(generated)
        vm.tapMutatorBadge()
        if let mutator = expectedMutator, let banner = vm.statusBannerMessage {
            let occurrences = banner.components(separatedBy: mutator.title).count - 1
            #expect(occurrences == 1)
        }

        // Verify LevelFeaturePolicy progression gates across L1, L25, L50, and L230
        let p1 = LevelConfig.forLevel(1).featurePolicy
        #expect(p1.staticObstacleTarget == 0)
        #expect(p1.rareColorSlots == 0)
        #expect(!p1.hasWildcardShuttle)
        #expect(p1.chameleonTarget == 0)

        let p25 = LevelConfig.forLevel(25).featurePolicy
        #expect(p25.rareColorSlots == 2)
        #expect(p25.hasWildcardShuttle)
        #expect(p25.colorBarrierTarget >= 1)
        #expect(p25.vipRiderTarget == 1)
        #expect(p25.runwayTarget == 1)

        let p230 = LevelConfig.forLevel(230).featurePolicy
        #expect(p230.rareColorSlots == 3)
        #expect(p230.splitCoachTarget >= 2)
        #expect(p230.phaseGateTarget >= 1)
        #expect(p230.pressureBridgeTarget >= 1)
        #expect(p230.chameleonTarget >= 2)
    }

    @Test("TactileFeedbackEngine cancels scheduled win fanfare tasks when muted or suspended")
    @MainActor
    func testTactileFeedbackEngineCancelsFanfareOnSuspend() async throws {
        let engine = TactileFeedbackEngine.shared
        let originalEnabled = engine.isEnabled
        defer {
            engine.suspendAudioIfNeeded()
            engine.isEnabled = originalEnabled
        }

        engine.isEnabled = false
        engine.playLevelWin()
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(!engine.isAudioEngineRunning)

        engine.suspendAudioIfNeeded()
        #expect(!engine.isAudioEngineRunning)
    }

    @Test("Undo history caps cleanly at GameViewModel.maxUndoHistoryCount while preserving recent undo recovery")
    @MainActor
    func testUndoStackCapsHistoryAtMaxUndoHistoryCount() {
        var buses: [Bus] = []
        var passengers: [Passenger] = []
        for idx in 0..<25 {
            let rowGroup = idx / 13
            let row = rowGroup * 4 + 1
            let col = idx % 13
            let dir: GridDirection = rowGroup == 0 ? .up : .down
            buses.append(
                Bus(
                    color: .crimson,
                    capacity: 3,
                    direction: dir,
                    cells: [GridCoord(row: row, col: col), GridCoord(row: row + 1, col: col)]
                )
            )
            passengers.append(Passenger(color: .crimson, queueIndex: -1, circleSlot: idx))
        }
        let config = LevelConfig(
            levelNumber: 1,
            gridRows: 16,
            gridCols: 16,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.4
        )
        let level = GeneratedLevel(
            config: config,
            buses: buses,
            circlePassengers: passengers,
            queues: [[], []],
            solutionOrder: buses.map(\.id)
        )

        let vm = GameViewModel(levelNumber: 1, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Dispatch 24 of 25 buses so the game remains .playing while exercising > maxUndoHistoryCount pushes
        for idx in 0..<24 {
            #expect(vm.tapBus(buses[idx].id) == true)
        }
        #expect(vm.status == .playing)
        #expect(vm.undoStack.count == GameViewModel.maxUndoHistoryCount)
        #expect(vm.canUndo == true)

        vm.activateBooster(.undoTow)
        #expect(vm.bus(for: buses[23].id)?.state == .inLot)
        #expect(vm.undoStack.count == GameViewModel.maxUndoHistoryCount - 1)
    }

    @Test("Persistence separates initialLevel from per-move snapshots and supports immediate flush")
    @MainActor
    func testPersistenceSeparatesInitialLevelAndImmediateFlushWorks() throws {
        let suiteName = "BusSortTest.PerfSave.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storageKey = "test.perf.save"

        let vm = GameViewModel(
            levelNumber: nil,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: defaults
        )
        vm.loadLevel(5, customSeed: 5555)

        let storedInitial = GameProgressStore.loadInitialLevel(key: storageKey, defaults: defaults)
        #expect(storedInitial?.config.levelNumber == 5)
        let savedActive = GameProgressStore.load(key: storageKey, defaults: defaults)?.activeLevel
        #expect(savedActive != nil)
        #expect(savedActive?.initialLevel == nil)

        // Dispatch one bus so live board differs from initial board
        if let firstBusID = storedInitial?.solutionOrder.first {
            #expect(vm.tapBus(firstBusID) == true)
        }

        // Restore into a brand-new GameViewModel and verify restartLevel() restores the initial board
        let restored = GameViewModel(
            levelNumber: nil,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: defaults
        )
        #expect(restored.levelConfig.levelNumber == 5)
        restored.restartLevel()
        #expect(restored.departedBusCount == 0)
        #expect(restored.totalBoardedPassengers == 0)

        // Immediate flush check with animationsEnabled = true
        let animatedSuiteName = "BusSortTest.PerfSaveAnim.\(UUID().uuidString)"
        let animDefaults = try #require(UserDefaults(suiteName: animatedSuiteName))
        defer { animDefaults.removePersistentDomain(forName: animatedSuiteName) }
        let animVM = GameViewModel(
            levelNumber: nil,
            animationsEnabled: true,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: animDefaults
        )
        animVM.setZenMode(true)
        let flushed = GameProgressStore.load(key: storageKey, defaults: animDefaults)
        #expect(flushed?.isZenMode == true)
    }

    @Test("StationQueuesView side-chute cache returns identical geometry for matching dimensions and updates on resize")
    @MainActor
    func testChuteSampleCacheReusesGeometryDeterministically() {
        let first = StationQueuesView.cachedSideChuteSamples(
            width: 390,
            height: 180,
            circleCenter: CGPoint(x: 195, y: 105),
            outerRadius: 72,
            figureSize: 28,
            count: 28
        )
        let second = StationQueuesView.cachedSideChuteSamples(
            width: 390,
            height: 180,
            circleCenter: CGPoint(x: 195, y: 105),
            outerRadius: 72,
            figureSize: 28,
            count: 28
        )
        #expect(!first.left.isEmpty)
        #expect(first.left == second.left)
        #expect(first.right == second.right)

        let resized = StationQueuesView.cachedSideChuteSamples(
            width: 430,
            height: 190,
            circleCenter: CGPoint(x: 215, y: 110),
            outerRadius: 76,
            figureSize: 30,
            count: 28
        )
        #expect(resized.left != first.left)
    }

    @Test("TactileFeedbackEngine publishes crisp SwiftUI sensoryFeedback bus triggers for taps, throttled boarding, and alerts without post-load departure pops")
    @MainActor
    func testHapticsThrottlingAndMuteGating() throws {
        let engine = TactileFeedbackEngine.shared
        let originalSoundEnabled = engine.isEnabled
        let originalHapticsEnabled = engine.isHapticsEnabled
        defer {
            engine.suspendAudioIfNeeded()
            engine.resetHapticMetricsForTesting()
            engine.isEnabled = originalSoundEnabled
            engine.isHapticsEnabled = originalHapticsEnabled
        }

        // 0. Guardrail: TactileFeedbackEngine uses pure SwiftUI .sensoryFeedback with zero UIKit UIFeedbackGenerator / .prepare()
        let testFileURL = URL(fileURLWithPath: #filePath)
        let tactileURL = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/BusSortKit/Engine/TactileFeedbackEngine.swift")
        let tactileSource = try String(contentsOf: tactileURL, encoding: .utf8)
        let tactileCodeLines = tactileSource
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
        #expect(!tactileCodeLines.contains { $0.contains("UIFeedbackGenerator") })
        #expect(!tactileCodeLines.contains { $0.contains("UISelectionFeedbackGenerator") })
        #expect(!tactileCodeLines.contains { $0.contains(".prepare(") })

        // 1. Muting speaker audio (isEnabled = false) must NOT disable tap/gameplay haptics
        engine.isEnabled = false
        engine.isHapticsEnabled = true
        engine.resetHapticMetricsForTesting()
        engine.playBusTap()
        #expect(engine.totalHapticsTriggered == 1)
        #expect(engine.hapticBus.latestTrigger == HapticSignalTrigger(sequence: 1, event: .busTap))
        #expect(!engine.isAudioEngineRunning)

        // 2. Synchronous burst of 12 boarding hops inside the 500 ms cooldown coalesces to 1 tick
        for step in 0..<12 {
            engine.playPassengerBoard(stepIndex: step, at: 100.0)
        }
        #expect(engine.totalHapticsTriggered == 2)
        #expect(engine.hapticBus.latestTrigger == HapticSignalTrigger(sequence: 2, event: .passengerBoard))

        // 2b. Single-wave (165 ms), carousel-reload jitter (250 ms), and 2-wave (330 ms) stay suppressed under 500 ms;
        // emitHaptic: false emits ZERO haptics even well past 500 ms; 500 ms+ with emitHaptic: true fires cleanly.
        engine.playPassengerBoard(stepIndex: 1, at: 100.165)
        engine.playPassengerBoard(stepIndex: 2, at: 100.250)
        engine.playPassengerBoard(stepIndex: 3, at: 100.330)
        engine.playPassengerBoard(stepIndex: 4, emitHaptic: false, at: 101.000)
        #expect(engine.totalHapticsTriggered == 2)
        engine.playPassengerBoard(stepIndex: 5, emitHaptic: true, at: 100.510)
        #expect(engine.totalHapticsTriggered == 3)

        // 3. Departure emits ZERO haptics (no post-load pop after boarding visuals finish)
        engine.playBusDepart()
        engine.playBusDepart()
        #expect(engine.totalHapticsTriggered == 3)
        #expect(engine.hapticBus.latestTrigger == HapticSignalTrigger(sequence: 3, event: .passengerBoard))

        // 4. Direct alert/blocked feedback fires immediately on its own channel
        engine.playBlocked()
        #expect(engine.totalHapticsTriggered == 4)
        #expect(engine.hapticBus.latestTrigger == HapticSignalTrigger(sequence: 4, event: .blocked))

        // 5. Explicitly disabling haptics silences all haptic channels
        engine.isHapticsEnabled = false
        engine.resetHapticMetricsForTesting()
        engine.playBusTap()
        engine.playPassengerBoard(stepIndex: 0)
        engine.playBusDepart()
        engine.playBlocked()
        engine.playBooster()
        engine.playLevelWin()
        engine.playLevelLose()
        #expect(engine.totalHapticsTriggered == 0)
        #expect(engine.hapticBus.latestTrigger == nil)
    }

    @Test("Haptics preference persists with legacy true default, and Levels sheet shows locked tiles with clear unlock hints")
    @MainActor
    func testHapticsPersistenceAndLockedLevelHints() throws {
        // Legacy SavedGameProgress JSON missing isHapticsEnabled defaults cleanly to true
        let legacyJSON = """
        {
          "currentLevel": 18,
          "highestUnlockedLevel": 22,
          "completedLevels": [1, 2],
          "isZenMode": false,
          "coins": 300,
          "boosterCounts": {},
          "customCapacityFilter": [3, 9, 18, 27]
        }
        """.data(using: .utf8)!
        let decodedLegacy = try JSONDecoder().decode(SavedGameProgress.self, from: legacyJSON)
        #expect(decodedLegacy.isHapticsEnabled == true)

        // Round-trip persistence of isHapticsEnabled = false through GameViewModel + UserDefaults
        let suiteName = "BusSortTest.HapticsPref.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storageKey = "test.haptics.pref"

        let vm = GameViewModel(
            levelNumber: 1,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: defaults
        )
        let originalGlobalHaptics = TactileFeedbackEngine.shared.isHapticsEnabled
        defer { TactileFeedbackEngine.shared.isHapticsEnabled = originalGlobalHaptics }

        #expect(vm.isHapticsEnabled == true)
        vm.isHapticsEnabled = false
        #expect(TactileFeedbackEngine.shared.isHapticsEnabled == false)

        let reloadedVM = GameViewModel(
            levelNumber: nil,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: defaults
        )
        #expect(reloadedVM.isHapticsEnabled == false)
        #expect(TactileFeedbackEngine.shared.isHapticsEnabled == false)

        // Levels sheet exposes locked preview tiles including across 20-level chapter boundaries
        #expect(LevelAndCapacitySettingsSheet.visibleMaxLevel(maxUnlockedLevel: 15) == 20)
        #expect(LevelAndCapacitySettingsSheet.visibleMaxLevel(maxUnlockedLevel: 230) == 240)
        #expect(LevelAndCapacitySettingsSheet.visibleMaxLevel(maxUnlockedLevel: 240) == 245)

        let hint = LevelAndCapacitySettingsSheet.lockedLevelHintMessage(requestedLevel: 18, maxUnlockedLevel: 15)
        #expect(hint.contains("Level 18"))
        #expect(hint.contains("finish Level 15"))
        #expect(hint.contains("unlock Level 16"))
    }

    @Test("GameViewModel.lotBuses mirrors sorted in-lot buses and stays invariant when docked buses board passengers")
    @MainActor
    func testLotBusesInvariantDuringBoarding() throws {
        let dockedBus = Bus(
            color: .crimson,
            capacity: 9,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2), GridCoord(row: 4, col: 2)]
        )
        let surfaceBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 6, col: 4), GridCoord(row: 7, col: 4)]
        )
        let undergroundBus = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 5, col: 4), GridCoord(row: 6, col: 4)],
            layer: 1
        )
        let bridge = PressureBridge(
            plateCoord: GridCoord(row: 6, col: 4),
            bridgeCoord: GridCoord(row: 1, col: 6),
            color: .cobalt
        )
        let config = LevelConfig(
            levelNumber: 60,
            gridRows: 10,
            gridCols: 10,
            holdingBayCount: 5,
            allowedCapacities: [3, 9],
            colorCount: 3,
            targetFillDensity: 0.2
        )
        let circle: [Passenger] = (0..<config.boardingGateWindow).map {
            Passenger(color: .cobalt, queueIndex: -1, circleSlot: $0)
        } + [
            Passenger(color: .crimson, queueIndex: -1, circleSlot: config.boardingGateWindow),
            Passenger(color: .crimson, queueIndex: -1, circleSlot: config.boardingGateWindow + 1)
        ]
        let level = GeneratedLevel(
            config: config,
            buses: [dockedBus, surfaceBus, undergroundBus],
            pressureBridges: [bridge],
            circlePassengers: circle,
            queues: [[], []],
            solutionOrder: [dockedBus.id, surfaceBus.id, undergroundBus.id]
        )

        let vm = GameViewModel(levelNumber: 60, animationsEnabled: false, persistenceEnabled: false)
        vm.applyGeneratedLevel(level)

        // Initially underground layer 1 precedes surface layer 0, and dockedBus row 4 precedes surfaceBus row 7
        #expect(vm.lotBuses.map(\.id) == [undergroundBus.id, dockedBus.id, surfaceBus.id])
        #expect(vm.dockedBuses.isEmpty)
        #expect(vm.activeBayAcceptedColors.isEmpty)
        #expect(vm.maxBusCellLengthInLevel == 3)
        #expect(vm.isPressureBridgeOpen(bridge) == true)

        // Tap dockedBus -> leaves lotBuses, enters dockedBuses/activeBayAcceptedColors, stays docked (crimson sits beyond boardingGateWindow)
        #expect(vm.tapBus(dockedBus.id) == true)
        #expect(vm.lotBuses.map(\.id) == [undergroundBus.id, surfaceBus.id])
        #expect(vm.dockedBuses.map(\.id) == [dockedBus.id])
        #expect(vm.activeBayAcceptedColors == [.crimson])
        #expect(vm.maxBusCellLengthInLevel == 3)
        #expect(vm.isPressureBridgeOpen(bridge) == true)

        let snapshotBeforeBoard = vm.lotBuses
        if let idx = vm.busIndex(for: dockedBus.id) {
            vm.buses[idx].boardedCount += 3
        }
        #expect(vm.lotBuses == snapshotBeforeBoard)
        #expect(vm.dockedBuses.first?.boardedCount == 3)
        #expect(vm.activeBayAcceptedColors == [.crimson])

        // Guardrail: ParkingLotGridView and isPressureBridgeOpen must not subscribe directly to `buses`
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let gridSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Views/ParkingLotGridView.swift"), encoding: .utf8)
        #expect(!gridSource.contains("viewModel.buses"))
        let vmSource = try String(contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Engine/GameViewModel.swift"), encoding: .utf8)
        #expect(vmSource.contains("LotGameplayRules.isPressureBridgeOpen(bridge, buses: lotBuses)"))
    }

    @Test("Lot deadlock behind retracted Pressure-Plate Bridge or RED Phase Gate triggers .lotDeadlocked and 1-tap VIP Airlift rescues and wins")
    @MainActor
    func testLotDeadlockDetectionAndOneTapVIPRescue() throws {
        // Scenario A: Retracted Pressure-Plate Bridge traps remaining bus -> .lotDeadlocked -> 1-tap VIP rescues & wins
        let bridge = PressureBridge(
            plateCoord: GridCoord(row: 4, col: 2),
            bridgeCoord: GridCoord(row: 1, col: 6),
            color: .cyan
        )
        let plateBus = Bus(
            color: .amber,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 3, col: 2), GridCoord(row: 4, col: 2)]
        )
        let crossingBus = Bus(
            color: .emerald,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 3, col: 6), GridCoord(row: 4, col: 6)]
        )
        let configA = LevelConfig(
            levelNumber: 40,
            gridRows: 12,
            gridCols: 12,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 2,
            targetFillDensity: 0.2
        )
        let levelA = GeneratedLevel(
            config: configA,
            buses: [plateBus, crossingBus],
            pressureBridges: [bridge],
            circlePassengers: [
                Passenger(color: .amber, queueIndex: -1, circleSlot: 0),
                Passenger(color: .emerald, queueIndex: -1, circleSlot: 1)
            ],
            queues: [[], []],
            solutionOrder: [crossingBus.id, plateBus.id]
        )
        let vmA = GameViewModel(levelNumber: 40, animationsEnabled: false, persistenceEnabled: false)
        vmA.applyGeneratedLevel(levelA)

        // Dispatching plateBus clears the plate, retracts the bridge, and traps crossingBus
        #expect(vmA.tapBus(plateBus.id) == true)
        #expect(vmA.status.lossReason == .lotDeadlocked)
        #expect(vmA.blockedPressureBridgeID == bridge.id)

        // 1-tap VIP Airlift immediately rescues the trapped single bus and wins the level
        vmA.activateBooster(.vipAirlift)
        #expect(vmA.status == .won)

        // Scenario B: Saved progress with last bus trapped behind a RED Phase Gate detects .lotDeadlocked on launch and 1-tap VIP wins
        let gate = PhaseGate(coord: GridCoord(row: 1, col: 4), phaseGroup: 1, isOpen: false)
        let gatedBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 3, col: 4), GridCoord(row: 4, col: 4)]
        )
        let configB = LevelConfig(
            levelNumber: 267,
            gridRows: 12,
            gridCols: 12,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 1,
            targetFillDensity: 0.2
        )
        let suiteName = "BusSortTest.LotDeadlockRestore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storageKey = "test.lot.deadlock.restore"

        let savedActive = SavedActiveLevelState(
            config: configB,
            seed: 267,
            buses: [gatedBus],
            obstacles: [],
            tunnels: [],
            barriers: [],
            phaseGates: [gate],
            holdingBays: [nil, nil, nil, nil, nil],
            circlePassengers: [Passenger(color: .cobalt, queueIndex: -1, circleSlot: 0)],
            queues: [[], []],
            solutionOrder: [gatedBus.id],
            totalPassengersInLevel: 3,
            totalBoardedPassengers: 0,
            departedBusCount: 0,
            boostersUsedInCurrentLevel: 0
        )
        let savedProgress = SavedGameProgress(
            currentLevel: 267,
            highestUnlockedLevel: 267,
            completedLevels: [],
            activeLevel: savedActive
        )
        GameProgressStore.save(savedProgress, key: storageKey, defaults: defaults)

        let vmB = GameViewModel(
            levelNumber: nil,
            animationsEnabled: false,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: defaults
        )
        #expect(vmB.status.lossReason == .lotDeadlocked)
        #expect(vmB.blockedPhaseGateID == gate.id)

        // Requesting hint highlights trapped bus and explains VIP / Undo
        vmB.activateBooster(.vipAirlift)
        #expect(vmB.status == .won)
    }

    @Test("PerformanceTelemetryManager stays zero-cost when OFF, records metrics when ON, and exports valid JSON")
    @MainActor
    func testPerformanceTelemetryLifecycleAndExport() throws {
        let suiteName = "BusSortTest.Telemetry.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("BusSortTelemetryTest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let manager = PerformanceTelemetryManager(
            storageKey: "test.debugMode",
            storageDefaults: defaults,
            autoStartIfPersisted: false
        )
        let vm = GameViewModel(levelNumber: 1, animationsEnabled: false, persistenceEnabled: false)
        let context = vm.makeTelemetryContext()

        // Default OFF: zero samples or events recorded
        #expect(manager.isDebugModeEnabled == false)
        manager.recordRender(.lotGrid)
        manager.recordEvent(category: "test", detail: "ignored")
        manager.captureSampleNow()
        #expect(manager.sampleCount == 0)
        #expect(manager.eventCount == 0)

        // Turn ON: captures counters, events, CPU/memory metrics, and persists JSON report cleanly
        manager.isDebugModeEnabled = true
        defer { manager.isDebugModeEnabled = false }
        manager.recordRender(.lotGrid)
        manager.recordRender(.holdingBays)
        manager.recordRender(.carouselCanvas)
        manager.recordRender(.hapticFired)
        manager.recordEvent(category: "boardingStart", detail: "docked=1")
        manager.captureSampleNow()

        #expect(manager.sampleCount == 1)
        #expect(manager.eventCount == 1)
        #expect(manager.recentLotRendersPerSec == 1)
        #expect(manager.recentBayRendersPerSec == 1)
        #expect(manager.recentCarouselRendersPerSec == 1)
        #expect(manager.recentHapticCount == 1)
        #expect(manager.memoryFootprintMB > 0)
        #expect(manager.cpuUsagePercent >= 0)

        let export = manager.exportReportToDisk(context: context, directoryOverride: tempDir)
        let fileURL = try #require(export.localURL)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))
        let decoded = try JSONDecoder().decode(TelemetryReport.self, from: Data(contentsOf: fileURL))
        #expect(decoded.gameContext.levelNumber == context.levelNumber)
        #expect(decoded.summary.sampleCount == 1)
        #expect(decoded.summary.totalRenderCounts["lotGrid"] == 1)
        #expect(decoded.summary.totalRenderCounts["hapticFired"] == 1)
        #expect(decoded.events.count == 1)

        manager.resetTelemetry()
        #expect(manager.sampleCount == 0)
        #expect(manager.eventCount == 0)
        #expect(manager.recentHapticCount == 0)
    }

    @Test("Thermal hardening guardrails remove hot-path shadows, apply Equatable diffing, and pause carousel on serious thermal state")
    func testOffscreenShadowsRemovedAndThermalPauseEnabled() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let transitSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Views/BusDrivingTransitView.swift"),
            encoding: .utf8
        )
        let transitCode = transitSource.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        #expect(!transitCode.contains { $0.contains(".shadow(") })

        let lotFeaturesSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Views/LotFeatureViews.swift"),
            encoding: .utf8
        )
        let lotCode = lotFeaturesSource.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
        // Only the explicit blocker/expired halo inside ParkingLotBusView may remain; zero tile shadows
        let lotShadowCount = lotCode.filter { $0.contains(".shadow(") }.count
        #expect(lotShadowCount <= 2)
        #expect(lotFeaturesSource.contains("struct ParkingLotBusView: View, Equatable"))
        #expect(lotFeaturesSource.contains("struct MovingRunwayTrackView: View, Equatable"))
        #expect(!lotCode.contains { $0.contains(".zIndex(") })

        let gridSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Views/ParkingLotGridView.swift"),
            encoding: .utf8
        )
        #expect(gridSource.contains(".equatable()\n                .zIndex(busZIndex)"))
        #expect(gridSource.contains("GarageTunnelCountBadgeView"))
        #expect(gridSource.contains(".zIndex(2.55)"))

        let stationSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Views/StationQueuesView.swift"),
            encoding: .utf8
        )
        #expect(stationSource.contains("struct PromenadeTroughView: View, Equatable"))
        #expect(stationSource.contains("struct RevolvingCarouselPawnsLayer: View, Equatable"))
        #expect(stationSource.contains("thermalStateDidChangeNotification"))
        #expect(stationSource.contains("isThermallyConstrained"))

        let telemetrySource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Engine/PerformanceTelemetryManager.swift"),
            encoding: .utf8
        )
        #expect(telemetrySource.contains("vm_deallocate"))
        #expect(telemetrySource.contains("@ObservationIgnored private var isRecordingActive: Bool"))
    }

    @Test("Build 13 eliminates eager BusSortMainView GameViewModel init loop and UserDefaults write storm")
    @MainActor
    func testNoEagerViewModelLoopAndCleanRestoreSkipsSaveAndEmptyBoarding() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()

        let mainViewSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/BusSortKit/Views/BusSortMainView.swift"),
            encoding: .utf8
        )
        #expect(!mainViewSource.contains("State(initialValue: GameViewModel("))

        let appSource = try String(
            contentsOf: repoRoot.appendingPathComponent("Sources/BusSortApp/BusSortApp.swift"),
            encoding: .utf8
        )
        #expect(appSource.contains("@State private var viewModel = GameViewModel()"))
        #expect(appSource.contains("BusSortMainView(viewModel: viewModel)"))

        // Verify BoardAnchors sub-pixel jitter filter
        let a = BoardAnchors(
            lotGridFrame: CGRect(x: 10, y: 20, width: 300, height: 300),
            bayFrames: [0: CGRect(x: 12, y: 40, width: 44, height: 64)],
            bayScale: 1.0,
            gatePoint: CGPoint(x: 160, y: 120)
        )
        let jitter = BoardAnchors(
            lotGridFrame: CGRect(x: 10.1, y: 20.05, width: 300, height: 300),
            bayFrames: [0: CGRect(x: 12.1, y: 40.05, width: 44, height: 64)],
            bayScale: 1.05,
            gatePoint: CGPoint(x: 160.1, y: 120.05)
        )
        let moved = BoardAnchors(
            lotGridFrame: CGRect(x: 12.0, y: 20, width: 300, height: 300),
            bayFrames: [0: CGRect(x: 12, y: 40, width: 44, height: 64)],
            bayScale: 1.0,
            gatePoint: CGPoint(x: 160, y: 120)
        )
        #expect(a.isApproximatelyEqual(to: jitter))
        #expect(!a.isApproximatelyEqual(to: moved))

        // Verify clean save restore does NOT rewrite UserDefaults or fire empty boardingStart waves
        let suiteName = "BusSortTest.CleanRestore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let storageKey = "test.clean.restore"

        let redBus = Bus(
            color: .crimson,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 2), GridCoord(row: 3, col: 2)],
            state: .inBay(bayIndex: 1)
        )
        let blueBus = Bus(
            color: .cobalt,
            capacity: 3,
            direction: .up,
            cells: [GridCoord(row: 2, col: 5), GridCoord(row: 3, col: 5)],
            state: .inLot
        )
        let config = LevelConfig(
            levelNumber: 10,
            gridRows: 10,
            gridCols: 10,
            holdingBayCount: 5,
            allowedCapacities: [3],
            colorCount: 3,
            targetFillDensity: 0.2
        )
        let fullCircle = (0..<GameViewModel.revolvingCircleGroupCapacity).map { slot in
            Passenger(color: .emerald, queueIndex: -1, circleSlot: slot)
        }
        let cleanActive = SavedActiveLevelState(
            config: config,
            seed: 99,
            buses: [redBus, blueBus],
            obstacles: [],
            tunnels: [],
            barriers: [],
            runways: [],
            phaseGates: [],
            pressureBridges: [],
            turboBayIndex: 2,
            turboBayColor: .cobalt,
            holdingBays: [nil, redBus.id, nil, nil, nil],
            circlePassengers: fullCircle,
            queues: [[], []],
            solutionOrder: [redBus.id, blueBus.id],
            totalPassengersInLevel: fullCircle.count * LevelConfig.groupBatchSize,
            totalBoardedPassengers: 0,
            departedBusCount: 0,
            boostersUsedInCurrentLevel: 0,
            initialLevel: nil
        )
        let saved = SavedGameProgress(
            currentLevel: 10,
            highestUnlockedLevel: 10,
            completedLevels: [1],
            levelStars: [1: 3],
            isSoundEnabled: false,
            isHapticsEnabled: true,
            isZenMode: false,
            coins: 500,
            boosterCounts: [:],
            customCapacityFilter: Bus.allValidCapacities,
            activeLevel: cleanActive,
            busVisualStyle: .clayExtruded
        )
        GameProgressStore.save(saved, key: storageKey, defaults: defaults)

        var didChangeCount = 0
        let observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: defaults,
            queue: nil
        ) { _ in
            didChangeCount += 1
        }
        defer { NotificationCenter.default.removeObserver(observer) }

        let telemetry = PerformanceTelemetryManager.shared
        let prevDebug = telemetry.isDebugModeEnabled
        telemetry.isDebugModeEnabled = true
        telemetry.resetTelemetry()
        defer { telemetry.isDebugModeEnabled = prevDebug }

        let vm = GameViewModel(
            animationsEnabled: true,
            persistenceEnabled: true,
            storageKey: storageKey,
            storageDefaults: defaults
        )
        #expect(vm.levelConfig.levelNumber == 10)
        #expect(didChangeCount == 0)
        #expect(telemetry.eventCount == 0)
        #expect(!vm.isProcessingWave)
    }

    @Test("PerformanceTelemetryManager distinguishes iCloud Drive URLs from on-device folders accurately")
    @MainActor
    func testTelemetryCloudURLDetectionAndHonestExportMessage() throws {
        let iCloudURL = URL(fileURLWithPath: "/Users/test/Library/Mobile Documents/com~apple~CloudDocs/Telemetry")
        let localURL = URL(fileURLWithPath: "/var/mobile/Containers/Data/Application/1234/Documents/Telemetry")
        #expect(PerformanceTelemetryManager.isCloudDriveURL(iCloudURL))
        #expect(!PerformanceTelemetryManager.isCloudDriveURL(localURL))

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("BusSortTelemetryCloudTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let suiteName = "BusSortTest.TelemetryCloud.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let manager = PerformanceTelemetryManager(
            storageKey: "test.telemetry.cloud",
            storageDefaults: defaults,
            autoStartIfPersisted: false
        )
        let context = TelemetryGameContext(
            levelNumber: 274,
            gridRows: 16,
            gridCols: 16,
            totalBuses: 43,
            lotBusCount: 31,
            dockedBusCount: 1,
            remainingPassengers: 495,
            isSoundEnabled: false,
            isHapticsEnabled: true,
            isZenMode: false,
            isFeverMode: false,
            hasRestrictedBoardingArc: true,
            boardingGateWindow: 9,
            busVisualStyle: "Soft Clay 2.5D"
        )
        let result = manager.exportReportToDisk(context: context, directoryOverride: tempDir)
        #expect(result.localURL != nil)
        #expect(result.iCloudURL == nil)
        #expect(result.statusMessage.contains("on iPhone"))
    }
}
