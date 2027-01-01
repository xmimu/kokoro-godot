use godot::classes::Node3D;
use godot::prelude::*;

use crate::audio_manager::KokoroAudioManager;

/// Node3D that plays spatial events from its global position.
///
/// On `_ready()` it allocates a Kokoro emitter id and starts tracking its
/// position. Use `play_event("SFX.Footstep")` from GDScript.
#[derive(GodotClass)]
#[class(base=Node3D, init)]
pub struct KokoroAudioEmitter3D {
    base: Base<Node3D>,
    emitter_id: i64,
    /// Host-supplied metres per second. Leave at zero for teleports.
    #[export]
    pub velocity: Vector3,
}

#[godot_api]
impl INode3D for KokoroAudioEmitter3D {
    fn ready(&mut self) {
        self.ensure_emitter();
        self.sync_position();
    }

    fn process(&mut self, _delta: f64) {
        self.sync_position();
    }

    fn exit_tree(&mut self) {
        if self.emitter_id > 0 {
            if let Some(mut manager) = self.manager() {
                manager.bind_mut().destroy_emitter(self.emitter_id);
            }
            self.emitter_id = 0;
        }
    }
}

#[godot_api]
impl KokoroAudioEmitter3D {
    /// Plays an event attached to this emitter.
    #[func]
    fn play_event(&mut self, name: GString, #[opt(default = -1)] profile: i64) -> i64 {
        if self.emitter_id <= 0 {
            self.ensure_emitter();
        }
        if self.emitter_id <= 0 {
            return 0;
        }
        self.sync_position();
        let Some(manager) = self.manager() else {
            return 0;
        };
        manager
            .bind()
            .play_event_from_emitter(name, self.emitter_id, profile)
    }

    /// Returns the emitter id allocated for this node.
    #[func]
    fn get_emitter_id(&self) -> i64 {
        self.emitter_id
    }
}

impl KokoroAudioEmitter3D {
    fn manager(&self) -> Option<Gd<KokoroAudioManager>> {
        self.base()
            .try_get_node_as::<KokoroAudioManager>("/root/AudioManager")
    }

    fn ensure_emitter(&mut self) {
        if self.emitter_id > 0 {
            return;
        }
        if let Some(manager) = self.manager() {
            let id = manager.bind().create_emitter();
            if id > 0 {
                self.emitter_id = id;
            }
        }
    }

    fn sync_position(&self) {
        if self.emitter_id <= 0 {
            return;
        }
        let Some(manager) = self.manager() else {
            return;
        };
        let position = self.base().get_global_position();
        manager
            .bind()
            .set_emitter_motion(self.emitter_id, position, self.velocity);
    }
}

/// Node3D that drives the Kokoro listener pose from its global transform.
///
/// Place it on the active camera (or a dedicated listener node) so that
/// spatial events are panned and attenuated relative to the camera. Only one
/// listener should be active at a time.
#[derive(GodotClass)]
#[class(base=Node3D, init)]
pub struct KokoroAudioListener3D {
    base: Base<Node3D>,
    active: bool,
    /// Velocity of the distance anchor in m/s. Set to zero for a teleport.
    #[export]
    pub velocity: Vector3,
}

#[godot_api]
impl INode3D for KokoroAudioListener3D {
    fn ready(&mut self) {
        self.active = true;
        self.update_listener();
    }

    fn process(&mut self, _delta: f64) {
        if self.active {
            self.update_listener();
        }
    }
}

#[godot_api]
impl KokoroAudioListener3D {
    /// Enables or disables this listener node.
    #[func]
    fn set_active(&mut self, active: bool) {
        self.active = active;
    }
}

impl KokoroAudioListener3D {
    fn update_listener(&self) {
        let Some(manager) = self
            .base()
            .try_get_node_as::<KokoroAudioManager>("/root/AudioManager")
        else {
            return;
        };
        let transform = self.base().get_global_transform();
        let z = transform.basis.col_c();
        let forward = Vector3::new(-z.x, -z.y, -z.z);
        let up = transform.basis.col_b();
        manager
            .bind()
            .set_listener_motion(transform.origin, forward, up, self.velocity);
    }
}
