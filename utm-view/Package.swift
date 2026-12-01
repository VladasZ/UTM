// swift-tools-version:5.9
import PackageDescription

let sysroot = Context.packageDirectory + "/../sysroot-macos-arm64"

// CocoaSpice registers these GStreamer plugins by name, and the bundle has them
// only as static libraries. The UTM app links the same 19.
let plugins = [
    "adder", "app", "audioconvert", "audiorate", "audioresample", "audiotestsrc", "autodetect",
    "coreelements", "gio", "jpeg", "osxaudio", "playback", "typefindfunctions", "videoconvert",
    "videofilter", "videorate", "videoscale", "videotestsrc", "volume",
]

let frameworks = [
    "glib-2.0.0", "gobject-2.0.0", "gio-2.0.0", "gmodule-2.0.0", "spice-client-glib-2.0.8",
    "gstreamer-1.0.0", "gstapp-1.0.0", "gstaudio-1.0.0", "gstbase-1.0.0", "gstpbutils-1.0.0",
    "gsttag-1.0.0", "gstvideo-1.0.0", "jpeg.62", "intl.8",
    "AudioToolbox", "AudioUnit", "CoreAudio",
]

let package = Package(
    name: "utm-view",
    platforms: [.macOS(.v13)],
    dependencies: [
        // The revision the UTM app itself pins in its Package.resolved.
        .package(
            url: "https://github.com/utmapp/CocoaSpice.git",
            revision: "e239fab0828ebafc3a5a973fa84039400d7ac703"),
    ],
    targets: [
        .executableTarget(
            name: "utm-view",
            dependencies: [.product(name: "CocoaSpiceNoUsb", package: "CocoaSpice")],
            linkerSettings: [
                .unsafeFlags([
                    "-F", sysroot + "/Frameworks",
                    "-L", sysroot + "/lib/gstreamer-1.0",
                    "-Xlinker", "-rpath",
                    "-Xlinker", "@executable_path/../../sysroot-macos-arm64/Frameworks",
                ])
            ] + plugins.map { .linkedLibrary("gst" + $0) } + frameworks.map { .linkedFramework($0) }),
    ]
)
