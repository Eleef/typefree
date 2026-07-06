use std::fs::{self, File, OpenOptions};
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use input::UserVisibleStatus;
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};
use thiserror::Error;
use zip::write::SimpleFileOptions;
use zip::{CompressionMethod, ZipWriter};

use crate::error_taxonomy::DiagnosticFamily;
use crate::redaction::redact_diagnostic_fields;

const MAIN_LOG_FILE_NAME: &str = "diagnostics.jsonl";
const RECENT_RESULTS_FILE_NAME: &str = "recent-results.json";
const ENHANCED_MODE_FILE_NAME: &str = "enhanced-mode.json";
const ENHANCED_MODE_SCHEMA_VERSION: u8 = 1;
const EXPORT_SCHEMA_VERSION: u8 = 1;
const EXPORT_FILE_PREFIX: &str = "voiceinputbridge-diagnostics-";
const MAX_RECENT_SUMMARIES: usize = 50;
const MAX_LOG_BYTES: u64 = 10 * 1024 * 1024;
const MAX_LOG_AGE_SECONDS: u64 = 7 * 24 * 60 * 60;
const DEFAULT_ENHANCED_DIAGNOSTICS_HOURS: u8 = 4;
const MAX_ENHANCED_DIAGNOSTICS_HOURS: u8 = 24;

