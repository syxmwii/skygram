load("@build_bazel_rules_swift//swift:swift.bzl", "swift_library")

swift_library(
    name = "VoiceEffects",
    module_name = "VoiceEffects",
    srcs = glob([
        "Sources/**/*.swift",
    ]),
    copts = [
        "-warnings-as-errors",
    ],
    deps = [
        "//submodules/AsyncDisplayKit",
        "//submodules/Display",
        "//submodules/SSignalKit/SwiftSignalKit",
        "//submodules/ComponentFlow",
        "//submodules/TelegramPresentationData",
        "//submodules/TelegramUI/Components/GlassBackgroundComponent",
        "//submodules/AudioWaveform",
        "//submodules/OpusBinding",
        "//submodules/FFMpegBinding",
    ],
    visibility = [
        "//visibility:public",
    ],
)
