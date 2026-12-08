// Lazy-loaded video preview surface for WallpaperPicker.
// Kept in its own file so QtMultimedia (and its FFmpeg/GStreamer shared libraries) is never
// imported or mapped into memory until the user explicitly requests motion preview (Ctrl+P).
import QtQuick
import QtMultimedia

Item {
    id: root
    property alias player: mp
    property alias out: vo
    signal playingStarted()
    signal errorHit()

    MediaPlayer {
        id: mp
        videoOutput: vo
        loops: MediaPlayer.Infinite
        // No audioOutput — a wallpaper never opens an audio stream.
        onPlaybackStateChanged: if (playbackState === MediaPlayer.PlayingState) root.playingStarted()
        onErrorOccurred: root.errorHit()
    }
    VideoOutput {
        id: vo
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
        opacity: 0
    }
}
