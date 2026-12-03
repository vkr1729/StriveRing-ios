// The domain model (TimeSession, SessionStore, scoring, live timer) lives in
// Sources/StriveRingCore. SwiftPM/xtool builds it as its own module (so its tests
// run on Linux) and re-exports it here; the XcodeGen project compiles the same
// files straight into the app module, where this import doesn't exist.
#if canImport(StriveRingCore)
@_exported import StriveRingCore
#endif
