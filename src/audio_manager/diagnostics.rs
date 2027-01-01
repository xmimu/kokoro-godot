//! All Godot conversions, console output and file writes happen on the host.
use super::*;
use kokoro::engine::{LogLevel, LogRecord, VoiceTrace};
use std::collections::VecDeque;

#[derive(Default)]
pub(super) struct LogCapture {
    rows: VecDeque<LogRecord>,
    capacity: usize,
    dropped: u64,
}

impl LogCapture {
    pub(super) fn process(&mut self, control: &EngineControl, console: bool, budget: usize) {
        for row in control.read_logs(budget) {
            if console {
                match row.code.level() {
                    LogLevel::Error => godot_error!("Kokoro {row}"),
                    LogLevel::Warn => godot_warn!("Kokoro {row}"),
                    _ => godot_print!("Kokoro {row}"),
                }
            }
            if self.capacity > 0 {
                if self.rows.len() < self.capacity {
                    self.rows.push_back(row);
                } else {
                    self.dropped += 1;
                }
            }
        }
    }
}

fn trace_row(trace: VoiceTrace) -> VarDictionary {
    let mut result = VarDictionary::new();
    result.set("session_id", trace.session_id as i64);
    result.set("sequence", trace.sequence as i64);
    let event = trace.event;
    result.set("voice", event.handle.raw() as i64);
    if let Some(instance) = trace.instance {
        result.set("instance", instance.0 as i64);
    }
    if let Some(id) = trace.parent {
        result.set("parent_id", id.0 as i64);
    }
    if let Some(id) = trace.sync_group {
        result.set("sync_group", id as i64);
    }
    if let Some(frame) = trace.target_sample {
        result.set("target_sample", frame as i64);
    }
    if let Some(id) = trace.object {
        result.set("object_id", id.0 as i64);
    }
    if let Some(id) = trace.event_id {
        result.set("event_id", id.0 as i64);
    }
    if let Some(id) = trace.bus {
        result.set("bus_id", id.0 as i64);
    }
    if let Some(id) = trace.asset_id {
        result.set("asset_id", id.0 as i64);
        result.set("asset_revision", trace.asset_revision as i64);
    }
    if let Some(frame) = trace.requested_sample {
        result.set("requested_sample", frame as i64);
    }
    result.set("sample_position", event.sample_position as i64);
    if let Some(cause) = event.transition {
        result.set("transition", format!("{cause:?}"));
    }
    result.set("kind", format!("{:?}", event.kind));
    if let Some(reason) = event.reason {
        result.set("reason", format!("{reason:?}"));
    }
    result
}

#[godot_api(secondary)]
impl KokoroAudioManager {
    /// 0 off, 1 error, 2 warn, 3 info, 4 debug, 5 trace. Category bits are
    /// independent of playback detail capture and trace subscriptions.
    #[func]
    pub(crate) fn set_log_filter(
        &mut self,
        level: i32,
        #[opt(default = 255)] categories: i32,
    ) -> bool {
        let Some(filter) = LogFilter::new(level as u32, categories as u32) else {
            return false;
        };
        self.initial_log_level = level;
        self.initial_log_categories = categories;
        if let Some(c) = &self.control {
            c.set_log_filter(filter);
        }
        true
    }

    /// Opt in to a bounded script copy of subsequent log deliveries, or zero
    /// to discard the capture and its backlog. Console delivery is independent.
    #[func]
    pub(crate) fn set_log_capture(&mut self, capacity: i32) -> bool {
        if !(0..=1024).contains(&capacity) || self.control.is_none() {
            return false;
        }
        self.log_capture = LogCapture {
            capacity: capacity as usize,
            ..Default::default()
        };
        true
    }

    #[func]
    pub(crate) fn poll_log(&mut self) -> VarDictionary {
        let mut result = VarDictionary::new();
        if let Some(row) = self.log_capture.rows.pop_front() {
            result.set("session_id", row.session_id as i64);
            result.set("elapsed_ms", row.elapsed_ms as i64);
            result.set("level", format!("{:?}", row.code.level()));
            result.set("category", format!("{:?}", row.code.category()));
            result.set("code", row.code as i64);
            result.set("name", format!("{:?}", row.code));
            result.set("resource", row.resource.as_str());
            result.set("field", row.field.as_str());
            if let Some(clip) = row.clip {
                result.set("clip", clip as i64);
            }
            result.set("message", row.message.as_str());
            result.set("count", row.count as i64);
            result.set("summary", row.summary);
        }
        result
    }

