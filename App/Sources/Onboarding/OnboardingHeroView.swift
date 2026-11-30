import SwiftUI

struct OnboardingHeroView: View {
    var onNext: () -> Void
    @State private var pulse = false
    @State private var contentVisible = false

    var body: some View {
        ZStack {
            Color.red.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                Image("kangeroosmashingads", bundle: .skip)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 20))
                    .padding(.horizontal, 24)
                    .offset(y: contentVisible ? 0 : -80)
                    .opacity(contentVisible ? 1 : 0)

                Spacer().frame(height: 24)

                VStack(alignment: .leading, spacing: -4) {
                    Text("Auto Skip")
                        .foregroundStyle(.white)

                    Text("annoying")
                        .foregroundStyle(.white)
                    Text("podcast")
                        .foregroundStyle(.white)
                    Text("ads")
                        .foregroundStyle(.white)
                }
                .font(.custom("Helvetica-Bold", size: 52))
                .tracking(-2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 24)
                .offset(y: contentVisible ? 0 : -60)
                .opacity(contentVisible ? 1 : 0)

                Spacer()

                Button {
                    onNext()
                } label: {
                    HStack(spacing: 8) {
                        Text("How")
                            .font(.custom("Helvetica-Bold", size: 18))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 18, weight: .bold))
                    }
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(.white)
                    .clipShape(.rect(cornerRadius: 16))
                }
                .scaleEffect(pulse ? 1.03 : 1.0)
                .padding(.horizontal, 24)
                .padding(.bottom, 56)
                .opacity(contentVisible ? 1 : 0)
            }
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.7)) {
                contentVisible = true
            }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true).delay(0.7)) {
                pulse = true
            }
        }
    }
}
