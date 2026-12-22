import AppKit
import SayPillKit

// saypill-dev clips <folder> <model id>  |  saypill-dev render <folder>  |  saypill-dev sky <request>
let args = CommandLine.arguments
guard args.count >= 3 else { print("usage: saypill-dev clips <folder> <model> | render <folder>"); exit(2) }
let folder = URL(fileURLWithPath: args[2])
if args[1] == "render" {
    NSApplication.shared.setActivationPolicy(.prohibited)
    try DevTools.render(to: folder)
} else if args[1] == "screenshots" {
    NSApplication.shared.setActivationPolicy(.prohibited)
    try Screenshots.make(in: folder, icon: URL(fileURLWithPath: "Icon.icns"))
} else if args[1] == "waveforms" {
    try DevTools.waveforms(folder)
} else if args[1] == "layout" {
    try await DevTools.layout(folder)
} else if args[1] == "sky" {
    try await SkyDev.dryRun(args.dropFirst(2).joined(separator: " "))
} else if args[1] == "clipboard" {
    try await DevTools.clipboard()
} else {
    try await DevTools.clips(folder, model: args.count > 3 ? args[3] : "nano")
}
