use std::fs;
use std::path::{Path, PathBuf};

use protocol::CanonicalUuid;
use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::config::VoiceInputPaths;

const PAIRED_DEVICES_SCHEMA_VERSION: u8 = 1;
const PAIRED_DEVICES_FILE: &str = "paired_devices.json";

#[derive(Debug, Error)]
pub enum TrustedDevicesError {
    #[error("failed to read trusted device file at '{path}': {source}")]
    Read {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to parse trusted device file at '{path}': {source}")]
    Parse {
        path: String,
        #[source]
        source: serde_json::Error,
    },
    #[error("failed to write trusted device file at '{path}': {source}")]
    Write {
        path: String,
        #[source]
        source: std::io::Error,
    },
}

#[derive(Debug, Clone)]
pub struct PairedDevicesStore {
    path: PathBuf,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PairedDeviceRecord {
    pub pairing_id: CanonicalUuid,
    pub phone_device_id: CanonicalUuid,
    pub phone_name: String,
    pub phone_pubkey: String,
    pub display_name: String,
    pub app_version: String,
    pub pc_id: CanonicalUuid,
    pub pc_tls_spki_sha256: String,
    pub paired_at: u64,
    pub last_seen_at: u64,
    #[serde(default)]
    pub revoked: bool,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub revoked_at: Option<u64>,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PairedDevicesFile {
    pub schema_version: u8,
    #[serde(default)]
    pub devices: Vec<PairedDeviceRecord>,
}

impl PairedDevicesStore {
    #[must_use]
    pub fn new(paths: VoiceInputPaths) -> Self {
        Self {
            path: paths.state_dir().join(PAIRED_DEVICES_FILE),
        }
    }

    #[must_use]
    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn load_or_default(&self) -> Result<PairedDevicesFile, TrustedDevicesError> {
        if !self.path.exists() {
            return Ok(PairedDevicesFile::default());
        }

        let raw = fs::read_to_string(&self.path).map_err(|source| TrustedDevicesError::Read {
            path: self.path.display().to_string(),
            source,
        })?;

        serde_json::from_str(&raw).map_err(|source| TrustedDevicesError::Parse {
            path: self.path.display().to_string(),
            source,
        })
    }

    pub fn save(&self, document: &PairedDevicesFile) -> Result<(), TrustedDevicesError> {
        if let Some(parent) = self.path.parent() {
            fs::create_dir_all(parent).map_err(|source| TrustedDevicesError::Write {
                path: parent.display().to_string(),
                source,
            })?;
        }

        let temp_path = self.path.with_extension("tmp");
        let serialized = serde_json::to_vec_pretty(document)
            .expect("paired devices serialization should be infallible");
        fs::write(&temp_path, serialized).map_err(|source| TrustedDevicesError::Write {
            path: temp_path.display().to_string(),
            source,
        })?;
        fs::rename(&temp_path, &self.path).map_err(|source| TrustedDevicesError::Write {
            path: self.path.display().to_string(),
            source,
        })?;

        Ok(())
    }
}

impl PairedDevicesFile {
    pub fn upsert(&mut self, record: PairedDeviceRecord) {
        if let Some(existing) = self
            .devices
            .iter_mut()
            .find(|existing| existing.phone_device_id == record.phone_device_id)
        {
            *existing = record;
            return;
        }

        self.devices.push(record);
    }

    pub fn revoke(&mut self, pairing_id: CanonicalUuid, now_ms: u64) -> bool {
        let Some(existing) = self
            .devices
            .iter_mut()
            .find(|existing| existing.pairing_id == pairing_id)
        else {
            return false;
        };

        existing.revoked = true;
        existing.revoked_at = Some(now_ms);
        existing.last_seen_at = now_ms;
        true
    }
}

impl Default for PairedDevicesFile {
    fn default() -> Self {
        Self {
            schema_version: PAIRED_DEVICES_SCHEMA_VERSION,
            devices: Vec::new(),
        }
    }
}
