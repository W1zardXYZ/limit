import SwiftUI

/// What the iPhone and the Mac do differently, so that the screens don't have to know.
extension View {
    func inlineTitle() -> some View {
        #if os(macOS)
        self
        #else
        navigationBarTitleDisplayMode(.inline)
        #endif
    }

    /// Wide windows and iPads don't stretch rows across the whole screen.
    func readable() -> some View {
        #if os(macOS)
        padding(.top, 12).frame(maxWidth: 720).frame(maxWidth: .infinity)
        #else
        frame(maxWidth: 720).frame(maxWidth: .infinity)
        #endif
    }

    func addressField() -> some View {
        #if os(macOS)
        autocorrectionDisabled().accessibilityLabel("Address")
        #else
        keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("Address")
        #endif
    }

    /// Names and codes that aren't words.
    func literalField() -> some View {
        #if os(macOS)
        autocorrectionDisabled()
        #else
        textInputAutocapitalization(.never).autocorrectionDisabled()
        #endif
    }

    /// A Mac sheet is as small as its content lets it be.
    func sheetSize(width: CGFloat = 480, height: CGFloat = 560) -> some View {
        #if os(macOS)
        frame(width: width, height: height)
        #else
        self
        #endif
    }

    /// The whole screen on an iPhone, a sheet on the Mac.
    func takeover(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> some View) -> some View {
        #if os(macOS)
        sheet(isPresented: isPresented) { content().sheetSize(height: 620) }
        #else
        fullScreenCover(isPresented: isPresented, content: content)
        #endif
    }

    /// A button at the end of the row on the Mac. On the iPhone the list's `onDelete` offers a swipe.
    func removable(_ name: String, remove: @escaping () -> Void) -> some View {
        #if os(macOS)
        HStack {
            self
            Spacer()
            Button("Remove \(name)", systemImage: "minus.circle", action: remove).labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
        }
        #else
        self
        #endif
    }
}
