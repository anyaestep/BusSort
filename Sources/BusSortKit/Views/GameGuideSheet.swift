import SwiftUI

/// Short visual reference card explaining every bus size, special bus, and board mechanic with live mini previews.
struct GameGuideSheet: View {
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
                            title: "Moving Runway (Level 20+)",
                            subtitle: "Motorized shuttle lane that shifts buses riding on it by 1 tile after every move and bounces back off its end bumpers."
                        ) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [Theme.road.opacity(0.46), Theme.slot.opacity(0.62)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(Theme.slotEdge.opacity(0.88), lineWidth: 1.2)
                                    )

                                HStack(spacing: 4) {
                                    Capsule()
                                        .fill(Theme.slotEdge)
                                        .frame(width: 2.6, height: 13)

                                    Spacer(minLength: 0)

                                    HStack(spacing: 5) {
                                        ForEach(0..<3, id: \.self) { _ in
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 7.5, weight: .black))
                                                .foregroundStyle(.white)
                                        }
                                    }

                                    Spacer(minLength: 0)

                                    Capsule()
                                        .fill(Theme.gold)
                                        .frame(width: 2.6, height: 13)
                                }
                                .padding(.horizontal, 3)
                            }
                            .frame(width: 56, height: 22)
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
