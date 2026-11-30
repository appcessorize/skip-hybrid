import SwiftUI

struct OnboardingAIView: View {
    var onNext: () -> Void
    @State private var pulse = false

    var body: some View {
        GeometryReader { geo in
            let fontSize = geo.size.width * 0.09

            ZStack {
                Image("kangerooKickingads", bundle: .skip)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geo.size.width, height: geo.size.height)
                    .clipped()

                LinearGradient(
                    stops: [
                        .init(color: .black.opacity(0.55), location: 0),
                        .init(color: .black.opacity(0.05), location: 0.4),
                        .init(color: .black.opacity(0.4), location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                VStack(spacing: 0) {
                    VStack(spacing: 4) {
                        Text("Use AI to")
                        Text("auto skip ads")
                    }
                    .font(.custom("Helvetica-Bold", size: fontSize))
                    .tracking(-1)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .shadow(color: .black.opacity(0.9), radius: 12, x: 0, y: 4)
                    .shadow(color: .black.opacity(0.5), radius: 4, x: 0, y: 2)
                    .padding(.top, geo.size.height * 0.12)

                    Spacer()

                    Button {
                        onNext()
                    } label: {
                        HStack(spacing: 8) {
                            Text("YES")
                                .font(.custom("Helvetica-Bold", size: 18))
                            Image(systemName: "arrow.right")
                                .font(.system(size: 18, weight: .bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(.white.opacity(0.2))
                        .background(.ultraThinMaterial)
                        .clipShape(.rect(cornerRadius: 16))
                    }
                    .scaleEffect(pulse ? 1.03 : 1.0)
                    .animation(
                        .easeInOut(duration: 1.2).repeatForever(autoreverses: true),
                        value: pulse
                    )
                    .padding(.horizontal, 24)
                    .padding(.bottom, 56)
                    .onAppear { pulse = true }
                }
            }
        }
        .ignoresSafeArea()
    }
}
