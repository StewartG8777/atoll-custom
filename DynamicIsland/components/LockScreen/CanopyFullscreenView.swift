import AppKit
import Defaults
import SwiftUI

struct CanopyFullscreenArtwork: View {
    let side: CGFloat
    let lyricsWidth: CGFloat
    let spacing: CGFloat

    @ObservedObject private var music = MusicManager.shared
    @Default(.canopyFullscreenLyrics) private var showLyrics
    @Default(.enableLyrics) private var lyricsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: spacing) {
            Image(nsImage: music.albumArt)
                .resizable()
                .scaledToFill()
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: side * 0.065))
                .shadow(color: .black.opacity(0.42), radius: 22, y: 12)
                .accessibilityLabel("Album artwork")

            if showLyrics && lyricsEnabled && lyricsWidth > 0 {
                lyrics.frame(width: lyricsWidth, height: side)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: showLyrics)
    }

    private var lyrics: some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    if !music.syncedLyrics.contains(where: \.isTimed) {
                        Text(music.syncedLyrics.isEmpty && !music.currentLyrics.isEmpty ? music.currentLyrics : "No synced lyrics available")
                            .foregroundStyle(.white.opacity(0.8))
                    } else {
                        ForEach(Array(music.syncedLyrics.enumerated()), id: \.element.id) { index, line in
                            Text(line.text)
                                .foregroundStyle(.white.opacity(music.currentLyricIndex == index ? 1 : 0.55))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                }
                .padding(.vertical, side * 0.2)
                .font(.system(size: min(31, max(18, side * 0.077)), weight: .semibold))
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                        .frame(height: 20)
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 20)
                }
            }
            .onChange(of: music.currentLyricIndex, initial: true) { _, index in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    proxy.scrollTo(max(0, index), anchor: .center)
                }
            }
        }
    }
}

struct CanopyFullscreenControls: View {
    let canFitLyrics: Bool
    let dismiss: () -> Void

    @ObservedObject private var music = MusicManager.shared
    @Default(.canopyFullscreenLyrics) private var showLyrics
    @Default(.enableLyrics) private var lyricsEnabled

    var body: some View {
        VStack(spacing: 5) {
            VStack(spacing: 1) {
                Text(music.songTitle).font(.callout.weight(.semibold))
                Text(music.artistName).font(.caption).foregroundStyle(.white.opacity(0.75))
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)

            if music.songDuration > 0 {
                ProgressView(value: min(max(0, music.elapsedTime), music.songDuration), total: music.songDuration)
                    .tint(.white.opacity(0.8))
                    .accessibilityLabel("Playback progress")
            }

            playbackButtons
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 18).fill(.black.opacity(0.62))
        }
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.28)) }
        .foregroundStyle(.white)
        .colorScheme(.dark)
    }

    private var playbackButtons: some View {
        HStack(spacing: 10) {
            control("backward.fill", label: "Previous track", action: music.previousTrack)
            control(
                music.isPlaying ? "pause.fill" : "play.fill",
                label: music.isPlaying ? "Pause" : "Play",
                action: music.togglePlay
            )
            control("forward.fill", label: "Next track", action: music.nextTrack)

            if lyricsEnabled && canFitLyrics {
                control(showLyrics ? "quote.bubble.fill" : "quote.bubble", label: showLyrics ? "Hide lyrics" : "Show lyrics") {
                    showLyrics.toggle()
                }
            }
            control("xmark", label: "Close fullscreen artwork", action: dismiss)
        }
    }

    private func control(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 24, height: 32)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
        .help(label)
    }
}

final class CanopyFullscreenControlHost: NSHostingView<CanopyFullscreenControls> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = convert(point, from: superview)
        guard NSBezierPath(roundedRect: bounds, xRadius: 18, yRadius: 18)
            .contains(localPoint) else { return nil }
        return super.hitTest(point)
    }
}