#[derive(Debug, Error)]
pub enum DiagnosticsStoreError {
    #[error("failed to read diagnostics file at '{path}': {source}")]
    Read {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to parse diagnostics file at '{path}': {source}")]
    Parse {
        path: String,
        #[source]
        source: serde_json::Error,
    },
    #[error("failed to write diagnostics file at '{path}': {source}")]
    Write {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to assemble diagnostics export: {0}")]
    Export(#[from] zip::result::ZipError),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DiagnosticsCaptureLevel {
    Standard,
    Enhanced,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct RetentionSettings {
    pub max_recent_summaries: usize,
    pub max_log_bytes: u64,
    pub max_log_age_seconds: u64,
}

impl Default for RetentionSettings {
    fn default() -> Self {
        Self {
            max_recent_summaries: MAX_RECENT_SUMMARIES,
            max_log_bytes: MAX_LOG_BYTES,
            max_log_age_seconds: MAX_LOG_AGE_SECONDS,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct DiagnosticsRecord {
    pub recorded_at: u64,
    pub request_id: String,
    pub processing_path: String,
    pub status: UserVisibleStatus,
    pub status_label: String,
    pub headline: String,
    pub detail: String,
    pub next_action: String,
    pub method_label: String,
    pub failure_label: String,
    pub latency_label: String,
    pub latency_ms: u64,
    pub diagnostic_family: Option<DiagnosticFamily>,
    pub error_code_name: Option<String>,
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct DiagnosticsLogContext {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub session_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub pairing_id: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub device_id: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub struct DiagnosticsSnapshot {
    pub recent_summaries: Vec<DiagnosticsRecord>,
    pub total_records: usize,
    pub retention_settings: RetentionSettings,
    pub log_directory: String,
    pub log_file_path: String,
    pub log_bytes: u64,
    pub last_recorded_at: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct EnhancedDiagnosticsStatus {
    pub enabled: bool,
    pub capture_level: DiagnosticsCaptureLevel,
    pub expires_at: Option<u64>,
    pub remaining_seconds: Option<u64>,
    pub default_duration_hours: u8,
    pub max_duration_hours: u8,
    pub status_label: String,
    pub detail: String,
    pub next_action: String,
    pub extra_signal_labels: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct DiagnosticsExportEnvironment {
    pub app_name: String,
    pub app_version: String,
    pub platform_os: String,
    pub platform_arch: String,
    pub pc_id: String,
    pub pc_name: String,
    pub delivery_mode: String,
    pub connection_state: String,
    pub connection_note: String,
    pub trusted_device_count: usize,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub struct DiagnosticsExportResult {
    pub exported_at: u64,
    pub file_name: String,
    pub artifact_path: String,
    pub headline: String,
    pub detail: String,
    pub next_action: String,
    pub includes_enhanced_capture: bool,
}

#[derive(Debug, Clone)]
pub struct DiagnosticsRecorder {
    log_dir: PathBuf,
    diagnostics_dir: PathBuf,
    retention: RetentionSettings,
    recent_summaries: Vec<DiagnosticsRecord>,
    enhanced_mode: PersistedEnhancedMode,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
struct PersistedEnhancedMode {
    schema_version: u8,
    capture_level: DiagnosticsCaptureLevel,
    expires_at: Option<u64>,
    updated_at: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
struct ExportableDiagnosticsSnapshot {
    recent_summaries: Vec<DiagnosticsRecord>,
    total_records: usize,
    retention_settings: RetentionSettings,
    log_bytes: u64,
    last_recorded_at: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
struct DiagnosticsExportManifest {
    schema_version: u8,
    exported_at: u64,
    includes_enhanced_capture: bool,
    included_files: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
struct PersistedRecentResults {
    schema_version: u8,
    recent_summaries: Vec<DiagnosticsRecord>,
}

impl Default for PersistedEnhancedMode {
    fn default() -> Self {
        Self {
            schema_version: ENHANCED_MODE_SCHEMA_VERSION,
            capture_level: DiagnosticsCaptureLevel::Standard,
            expires_at: None,
            updated_at: 0,
        }
    }
}

impl PersistedEnhancedMode {
    fn is_active_at(&self, now_ms: u64) -> bool {
        self.capture_level == DiagnosticsCaptureLevel::Enhanced
            && self
                .expires_at
                .is_some_and(|expires_at| expires_at > now_ms)
    }
}

impl DiagnosticsRecorder {
    #[must_use]
    pub fn new(log_dir: PathBuf, diagnostics_dir: PathBuf) -> Self {
        Self::with_retention(log_dir, diagnostics_dir, RetentionSettings::default())
    }

    #[must_use]
    pub fn with_retention(
        log_dir: PathBuf,
        diagnostics_dir: PathBuf,
        retention: RetentionSettings,
    ) -> Self {
        let mut recorder = Self {
            log_dir,
            diagnostics_dir,
            retention,
            recent_summaries: Vec::new(),
            enhanced_mode: PersistedEnhancedMode::default(),
        };
        recorder.load_from_disk();
        recorder
    }

    pub fn record(
        &mut self,
        record: DiagnosticsRecord,
        context: DiagnosticsLogContext,
        payload: Value,
    ) {
        let _ = self.record_checked(record, context, payload);
    }

    pub fn snapshot(&self) -> DiagnosticsSnapshot {
        DiagnosticsSnapshot {
            recent_summaries: self.recent_summaries.clone(),
            total_records: self.recent_summaries.len(),
            retention_settings: self.retention,
            log_directory: self.log_dir.display().to_string(),
            log_file_path: self.log_file_path().display().to_string(),
            log_bytes: self.total_log_bytes(),
            last_recorded_at: self
                .recent_summaries
                .first()
                .map(|record| record.recorded_at),
        }
    }

    pub fn enhanced_status(&mut self) -> Result<EnhancedDiagnosticsStatus, DiagnosticsStoreError> {
        self.enhanced_status_at(current_time_millis())
    }

    pub fn enhanced_status_at(
        &mut self,
        now_ms: u64,
    ) -> Result<EnhancedDiagnosticsStatus, DiagnosticsStoreError> {
        self.ensure_directories()?;
        self.normalize_enhanced_mode(now_ms)?;
        Ok(self.build_enhanced_status(now_ms))
    }

    pub fn enable_enhanced_mode(
        &mut self,
        requested_hours: Option<u8>,
    ) -> Result<EnhancedDiagnosticsStatus, DiagnosticsStoreError> {
        self.enable_enhanced_mode_at(current_time_millis(), requested_hours)
    }

    pub fn enable_enhanced_mode_at(
        &mut self,
        now_ms: u64,
        requested_hours: Option<u8>,
    ) -> Result<EnhancedDiagnosticsStatus, DiagnosticsStoreError> {
        self.ensure_directories()?;
        let duration_hours = requested_hours
            .unwrap_or(DEFAULT_ENHANCED_DIAGNOSTICS_HOURS)
            .clamp(1, MAX_ENHANCED_DIAGNOSTICS_HOURS);
        self.enhanced_mode = PersistedEnhancedMode {
            schema_version: ENHANCED_MODE_SCHEMA_VERSION,
            capture_level: DiagnosticsCaptureLevel::Enhanced,
            expires_at: Some(now_ms + u64::from(duration_hours) * 60 * 60 * 1_000),
            updated_at: now_ms,
        };
        self.persist_enhanced_mode()?;
        Ok(self.build_enhanced_status(now_ms))
    }

    pub fn disable_enhanced_mode(
        &mut self,
    ) -> Result<EnhancedDiagnosticsStatus, DiagnosticsStoreError> {
        self.disable_enhanced_mode_at(current_time_millis())
    }

    pub fn disable_enhanced_mode_at(
        &mut self,
        now_ms: u64,
    ) -> Result<EnhancedDiagnosticsStatus, DiagnosticsStoreError> {
        self.ensure_directories()?;
        self.enhanced_mode = PersistedEnhancedMode {
            schema_version: ENHANCED_MODE_SCHEMA_VERSION,
            capture_level: DiagnosticsCaptureLevel::Standard,
            expires_at: None,
            updated_at: now_ms,
        };
        self.persist_enhanced_mode()?;
        Ok(self.build_enhanced_status(now_ms))
    }

    pub fn export_package(
        &mut self,
        environment: DiagnosticsExportEnvironment,
    ) -> Result<DiagnosticsExportResult, DiagnosticsStoreError> {
        self.export_package_at(current_time_millis(), environment)
    }

    pub fn export_package_at(
        &mut self,
        exported_at: u64,
        environment: DiagnosticsExportEnvironment,
    ) -> Result<DiagnosticsExportResult, DiagnosticsStoreError> {
        self.ensure_directories()?;
        self.normalize_enhanced_mode(exported_at)?;
        self.persist_recent_summaries()?;
        self.ensure_log_file_exists()?;

        let enhanced_status = self.build_enhanced_status(exported_at);
        let file_name = format!("{EXPORT_FILE_PREFIX}{exported_at}.zip");
        let artifact_path = self.diagnostics_dir.join(&file_name);
        let log_paths = self.log_paths()?;
        let snapshot = self.exportable_snapshot();
        let mut included_files = vec![
            "manifest.json".to_owned(),
            "environment.json".to_owned(),
            "enhanced-diagnostics.json".to_owned(),
            "snapshot.json".to_owned(),
            format!("logs/{RECENT_RESULTS_FILE_NAME}"),
        ];
        for path in &log_paths {
            included_files.push(format!(
                "logs/{}",
                path.file_name().unwrap_or_default().to_string_lossy()
            ));
        }

        let manifest = DiagnosticsExportManifest {
            schema_version: EXPORT_SCHEMA_VERSION,
            exported_at,
            includes_enhanced_capture: enhanced_status.enabled,
            included_files: included_files.clone(),
        };

        let file = File::create(&artifact_path).map_err(|source| DiagnosticsStoreError::Write {
            path: artifact_path.display().to_string(),
            source,
        })?;
        let mut writer = ZipWriter::new(file);
        let options = SimpleFileOptions::default().compression_method(CompressionMethod::Deflated);

        write_json_entry(&mut writer, options, "manifest.json", &manifest)?;
        write_json_entry(&mut writer, options, "environment.json", &environment)?;
        write_json_entry(
            &mut writer,
            options,
            "enhanced-diagnostics.json",
            &enhanced_status,
        )?;
        write_json_entry(&mut writer, options, "snapshot.json", &snapshot)?;
        write_json_entry(
            &mut writer,
            options,
            &format!("logs/{RECENT_RESULTS_FILE_NAME}"),
            &self.recent_summaries,
        )?;
        for path in &log_paths {
            let name = format!(
                "logs/{}",
                path.file_name().unwrap_or_default().to_string_lossy()
            );
            write_file_entry(&mut writer, options, &name, path)?;
        }
        writer.finish()?;

        Ok(DiagnosticsExportResult {
            exported_at,
            file_name,
            artifact_path: artifact_path.display().to_string(),
            headline: "Diagnostics package ready.".to_owned(),
            detail: format!(
                "A privacy-safe support bundle was saved with {} recent results and redacted desktop logs.",
                snapshot.total_records
            ),
            next_action:
                "Attach the ZIP file to the support request or share it with the maintainer."
                    .to_owned(),
            includes_enhanced_capture: enhanced_status.enabled,
        })
    }

    fn load_from_disk(&mut self) {
        if self.ensure_directories().is_err() {
            return;
        }
        self.recent_summaries = self.load_recent_summaries().unwrap_or_default();
        self.enhanced_mode = self.load_enhanced_mode().unwrap_or_default();
        let _ = self.enforce_retention(current_time_millis());
    }

    fn record_checked(
        &mut self,
        record: DiagnosticsRecord,
        context: DiagnosticsLogContext,
        payload: Value,
    ) -> Result<(), DiagnosticsStoreError> {
        self.ensure_directories()?;
        self.normalize_enhanced_mode(record.recorded_at)?;

        self.recent_summaries.insert(0, record.clone());
        self.recent_summaries
            .truncate(self.retention.max_recent_summaries);
        self.persist_recent_summaries()?;

        let entry = self.build_log_entry(&record, &context, &payload);
        self.append_log_entry(&entry, record.recorded_at)?;
        Ok(())
    }

    fn build_log_entry(
        &self,
        record: &DiagnosticsRecord,
        context: &DiagnosticsLogContext,
        payload: &Value,
    ) -> Value {
        let mut object =
            value_as_object(serde_json::to_value(record).expect("record should serialize"));
        let capture_level = if self.enhanced_mode.is_active_at(record.recorded_at) {
            DiagnosticsCaptureLevel::Enhanced
        } else {
            DiagnosticsCaptureLevel::Standard
        };
        object.insert(
            "capture_level".to_owned(),
            serde_json::to_value(capture_level).expect("capture level should serialize"),
        );

        if capture_level == DiagnosticsCaptureLevel::Enhanced {
            if let Some(session_id) = &context.session_id {
                object.insert("session_id".to_owned(), Value::String(session_id.clone()));
            }
            if let Some(pairing_id) = &context.pairing_id {
                object.insert("pairing_id".to_owned(), Value::String(pairing_id.clone()));
            }
            if let Some(device_id) = &context.device_id {
                object.insert("device_id".to_owned(), Value::String(device_id.clone()));
            }

            let redacted_payload = match payload {
                Value::Object(map) => Value::Object(redact_diagnostic_fields(
                    map,
                    Some(record.request_id.as_bytes()),
                )),
                _ => payload.clone(),
            };
            object.insert("payload".to_owned(), redacted_payload);
        }

        Value::Object(object)
    }

    fn append_log_entry(
        &mut self,
        entry: &Value,
        recorded_at: u64,
    ) -> Result<(), DiagnosticsStoreError> {
        self.ensure_log_file_exists()?;
        let serialized = serde_json::to_vec(entry).expect("log entry should serialize");
        let log_path = self.log_file_path();
        let mut file = OpenOptions::new()
            .create(true)
            .append(true)
            .open(&log_path)
            .map_err(|source| DiagnosticsStoreError::Write {
                path: log_path.display().to_string(),
                source,
            })?;
        file.write_all(&serialized)
            .and_then(|_| file.write_all(b"\n"))
            .map_err(|source| DiagnosticsStoreError::Write {
                path: log_path.display().to_string(),
                source,
            })?;
        drop(file);

        if file_len(&log_path) > self.retention.max_log_bytes {
            self.rotate_main_log(recorded_at)?;
        }
        self.enforce_retention(recorded_at)?;
        Ok(())
    }

    fn ensure_directories(&self) -> Result<(), DiagnosticsStoreError> {
        create_dir(&self.log_dir)?;
        create_dir(&self.diagnostics_dir)?;
        Ok(())
    }

    fn ensure_log_file_exists(&self) -> Result<(), DiagnosticsStoreError> {
        let log_path = self.log_file_path();
        if log_path.exists() {
            return Ok(());
        }

        File::create(&log_path).map_err(|source| DiagnosticsStoreError::Write {
            path: log_path.display().to_string(),
            source,
        })?;
        Ok(())
    }

    fn load_recent_summaries(&self) -> Result<Vec<DiagnosticsRecord>, DiagnosticsStoreError> {
        let path = self.recent_results_path();
        if !path.exists() {
            return Ok(Vec::new());
        }

        let raw = fs::read_to_string(&path).map_err(|source| DiagnosticsStoreError::Read {
            path: path.display().to_string(),
            source,
        })?;
        let parsed: PersistedRecentResults =
            serde_json::from_str(&raw).map_err(|source| DiagnosticsStoreError::Parse {
                path: path.display().to_string(),
                source,
            })?;
        Ok(parsed.recent_summaries)
    }

    fn persist_recent_summaries(&self) -> Result<(), DiagnosticsStoreError> {
        write_json_atomic(
            &self.recent_results_path(),
            &PersistedRecentResults {
                schema_version: EXPORT_SCHEMA_VERSION,
                recent_summaries: self.recent_summaries.clone(),
            },
        )
    }

    fn load_enhanced_mode(&self) -> Result<PersistedEnhancedMode, DiagnosticsStoreError> {
        let path = self.enhanced_mode_path();
        if !path.exists() {
            return Ok(PersistedEnhancedMode::default());
        }

        let raw = fs::read_to_string(&path).map_err(|source| DiagnosticsStoreError::Read {
            path: path.display().to_string(),
            source,
        })?;
        serde_json::from_str(&raw).map_err(|source| DiagnosticsStoreError::Parse {
            path: path.display().to_string(),
            source,
        })
    }

    fn persist_enhanced_mode(&self) -> Result<(), DiagnosticsStoreError> {
        write_json_atomic(&self.enhanced_mode_path(), &self.enhanced_mode)
    }

    fn normalize_enhanced_mode(&mut self, now_ms: u64) -> Result<(), DiagnosticsStoreError> {
        if self.enhanced_mode.capture_level == DiagnosticsCaptureLevel::Enhanced
            && !self.enhanced_mode.is_active_at(now_ms)
        {
            self.enhanced_mode = PersistedEnhancedMode {
                schema_version: ENHANCED_MODE_SCHEMA_VERSION,
                capture_level: DiagnosticsCaptureLevel::Standard,
                expires_at: None,
                updated_at: now_ms,
            };
            self.persist_enhanced_mode()?;
        }
        Ok(())
    }

    fn build_enhanced_status(&self, now_ms: u64) -> EnhancedDiagnosticsStatus {
        let enabled = self.enhanced_mode.is_active_at(now_ms);
        let expires_at = if enabled {
            self.enhanced_mode.expires_at
        } else {
            None
        };
        let remaining_seconds =
            expires_at.map(|expires_at| expires_at.saturating_sub(now_ms).div_ceil(1_000));
        let extra_signal_labels = vec![
            "Session, pairing, and device identifiers".to_owned(),
            "Redacted request payload metadata".to_owned(),
        ];

        EnhancedDiagnosticsStatus {
            enabled,
            capture_level: if enabled {
                DiagnosticsCaptureLevel::Enhanced
            } else {
                DiagnosticsCaptureLevel::Standard
            },
            expires_at,
            remaining_seconds,
            default_duration_hours: DEFAULT_ENHANCED_DIAGNOSTICS_HOURS,
            max_duration_hours: MAX_ENHANCED_DIAGNOSTICS_HOURS,
            status_label: if enabled {
                "Enhanced diagnostics is temporarily enabled.".to_owned()
            } else {
                "Enhanced diagnostics is off.".to_owned()
            },
            detail: if enabled {
                "Desktop JSONL logs are temporarily keeping additional redacted bridge context until the expiry window ends.".to_owned()
            } else {
                "Standard diagnostics keeps recent summaries and redacted desktop history only. Enable the temporary mode only while reproducing a support issue.".to_owned()
            },
            next_action: if enabled {
                "Reproduce the issue before the timer ends, then export the diagnostics package."
                    .to_owned()
            } else {
                "Enable enhanced diagnostics only when a maintainer asks for deeper tracing."
                    .to_owned()
            },
            extra_signal_labels,
        }
    }

    fn exportable_snapshot(&self) -> ExportableDiagnosticsSnapshot {
        ExportableDiagnosticsSnapshot {
            recent_summaries: self.recent_summaries.clone(),
            total_records: self.recent_summaries.len(),
            retention_settings: self.retention,
            log_bytes: self.total_log_bytes(),
            last_recorded_at: self
                .recent_summaries
                .first()
                .map(|record| record.recorded_at),
        }
    }

    fn enforce_retention(&mut self, now_ms: u64) -> Result<(), DiagnosticsStoreError> {
        let max_age_ms = self.retention.max_log_age_seconds.saturating_mul(1_000);
        let log_file_path = self.log_file_path();
        let mut log_paths = self.log_paths()?;
        for path in &log_paths {
            if path == &log_file_path {
                continue;
            }
            let Some(timestamp_ms) = rotated_timestamp(path) else {
                continue;
            };
            if now_ms.saturating_sub(timestamp_ms) > max_age_ms {
                fs::remove_file(path).map_err(|source| DiagnosticsStoreError::Write {
                    path: path.display().to_string(),
                    source,
                })?;
            }
        }

        log_paths = self.log_paths()?;
        let mut total_bytes = log_paths.iter().map(|path| file_len(path)).sum::<u64>();
        let mut rotated_paths: Vec<PathBuf> = log_paths
            .into_iter()
            .filter(|path| path != &log_file_path)
            .collect();
        rotated_paths.sort_by_key(|path| rotated_timestamp(path).unwrap_or(u64::MAX));
        while total_bytes > self.retention.max_log_bytes {
            let Some(path) = rotated_paths.first().cloned() else {
                break;
            };
            total_bytes = total_bytes.saturating_sub(file_len(&path));
            fs::remove_file(&path).map_err(|source| DiagnosticsStoreError::Write {
                path: path.display().to_string(),
                source,
            })?;
            rotated_paths.remove(0);
        }

        self.ensure_log_file_exists()?;
        Ok(())
    }

    fn rotate_main_log(&self, recorded_at: u64) -> Result<(), DiagnosticsStoreError> {
        let current = self.log_file_path();
        if !current.exists() || file_len(&current) == 0 {
            return Ok(());
        }

        let rotated = self.rotated_log_path(recorded_at);
        fs::rename(&current, &rotated).map_err(|source| DiagnosticsStoreError::Write {
            path: rotated.display().to_string(),
            source,
        })?;
        self.ensure_log_file_exists()?;
        Ok(())
    }

    fn rotated_log_path(&self, recorded_at: u64) -> PathBuf {
        let base = self
            .log_dir
            .join(format!("diagnostics-{recorded_at}.jsonl"));
        if !base.exists() {
            return base;
        }

        let mut ordinal = 1_u32;
        loop {
            let candidate = self
                .log_dir
                .join(format!("diagnostics-{recorded_at}-{ordinal}.jsonl"));
            if !candidate.exists() {
                return candidate;
            }
            ordinal = ordinal.saturating_add(1);
        }
    }

    fn recent_results_path(&self) -> PathBuf {
        self.log_dir.join(RECENT_RESULTS_FILE_NAME)
    }

    fn log_file_path(&self) -> PathBuf {
        self.log_dir.join(MAIN_LOG_FILE_NAME)
    }

    fn enhanced_mode_path(&self) -> PathBuf {
        self.diagnostics_dir.join(ENHANCED_MODE_FILE_NAME)
    }

    fn log_paths(&self) -> Result<Vec<PathBuf>, DiagnosticsStoreError> {
        if !self.log_dir.exists() {
            return Ok(Vec::new());
        }

        let mut files = Vec::new();
        for entry in fs::read_dir(&self.log_dir).map_err(|source| DiagnosticsStoreError::Read {
            path: self.log_dir.display().to_string(),
            source,
        })? {
            let entry = entry.map_err(|source| DiagnosticsStoreError::Read {
                path: self.log_dir.display().to_string(),
                source,
            })?;
            let path = entry.path();
            let Some(file_name) = path.file_name().and_then(|value| value.to_str()) else {
                continue;
            };
            if file_name == MAIN_LOG_FILE_NAME
                || (file_name.starts_with("diagnostics-") && file_name.ends_with(".jsonl"))
            {
                files.push(path);
            }
        }

        files.sort_by_key(|path| path.file_name().map(|name| name.to_os_string()));
        Ok(files)
    }

    fn total_log_bytes(&self) -> u64 {
        self.log_paths()
            .map(|paths| paths.iter().map(|path| file_len(path)).sum::<u64>())
            .unwrap_or(0)
    }
}

fn create_dir(path: &Path) -> Result<(), DiagnosticsStoreError> {
    fs::create_dir_all(path).map_err(|source| DiagnosticsStoreError::Write {
        path: path.display().to_string(),
        source,
    })
}

fn write_json_atomic(path: &Path, value: &impl Serialize) -> Result<(), DiagnosticsStoreError> {
    if let Some(parent) = path.parent() {
        create_dir(parent)?;
    }
    let temp_path = path.with_extension("tmp");
    let serialized = serde_json::to_vec_pretty(value).expect("diagnostics value should serialize");
    fs::write(&temp_path, serialized).map_err(|source| DiagnosticsStoreError::Write {
        path: temp_path.display().to_string(),
        source,
    })?;
    fs::rename(&temp_path, path).map_err(|source| DiagnosticsStoreError::Write {
        path: path.display().to_string(),
        source,
    })?;
    Ok(())
}

fn write_json_entry(
    writer: &mut ZipWriter<File>,
    options: SimpleFileOptions,
    name: &str,
    value: &impl Serialize,
) -> Result<(), DiagnosticsStoreError> {
    writer.start_file(name, options)?;
    writer
        .write_all(&serde_json::to_vec_pretty(value).expect("export json should serialize"))
        .map_err(|source| DiagnosticsStoreError::Write {
            path: name.to_owned(),
            source,
        })?;
    Ok(())
}

fn write_file_entry(
    writer: &mut ZipWriter<File>,
    options: SimpleFileOptions,
    name: &str,
    source_path: &Path,
) -> Result<(), DiagnosticsStoreError> {
    writer.start_file(name, options)?;
    let mut file = File::open(source_path).map_err(|source| DiagnosticsStoreError::Read {
        path: source_path.display().to_string(),
        source,
    })?;
    let mut buffer = Vec::new();
    file.read_to_end(&mut buffer)
        .map_err(|source| DiagnosticsStoreError::Read {
            path: source_path.display().to_string(),
            source,
        })?;
    writer
        .write_all(&buffer)
        .map_err(|source| DiagnosticsStoreError::Write {
            path: name.to_owned(),
            source,
        })?;
    Ok(())
}

fn value_as_object(value: Value) -> Map<String, Value> {
    match value {
        Value::Object(map) => map,
        _ => Map::new(),
    }
}

fn file_len(path: &Path) -> u64 {
    fs::metadata(path)
        .map(|metadata| metadata.len())
        .unwrap_or(0)
}

fn rotated_timestamp(path: &Path) -> Option<u64> {
    let file_name = path.file_name()?.to_str()?;
    let stem = file_name.strip_suffix(".jsonl")?;
    let suffix = stem.strip_prefix("diagnostics-")?;
    suffix.split('-').next()?.parse().ok()
}

fn current_time_millis() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

#[cfg(test)]
mod tests {
    use std::fs;
    use std::fs::File;
    use std::io::Read;

    use serde_json::Value;
    use tempfile::tempdir;
    use zip::ZipArchive;

    use super::{
        DiagnosticsCaptureLevel, DiagnosticsExportEnvironment, DiagnosticsLogContext,
        DiagnosticsRecord, DiagnosticsRecorder, RetentionSettings,
    };

    fn sample_record(recorded_at: u64, request_id: &str) -> DiagnosticsRecord {
        DiagnosticsRecord {
            recorded_at,
            request_id: request_id.to_owned(),
            processing_path: "unicode".to_owned(),
            status: input::UserVisibleStatus::Delivered,
            status_label: "Delivered".to_owned(),
            headline: "Delivered into the focused target.".to_owned(),
            detail: "Unicode injection succeeded.".to_owned(),
            next_action: "Keep typing.".to_owned(),
            method_label: "Unicode".to_owned(),
            failure_label: "No failure".to_owned(),
            latency_label: "12 ms".to_owned(),
            latency_ms: 12,
            diagnostic_family: None,
            error_code_name: None,
        }
    }

    fn sample_payload() -> Value {
        serde_json::json!({
            "text": "secret text",
            "pair_token": "secret-token",
            "target": "focused"
        })
    }

    fn sample_environment() -> DiagnosticsExportEnvironment {
        DiagnosticsExportEnvironment {
            app_name: "VoiceInputBridge".to_owned(),
            app_version: "0.1.0".to_owned(),
            platform_os: "windows".to_owned(),
            platform_arch: "x86_64".to_owned(),
            pc_id: "pc-1".to_owned(),
            pc_name: "Desk".to_owned(),
            delivery_mode: "automatic".to_owned(),
            connection_state: "connected".to_owned(),
            connection_note: "Probe acknowledged".to_owned(),
            trusted_device_count: 1,
        }
    }

    #[test]
    fn standard_capture_omits_context_and_payload() {
        let temp = tempdir().unwrap();
        let log_dir = temp.path().join("logs");
        let diagnostics_dir = temp.path().join("diagnostics");
        let mut recorder = DiagnosticsRecorder::new(log_dir.clone(), diagnostics_dir);

        recorder.record(
            sample_record(1_000, "req-1"),
            DiagnosticsLogContext {
                session_id: Some("session-1".to_owned()),
                pairing_id: Some("pairing-1".to_owned()),
                device_id: Some("device-1".to_owned()),
            },
            sample_payload(),
        );

        let log = fs::read_to_string(log_dir.join("diagnostics.jsonl")).unwrap();
        assert!(log.contains("\"capture_level\":\"standard\""));
        assert!(!log.contains("session-1"));
        assert!(!log.contains("pairing-1"));
        assert!(!log.contains("device-1"));
        assert!(!log.contains("secret text"));
        assert!(!log.contains("secret-token"));
    }

    #[test]
    fn enhanced_mode_persists_and_redacts_payload() {
        let temp = tempdir().unwrap();
        let log_dir = temp.path().join("logs");
        let diagnostics_dir = temp.path().join("diagnostics");
        let mut recorder = DiagnosticsRecorder::new(log_dir.clone(), diagnostics_dir.clone());

        let enabled = recorder.enable_enhanced_mode_at(5_000, Some(2)).unwrap();
        assert!(enabled.enabled);
        assert_eq!(enabled.capture_level, DiagnosticsCaptureLevel::Enhanced);

        recorder.record(
            sample_record(6_000, "req-2"),
            DiagnosticsLogContext {
                session_id: Some("session-2".to_owned()),
                pairing_id: Some("pairing-2".to_owned()),
                device_id: Some("device-2".to_owned()),
            },
            sample_payload(),
        );

        let mut restored = DiagnosticsRecorder::new(log_dir.clone(), diagnostics_dir.clone());
        let active = restored.enhanced_status_at(7_000).unwrap();
        assert!(active.enabled);

        let log = fs::read_to_string(log_dir.join("diagnostics.jsonl")).unwrap();
        assert!(log.contains("\"capture_level\":\"enhanced\""));
        assert!(log.contains("session-2"));
        assert!(log.contains("\"text_meta\""));
        assert!(log.contains("\"pair_token_meta\""));
        assert!(!log.contains("secret text"));
        assert!(!log.contains("secret-token"));

        let expired = restored.enhanced_status_at(8_000_000).unwrap();
        assert!(!expired.enabled);
        let state = fs::read_to_string(diagnostics_dir.join("enhanced-mode.json")).unwrap();
        assert!(state.contains("\"expires_at\": null"));
    }

    #[test]
    fn export_package_contains_expected_files() {
        let temp = tempdir().unwrap();
        let log_dir = temp.path().join("logs");
        let diagnostics_dir = temp.path().join("diagnostics");
        let mut recorder = DiagnosticsRecorder::new(log_dir, diagnostics_dir.clone());
        recorder.enable_enhanced_mode_at(10_000, Some(1)).unwrap();
        recorder.record(
            sample_record(11_000, "req-3"),
            DiagnosticsLogContext {
                session_id: Some("session-3".to_owned()),
                pairing_id: Some("pairing-3".to_owned()),
                device_id: Some("device-3".to_owned()),
            },
            sample_payload(),
        );

        let result = recorder
            .export_package_at(12_000, sample_environment())
            .unwrap();
        assert!(result.artifact_path.ends_with(".zip"));
        assert!(result.includes_enhanced_capture);

        let file = File::open(&result.artifact_path).unwrap();
        let mut archive = ZipArchive::new(file).unwrap();
        let names = (0..archive.len())
            .map(|index| archive.by_index(index).unwrap().name().to_owned())
            .collect::<Vec<_>>();
        assert!(names.contains(&"manifest.json".to_owned()));
        assert!(names.contains(&"environment.json".to_owned()));
        assert!(names.contains(&"enhanced-diagnostics.json".to_owned()));
        assert!(names.contains(&"snapshot.json".to_owned()));
        assert!(names.contains(&"logs/recent-results.json".to_owned()));
        assert!(names.iter().any(|name| name == "logs/diagnostics.jsonl"));

        let mut log_entry = String::new();
        archive
            .by_name("logs/diagnostics.jsonl")
            .unwrap()
            .read_to_string(&mut log_entry)
            .unwrap();
        assert!(!log_entry.contains("secret text"));
        assert!(!log_entry.contains("secret-token"));
    }

    #[test]
    fn recent_results_are_capped_and_logs_rotate() {
        let temp = tempdir().unwrap();
        let log_dir = temp.path().join("logs");
        let diagnostics_dir = temp.path().join("diagnostics");
        let retention = RetentionSettings {
            max_recent_summaries: 2,
            max_log_bytes: 120,
            max_log_age_seconds: 7 * 24 * 60 * 60,
        };
        let mut recorder =
            DiagnosticsRecorder::with_retention(log_dir.clone(), diagnostics_dir, retention);

        recorder.record(
            sample_record(1_000, "req-a"),
            DiagnosticsLogContext::default(),
            serde_json::json!({"target": "focused"}),
        );
        recorder.record(
            sample_record(2_000, "req-b"),
            DiagnosticsLogContext::default(),
            serde_json::json!({"target": "focused"}),
        );
        recorder.record(
            sample_record(3_000, "req-c"),
            DiagnosticsLogContext::default(),
            serde_json::json!({"target": "focused"}),
        );

        let snapshot = recorder.snapshot();
        assert_eq!(snapshot.total_records, 2);
        assert_eq!(snapshot.recent_summaries[0].request_id, "req-c");
        assert_eq!(snapshot.recent_summaries[1].request_id, "req-b");
        assert!(snapshot.log_bytes <= retention.max_log_bytes);
    }
}