    #[func]
    pub(crate) fn flush_logs(&mut self) {
        if let Some(c) = &self.control {
            c.flush_logs();
            self.log_capture.process(c, self.log_to_console, 128);
        }
    }

    #[func]
    pub(crate) fn diagnostic_stats(&self) -> VarDictionary {
        let mut result = VarDictionary::new();
        if let Some(c) = &self.control {
            let stats = c.diagnostic_stats();
            result.set("session_id", stats.session_id as i64);
            result.set("dropped_notifications", stats.dropped_notifications as i64);
            result.set("dropped_details", stats.dropped_details as i64);
            result.set("filtered_logs", stats.filtered_logs as i64);
            result.set("merged_logs", stats.merged_logs as i64);
            result.set("dropped_logs", stats.dropped_logs as i64);
            result.set("full_log_keys", stats.full_log_keys as i64);
            result.set("busy_logs", stats.busy_logs as i64);
            result.set("pending_logs", stats.pending_logs as i64);
            result.set("dropped_script_logs", self.log_capture.dropped as i64);
        }
        result
    }

    /// Subscribe before triggering events. Zero indicates failure.
    #[func]
    pub(crate) fn subscribe_trace(&self, #[opt(default = 1024)] capacity: i32) -> i64 {
        self.control
            .as_ref()
            .and_then(|c| c.subscribe_trace(capacity as usize).ok())
            .unwrap_or(0) as i64
    }

    #[func]
    pub(crate) fn unsubscribe_trace(&self, id: i64) -> bool {
        self.control
            .as_ref()
            .is_some_and(|c| c.unsubscribe_trace(id as u64))
    }

    #[func]
    pub(crate) fn trace_stats(&self, #[opt(default = 0)] id: i64) -> VarDictionary {
        let mut result = VarDictionary::new();
        if let Some(s) = self.control.as_ref().and_then(|c| c.trace_stats(id as u64)) {
            result.set("pending", s.pending as i64);
            result.set("capacity", s.capacity as i64);
            result.set("detail_capacity", s.detail_capacity as i64);
            result.set("dropped", s.dropped as i64);
            result.set("dropped_details", s.dropped_details as i64);
        }
        result
    }

    #[func]
    pub(crate) fn read_trace(
        &self,
        id: i64,
        #[opt(default = 64)] limit: i32,
    ) -> Array<VarDictionary> {
        let mut rows = Array::new();
        if let Some(batch) = self
            .control
            .as_ref()
            .and_then(|c| c.read_trace(id as u64, limit.clamp(0, 1024) as usize))
        {
            for row in batch {
                rows.push(&trace_row(row));
            }
        }
        rows
    }

    /// Write this recording to a new user:// JSONL file. On failed writes
    /// the subscription retains its records for retry under a fresh path.
    #[func]
    pub(crate) fn export_voice_trace(&self, path: GString, id: i64) -> i64 {
        let Some(c) = &self.control else {
            return -1;
        };
        let name = path.to_string();
        if !valid_trace_path(&name) || id <= 0 || c.trace_stats(id as u64).is_none() {
            return -1;
        }
        let file = ProjectSettings::singleton()
            .globalize_path(&path)
            .to_string();
        let result = std::fs::File::create_new(file)
            .and_then(|f| c.write_trace_jsonl(id as u64, usize::MAX, BufWriter::new(f)));
        match result {
            Ok(count) => count as i64,
            Err(err) => {
                c.report_diagnostic(
                    LogCode::TraceExportFailed,
                    &name,
                    "path",
                    None,
                    &err.to_string(),
                );
                -1
            }
        }
    }

    #[func]
    pub(crate) fn poll_voice_event(&self) -> VarDictionary {
        self.control
            .as_ref()
            .and_then(EngineControl::poll_voice_trace)
            .map(trace_row)
            .unwrap_or_default()
    }
}
