import SwiftUI

struct OnboardingSkipAdsView: View {
    var onNext: () -> Void
    @State private var pulse = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                Image("kangeroosmashingadssquare", bundle: .skip)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 20))
                    .padding(.horizontal, 24)

                Spacer().frame(height: 24)

                Text("Use AI to\nSkip Ads")
                    .font(.custom("Helvetica-Bold", size: 48))
                    .tracking(-2)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)

                Spacer().frame(height: 12)

                Text("Life's too short to listen to podcasters shilling mattresses, green juice and energy drinks")
                    .font(.custom("Helvetica", size: 16))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Spacer()

                Button {
                    onNext()
                } label: {
                    HStack(spacing: 8) {
                        Text("Next")
                            .font(.custom("Helvetica-Bold", size: 18))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 18, weight: .bold))
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(.white)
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
}
