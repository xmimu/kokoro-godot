//! Parse complete cue descriptions on the main thread. No Godot objects
//! cross the control queue or remain attached to a music parent.
use super::*;
use kokoro::engine::{
    Blend, MusicCue, MusicGroup, MusicRole, MusicTrack, Quantization, TempoMap, TempoPoint,
};

fn frame(d: &VarDictionary, key: &str) -> Option<u64> {
    d.get(key)?.try_to::<i64>().ok()?.try_into().ok()
}

fn text(d: &VarDictionary, key: &str) -> Option<String> {
    Some(d.get(key)?.try_to::<GString>().ok()?.to_string())
}

fn tempo_point(d: &VarDictionary) -> Option<TempoPoint> {
    let value = d.get("bpm")?;
    let bpm = match value.get_type() {
        VariantType::INT => value.try_to::<i64>().ok()? as f64,
        VariantType::FLOAT => value.try_to::<f64>().ok()?,
        _ => return None,
    };
    Some(TempoPoint {
        beat: frame(d, "beat")?,
        bpm,
        beats_per_bar: frame(d, "beats_per_bar")?.try_into().ok()?,
    })
}

fn track(d: &VarDictionary) -> Option<MusicTrack> {
    let gain = if d.contains_key("gain") {
        scene::number(d, "gain")?
    } else {
        1.
    };
    let blend = if d.contains_key("parameter")
        || d.contains_key("silent_at")
        || d.contains_key("full_at")
    {
        Some(Blend {
            parameter: text(d, "parameter")?,
            silent_at: scene::number(d, "silent_at")?,
            full_at: scene::number(d, "full_at")?,
        })
    } else {
        None
    };
    Some(MusicTrack {
        event: text(d, "event")?,
        gain,
        blend,
    })
}

fn parse_cue(d: &VarDictionary, limit: usize) -> Option<MusicCue> {
    let tracks = scene::rows(&d.get("tracks")?.try_to::<VarArray>().ok()?, limit, track)?;
    let fade = if d.contains_key("crossfade_frames") {
        frame(d, "crossfade_frames")?.try_into().ok()?
    } else {
        0
    };
    let role = match text(d, "role")?.as_str() {
        "layer" if fade == 0 => MusicRole::Layer,
        "segment" => MusicRole::Segment {
            crossfade_frames: fade,
        },
        "stinger" if fade == 0 => MusicRole::Stinger,
        _ => return None,
    };
    let grid = match text(d, "grid")?.as_str() {
        "exact" => Quantization::Exact,
        "beat" => Quantization::Beat,
        "bar" => Quantization::Bar,
        _ => return None,
    };
    let retries = if d.contains_key("retries") {
        frame(d, "retries")?.try_into().ok()?
    } else {
        0
    };
    Some(MusicCue {
        tracks,
        role,
        at: frame(d, "at")?,
        grid,
        retries,
    })
}

fn group_row(group: MusicGroup) -> VarDictionary {
    let mut result = VarDictionary::new();
    result.set("parent_id", group.parent.0 as i64);
    result.set("sync_group", group.sync_group as i64);
    result.set("target_sample", group.target_sample as i64);
    let mut children = Array::<VarDictionary>::new();
    for ticket in group.children {
        let mut child = VarDictionary::new();
        child.set("instance", ticket.id.0 as i64);
        child.set("voice", ticket.voice.raw() as i64);
        children.push(&child);
    }
    result.set("children", &children);
    result
}

fn invalid(c: &EngineControl, field: &str) -> VarDictionary {
    c.report_diagnostic(
        LogCode::MusicInvalid,
        "Godot",
        field,
        None,
        "invalid music descriptor",
    );
    VarDictionary::new()
}

#[godot_api(secondary)]
impl KokoroAudioManager {
    /// Create a parent with an absolute sample origin. Empty result means
    /// submission failed. Check instance_status for renderer admission.
    #[func]
    fn post_music(
        &self,
        object: i64,
        origin: i64,
        tempo: VarArray,
        cue: VarDictionary,
    ) -> VarDictionary {
        let Some(c) = &self.control else {
            return VarDictionary::new();
        };
        let Some(cue) = parse_cue(&cue, c.config().max_voices) else {
            return invalid(c, "cue");
        };
        let Some(points) = scene::rows(&tempo, usize::MAX, tempo_point) else {
            return invalid(c, "tempo");
        };
        let Ok(origin) = u64::try_from(origin) else {
            return invalid(c, "origin");
        };
        let Ok(map) = TempoMap::new(c.audio_config().sample_rate, origin, &points) else {
            return invalid(c, "tempo");
        };
        c.post_music(AudioObjectId(object as u64), map, cue)
            .map(group_row)
            .unwrap_or_default()
    }

    /// Queue a layer, transition or one-shot stinger on the parent's clock.
    #[func]
    fn schedule_music(&self, parent: i64, cue: VarDictionary) -> VarDictionary {
        let Some(c) = &self.control else {
            return VarDictionary::new();
        };
        let Some(cue) = parse_cue(&cue, c.config().max_voices) else {
            return invalid(c, "cue");
        };
        c.schedule_music(EventInstanceId(parent as u64), cue)
            .map(group_row)
            .unwrap_or_default()
    }
}
