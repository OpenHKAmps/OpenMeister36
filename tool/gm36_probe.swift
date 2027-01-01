// No app window, catalog access or automatic device selection.
import Cocoa
import FlutterMacOS
import flutter_midi_command_darwin

_ = NSApplication.shared
NSApp.setActivationPolicy(.prohibited)
let project = FlutterDartProject(precompiledDartBundle: Bundle.main)
project.dartEntrypointArguments = Array(CommandLine.arguments.dropFirst())
let engine = FlutterEngine(name: "OpenMeister36Probe", project: project, allowHeadlessExecution: true)
guard engine.run(withEntrypoint: nil) else { exit(1) }
SwiftFlutterMidiCommandPlugin.register(with: engine.registrar(forPlugin: "SwiftFlutterMidiCommandPlugin"))
DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(90)) {
    fputs("GM36 probe host timed out.\n", stderr)
    exit(1)
}
RunLoop.main.run()
