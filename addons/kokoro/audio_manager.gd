extends KokoroAudioManager
## Kokoro autoload.
##
## The Rust `KokoroAudioManager` creates the engine, loads assets/events and starts
## the global output stream in `_ready()`. This GDScript simply makes the
## GDExtension class available as an autoload.
