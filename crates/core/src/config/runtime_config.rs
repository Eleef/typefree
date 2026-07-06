use std::fs;
use std::net::Ipv4Addr;
use std::path::Path;

use input::DesktopDeliveryMode;
use protocol::CanonicalUuid;
use serde::{Deserialize, Serialize};
use thiserror::Error;
use uuid::Uuid;

use super::paths::VoiceInputPaths;

const CONFIG_SCHEMA_VERSION: u8 = 5;
const DEFAULT_PC_NAME: &str = "VoiceInputBridge PC";
const DEFAULT_LOCALE: &str = "zh-CN";

#[derive(Debug, Error)]
pub enum ConfigError {
    #[error("required environment variable '{0}' is not available")]
    MissingEnv(&'static str),
    #[error("failed to read config file at '{path}': {source}")]
    ReadFile {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to write config file at '{path}': {source}")]
    WriteFile {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to parse config file at '{path}': {source}")]
    ParseFile {
        path: String,
        #[source]
        source: serde_json::Error,
    },
    #[error("generated config contains invalid desktop identity: {0}")]
    InvalidGeneratedIdentity(String),
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DesktopConfig {
    pub pc_id: CanonicalUuid,
    pub pc_name: String,
    pub delivery_mode: DesktopDeliveryMode,
    pub preferred_pairing_ipv4: Option<String>,
    pub preferred_locale: String,
    pub autostart_preference: Option<bool>,
    pub autostart_prompt_dismissed: bool,
}

#[derive(Debug, Clone)]
pub struct DesktopConfigStore {
    paths: VoiceInputPaths,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
struct DesktopConfigFile {
    schema_version: u8,
    pc_id: CanonicalUuid,
    pc_name: String,
    #[serde(default = "default_delivery_mode")]
    delivery_mode: DesktopDeliveryMode,
    #[serde(default)]
    preferred_pairing_ipv4: Option<String>,
    #[serde(default = "default_locale")]
    preferred_locale: String,
    #[serde(default)]
    autostart_preference: Option<bool>,
    #[serde(default)]
    autostart_prompt_dismissed: bool,
}

impl DesktopConfigStore {
    #[must_use]
    pub fn new(paths: VoiceInputPaths) -> Self {
        Self { paths }
    }

    pub fn load_or_create(&self) -> Result<DesktopConfig, ConfigError> {
        let config_path = self.paths.config_path();
        if config_path.exists() {
            let raw = fs::read_to_string(&config_path).map_err(|source| ConfigError::ReadFile {
                path: config_path.display().to_string(),
                source,
            })?;
            let parsed: DesktopConfigFile =
                serde_json::from_str(&raw).map_err(|source| ConfigError::ParseFile {
                    path: config_path.display().to_string(),
                    source,
                })?;
            return Ok(DesktopConfig {
                pc_id: parsed.pc_id,
                pc_name: sanitize_pc_name(&parsed.pc_name),
                delivery_mode: parsed.delivery_mode,
                preferred_pairing_ipv4: sanitize_optional_ipv4(
                    parsed.preferred_pairing_ipv4.as_deref(),
                ),
                preferred_locale: sanitize_locale(&parsed.preferred_locale),
                autostart_preference: parsed.autostart_preference,
                autostart_prompt_dismissed: parsed.autostart_prompt_dismissed,
            });
        }

        let generated = DesktopConfigFile {
            schema_version: CONFIG_SCHEMA_VERSION,
            pc_id: CanonicalUuid::parse_str(&Uuid::new_v4().to_string())
                .map_err(ConfigError::InvalidGeneratedIdentity)?,
            pc_name: infer_pc_name(),
            delivery_mode: default_delivery_mode(),
            preferred_pairing_ipv4: None,
            preferred_locale: default_locale(),
            autostart_preference: None,
            autostart_prompt_dismissed: false,
        };

        write_json_file(&config_path, &generated)?;

        Ok(DesktopConfig {
            pc_id: generated.pc_id,
            pc_name: generated.pc_name,
            delivery_mode: generated.delivery_mode,
            preferred_pairing_ipv4: generated.preferred_pairing_ipv4,
            preferred_locale: generated.preferred_locale,
            autostart_preference: generated.autostart_preference,
            autostart_prompt_dismissed: generated.autostart_prompt_dismissed,
        })
    }

    pub fn set_delivery_mode(
        &self,
        delivery_mode: DesktopDeliveryMode,
    ) -> Result<DesktopConfig, ConfigError> {
        let mut config = self.load_or_create()?;
        config.delivery_mode = delivery_mode;
        self.persist(&config)?;
        Ok(config)
    }

    pub fn set_preferred_pairing_ipv4(
        &self,
        preferred_pairing_ipv4: Option<Ipv4Addr>,
    ) -> Result<DesktopConfig, ConfigError> {
        let mut config = self.load_or_create()?;
        config.preferred_pairing_ipv4 = preferred_pairing_ipv4.map(|ipv4| ipv4.to_string());
        self.persist(&config)?;
        Ok(config)
    }

    pub fn set_preferred_locale(
        &self,
        preferred_locale: &str,
    ) -> Result<DesktopConfig, ConfigError> {
        let mut config = self.load_or_create()?;
        config.preferred_locale = sanitize_locale(preferred_locale);
        self.persist(&config)?;
        Ok(config)
    }

    pub fn record_autostart_preference(&self, enabled: bool) -> Result<DesktopConfig, ConfigError> {
        let mut config = self.load_or_create()?;
        config.autostart_preference = Some(enabled);
        self.persist(&config)?;
        Ok(config)
    }

    pub fn dismiss_autostart_prompt(&self) -> Result<DesktopConfig, ConfigError> {
        let mut config = self.load_or_create()?;
        config.autostart_prompt_dismissed = true;
        self.persist(&config)?;
        Ok(config)
    }

    fn persist(&self, config: &DesktopConfig) -> Result<(), ConfigError> {
        let file = DesktopConfigFile {
            schema_version: CONFIG_SCHEMA_VERSION,
            pc_id: config.pc_id,
            pc_name: sanitize_pc_name(&config.pc_name),
            delivery_mode: config.delivery_mode,
            preferred_pairing_ipv4: sanitize_optional_ipv4(
                config.preferred_pairing_ipv4.as_deref(),
            ),
            preferred_locale: sanitize_locale(&config.preferred_locale),
            autostart_preference: config.autostart_preference,
            autostart_prompt_dismissed: config.autostart_prompt_dismissed,
        };
        write_json_file(&self.paths.config_path(), &file)
    }
}

fn default_delivery_mode() -> DesktopDeliveryMode {
    DesktopDeliveryMode::Automatic
}

fn default_locale() -> String {
    DEFAULT_LOCALE.to_owned()
}

fn infer_pc_name() -> String {
    for key in ["COMPUTERNAME", "HOSTNAME"] {
        if let Ok(value) = std::env::var(key) {
            let trimmed = value.trim();
            if !trimmed.is_empty() {
                return sanitize_pc_name(trimmed);
            }
        }
    }

    DEFAULT_PC_NAME.to_owned()
}

fn sanitize_pc_name(raw: &str) -> String {
    let mut value = raw.trim().replace('\n', " ");
    if value.is_empty() {
        value = DEFAULT_PC_NAME.to_owned();
    }

    if value.chars().count() > 64 {
        value = value.chars().take(64).collect();
    }

    value
}

fn sanitize_optional_ipv4(raw: Option<&str>) -> Option<String> {
    raw.and_then(|value| value.trim().parse::<Ipv4Addr>().ok())
        .map(|ipv4| ipv4.to_string())
}

fn sanitize_locale(raw: &str) -> String {
    match raw.trim() {
        "en" => "en".to_owned(),
        "zh-CN" | "zh" => "zh-CN".to_owned(),
        _ => DEFAULT_LOCALE.to_owned(),
    }
}

fn write_json_file(path: &Path, value: &DesktopConfigFile) -> Result<(), ConfigError> {
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent).map_err(|source| ConfigError::WriteFile {
            path: parent.display().to_string(),
            source,
        })?;
    }

    let temp_path = path.with_extension("tmp");
    let serialized = serde_json::to_vec_pretty(value).expect("config serialization should succeed");
    fs::write(&temp_path, serialized).map_err(|source| ConfigError::WriteFile {
        path: temp_path.display().to_string(),
        source,
    })?;
    fs::rename(&temp_path, path).map_err(|source| ConfigError::WriteFile {
        path: path.display().to_string(),
        source,
    })?;

    Ok(())
}

#[cfg(test)]
mod tests {
    use tempfile::tempdir;

    use super::{CONFIG_SCHEMA_VERSION, DesktopConfigStore, VoiceInputPaths};

    #[test]
    fn persists_autostart_preference_and_prompt_dismissal() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let store = DesktopConfigStore::new(paths.clone());

        let initial = store.load_or_create().unwrap();
        assert_eq!(initial.autostart_preference, None);
        assert!(!initial.autostart_prompt_dismissed);

        let dismissed = store.dismiss_autostart_prompt().unwrap();
        assert_eq!(dismissed.autostart_preference, None);
        assert!(dismissed.autostart_prompt_dismissed);

        let enabled = store.record_autostart_preference(true).unwrap();
        assert_eq!(enabled.autostart_preference, Some(true));
        assert!(enabled.autostart_prompt_dismissed);

        let reloaded = store.load_or_create().unwrap();
        assert_eq!(reloaded.autostart_preference, Some(true));
        assert!(reloaded.autostart_prompt_dismissed);

        let raw = std::fs::read_to_string(paths.config_path()).unwrap();
        let json: serde_json::Value = serde_json::from_str(&raw).unwrap();
        assert_eq!(
            json["schema_version"].as_u64(),
            Some(u64::from(CONFIG_SCHEMA_VERSION))
        );
        assert_eq!(json["autostart_preference"].as_bool(), Some(true));
        assert_eq!(json["autostart_prompt_dismissed"].as_bool(), Some(true));
    }

    #[test]
    fn persists_preferred_pairing_ipv4() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let store = DesktopConfigStore::new(paths.clone());

        let initial = store.load_or_create().unwrap();
        assert_eq!(initial.preferred_pairing_ipv4, None);

        let updated = store
            .set_preferred_pairing_ipv4(Some(std::net::Ipv4Addr::new(192, 168, 6, 100)))
            .unwrap();
        assert_eq!(
            updated.preferred_pairing_ipv4.as_deref(),
            Some("192.168.6.100")
        );

        let reloaded = store.load_or_create().unwrap();
        assert_eq!(
            reloaded.preferred_pairing_ipv4.as_deref(),
            Some("192.168.6.100")
        );

        let cleared = store.set_preferred_pairing_ipv4(None).unwrap();
        assert_eq!(cleared.preferred_pairing_ipv4, None);

        let raw = std::fs::read_to_string(paths.config_path()).unwrap();
        let json: serde_json::Value = serde_json::from_str(&raw).unwrap();
        assert!(json["preferred_pairing_ipv4"].is_null());
    }

    #[test]
    fn persists_preferred_locale() {
        let temp = tempdir().unwrap();
        let paths =
            VoiceInputPaths::from_roots(temp.path().join("appdata"), temp.path().join("local"));
        let store = DesktopConfigStore::new(paths.clone());

        let initial = store.load_or_create().unwrap();
        assert_eq!(initial.preferred_locale, "zh-CN");

        let updated = store.set_preferred_locale("en").unwrap();
        assert_eq!(updated.preferred_locale, "en");

        let reloaded = store.load_or_create().unwrap();
        assert_eq!(reloaded.preferred_locale, "en");

        let fallback = store.set_preferred_locale("fr-FR").unwrap();
        assert_eq!(fallback.preferred_locale, "zh-CN");

        let raw = std::fs::read_to_string(paths.config_path()).unwrap();
        let json: serde_json::Value = serde_json::from_str(&raw).unwrap();
        assert_eq!(json["preferred_locale"].as_str(), Some("zh-CN"));
    }
}
